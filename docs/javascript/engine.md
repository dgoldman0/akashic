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
