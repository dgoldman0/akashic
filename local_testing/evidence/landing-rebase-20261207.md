<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Commit IDs before and after the landing's rebase — 2026-12-07

On 2026-12-07 the JavaScript engine and the external-memory allocator work
reached the mains by a rebase and a fast-forward. Akashic's
practice-direction, xmem-merge and js-engine-core branches went onto main
e88fb18a as one line, in that order, and MegaPad's xmem-merge went onto
main 36536664. A rebase gives every commit a new ID, and the messages kept
their words, so a message that names another commit of these branches
names it by its ID before the rebase. The figures and checks a message
reports were measured on that earlier commit. The tables below map each
earlier ID to the commit it became.

The rebase changed each commit's tree only by adding the newer work on its
main. Every rebased tree equals a merge of its main with the earlier commit,
except for three Akashic ratchet files that both sides changed:
`local_testing/language_checker_counts.json`,
`local_testing/refactor_architecture.json` and the expected summary in
`local_testing/test_refactor_inventory.py`. In each rebased commit those
files carry the figures of its rebased parent plus the commit's own change,
so they describe the commit's own tree. The JavaScript and KDOS sources
behind a message's figures are the same before and after, but an absolute
ratchet total a message states can differ: Akashic dd92d375 (before,
0c1624bb) states 732 modules and 2,705 edges, which its rebased tree holds
as 779 and 2,811. Akashic 3101f4a2, written after the rebase, also names
cf975d18, which became 0fb6851b.

## MegaPad xmem-merge, onto main 36536664

| Before | After | Subject |
|---|---|---|
| b8aff630 | 2376b2a7 | Join freed external-memory blocks with their free neighbours |
| e2725516 | afe99c9c | Check that free and live external-memory blocks tile the allocated span |
| f825fef7 | f1005626 | Give a freed top block back to KDOS's external-memory tail |
| c6905c97 | 7206a599 | Keep the free blocks below the floor across an external-memory reset |
| 8c6b926a | e28b47c3 | List the gap XMEM-TALIGN passes over as a free block |
| dd4a772d | bf9b49f2 | Hold HEAP-LOCK while USERLAND-INIT moves XMEM-HERE |
| 5d408f87 | 146beee7 | Raise XMEM-FLOOR to XMEM-HERE under HEAP-LOCK |

## Akashic practice-direction, xmem-merge and js-engine-core, onto main e88fb18a

| Before | After | Subject |
|---|---|---|
| 3010948f | 9d1cd4e1 | Set the direction for running several Practices at once |
| f05c9c6c | 6695d751 | List five loader words as state in both token-equivalence pairs |
| c3fb10a2 | b514164c | Let Akashic's memory tests expect KDOS to give its top back |
| 5a2aefb0 | eac565fe | Define caller-owned contexts for Akashic JavaScript |
| f9b1a514 | 8c178c4e | Run JavaScript closures in caller-owned Akashic contexts |
| 1f5cb878 | 70e20d10 | Plan the first eleven Test262 cases for headless Akashic |
| baad766c | 31c9755a | Read a hashbang at the start of a JavaScript source buffer |
| 7ba2cada | 57f6406c | Run the first eleven Test262 cases in the Akashic guest |
| 6bc15cfc | da176b91 | Measure Akashic against the Test262 addition and multiplication families |
| df23d29f | 9635281a | Implement Number and numeric conversion in the Akashic guest |
| 95108908 | d1269f9f | Box Boolean and String values in their JavaScript realm |
| f92a6eed | 97e4b45f | Implement signed BigInt arithmetic and primitive conversions |
| 50f8c8cd | 3994664c | Honor Symbol property keys and operand conversion order |
| 70e3141a | 18f75665 | Evaluate nested Scripts and retain function source text |
| 45e7904a | 953aeebb | Use guest UTC dates in JavaScript primitive conversion |
| 4e3c6197 | f3ce7d08 | Pass the complete Test262 addition and multiplication families |
| f7f7b704 | d641b37d | Share arbitrary-precision integer arithmetic across Akashic |
| 8eb14dc6 | 1d9e649c | Convert signed Unix days in Akashic's UTC calendar |
| 1c2b3a1a | 6ffc448a | Share UTF-16 surrogate arithmetic across JavaScript, JSON and PDF |
| 7a910967 | 5eac44fd | Record the shared-library checks and the Daybook comparison |
| d541c5ee | 239920f9 | Hold JavaScript numbers, Booleans and null in one cell |
| 0b4927f4 | 80df17c6 | Keep the JavaScript operand stack, frames and handlers in arrays |
| 05fe27a3 | 42df697c | Collect JavaScript garbage during an evaluation |
| 2a5f1057 | 69db075d | Dispatch JavaScript instructions through an opcode table |
| d1391230 | 9ed97c62 | Hash JavaScript names and index long property lists |
| fffcfd1a | a617324f | Format integers and combine two numbers without the general paths |
| e9b09d16 | 1457274f | Guard the JavaScript core with stress checks and every Test262 group |
| 52eae339 | 8d2d6b6d | Record the JavaScript core's guest steps before and after |
| 56a1dab9 | c2015801 | Describe the JavaScript storage model in separate paragraphs |
| b1f7fd94 | abfc1c23 | Run JavaScript's operators and statements through 27 Test262 directories |
| dc8417cd | 739fe244 | Give each JavaScript context a memory budget from its embedder |
| 6609f025 | 4690884f | Resolve JavaScript names to environment slots when compiling |
| 2a6c32c4 | 9a49e1ea | Collect at the end of an evaluation only when the threshold is reached |
| 63094b5c | 4e7b74a2 | Give the JavaScript engine its Object, Function and Math built-ins |
| 3f6480e1 | a780f04f | Give the JavaScript engine its String built-ins |
| c235933a | 0c685bef | Give the JavaScript engine its Array built-ins |
| ff19e20b | faafe533 | Give the JavaScript engine finally blocks and the Error built-ins |
| cf975d18 | 0fb6851b | Keep a JavaScript context's grown stack blocks until it closes |
| 53bab3a8 | 3dc33202 | Reduce JavaScript trigonometry arguments as fdlibm does |
| d75fb94a | c5c1de3c | Give the bind name test a JavaScript step budget of its own |
| 8b6cc924 | f47c0b92 | Give the JavaScript engine template literals and default parameters |
| a739d00d | 1274ffd0 | Give the JavaScript engine object literals by the specification |
| 0c1624bb | dd92d375 | Give the JavaScript engine the iteration protocol and for-of |
| f730ce74 | d7103b15 | Give the JavaScript engine spread and rest parameters |
| d0abba79 | 9c8f391c | Give the JavaScript engine destructuring |
| 0bf39fee | 88933afe | Read JavaScript properties with one search of the prototype chain |
| 83adb42e | 38f194f3 | Give Array its Symbol.species getter |
| 4c51002c | a34b94da | Move the JavaScript Test262 run records out of the docs |
| ec51830c | 02795685 | Move the JavaScript engine's measurement history out of its page |
| bb340a55 | 150d956c | Collect where a JavaScript context's budget refuses a block |
| 9abff4f7 | 03e83735 | Find the end of a JavaScript bracket group once |
| 031ad9c4 | a1248ba4 | Write JavaScript properties with one search of the prototype chain |
| 7cdf15e8 | 7a2fe75b | Make the methods of Object and the two prototypes on first touch |
