<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# JavaScript engine measurements, 2026-12-05

Akashic's [engine page](../../docs/javascript/engine.md) describes the engine and how it is checked. These are the guest-step and memory measurements that page carried until 2026-12-06, word for word: the engine before its core (Akashic `7a910967`) against the core (`e9b09d16`), the core with its memory budget (`dc8417cd`) against compile-time name resolution, and the standard library measured the same way.

The table compares the engine before this core, at Akashic `7a910967`, with the engine at `e9b09d16`, both on MegaPad `95d0c6a3`. Memory is the rise of XMEM-HERE during the evaluation; the earlier engine ran each failing script until it had taken the machine's free 8.3 MB.

| Script | Guest steps, 7a910967 | Guest steps, e9b09d16 |
| --- | ---: | ---: |
| 21 starter executions | 8.87M | 9.76M |
| 174 operator executions | 230.2M | 238.7M |
| Loading the Test262 harness into a realm | 2.87M | 3.10M |
| 10,000 additions | 101.6M, 6.8 MB | 54.2M, 0.27 MB |
| 1,000,000 additions | JS-E-MEMORY after 125.2M | 5,415M, 0.27 MB |
| 4,000 string appends | JS-E-MEMORY after 14.9M | 29.6M, 2.2 MB |
| 500 properties and 500 short-lived objects | 92.9M, 2.0 MB | 49.4M, 0.42 MB |
| 20,000 iterations building two closures | JS-E-MEMORY after 75.8M | 402.5M, 0.29 MB |
| Unbounded recursion | JS-E-MEMORY after 69.8M | RangeError caught after 149.3M |

The loops take between half and three quarters of their former steps. The Test262 executions spend most of theirs compiling: compiling `harness/assert.js` without running it takes 2.39M of the 3.10M steps that load the harness, against 2.24M before, because every identifier is now hashed with FNV-1a and every node is sized to its class. A loop iteration still costs a few thousand steps, most of them in looking up variables by name.

Resolving names at compile time takes the loops further. The second table compares the engine with its memory budget, at Akashic `dc8417cd`, with the engine that resolves names, both on MegaPad `95d0c6a3` and measured by `measure_javascript.py`. The additions loop runs at the top level of its script, so its gain comes from the cached global bindings and from its body block, which no longer makes an environment on each iteration; that block was the loop's only garbage. Compiling now does the resolution as well, so loading the harness costs 5% more.

| Script | Guest steps, dc8417cd | Guest steps, resolved names |
| --- | ---: | ---: |
| 21 starter executions | 9.65M | 9.68M |
| Loading the Test262 harness into a realm | 2.88M | 3.01M |
| 1,000,000 additions | 5,512M, 0.27 MB | 3,875M, 0.02 MB |
| 4,000 string appends | 30.6M | 25.9M |
| 2,000 properties and 20,000 short-lived objects | 590.5M | 393.9M |
| 20,000 iterations building two closures | 415.7M | 378.3M |
| Unbounded recursion within a 2 MiB budget | 96.8M | 89.2M |

The 2,169 language executions take 2,350M steps against 2,388M before. A loop iteration that adds to a global still costs about 3,900 steps, most of them in dispatching and running its eighteen instructions.

With the standard library, measured the same way on MegaPad `95d0c6a3`, the 2,219 language executions take 1,654M steps and loading the harness 2.34M, against 2,350M for 2,169 executions and 3.01M with resolved names: evaluations no longer end with a full collection. One million additions still take 3,875M steps, while 4,000 string appends take 29.6M against 25.9M, 2,000 properties and 20,000 short-lived objects 410.6M against 393.9M and unbounded recursion within a 2 MiB budget 91.8M against 89.2M, since every collection now marks the realm's `Object` and `Function` built-ins; 20,000 closure pairs take 344.5M against 378.3M. Probing property indexes from the low bits of the hash brings the 2,000 properties and 20,000 short-lived objects to 300.1M steps. With the `Array` built-ins the 2,221 language executions take 1,677.7M against 1,669.6M, those that make an array paying for `Array`, and opening a context takes 57,100 steps.

## Collection where a block is refused, 2026-12-06

This change collects where a context's budget or KDOS refuses a block, and no longer shrinks the allowance between collections as the budget fills. The figures compare it with its parent, Akashic `ec51830c`, both on MegaPad `36536664`; the parent's figures on MegaPad `95d0c6a3` are the same step for step.

Before the change, the allowance between collections was at most half the room the budget had left, so near the budget the context collected ever more often. In the unit's deep recursion check, a 2 MiB context in a Test262 realm, those late collections marked the whole live recursion and freed nothing, and their number followed the room left at exhaustion. With `heap.f` instrumented to log array growth and collections, the first exhaustion took these guest steps with no, one and two unused cells added to the context record:

| Unused cells | Before | After |
| ---: | ---: | ---: |
| 0 | 109,264,685 | 35,267,517 |
| 1 | 137,966,974 | 35,267,617 |
| 2 | 137,967,434 | 35,267,717 |

Uninstrumented, the check's three exhaustions take 35,245,456, 35,599,932 and 35,699,806 steps, where the first two took 109,240,278 and 96,771,927; the memory high-water mark stays where the first exhaustion left it, as before.

`measure_javascript.py` before and after:

| Measurement | ec51830c | This change |
| --- | ---: | ---: |
| 9,057 language executions | 6,074,033,190 | 6,081,957,006 |
| Loading the Test262 harness into a realm | 2,337,178 | 2,339,596 |
| Opening a context | 57,085 | 57,293 |
| A collection in a fresh context | 32,052 | 32,032 |
| 1,000,000 additions | 3,876,076,169 | 3,876,076,384 |
| 4,000 string appends | 29,622,544 | 29,742,349 |
| 2,000 properties and 20,000 short-lived objects | 300,009,274 | 300,092,463 |
| 20,000 iterations building two closures | 347,643,727 | 347,938,167 |
| Unbounded recursion within a 2 MiB budget | 92,019,898 | 35,287,674 |

The language executions take 0.13% more: 9,055 grew, by 477 steps at the median and by at most 18,171, for `language/expressions/right-shift/S11.7.2_A4_T2.js` and its 60 KB of source, and two fell. The stress checks' memory rises are unchanged. `built-ins/Function/prototype/bind/instance-name-non-string.js` takes 5,013,736 steps ordinary and 5,023,817 strict (5,009,324 and 5,019,387 before), `built-ins/Array/prototype/sort/precise-setter-appends-elements.js` 4,787,366 and 4,794,610 (4,785,769 and 4,793,051), and `language/expressions/addition/S11.6.1_A1.js` 676,863 and 681,566 (675,393 and 680,096).

The unit's new check, in which a 128 KiB budget refuses blocks while strings, objects, arrays and key lists are built and while `eval` compiles, takes 31,026,389 steps against its ceiling of 41M.

Two debug copies of the engine forced the new paths through the unit's Test262 executions, each with 400M steps, whose outcomes had to match the unit's expectations. The first refused every other block take of a running program, so page and array takes went through a collection with the stacks as roots, and refused the first block take of every compilation, so each compilation started again; none of every 20th execution, 1,203 in all, differed. The second also collected with the stacks as roots at every 97th allocation of a running program; none of every 40th execution, 602 in all, differed. In both copies 28 property-write checks gave the engine's own results.

## Bracket groups found once, 2026-12-06

This change records, in each opening bracket's token, the token after its group, so that no group is scanned twice, and classifies tokens with a 256-byte table. The figures compare it with its parent, Akashic `bb340a55`, and with `ec51830c` before that, all on MegaPad `36536664`. Each snippet ran twice in one context with the Test262 harness, the first run paying first-use costs:

| Snippet | ec51830c | bb340a55 | This change |
| --- | ---: | ---: | ---: |
| `({a: 1});` | 17,676 / 18,035 | 17,835 / 18,232 | 17,280 / 17,677 |
| A literal nested six deep | 184,696 / 87,172 | 185,285 / 87,463 | 176,848 / 79,026 |
| Eight object literals that each hold a function | 260,538 / 254,890 | 260,883 / 255,311 | 258,371 / 252,799 |
| An array literal of 20 numbers | 144,284 / 143,644 | 144,499 / 143,935 | 142,727 / 142,163 |
| Nested array literals and array and object patterns | 1,119,844 / 289,300 | 1,121,233 / 289,863 | 1,112,302 / 284,636 |
| An expression of 300 additions, 606 tokens | 1,577,699 / 1,573,523 | 1,578,680 / 1,574,466 | 1,578,680 / 1,574,466 |

Whole files, ordinary and strict:

| File | ec51830c | bb340a55 | This change |
| --- | ---: | ---: | ---: |
| `language/expressions/addition/S11.6.1_A1.js` | 675,393 / 680,096 | 676,863 / 681,566 | 676,863 / 681,566 |
| `built-ins/Function/prototype/bind/instance-name-non-string.js` | 5,009,324 / 5,019,387 | 5,013,736 / 5,023,817 | 5,012,484 / 5,022,565 |
| `built-ins/Array/prototype/sort/precise-setter-appends-elements.js` | 4,785,769 / 4,793,051 | 4,787,366 / 4,794,610 | 4,785,542 / 4,792,786 |
| `language/expressions/addition/S11.6.1_A2.2_T1.js` | 1,274,493 / 1,281,029 | 1,275,682 / 1,282,218 | 1,257,011 / 1,263,547 |

The 9,057 language executions take 6,064,209,781 steps against 6,081,957,006 (-0.29%): none grew, 6,518 fell, by 634 steps at the median, 305 of them by more than 1%, and `language/statements/try/S12.14_A7_T3.js` the most, by 39,509 of 1,688,876. Loading the harness takes 2,333,810 steps against 2,339,596; opening a context, a fresh collection and the stress checks take what they took, apart from a few hundred steps fewer for the property and recursion checks.

## Property writes with one search, 2026-12-06

This change makes a property write search the prototype chain once and drops the context's has-accessors flag. The figures compare it with its parent, Akashic `9abff4f7`, both on MegaPad `36536664`. Each loop of 2,000 iterations ran in one context, before and after the context made `Array`, whose `Symbol.species` getter is an accessor; before this change that getter made every later write look for a setter:

| Loop | Before `Array`, 9abff4f7 | Before `Array`, this change | After `Array`, 9abff4f7 | After `Array`, this change |
| --- | ---: | ---: | ---: | ---: |
| `w.a = i` in global code | 7,913,156 | 7,875,156 | 8,341,388 | 7,871,388 |
| `w.a = i` in a function | 8,110,561 | 8,072,561 | 8,541,035 | 8,071,035 |
| `t = t + o.a` in global code | 8,999,463 | 8,999,463 | 9,139,261 | 8,991,261 |
| `t = t + o.a` in a function | 9,258,576 | 9,258,576 | 9,407,121 | 9,259,121 |

In the same context, 28 checks of writes gave the same results before and after: setters reached on the receiver, through `Object.create` and through a constructor's prototype; getter-only accessors and read-only properties along the chain, in ordinary and strict code; a setter on `Object.prototype` for `length` behind an array's virtual length and one on `Array.prototype` for an index; a string's length and other properties and a setter on `String.prototype`; a global accessor written by name; a built-in function's `name`; frozen and non-extensible objects; an object given 100 properties; an array's length and elements; writes to numbers, `null` and `undefined`; and compound assignment through an accessor.

`built-ins/Function/prototype/bind/instance-name-non-string.js` takes 4,962,330 steps ordinary and 4,972,411 strict (5,012,484 and 5,022,565 before), and `built-ins/Array/prototype/sort/precise-setter-appends-elements.js` 4,728,129 and 4,735,373 (4,785,542 and 4,792,786); `language/expressions/addition/S11.6.1_A1.js` and `S11.6.1_A2.2_T1.js` take what they took. The 9,057 language executions take 6,054,936,306 steps against 6,064,209,781 (-0.15%): 3,529 fell, `language/statements/try/S12.14_A12_T3.js` the most, by 135,394 of 3,715,049, and 311 grew, by at most 968, for `language/expressions/assignment/11.13.1-4-6-s.js`, whose `Function.length = 42` now walks the prototype chain before the virtual length refuses it. Loading the harness takes 2,328,974 steps against 2,333,810, and 2,000 properties with 20,000 short-lived objects 294,382,545 against 300,092,043 (-1.9%); opening a context, a fresh collection and the other stress checks take what they took, and an open context holds 16 bytes less.

## Built-in methods made on first touch, 2026-12-06

This change leaves the methods of `Object`, `Object.prototype` and `Function.prototype` unmade until a script first touches their object. The figures compare it with its parent, Akashic `031ad9c4`, both on MegaPad `36536664`.

| Measurement | 031ad9c4 | This change |
| --- | ---: | ---: |
| Opening a context, guest steps | 57,293 | 11,121 |
| A collection in a fresh context, guest steps | 32,032 | 8,611 |
| Bytes a fresh context holds | 31,856 | 15,472 |
| Its pages and live nodes | 6 and 121 | 2 and 27 |

The first touch now pays for the methods. Each line below ran twice in a fresh context, the first run paying first-use costs:

| Snippet | 031ad9c4 | This change |
| --- | ---: | ---: |
| `[];`, which makes `Array` | 103,029 / 7,569 | 103,701 / 7,569 |
| `''.at;`, which makes `String` | 72,267 / 11,970 | 72,939 / 11,562 |
| `({}).hasOwnProperty;` | 17,506 / 16,701 | 25,376 / 16,633 |
| `Object.keys;` | 17,249 / 14,476 | 51,846 / 14,440 |
| `(function () {}).call;` | 25,807 / 23,917 | 30,666 / 24,321 |
| `String({});` | 243,132 / 34,696 | 251,716 / 34,521 |

Twenty-seven checks, each in a fresh context, gave the same results before and after: the own property names of the three objects and their counts, the descriptors of their methods, `in`, `hasOwnProperty` and `propertyIsEnumerable` before any method is made, a method replaced, deleted, made enumerable or redefined, a property defined on `Object`, the objects frozen, sealed and made non-extensible and the integrity tests on them, for-in over objects and functions, `Function.prototype.call` and `bind`, and `Object.prototype.toString` reached through an array whose `join` is not callable.

| File, ordinary / strict | 031ad9c4 | This change |
| --- | ---: | ---: |
| `built-ins/Function/prototype/bind/instance-name-non-string.js` | 4,962,330 / 4,972,411 | 4,604,027 / 4,614,108 |
| `built-ins/Array/prototype/sort/precise-setter-appends-elements.js` | 4,728,129 / 4,735,373 | 4,756,327 / 4,764,093 |
| `language/expressions/addition/S11.6.1_A1.js` | 676,863 / 681,566 | 676,338 / 681,041 |
| `language/expressions/addition/S11.6.1_A2.2_T1.js` | 1,257,011 / 1,263,547 | 1,264,483 / 1,271,019 |

The 9,057 language executions take 6,026,327,744 steps against 6,054,936,306 (-0.47%). 6,750 fell, by 47.5M in all, since each collection marks fewer nodes: `language/statements/try/S12.14_A12_T3.js` the most, by 1,905,293 of 3,596,700. 993 grew, by 18.9M in all, those that touch the methods paying for them: `language/statements/for-of/dstr/obj-rest-order.js` the most, by 55,946 of 3,277,334. Loading the harness takes 2,320,721 steps against 2,328,974.

| Stress check | 031ad9c4 | This change |
| --- | ---: | ---: |
| 1,000,000 additions | 3,876,076,384, 16,384 bytes | 3,876,076,384, 16,384 bytes |
| 4,000 string appends | 29,742,349, 2,248,704 bytes | 26,491,047, 2,240,512 bytes |
| 2,000 properties and 20,000 short-lived objects | 294,382,545, 1,196,032 bytes | 283,256,479, 1,191,936 bytes |
| 20,000 iterations building two closures | 347,938,167, 282,624 bytes | 345,710,965, 294,912 bytes |
| Unbounded recursion within a 2 MiB budget | 35,287,069, 2,056,192 bytes | 35,569,070, 2,076,672 bytes |

The bytes are each check's rise of XMEM-HERE. A fresh context holds less, so the recursion runs deeper before its budget is spent; the unit's deep recursion check reaches its first exhaustion in 35,493,972 steps against 35,244,851.
