# Test262 built-ins directories in Akashic

This milestone runs the upstream `Object`, `Function` and `Math` directories of Test262's built-ins whole, at revision `b0f0d0972a66d8d35665c16edba725889faef15b`, with the harness files they include, `propertyHelper.js` among them. The fixtures are the upstream files byte for byte, each checked against its git blob hash when copied. [Case list](test262-builtins.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261205-231323.338-0145` passed every required execution of the 3,531 files the engine runs, 6,968 executions in all, together with the starter, operator and language milestones and the local and stress checks, 9,378 Test262 executions in the default unit, on MegaPad `95d0c6a3`. The unit took 439.5 seconds and peaked at 201 MiB.

| Directory below `test/built-ins/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `Object` | 2,926 | 485 | 5,832 |
| `Function` | 326 | 183 | 578 |
| `Math` | 279 | 48 | 558 |

The other 716 files need something the engine does not have yet, each named in the exclusion list by a feature tag, an include or the file itself. RegExp accounts for 109, `Reflect.construct` (through `isConstructor.js`) for 72, Proxy for 59, the legacy `__proto__` and `__defineGetter__` family for 56, the legacy `caller` and `arguments` properties of functions for 55, iteration for 51, and `Date` methods and `JSON` for 50 each. Another 55 wait for the `String` and `Array` parts of this slice, which add their own directories. Eleven test duplicate parameter names in sloppy functions, which the compiler refuses, and five the `finally` clause.

Eight files that call a `Math` function for many operands, seven of them here and one in the exponentiation directory, need between 9 and 51 million guest steps; they run with budgets of their own of about 1.3 times that, beside the 5 million that every other execution keeps. `Math/sqrt/results.js` is excluded for speed rather than a missing feature: compiling its 2,000 seventeen-digit decimal literals takes over 400 million guest steps.

## Reproducing the results

From the fantasy-engine checkout, run the built-ins group alone with

```sh
AKASHIC_TEST262_GROUP=builtins python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/built-ins/Math/` in place of the group name selects the matching files of every group.
