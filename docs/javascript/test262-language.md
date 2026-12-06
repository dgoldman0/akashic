# Test262 language directories in Akashic

This milestone runs 27 whole upstream directories of operator and statement tests at Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. They cover the operators and statements ordinary scripts use: arithmetic remainder and exponentiation, bitwise operators and shifts, prefix and postfix updates, compound and logical assignment, comma, `delete`, `in`, `void`, the conditional operator, optional chaining and nullish coalescing, and the `continue`, labelled, `do`-`while`, `for` and `switch` statements. The case list names the directories, and the fixtures are the upstream files byte for byte. [Case list](test262-language.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261205-194940.642-0de5` passed every required execution of the 1,163 files the engine runs, 2,169 executions in all, together with the starter and operator milestones and the local and stress checks, on MegaPad `95d0c6a3`. The unit took 145.0 seconds and peaked at 175 MiB.

| Directory below `test/language/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `expressions/bitwise-and` | 26 | 4 | 51 |
| `expressions/bitwise-not` | 16 | 0 | 32 |
| `expressions/bitwise-or` | 26 | 4 | 51 |
| `expressions/bitwise-xor` | 26 | 4 | 51 |
| `expressions/coalesce` | 22 | 2 | 44 |
| `expressions/comma` | 5 | 1 | 10 |
| `expressions/compound-assignment` | 352 | 103 | 637 |
| `expressions/conditional` | 20 | 2 | 40 |
| `expressions/delete` | 49 | 20 | 72 |
| `expressions/exponentiation` | 34 | 10 | 68 |
| `expressions/in` | 14 | 22 | 26 |
| `expressions/left-shift` | 41 | 4 | 81 |
| `expressions/logical-assignment` | 54 | 27 | 87 |
| `expressions/modulus` | 35 | 5 | 69 |
| `expressions/optional-chaining` | 23 | 15 | 46 |
| `expressions/postfix-decrement` | 32 | 5 | 59 |
| `expressions/postfix-increment` | 33 | 5 | 60 |
| `expressions/prefix-decrement` | 29 | 5 | 52 |
| `expressions/prefix-increment` | 28 | 5 | 51 |
| `expressions/right-shift` | 33 | 4 | 65 |
| `expressions/unsigned-right-shift` | 44 | 1 | 87 |
| `expressions/void` | 9 | 0 | 18 |
| `statements/continue` | 22 | 2 | 44 |
| `statements/do-while` | 31 | 5 | 61 |
| `statements/for` | 88 | 297 | 171 |
| `statements/labeled` | 10 | 14 | 16 |
| `statements/switch` | 61 | 50 | 120 |

The other 616 files need something the engine does not have yet. Each one is excluded by a rule that names it: a Test262 feature tag the file declares, such as `destructuring-binding` (286 files) or the class features (103), a flag such as `async`, or the file itself with its reason. The `with` statement accounts for 62 files, and 26 test BigInt remainder, shifts or bitwise operators. Another 38 need the `Math`, `Object`, `Function`, `Array` or `String` built-ins of the next library slice, and their exclusions end there. A rule that names a file or path must still select a listed file, so a rule left behind after its feature lands fails the unit.

Twelve shift files that iterate over many operand pairs need between 32 and 36 million guest steps each. They run with budgets of their own, 47 million steps, beside the 5 million that every other execution keeps.

## How the runner executes a file

Each execution starts from a fresh machine with a fresh realm, the Test262 host bindings and, outside raw mode, the pinned harness, as the [first milestone](test262-plan.md) requires. Building that machine is the same work every time: loading KDOS and the engine takes 0.45 seconds and the harness 0.09 seconds of the 0.58 seconds an execution used to take. The unit therefore builds each image once and forks the test process for every execution. The child runs the file in a copy-on-write image of exactly that state and reports its result, guest steps and printed text through a pipe, and one child runs at a time. An execution now costs about 25 milliseconds, and its step count matches a run on a newly built machine. Harness files that a test lists under `includes` load in the child before the test.

## Reproducing the results

From the fantasy-engine checkout, run the language group alone with

```sh
AKASHIC_TEST262_GROUP=language python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/language/expressions/modulus/` in place of the group name selects the matching files of every group.
