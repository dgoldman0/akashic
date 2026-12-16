<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Delegated calls through one shared path (2026-12-13)

Release plan item 5f, slice S2: the path a delegated request takes, from
the operation a caller names to its measured result, moves out of the
Agent's tool gateway into `interop/delegated-call.f`, with the run record
(`interop/mandate-run.f`) and the run's grants (`interop/run-grant.f`), so
that the Practice's script runner can make its calls through the words the
Agent uses (`docs/interop/delegated-call.md`). Capability facets gain the
flag for a change that commits within an approved permission
(`CFENTRY-F-APPROVED`), which nothing sets yet. These figures were taken on
Akashic 2dee61a33 and on it with S2's changes applied, with MegaPad
d3749d0b.

## What a tool call costs

`tool_call_steps.py` (session Z's notes) builds the fixture of
`test_agent_tool_scope.py`, a scoped test component on a bus whose
authority seals each grant, binds a run to the catalog's gateway, and
counts the guest steps of ten calls of each kind in MegaPad's native
simulator with `PYTHONHASHSEED` pinned: each call made through
`ATOOLG-CALL-WITH-ID`, dispatched by one pump of the bus, completed through
the result's measure, and cleared. The note call observes with no scope;
the read call has its collection, revision and digest filled by its scope;
the save call is a change on a second component, under a run whose
Mandate commits, which waits for review, is approved through the call's
resolve and is dispatched again. Each figure is the same in two runs.

| Ten calls | Before (2dee61a33) | After | Change |
|---|---:|---:|---:|
| Unscoped observations | 2,401,084 | 2,404,384 | +3,300 (+0.14%) |
| Observations with the scope's fill | 5,167,464 | 5,170,764 | +3,300 (+0.06%) |
| Reviewed changes, approved | 1,596,184 | 1,599,884 | +3,700 (+0.23%) |

A call costs 330 steps more, and a reviewed change 370. Where one guarded
preparation found the tool and built the request before, the gateway now
finds the tool and names the invocation under the call guard, and the call
then takes the guard again to build the request. `guard_steps.py` (session
Z's notes) counted the pieces on the same fixture, ten of each against an
empty loop: a round trip through the call guard costs 318 steps, the copy
of the 32-byte invocation id from the gateway into the request 15, and the
fetch of the gateway's call (`ATOOLG.CALL`) 6. One more round trip and one
copy make 333 steps, the observations' difference. A reviewed change's
remaining 37 lie in the words around its grant, which were not counted one
by one: its resolve fetches the gateway's call, and its call tests the
entry's flags for an approved permission. Every difference lies far inside
the 1% by which code placement alone moves a step count.

## Checks

The Agent's behaviour is the oracle: its suites run with the moved words'
names changed and nothing they expect changed. In lock slot 2 with plain
pytest, on the tree over 2dee61a33: the Agent's twenty suites with its
grant, run authority, tool scope, facet scope, context read and review
timing (197 passed); Desk's schedule agent and broker, scoped authority,
the four Rabbit facet and mount suites, packaging, case defaults and
retained UIDL (257 passed); `test_delegated_call.py` (8 passed); and
`agent-security` on two simulator cores, whose contracts include the
gateway's lock order against a worker core, the budget race and the result
measure. Laid over session X's Part 6 commits (bd65c39b8) before they
landed, the same change passed the Agent's suites, X's
`test_scripted_provider_calls.py` and `test_streams_contracts.py`, the new
suite and the three ratchets (239 passed), and the burrow journey, Desktop
Agent hardening, L7 agent actions and applet capabilities (5 passed). Ten
harness profiles the changes reach and no test wraps passed by hand on the
emulator, on both trees: agent-access, agent, agent-ui, agent-auth-ui,
agent-device-ui, agent-layout-ui, agent-persistence, openai-codec,
openai-provider and desk-external-io.

The closing run, 20261213-143606.570-a363 on bd65c39b8 with the change
(`run --recorded --jobs 3 --memory 3.5`, with the new suite and the suites
reading the changed files named), ran 289 units in 6,551 s of wall time:
287 passed, `test_live_net` skipped all its tests, none failed, and the
burrow journey's capstone passed its two tests but stayed unsettled,
because a comment in `agent/context-read.f` was edited and restored to the
same bytes while it ran. `test_library_stage_l12.py` ran out of its 400 s
smoke wall clock beside other units and passed alone in 344 s.
