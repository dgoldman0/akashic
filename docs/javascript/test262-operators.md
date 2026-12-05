# Test262 addition and multiplication in Akashic

This milestone covers every test in the addition and multiplication directories at Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. The two families exercise the same operand evaluation machinery. Addition also chooses between numeric addition and string concatenation after converting its operands. Of the 88 official files, one multiplication case already belongs to the starter set, so this selection adds 87 files. [Case list](test262-operators.txt) · [Upstream addition](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/addition) · [Upstream multiplication](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/multiplication)

## Accepted guest result

Akashic passed all 88 official files and all 174 required executions on the native MegaPad simulator at `95d0c6a3` in project run `20261204-201314.936-4f56`. The same run passed all 25 local checks, including the counter and numeric built-in check on the instruction emulator. The unit took 86.6 seconds and peaked at 166 MiB.

| Operator | Official files passing | Required executions passing |
| --- | ---: | ---: |
| Addition | 48 of 48 | 95 of 95 |
| Multiplication | 40 of 40 | 79 of 79 |
| Total | 88 of 88 | 174 of 174 |

Each file runs as one complete Script in each required mode, using the pinned upstream assertions. Both `bigint-arithmetic.js` files have a ceiling of 20 million guest steps per execution. They contain 306 addition assertions and 153 multiplication assertions. Both `bigint-toprimitive.js` files have a ceiling of 10 million steps and each contains 44 assertions about conversion methods, return values and exceptions. The other 84 files use the five-million-step ceiling.

Each conformance execution starts on a fresh machine and in a fresh realm, so earlier files cannot consume its harness-loading budget through their allocation history. A separate local check calls a retained closure across 200 evaluations on one machine and verifies that temporary code storage is reused. In a sweep that reused the machine across cases, one harness load exhausted its step budget after many realm lifetimes. Sustained allocator performance across that workload remains open.

The closing run `20261204-201530.768-5669` passed all 21 executions of the 11-file starter set, the same 25 local checks and the architecture inventory. The sandbox structure check reused its matching pass from `20261204-200906.641-4427`, recorded with Akashic `45e7904a` plus working changes, fantasy-engine `36780570`, LM1 `800cf80c` and MegaPad `95d0c6a3`.

## Initial guest results

Project test run `20261204-191046.481-a247` exercised the engine from Akashic commit `7ba2cada` on the native MegaPad simulator at `95d0c6a3`. Each execution used a fresh guest context. Test262 requires ordinary and strict Script mode for 86 files and ordinary mode alone for the two files marked `noStrict`, one in each family. A file passes when its assertions succeed in every required mode.

| Family | Official files | Files passing | Required executions | Executions passing |
| --- | ---: | ---: | ---: | ---: |
| Addition | 48 | 6 | 95 | 11 |
| Multiplication | 40 | 7 | 79 | 13 |
| Total | 88 | 13 | 174 | 24 |

Both operators passed the two cases that read an undeclared operand (`A2.1_T2` and `A2.1_T3`) and all four `A2.4` cases for operand evaluation order. Their filenames start with `S11.6.1_` for addition and `S11.5.1_` for multiplication. Multiplication also passed `line-terminator.js`, which splits a product across several lines and checks that it equals 324. Every other file failed in each required mode.

Of the 75 failing files, 49 finished with an uncaught `ReferenceError`, 15 reached an operation the engine reports as unsupported, and 11 containing `BigInt` literals raised a parse-time `SyntaxError`. All 15 local engine and harness checks passed. In the separate starter run `20261204-191231.839-a6cd`, all 11 official starter files passed their 21 executions. [Starter milestone](test262-plan.md)

## Number and numeric conversion

The 18 files in the two `A4` groups previously stopped at an unresolved reference. They now pass all 36 executions. The guest distinguishes positive and negative zero by taking their reciprocals, multiplies the smallest positive number by factors on either side of one half, and checks arithmetic at the largest finite number. These cases use the guest's `Number` constants and global `isNaN`. [Signed-zero addition](../../local_testing/fixtures/test262/test/language/expressions/addition/S11.6.1_A4_T5.js) · [Subnormal multiplication](../../local_testing/fixtures/test262/test/language/expressions/multiplication/S11.5.1_A4_T7.js)

| Family | Passing files / official files | Passing executions / required executions |
| --- | ---: | ---: |
| Addition | 21 / 48 | 41 / 95 |
| Multiplication | 22 / 40 | 43 / 79 |
| Total | 43 / 88 | 84 / 174 |

The complete selection gained 30 passing files. Beyond the 18 arithmetic edge cases, 12 more passed through number conversion, including cases where a guest method supplies the operand or throws an exception. Every file passed or failed consistently across its required modes. [Object conversion case](../../local_testing/fixtures/test262/test/language/expressions/addition/S11.6.1_A2.2_T1.js)

The 18-file numeric check ran in `20261204-192751.773-cf83` and the complete operator selection in `20261204-192817.196-d0b5`, on MegaPad `95d0c6a3`. The 11 official starter files passed all 21 executions in `20261204-192956.927-d4fe`. All three selections passed the 18 local engine and harness checks. The starter run also verified the numeric built-ins on the instruction emulator. After checking `isNaN(undefined)` and converting a boxed six, the guest returned the binary64 bit pattern `0x0000000000000001` for `Number.MIN_VALUE` over its serial port.

At that stage, 18 of the 45 remaining files needed the Boolean or String constructor, and other cases depended on `eval`, the `Object` constructor, `Symbol` or `BigInt`. [Boxed Boolean operands](../../local_testing/fixtures/test262/test/language/expressions/addition/S11.6.1_A3.1_T1.1.js) · [Boxed String operands](../../local_testing/fixtures/test262/test/language/expressions/multiplication/S11.5.1_A3_T1.3.js)

## Primitive wrappers

Run `20261204-193556.237-e4f3` passed 63 of 88 files in all required modes, accounting for 124 of 174 executions. The 20 additional files use Boolean and String objects or construct ordinary objects through `Object`. Run `20261204-193731.721-e91c` passed the starter selection, the 19 local checks and both architecture checks.

## BigInt arithmetic

Run `20261204-194528.677-ff93` passed 66 of 88 files and 130 of 174 executions. Both mixed BigInt/Number files and the BigInt string-concatenation file passed. The two larger arithmetic scripts, with 306 addition assertions and 153 multiplication assertions, reached the simulator's five-million-step limit in both modes. All 20 local checks passed, including the signed 242-bit product and its decimal spelling. The starter and architecture checks ran in `20261204-194646.550-053f`.

The two long arithmetic files have a budget of 20 million guest steps per execution. Run `20261204-194741.514-07d2` passed the multiplication script in both modes, taking the total to 67 files and 132 executions. The addition script reached the new limit. The other files used the five-million-step budget in that run.

## Symbol conversion and property keys

Run `20261204-195341.687-17e9` passed 77 of 88 files, 152 of 174 executions and all 21 local checks. The two operator-order files verify that multiplication attempts numeric conversion on the left before coercing the right, while addition obtains both primitives first. Other passing cases cover computed Symbol keys, method receivers and arguments, primitive return values, and exceptions for boxed Symbols mixed with BigInts.

## Script evaluation and function source

Run `20261204-195937.685-2928` passed 82 files, 162 required executions and all 23 local checks. Both whitespace cases evaluated their strings inside the guest, including nonbreaking space and Unicode line and paragraph separators. The three function-conversion cases exercised the ordinary prototype method and guest overrides.

## Dates as operands

Run `20261204-200253.798-32da` passed 83 files, 164 executions and the 24 local checks. Addition now obtains a date’s string by default, while multiplication obtains its timestamp. Local controls compare the UTC spelling at the epoch, one millisecond before it, a leap day and both ends of the ECMAScript time range.

## Reproducing the results

The fixture directories have the same Git tree IDs as the pinned upstream directories, `7493a1afc7638f843670046b676974e73553f5dc` for addition and `19b2315e4ba0df3b4488505be7183ea16209fc3d` for multiplication. These IDs cover every filename and its contents.

From the fantasy-engine checkout, run the complete operator selection in the JavaScript branch workspace with

```sh
AKASHIC_TEST262_GROUP=operators python3 -m fantasy_engine.testing run --workspace /dev/shm/akashic-javascript test_javascript_engine
```

Set `AKASHIC_TEST262_GROUP=number` to run the 18 numeric edge cases or `starter` for the starter selection. Omitting the variable runs every accepted group: the 98 files of the starter and operator selections, 193 executions in all. Each selection also runs the local engine and harness checks and the engine's stress checks.
