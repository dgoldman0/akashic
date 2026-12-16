<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Test262 addition and multiplication in Akashic

This milestone covers every test in the addition and multiplication directories at Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. The two families exercise the same operand evaluation machinery. Addition also chooses between numeric addition and string concatenation after converting its operands. Of the 88 official files, one multiplication case already belongs to the starter set, so this selection adds 87 files. [Case list](test262-operators.txt) · [Upstream addition](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/addition) · [Upstream multiplication](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/expressions/multiplication)

## Accepted guest result

Akashic passes all 88 official files and all 174 required executions.

| Operator | Official files passing | Required executions passing |
| --- | ---: | ---: |
| Addition | 48 of 48 | 95 of 95 |
| Multiplication | 40 of 40 | 79 of 79 |
| Total | 88 of 88 | 174 of 174 |

Each file runs as one complete Script in each required mode, using the pinned upstream assertions. Both `bigint-arithmetic.js` files have a ceiling of 20 million guest steps per execution. They contain 306 addition assertions and 153 multiplication assertions. Both `bigint-toprimitive.js` files have a ceiling of 10 million steps and each contains 44 assertions about conversion methods, return values and exceptions. The other 84 files use the five-million-step ceiling.

Each conformance execution starts on a fresh machine and in a fresh realm, so earlier files cannot consume its harness-loading budget through their allocation history. A separate local check calls a retained closure across 200 evaluations on one machine and verifies that temporary code storage is reused. In a sweep that reused the machine across cases, one harness load exhausted its step budget after many realm lifetimes. Sustained allocator performance across that workload remains open.

## Reproducing the results

The fixture directories have the same Git tree IDs as the pinned upstream directories, `7493a1afc7638f843670046b676974e73553f5dc` for addition and `19b2315e4ba0df3b4488505be7183ea16209fc3d` for multiplication. These IDs cover every filename and its contents.

From the fantasy-engine checkout, run the complete operator selection in the JavaScript branch workspace with

```sh
AKASHIC_TEST262_GROUP=operators python3 -m fantasy_engine.testing run --workspace /dev/shm/akashic-javascript test_javascript_engine
```

Set `AKASHIC_TEST262_GROUP=number` to run the 18 numeric edge cases or `starter` for the starter selection. Omitting the variable runs every accepted group: the 98 files of the starter and operator selections, 193 executions in all. Each selection also runs the local engine and harness checks and the engine's stress checks.
