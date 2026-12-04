# JavaScript in Akashic

Akashic will provide a general-purpose ECMAScript engine that a Forth program can embed. Its first client is a headless program. Desk, File Explorer and a future browser can each use the same library. Choosing which application first needs scripting can wait until there is a concrete use for it.

## The embedding contract

The caller creates an execution context, evaluates a script in it and receives a value or an error. It can evaluate further scripts in that context. Global bindings, functions and the variables their closures capture survive between evaluations. A separately created context starts with its own globals. The caller closes a context to release its storage. A caller that needs a fresh environment for each job can create and close a context around each evaluation.

The engine owns JavaScript values and their lifetimes within a context. The caller owns the source buffer and can reuse it after evaluation. An embedder that offers file access, a user interface or another service supplies an explicit binding for that service. The JavaScript language and its ordinary values must work in a headless Akashic process.

## Execution and language semantics

The first implementation will compile source to bytecode and interpret it in guest Forth on MegaPad. This gives Akashic a working implementation on the machine it already targets. ECMAScript defines the observable language behavior, including binary64 `Number` arithmetic and UTF-16 string semantics. We will add language features incrementally, record the supported subset and use the relevant Test262 cases as their prerequisites become available.

Uroko, the emerging Leviathan language, and the LM1 chiplet can later run a whole JavaScript job when the target supports its value, memory and control-flow requirements. Dispatching individual property accesses or calls across the chiplet boundary would split the object graph and add communication to ordinary execution. A second execution target must run the same programs against the same embedding contract. Its cost and benefit can be measured against the guest Forth implementation.

## First headless acceptance case

Create two contexts and evaluate the same counter factory in each. The factory returns a function that increments a variable captured from its invocation. Call the first context's counter twice and obtain `1` and `2`. Call the second context's counter once and obtain `1`. Close the first context, then call the second context's counter again and obtain `2`. Each call is a separate script evaluation. This exercises compiled code, captured variables, independent globals and caller-controlled lifetime without selecting an application host.

## Using the first implementation

Load `javascript/engine.f` in an Akashic guest. `JS-OPEN ( -- ctx status )` creates a context. `JS-EVAL ( addr len ctx -- payload tag status )` runs a Script synchronously. `JS-CLOSE ( ctx -- )` releases the context and its values. Each open or evaluation returns `JS-OK` on success. This Forth session creates a counter and calls it twice.

```forth
REQUIRE javascript/engine.f
VARIABLE COUNTERS
JS-OPEN THROW COUNTERS !
S" const make = n => () => ++n; const next = make(0);" COUNTERS @ JS-EVAL THROW 2DROP
S" next()" COUNTERS @ JS-EVAL THROW DROP F64>S .   \ prints 1
S" next()" COUNTERS @ JS-EVAL THROW DROP F64>S .   \ prints 2
COUNTERS @ JS-CLOSE
```

The tag identifies the payload. `JS-NUMBER` carries the raw IEEE 754 binary64 bits, `JS-UNDEFINED` carries zero, and `JS-FUNCTION` carries an opaque reference valid until the next evaluation in that context or its close. A function bound in JavaScript remains callable by name across evaluations. An unsuccessful evaluation returns a zero payload and tag. Its status distinguishes syntax, reference, type and allocation errors, an operation that needs a further language feature, and an internal bytecode error.

The supported Script grammar includes single-name `let` and `const` declarations, ASCII identifiers, decimal literals with fractions and exponents, grouping, numeric addition and subtraction, unary signs, prefix increment, expression-bodied arrow functions and calls. Arrows accept simple identifier parameters and capture their lexical environment. The lexer recognizes ASCII whitespace, both comment forms and line terminators for semicolon insertion. The initial global values include `undefined`, `NaN` and `Infinity`. Objects, strings, general assignment, control-flow statements and explicit host bindings are future work. In particular, adding a function to a value requires string conversion and returns `JS-E-UNSUPPORTED`.

The compiler checks the whole script before adding any new global declarations. Its bytecode is a chain of instructions whose operands refer to context-owned names, values and function bodies. An execution error preserves changes made before it. The interpreter keeps suspended calls on the context heap. At the end of each evaluation the engine traces the globals and the result, keeping reachable closures and returning the rest to the guest allocator. Peak storage depends on the work performed in one evaluation.

The tests in `local_testing/test_javascript_engine.py` run the two-context counter on both MegaPad's native simulator and its single-core instruction emulator. On the emulator the BIOS compiles the Forth library and the test reads the four answers from the serial port. The simulator also runs one upstream Test262 case from its original source bytes in ordinary Script mode. It requires a missing `const` initializer to produce a parse-time syntax error. The fixture and its license are in `local_testing/fixtures/test262/`. [Upstream case at the tested revision](https://github.com/tc39/test262/blob/b0f0d0972a66d8d35665c16edba725889faef15b/test/language/statements/const/syntax/block-scope-syntax-const-declarations-without-initialiser.js)

Scripts also accept a hashbang comment at the start of the source. The raw Test262 case runs directly in a fresh context, and a companion check evaluates an expression on the following line. The first conformance milestone selects 11 upstream files and specifies the required runs for each. [First Test262 milestone](test262-plan.md)
