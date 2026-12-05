# Test262 addition and multiplication in Akashic

The next milestone covers every test in the addition and multiplication directories at Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. The two families exercise the same operand evaluation machinery. Addition also chooses between numeric addition and string concatenation after converting its operands. Of the 88 official files, one multiplication case already belongs to the starter set, so this selection adds 87 files. [Case list](test262-operators.txt) · [Upstream addition](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/addition) · [Upstream multiplication](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/multiplication)

## Guest results

Project test run `20261204-191046.481-a247` exercised the engine from Akashic commit `7ba2cada` on the native MegaPad simulator at `95d0c6a3`. Each execution used a fresh guest context. Test262 requires ordinary and strict Script mode for 86 files and ordinary mode alone for the two files marked `noStrict`, one in each family. A file passes when its assertions succeed in every required mode.

| Family | Official files | Files passing | Required executions | Executions passing |
| --- | ---: | ---: | ---: | ---: |
| Addition | 48 | 6 | 95 | 11 |
| Multiplication | 40 | 7 | 79 | 13 |
| Total | 88 | 13 | 174 | 24 |

Both operators passed the two cases that read an undeclared operand (`A2.1_T2` and `A2.1_T3`) and all four `A2.4` cases for operand evaluation order. Their filenames start with `S11.6.1_` for addition and `S11.5.1_` for multiplication. Multiplication also passed `line-terminator.js`, which splits a product across several lines and checks that it equals 324. Every other file failed in each required mode.

Of the 75 failing files, 49 finished with an uncaught `ReferenceError`, 15 reached an operation the engine reports as unsupported, and 11 containing `BigInt` literals raised a parse-time `SyntaxError`. All 15 local engine and harness checks passed. In the separate starter run `20261204-191231.839-a6cd`, all 11 official starter files passed their 21 executions. [Starter milestone](test262-plan.md)

## Next implementation step

Start with the JavaScript `Number` built-in, its numeric constants and the global `isNaN` function. All 18 files in the two `A4` groups read properties of `Number`, and five also call `isNaN`. All 18 stopped with a `ReferenceError`. Supplying those built-ins will let the guest check signed zero, overflow, underflow and infinity against the values named in the tests. [Multiplication overflow case](../../local_testing/fixtures/test262/test/language/expressions/multiplication/S11.5.1_A4_T6.js)

Both families also need ordinary object-to-primitive conversion. For example, adding one to an object whose `valueOf()` returns one should produce two. Other cases check when to try `toString()` and which exceptions propagate. The full selection also exercises boxed primitives, `Symbol` and `BigInt`. [Object conversion case](../../local_testing/fixtures/test262/test/language/expressions/addition/S11.6.1_A2.2_T1.js)

## Reproducing the results

The fixture directories have the same Git tree IDs as the pinned upstream directories, `7493a1afc7638f843670046b676974e73553f5dc` for addition and `19b2315e4ba0df3b4488505be7183ea16209fc3d` for multiplication. These IDs cover every filename and its contents.

From the fantasy-engine checkout, run the complete operator selection in the JavaScript branch workspace with

```sh
AKASHIC_TEST262_GROUP=operators python3 -m fantasy_engine.testing run --workspace /dev/shm/akashic-javascript test_javascript_engine
```

The command reports failure until every selected file passes. Omitting `AKASHIC_TEST262_GROUP` runs the starter selection. Both commands run the local engine and harness checks.
