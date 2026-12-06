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
