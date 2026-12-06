# Test262 built-ins directories in Akashic

This milestone runs the upstream `Object`, `Function`, `Math` and `String` directories of Test262's built-ins whole, at revision `b0f0d0972a66d8d35665c16edba725889faef15b`, with the harness files they include, `propertyHelper.js` among them. The fixtures are the upstream files byte for byte, each checked against its git blob hash when copied. [Case list](test262-builtins.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261206-000732.814-4675` passed every required execution of the 4,499 files the engine runs, 8,904 executions in all, together with the starter, operator and language milestones and the local and stress checks, 11,316 Test262 executions in the default unit, on MegaPad `95d0c6a3`. The unit took 502.5 seconds and peaked at 209 MiB.

| Directory below `test/built-ins/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `Object` | 2,943 | 468 | 5,866 |
| `Function` | 326 | 183 | 578 |
| `Math` | 279 | 48 | 558 |
| `String` | 951 | 272 | 1,902 |

The other 971 files need something the engine does not have yet, each named in the exclusion list by a feature tag, an include, a path or the file itself. RegExp accounts for 306, among them every file of `String.prototype.match`, `matchAll` and `search`, `Reflect.construct` (through `isConstructor.js`) for 109, Proxy for 59, iteration for 57, the legacy `__proto__` and `__defineGetter__` family for 56, the legacy `caller` and `arguments` properties of functions for 55, and `Date` methods and `JSON` for 50 each. Another 38 wait for the `Array` part of this slice, which adds its own directory. Twelve `String` files map case beyond ASCII and Latin-1 and four normalize text beyond them, which need Unicode tables the engine does not have. Eleven test duplicate parameter names in sloppy functions, which the compiler refuses, and five the `finally` clause.

Eight files that call a `Math` function for many operands, seven of them here and one in the exponentiation directory, need between 9 and 51 million guest steps, and `String/prototype/repeat/repeat-string-n-times.js`, which builds a 10,000-unit string by appending one unit at a time, needs 227 million; they run with budgets of their own of about 1.3 times that, beside the 5 million that every other execution keeps. `Math/sqrt/results.js` is excluded for speed rather than a missing feature: compiling its 2,000 seventeen-digit decimal literals takes over 400 million guest steps.

## Reproducing the results

From the fantasy-engine checkout, run the built-ins group alone with

```sh
AKASHIC_TEST262_GROUP=builtins python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/built-ins/Math/` in place of the group name selects the matching files of every group.
