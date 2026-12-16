<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Operations narrowed to what a Practice binds (2026-12-12)

Release plan Part 5b, slice B5: a Practice's policy states each operation's
reach, `scope = "any"` or terms that narrow it to the Practice's bindings
(`docs/runtime/practice-policy.md`); Desk's authority service compiles a
narrowed operation only through its bindings into the facet's scope area
(`docs/interop/capability-facet.md`); the Agent's gateway shows the model
reduced tools and fills what a scope determines, and the run's grant
checks every operand against the scope (`docs/tui/applets/agent/provider.md`).

## What the formats cost

The facet's header grew from 136 to 144 bytes, for the scope area's size,
and each entry from 112 to 128, for its span. A facet of n entries without
scopes so takes 8 + 16n bytes more, and a scoped one also its spans: a
place value takes 104 bytes of head and its name and label, each padded to
a cell, and a term 32 bytes of head and its key strings. The development
Practice's largest preset, Practice Library Burrow, reaches 24 rows, whose
facet goes from 2,824 to 3,216 bytes; the Agent's run record carries it.
`test_run_authority.py` checks the sizes: a facet of 30 entries takes
3,984 bytes.

The policy's format 2 adds the reach to each operation, 8 bytes, a count to
the header, 8 bytes, and the Scopes table, 72 bytes a row. The development
Practice, whose 26 operations all state `scope = "any"`, holds no scope row,
so its record grows by 216 bytes.

These figures are arithmetic from the formats.

## What the gateway's refresh costs

The Agent's gateway rebuilds its catalog before every provider request and
every lookup of a tool by its wire name (ATOOLG-REFRESH), checking each
capability against the run's facet. `gateway_refresh_steps.py` (session T's
notes, `t-working-files`) builds a gateway under a Mandate run whose facet
holds 24 unscoped entries, the size of the development Practice's largest
preset, and counts the guest steps of ten refreshes in the native
simulator, with PYTHONHASHSEED pinned:

| Tree | Ten refreshes | Against before |
|---|---:|---:|
| Before B5 (ec27a4250) | 22,573,864 steps | |
| B5 as first built, which looked each catalog entry's facet entry up a second time | 43,948,604 steps | +94.7 percent |
| B5, which reuses the facet entry the gateway's check found | 23,425,354 steps | +3.8 percent |

Each lookup validates the whole facet, so the second lookup doubled the
refresh; B5 keeps one. What remains is clearing the catalog's entries, the
scope test of each entry, and the facet's span checks. The scoped compile,
which runs once a run, and the fill and the grant's check, which run once
a call over spans of a few hundred bytes, were not measured.

## Journey C, headless

`test_desk_scoped_authority.py` runs Desk three times in one boot over a
Practice whose preset reaches four operations of a test component: one
narrowed to a place, one to Daybook's document with the keys of its exact
state, one whose scope is any, and one narrowed to a place whose folder a
file replaced before Desk started. The first run's compile leaves the last
out with its notice, and the driver checks the facet's three entries, their
labels, the matcher on places and paths, and the fill of the document and
its state from the describe word a stand-in owner publishes. An update in
the guest (`PRACTICE-REENROLL`) then revokes the document's operation, and
the second run's facet holds no entry for it while the record still binds
the document; a second update removes the document's binding, and the third
run's record no longer holds it. Daybook's document keeps every byte, by
size and SHA3-256, through both updates. The smoke made 66 checks in
477,641,539 guest steps and 36 s of wall time in lock slot 2, while another
session's test run held slot 1, so the time shows the order of magnitude.

Journey C's other steps wait for their parts: Library's collection and
Streams' sources for their owners' realize and describe words (B6), and the
catalog policy, the arrangement of entry lenses and the binding screens for
Desk's Practice screens (contract Gates 13D and 13E).

## Checks

Narrow runs on the slice's scratch worktree, in lock slot 2:

| Run | Units | Result |
|---|---|---|
| b5n2 | `test_practice_enroll.py` | 112 passed |
| b5n5 | `test_capability_facet_scope.py` | 14 passed |
| b5n6 | facet, run authority, grant, gateway, codec and policy units | 232 passed, one failure fixed afterwards |
| b5n7 | `test_practice_policy.py`, `test_desk_bindings.py` | 9 passed |
| b5n8 | `test_agent_tool_scope.py` | 4 passed |
| b5n9 | `test_resource_owners.py`, `test_agent_run_grant.py` | 18 passed |
| b5n11 | `test_desk_scoped_authority.py` | passed, 40 s |
| b5n13 | the Agent's, providers', Practice, run authority, owner directory, facet, Rabbit facet and action mount, Desk schedule, entry lens and recovery suites (40 files) | 369 passed in 8 min 13 s |
| smoke | the harness profile `agent-access`, whose facet sizes changed | PASS, 131,087,701 steps |
| b5n14 | the Desktop's Agent hardening, L7 Agent actions, six Rabbit suites, Desk limits, schedule, shared document and host suites, profiles on simulator cores, Desk bindings (14 files) | 39 passed in 16 min 41 s |
