# Test262 built-ins directories in Akashic

This milestone runs the upstream `Object`, `Function`, `Math`, `String` and `Array` directories of Test262's built-ins whole, at revision `b0f0d0972a66d8d35665c16edba725889faef15b`, with the harness files they include, `propertyHelper.js` among them. The fixtures are the upstream files byte for byte, each checked against its git blob hash when copied. [Case list](test262-builtins.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261206-010920.450-2218` passed every required execution of the 7,215 files the engine runs, 14,296 executions in all, together with the starter, operator and language milestones and the local and stress checks, 16,708 Test262 executions in the default unit, on MegaPad `95d0c6a3`. The unit took 769.7 seconds and peaked at 226 MiB.

| Directory below `test/built-ins/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `Object` | 2,976 | 435 | 5,932 |
| `Function` | 326 | 183 | 578 |
| `Math` | 279 | 48 | 558 |
| `String` | 953 | 270 | 1,906 |
| `Array` | 2,681 | 403 | 5,322 |

The other 1,339 files need something the engine does not have yet, each named in the exclusion list by a feature tag, an include, a path or the file itself. RegExp accounts for 334, among them every file of `String.prototype.match`, `matchAll` and `search`, `Reflect.construct` (through `isConstructor.js`) for 156, typed arrays for 108, iteration for 104, among them every file of `Array.prototype.keys`, `values` and `entries`, Promise jobs for 96, most of them `Array.fromAsync`, Proxy for 91, `JSON` for 70, the legacy `caller` and `arguments` properties of functions for 57, the legacy `__proto__` and `__defineGetter__` family for 56, and `Date` methods for 51. Four `Array` files test its `Symbol.species` getter, which waits until property reads check accessors more cheaply. Twelve `String` files map case beyond ASCII and Latin-1 and four normalize text beyond them, which need Unicode tables the engine does not have. Twelve test duplicate parameter names in sloppy functions, which the compiler refuses, and seven the `finally` clause.

Eight files that call a `Math` function for many operands, seven of them here and one in the exponentiation directory, need between 9 and 51 million guest steps, and `String/prototype/repeat/repeat-string-n-times.js`, which builds a 10,000-unit string by appending one unit at a time, needs 227 million. Seventeen `Array` files that work through a few hundred elements, a sparse array-like or many sorts need between 5 and 209 million. They run with budgets of their own of about 1.3 times that, beside the 5 million that every other execution keeps. Eight `Array` files are excluded for speed: seven iterate a sparse array of a million indices, which visits every index, and one sorts 2,048 elements with a comparator; each takes over 400 million guest steps, since an element access converts its index to a property name. `Math/sqrt/results.js` is excluded for speed rather than a missing feature: compiling its 2,000 seventeen-digit decimal literals takes over 400 million guest steps.

## Reproducing the results

From the fantasy-engine checkout, run the built-ins group alone with

```sh
AKASHIC_TEST262_GROUP=builtins python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/built-ins/Math/` in place of the group name selects the matching files of every group.
