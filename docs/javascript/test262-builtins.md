# Test262 built-ins directories in Akashic

This milestone runs the upstream `Object`, `Function`, `Math`, `String`, `Array`, `Error`, `NativeErrors`, `ArrayIteratorPrototype`, `StringIteratorPrototype` and `Iterator/prototype/Symbol.iterator` directories of Test262's built-ins whole, at revision `b0f0d0972a66d8d35665c16edba725889faef15b`, with the harness files they include, `propertyHelper.js` and `nativeErrors.js` among them. The fixtures are the upstream files byte for byte, each checked against its git blob hash when copied. [Case list](test262-builtins.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261206-020545.952-a3fc` passed every required execution of the 7,382 files the engine runs, 14,625 executions in all, together with the starter, operator and language milestones and the local and stress checks, 17,226 Test262 executions in the default unit, on MegaPad `95d0c6a3`. The unit took 747.4 seconds and peaked at 228 MiB.

| Directory below `test/built-ins/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `Object` | 2,998 | 413 | 5,976 |
| `Function` | 339 | 170 | 600 |
| `Math` | 279 | 48 | 558 |
| `String` | 964 | 259 | 1,928 |
| `Array` | 2,736 | 348 | 5,429 |
| `Error` | 49 | 44 | 98 |
| `NativeErrors` | 82 | 12 | 164 |
| `ArrayIteratorPrototype` | 18 | 10 | 28 |
| `StringIteratorPrototype` | 7 | 0 | 14 |
| `Iterator/prototype/Symbol.iterator` | 5 | 0 | 10 |

The other 1,304 files need something the engine does not have yet, each named in the exclusion list by a feature tag, an include, a path or the file itself. RegExp accounts for 335, among them every file of `String.prototype.match`, `matchAll` and `search`, `Reflect.construct` (through `isConstructor.js`) for 170, typed arrays for 118, Promise jobs for 96, most of them `Array.fromAsync`, Proxy for 97, `JSON` for 70, the legacy `caller` and `arguments` properties of functions for 57, the legacy `__proto__` and `__defineGetter__` family for 56, `Date` methods for 51, and built-ins that iteration now serves but the engine does not provide yet, `Object.fromEntries`, `Object.groupBy` and `Map.groupBy`, the `Iterator` helpers and `Math.sumPrecise`, for 50. Four `Array` files test its `Symbol.species` getter, which waits until property reads check accessors more cheaply. Twelve `String` files map case beyond ASCII and Latin-1 and four normalize text beyond them, which need Unicode tables the engine does not have. The 24 `Error` files left are those of the `Error.prototype.stack` proposal, which the engine does not provide.

Eight files that call a `Math` function for many operands, seven of them here and one in the exponentiation directory, need between 9 and 51 million guest steps, and `String/prototype/repeat/repeat-string-n-times.js`, which builds a 10,000-unit string by appending one unit at a time, needs 227 million. Seventeen `Array` files that work through a few hundred elements, a sparse array-like or many sorts need between 5 and 209 million, `Array/prototype/methods-called-as-functions.js`, which calls each `Array.prototype` method as a plain function and so compiles the library source of every one, needs 15.2 million, `NativeErrors/cause_property_native_error.js`, which checks the `cause` property of all seven error constructors four ways, needs 8.4 million, and `Object/internals/DefineOwnProperty/nan-equivalence-define-own-property-reconfigure.js`, which defines and redefines a property for each ordered pair of nine NaN values, needs 14.7 million. They run with budgets of their own of about 1.3 times that, beside the 5 million that every other execution keeps. `Function/prototype/bind/instance-name-non-string.js`, which runs `propertyHelper.js`'s attribute checks on six bound functions, needs about 5 million, and runs with 6.5 million, since compile work that every file shares takes it past the default. Eight `Array` files are excluded for speed: seven iterate a sparse array of a million indices, which visits every index, and one sorts 2,048 elements with a comparator; each takes over 400 million guest steps, since an element access converts its index to a property name. `Math/sqrt/results.js` is excluded for speed rather than a missing feature: compiling its 2,000 seventeen-digit decimal literals takes over 400 million guest steps.

## Reproducing the results

From the fantasy-engine checkout, run the built-ins group alone with

```sh
AKASHIC_TEST262_GROUP=builtins python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/built-ins/Math/` in place of the group name selects the matching files of every group.
