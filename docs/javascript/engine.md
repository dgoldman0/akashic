# JavaScript in Akashic

Akashic provides a growing general-purpose ECMAScript engine that a Forth program can embed. Its first client is a headless program. Desk, File Explorer and a future browser can each use the same library. Choosing which application first needs scripting can wait until there is a concrete use for it.

## The embedding contract

The caller creates an execution context, evaluates a script in it and receives a value or an error. It can evaluate further scripts in that context. Global bindings, functions and the variables their closures capture survive between evaluations. A separately created context starts with its own globals. The caller closes a context to release its storage. A caller that needs a fresh environment for each job can create and close a context around each evaluation.

The engine owns JavaScript values and their lifetimes within a context. The caller owns the source buffer and can reuse it after evaluation. An embedder that offers file access, a user interface or another service supplies an explicit binding for that service. The JavaScript language and its ordinary values must work in a headless Akashic process.

## Execution and language semantics

The engine compiles source to bytecode and interprets it in guest Forth on MegaPad. This gives Akashic a working implementation on the machine it already targets. ECMAScript defines the observable language behavior, including binary64 `Number` arithmetic and UTF-16 string semantics. We will add language features incrementally, record the supported subset and use the relevant Test262 cases as their prerequisites become available.

Uroko, the emerging Leviathan language, and the LM1 chiplet can later run a whole JavaScript job when the target supports its value, memory and control-flow requirements. Dispatching individual property accesses or calls across the chiplet boundary would split the object graph and add communication to ordinary execution. A second execution target must run the same programs against the same embedding contract. Its cost and benefit can be measured against the guest Forth implementation.

## First headless acceptance case

Create two contexts and evaluate the same counter factory in each. The factory returns a function that increments a variable captured from its invocation. Call the first context's counter twice and obtain `1` and `2`. Call the second context's counter once and obtain `1`. Close the first context, then call the second context's counter again and obtain `2`. Each call is a separate script evaluation. This exercises compiled code, captured variables, independent globals and caller-controlled lifetime without selecting an application host.

## Using the first implementation

Load `javascript/engine.f` in an Akashic guest. `JS-OPEN ( budget -- ctx status )` creates a context that may hold at most `budget` bytes of memory. `JS-EVAL ( addr len ctx -- payload tag status )` runs a Script synchronously. `JS-CLOSE ( ctx -- )` releases the context and its values. Each open or evaluation returns `JS-OK` on success. This Forth session creates a counter with a 1 MiB budget and calls it twice.

```forth
REQUIRE javascript/engine.f
VARIABLE COUNTERS
1048576 JS-OPEN THROW COUNTERS !
S" const make = n => () => ++n; const next = make(0);" COUNTERS @ JS-EVAL THROW 2DROP
S" next()" COUNTERS @ JS-EVAL THROW DROP F64>S .   \ prints 1
S" next()" COUNTERS @ JS-EVAL THROW DROP F64>S .   \ prints 2
COUNTERS @ JS-CLOSE
```

The tag identifies the result. A number carries its IEEE 754 binary64 bits, a boolean carries zero or one, and null and undefined each carry zero with distinct tags. A string, BigInt, Symbol, function, array or object carries a reference borrowed until the next evaluation or the close of its context. `JS-STRING-DATA ( string -- addr units )` exposes a string's UTF-16 code units. A binding in JavaScript keeps its value across evaluations.

An unsuccessful evaluation returns a zero payload and tag. `JS-ERROR-PHASE ( ctx -- phase )` reports `JS-PARSE` or `JS-RUNTIME` for a language error. `JS-EXCEPTION ( ctx -- payload tag )` retrieves the thrown value, including the guest error object for a syntax, reference, type or range error. Allocation failure, an unsupported operation and an internal bytecode fault have separate status codes. A successful evaluation clears the error phase.

## Language coverage

Scripts can declare `var`, `let` and `const` bindings, define and call ordinary functions and arrows, and capture lexical variables. An expression can read or assign an identifier or property, and every compound assignment combines the target's value with the right operand before storing the result; `&&=`, `||=` and `??=` evaluate their right operand and store only when the target's value does not already decide the result. Assigning an unnamed function or arrow to a name gives the function that name. The arithmetic operators include `%`, an exact binary64 remainder, and `**`, which follows ECMAScript's rules for NaN, zero and the infinities and multiplies by repeated squaring for an integer exponent. The bitwise operators and the three shifts convert their operands to 32-bit integers. `++` and `--` work as prefix and postfix operators on names and properties. A script can compare, short-circuit with `&&`, `||` and `??`, choose with `?:`, discard a value with `void` or the comma operator, test a property with `in` and remove one with `delete`. An optional chain such as `a?.b.c()`, `a?.[k]` or `f?.()` yields undefined as soon as the value before a `?.` is null or undefined. A method call supplies its receiver as `this`. Constructors can initialize own properties, and `instanceof` follows the prototype chain.

The lexer reads ASCII identifiers, decimal and base-prefixed numbers, quoted strings, comments and an initial hashbang. Strings store UTF-16 code units and can contain NUL. Object literals create data properties from `key: value` pairs, shorthand names, methods and `get` or `set` accessors, with a name, string, number or computed key; a method or accessor has no prototype and cannot construct. `Object.defineProperty` supports data and accessor descriptors on ordinary objects. Inherited getters and setters receive the object through which the property was accessed. Redefinition of array length and virtual string properties needs separate qualification. Array literals preserve holes, indexed writes grow the length, and shrinking the length removes higher indices. Blocks, `if`, `while`, `do`-`while`, `for`, `switch`, labels, `break`, `continue`, `return` and `try`/`catch` provide synchronous control flow. A `for` loop whose head declares `let` or `const` gives each iteration its own copy of those bindings, so a closure keeps the value of the iteration that made it, and the cases of a `switch` share one block scope. At the top level of a script or eval code, a loop, `if`, `switch` or `try` statement completes with undefined unless a statement inside it leaves a value. A script or function can select strict mode with a directive. Strict code cannot assign to or declare `eval` or `arguments` or delete a name, and a strict write to a name finds its binding again, so a global property a getter deleted raises `ReferenceError`. Global `var` and function declarations are non-configurable properties of the global object. The `with` statement, `finally`, destructuring, spread, template literals, classes, generators, modules, promises and the standard collection libraries are further work. BigInt remainder, shifts and bitwise operators need long division and two's-complement operations that Akashic's bigint library does not provide yet, and `**` with a non-integer exponent waits for the exponential and logarithm the Math library will bring.

`Number(value)` converts a value to a binary64 number. Calling `Number()` returns positive zero, while `Number(undefined)` returns `NaN`. Numeric strings may use decimal, binary, octal or hexadecimal notation. The constructor form, `new Number(value)`, stores the number in an object. Its `valueOf()` method retrieves the number and its `toString()` method produces decimal text. The constructor exposes all eight numeric constants, including `Number.MIN_VALUE`, the smallest positive subnormal. Global `isNaN(value)` converts its argument before testing it. `Number.isNaN(value)` tests the original value, so only the global function returns true for the string `'abc'`. [ECMAScript Number objects](https://tc39.es/ecma262/multipage/numbers-and-dates.html#sec-number-objects) · [Global isNaN](https://tc39.es/ecma262/multipage/global-object.html#sec-isnan-number)

`Object(value)` preserves object identity and boxes primitive values in their realm. Boolean and String support function calls and construction. A String object exposes its UTF-16 length and indexed code units as read-only properties. A supplementary character occupies two indices. String literals can also hold an isolated surrogate. [Akashic UTF-16 operations](../text/utf16.md)

Each `BigInt` owns a signed integer record on the guest heap. Its size follows the value’s magnitude. The engine and Akashic’s floating-point decimal converter use the same arithmetic. [Akashic signed integers](../numeric/bigint.md)

The engine reads decimal, binary, octal and hexadecimal integer literals with the `n` suffix. It adds, subtracts and multiplies pairs of BigInts exactly. Mixing a BigInt and a Number in these arithmetic operations throws a `TypeError`. `BigInt(value)` accepts integral numbers and integer strings, `Object(value)` boxes a BigInt, and `toString(radix)` formats it in bases 2 through 36.

A headless `Date` uses UTC. Calling `Date()` formats the guest wall clock, and `new Date()` samples that clock. The constructor also accepts a single numeric timestamp in milliseconds, an object that converts to a number, or another Date. The engine clips timestamps to the ECMAScript range and formats invalid dates as `Invalid Date`. String date parsing and the multi-argument calendar constructor remain open.

For ordinary objects, numeric conversion tries `valueOf()` first and looks up `toString()` if the first method returns an object or is unavailable. The reverse order applies to `String(object)`. These calls run in the guest, including their side effects and exceptions. Addition and multiplication evaluate both operands before converting the left one and then the right one. An object can define its conversion method at `Symbol.toPrimitive`. It receives the original object as `this` and the hint `'default'`, `'number'` or `'string'`. Symbols have unique identity and serve as property keys, including in computed object literals. Ordinary functions can access their `arguments` object, and arrows inherit the enclosing function’s arguments. Guest functions retain their source spelling, including comments and whitespace, for `Function.prototype.toString`. The global `eval` compiles a string in the guest. Direct calls see the caller’s lexical bindings, indirect calls use the global environment, and strict eval declarations stay local to the evaluated script. Array default string conversion and nondecimal Number formatting remain open.

## Host functions and storage

A Forth embedder can install a synchronous function with `JS-BIND-HOST ( xt name-addr name-len ctx -- status )`. Its callback receives `( argv argc ctx -- value )`. Each cell of `argv` holds a guest value reference in argument order. `JS-VALUE` exposes its payload and tag, and `JS>STRING` converts a supported primitive to a guest string. A callback can return one of its arguments or return zero for undefined. Its arguments remain live throughout the call. The caller can start another evaluation in the same context once the current evaluation returns. An attempt during the callback returns `JS-E-ACTIVE`.

Each guest value occupies one cell. A number holds its binary64 bits offset by 2^49, with every NaN in one canonical form, and undefined, null and the Booleans are small constants, so none of these values takes heap storage. A string, BigInt, Symbol, function, array or object value is the address of its node on the context's heap. Zero is undefined, as a host callback's return value requires.

The compiler checks the whole script and prepares its global declarations before publishing them. Runtime errors preserve earlier effects in that script. Each context owns the bytecode, environments, values and suspended calls. Compiler temporaries live in scratch pages, which return to the allocator when their compilation ends. The compiler gives each identifier one string through a hash table that doubles at three-quarters full, using 64-bit FNV-1a over UTF-16 code units, and a string caches its hash.

The interpreter keeps its operand stack, call frames and try handlers in growable arrays. A reference to a variable or property occupies two operand cells, so reading or assigning one allocates nothing. An object's properties and an environment's bindings form a list in which a newer binding shadows an older one. Once the list holds more than eight entries it gains a hash index, so finding a property of a large object takes constant expected time.

The compiler resolves names before the program runs. Each environment holds, besides its list of bindings, one slot for each binding its scope declares, so a name declared in an enclosing function or block compiles to a slot that lies a known number of environments out. A block that declares nothing makes no environment. A name that no enclosing function declares is global: it skips the environments compilation proved cannot hold it, and once it finds a binding that can never move, a global `let` or `const` or a `var` or function declaration, the instruction keeps that binding. Names stay lookups only where the set of bindings can change while the program runs: in eval code, and past any function that sloppy direct `eval` can extend with new `var` bindings.

Every block the context takes from KDOS is a power of two from 4 KiB, because KDOS's extended-memory heap never joins free blocks: a freed page serves the next page, and a larger block splits into whole pages. Nodes of up to 1 KiB share 4 KiB pages in fourteen size classes, and a larger node has a block of its own.

The collector runs at safe points: after a jump or a call during an evaluation, and when an evaluation ends. At each it collects once the bytes allocated since the last collection exceed the bytes live after it, and at least 256 KiB, so a run of short evaluations collects no more often than one long evaluation doing the same work. An evaluation that ran out of memory or call stack collects at its end in any case. At a safe point every value the interpreter holds lies in a root: the globals, intrinsic constructors, result and pending exception, the running program, its environment and operand cells, each call frame's saved instruction, environment, callee and pending result, and each try handler. Marking works through an explicit gray list. The sweep reuses vacant slots and releases wholly vacant pages, and closing the context releases all its pages.

## Memory budget

The embedder gives each context a budget in bytes when it opens it, and the engine has no default of its own. The budget counts every byte the context holds from KDOS between `JS-OPEN` and `JS-CLOSE`: the context record, the heap pages, the operand, frame and handler arrays, and the compiler's scratch pages and name table while a compilation holds them. A budget too small for a new context makes `JS-OPEN` fail with `JS-E-MEMORY`, and the failed open holds nothing.

A block that would take the context past its budget is refused. Growing the operand stack, the frames or the try handlers then raises a `RangeError` the script can catch, as does allocating a function's activation while entering it. Any other refused allocation ends the evaluation with `JS-E-MEMORY`. Either way the context stays usable, and the next evaluation starts with the memory its live data needs. When KDOS runs out of memory before the budget does, the same two outcomes follow.

Collection keeps the budget in view. After each collection the context may allocate the larger of its live bytes and 256 KiB before the next one, but never more than half the room left in its budget, so garbage cannot crowd out live data that fits. A new context starts with the same allowance, measured from what opening it took. The collector runs only at safe points, after a jump or a call, when every value lies in a root. An allocation between two safe points that would pass the budget is refused even when garbage could have made room for it: concatenating two large strings, building a large literal or compiling a large script in one step can end an evaluation that the same data spread over a loop would complete. KDOS does not join freed blocks, so a stack array that doubles leaves its smaller blocks free behind it, and the memory high-water mark can rise up to about twice the budget while the context never holds more than the budget at once.

Deep recursion ends in a `RangeError` the script can catch. Failing to grow the operand, frame or handler array, or to allocate a function's activation while entering it, counts as exhausting the call stack. The handler collects the abandoned activations before it builds the error, and so does `JS-EVAL` when no handler catches it. Any other allocation failure ends the evaluation with `JS-E-MEMORY`.

## Verification

The first Test262 milestone runs 11 upstream files on the native MegaPad simulator. Each run gets a fresh context. The ten ordinary scripts also run in strict mode and use the original upstream assertion code. The two-context counter additionally runs on MegaPad's instruction emulator, where the BIOS compiles the Forth library and reports the four answers over the serial port. The case list, per-mode outcomes and reproduction command are in the [milestone record](test262-plan.md).

Five stress checks hold the core to bounded memory on the simulator's 16 MiB machine, each with a 12 MiB budget unless stated. One million additions in one script finish with XMEM-HERE 16 KB higher. A string built by 4,000 appends, whose intermediate strings total about 32 MB, ends 2.2 MB higher. One object gaining 2,000 properties and 20,000 short-lived objects gaining three each end 1.2 MB higher, and 20,000 iterations that each build two closures end 0.3 MB higher. Unbounded recursion in a context with a 2 MiB budget ends in a `RangeError` the script catches after 96.8M steps, with the memory high-water mark 2.1 MB higher, where it took all 8.3 MB free before the budget existed; repeated exhaustion reaches a steady state, the third leaving free memory exactly where the second left it. Uncaught, `JS-EVAL` returns `JS-E-RANGE` with that error as its exception, and the context remains usable. Separate checks show that a budget too small for a context holds nothing, that a string outgrowing a 1 MiB budget ends only its own evaluation, that about 10 MB of short-lived objects pass through a 1 MiB budget, that 200 evaluations in a 128 KiB budget leave the memory high-water mark where it stood after their first collection, and that closing a context returns every byte it held. `local_testing/measure_javascript.py` counts the guest steps of these scripts and of the Test262 selections.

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

The engine passes all 48 addition files and all 40 multiplication files at the pinned Test262 revision. Their 174 required executions cover operand evaluation and conversion, arithmetic and string concatenation, and numeric limits. The milestone record gives the results by family, simulator step limits and reproduction command. [Operator milestone](test262-operators.md)

The engine also passes 1,163 files from 27 language directories, every required execution of each, 2,169 executions in all: the arithmetic, bitwise, shift, update, compound and logical assignment, comma, `delete`, `in`, `void`, conditional, optional chaining and coalescing expressions, and the `continue`, labelled, `do`-`while`, `for` and `switch` statements. The remaining 616 files of those directories need a feature the engine lacks, each named in the exclusion list. [Language milestone](test262-language.md)
