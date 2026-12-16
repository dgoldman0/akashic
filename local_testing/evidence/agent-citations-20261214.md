<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The Agent's citations (2026-12-14)

Release plan Part 6's slice P6.10 lets the Agent cite what its tools read
and save a summary whose lineage names the exact versions it cites, as the
sample configurations' design gives Study: the Agent summarizes corpus
documents, citing each capture's exact revision and a PDF's page, and the
person saves the summary into Summaries after reviewing its lineage
(design section 5.8, decision C4, and the contract's Journey D2). This note
records what the slice built, what it costs and how it was checked.

## How a citation resolves

A run's sources are the exact reads its tool calls received: each
completed call of a capability that observes and carries the new flag
`CAP-F-EXACT-READ`, whose result names an exact version of a resource and
gives its text. The runtime numbers the sources in the order their
results come back and hands the model each one as
`{"source":N,"result":...}`, charging the wrapper's bytes to the run's
disclosure. The model cites `[N]`, or `[N, p. LABEL]` for a page its text
marks with a page line, as the standing instructions now say. When a reply
completes, the runtime resolves each citation against the run's ledger
alone and appends a SOURCES card: the title, domain revision, page and
resource of each citation that resolves, and for each that does not, that
it names no source the run read or that its source marks no such page.

A tool carrying the second new flag, `CAP-F-LINEAGE`, is shown without its
lineage, which the gateway fills with the exact versions the call's content
cites before the shared path seals the arguments and the person reviews
them; content citing anything unread is refused before review. Library's
read carries the first flag and its create the second.
`docs/tui/applets/agent/citations.md` gives the whole account.

Library's collection-scoped query and read admitted managed documents
only, while Study's corpus is captures, so both now see every active text
member of the collection, and a read answers the version's title, which a
citation names.

## What citations cost

Measured in MegaPad's native simulator, in guest steps, in the citations
suite's machine: the scripted provider's runtime over Library's resident
and a real store on a RAM volume, with a run's authority compiled as
Study's policy compiles it
(`citations-20261214/ae-working-files/measure_citations.py`). Each turn
starts from an empty conversation.

| Turn: two reads of the corpus, a Markdown capture and a PDF's text capture, then a reply | Steps (three turns) |
|---|---|
| Sources made and the reply citing `[1]` and `[2, p. 2]`, so a SOURCES card follows | 21,390,859; 21,387,012; 21,360,380 |
| The read's capability without `CAP-F-EXACT-READ`, so no source is made, and a reply citing nothing | 20,971,763; 21,001,591; 20,991,907 |

So a turn with two cited reads costs about 0.39 million steps more, 1.9
percent. The words alone, on the reads' actual results, each measured as a
line of the interpreter's, whose own few steps the figures include:

| Word | Calls in that turn | Steps a call |
|---|---:|---:|
| `ACITE-RECORD` on the Markdown capture's result, 565 bytes of JSON | 1 | 32,989 |
| `ACITE-RECORD` on the PDF capture's result, 1,377 bytes with 822 of text and three page lines | 1 | 62,082 |
| `ACITE-WRAP` | 2 | 7,471 |
| The wrapper's share of encoding a result: the PDF's result wrapped, 216,607 steps, against 201,281 plain | 2 a source, the run's context and the provider's | 15,326 |
| `ACITE-CARD`, a reply of three citations | 1 | 18,990 |
| `ACITE-CARD`, a reply citing nothing | 1 | 1,068 |
| `ACITE-LINEAGE`, a summary citing two versions | 1 a create | 37,527 |

Recording a source scans the text for page lines, about 36 steps a byte;
the rest of the turn's difference is the transcript's and snapshot's larger
text, saved with the conversation. Every call is paid once a tool result or
once a reply, never a frame.

## Checks while the slice was built

Slot 1 held another session's closing run, so the narrow suites ran under
plain pytest in slot 2.

| Check | Result |
|---|---|
| The citations suite and the transcript's card list | 10 passed |
| Library's resident answers, capability L1 with its wire bounds, the scripted provider's calls, the Agent's tool scope, the facet scope, the delegated call, the Anthropic codec, the Agent's text settings, the document text, the realize suite and the refactor inventory | 104 passed, 2 failed: the resident answers' query, which now lists the collection's two captures before the new document, and the inventory's module and edge counts; both now take the slice's figures |
| Sixteen Agent suites, Library's capability boundary suites, the Rabbit provider's load, the checker ratchet, packaging and the practice policy | 281 passed, 4 skipped, 1 failed: packaging's pin of Library's capabilities' requires, which now names the exact-version module; it passes (155 passed, its 4 system-volume cases skipping without the pinned e2fsprogs, which the test tool sets) |
| After the page line's last change: the document text, realize, citations, transcript and functional ledger suites | 34 passed |

The checker's counts do not move: its definitions grow by 87, every one
inferred. The refactor inventory gains three modules, the page line's, the
exact-version keys' and the Agent's citations, and ten edges: their own
five requires, and the document text module's, the gateway's two, the
runtime's and Library's capabilities' requires of them: 813 modules and
3,069 edges over the Practice scripts' runner (211301302), on which this
slice is rebased, against 810 and 3,059 there. Desk with Library's Burrow journey suite
passed alone in slot 2 (2 passed, 558.5 s); its capstone, which checks a
read over the Burrow field by field, the title now among them, runs in the
closing run.

## Profiles run by hand

The harness profiles that no pytest file runs whose closures hold a module
this slice changes, run through the harness's smoke loop on the emulator:

| Profile | Result |
|---|---|
| `agent-access` | PASS, 139,445,575 steps |
| `interop-construction-contracts` | PASS, 40,798,301 steps |
| `agent` | PASS, 154,255,501 steps |
| `agent-control-plane` | PASS, 284,986,226 steps |
| `agent-persistence` | PASS, 112,305,128 steps |

These five and the six other profiles the slice reaches ran again on the
combined tree, beside the closing run.

## Closing checks

The slice's closing run was a combined one over the Practice scripts'
runner (release plan item 5f, slice S4) and this slice, since both reach
nearly every unit. Run 20261214-031741.528-a24d took Akashic 23e86bb1b,
this slice rebased onto the runner's 211301302, with fantasy-engine
f7e76ec, MegaPad d3749d0b and LM1 650c2d5. Of its 1,071 units, every unit
on record and those the patterns of this slice's tests and the runner's
four name, it ran the 356 that were new, had changed or always run, up to
three at once within 3.5 GiB, in 86 minutes of wall time for 12,318
seconds of unit work, and skipped 715 unchanged; the units running
together held at most 2.2 GiB, and 9 ran alone. 354 passed. MegaPad's
`test_live_net.py` skipped all its tests, as it does without its TAP
device. `test_interval_timers.py` failed alone as beside others: its
ledger of the places that read wall-clock time lacked the runner's read of
`DT-NOW-MS` in `runtime/scripts/runner.f`, which the runner's test-only
commit 9859228e3 enters. Desk with Library's Burrow journey suite passed
in 488.5 s and its capstone, which checks a read field by field with the
title now among them, in 595.3 s, each alone; the L12 service scale test
passed alone in 428.8 s.

Beside that run, in slot 2, the harness profiles the slice reaches ran
again on the combined tree, and all passed:

| Profile | Result |
|---|---|
| `agent-access` | PASS, 140,194,819 steps |
| `interop-construction-contracts` | PASS, 40,798,531 steps |
| `agent` | PASS, 155,004,971 steps |
| `agent-control-plane` | PASS, 286,271,622 steps |
| `agent-persistence` | PASS, 112,692,734 steps |
| `agent-context` | PASS, 855,934,222 steps |
| `agent-layout-ui` | PASS, 1,452,902,624 steps |
| `interop` | PASS, 198,750,544 steps |
| `library-applet-contracts` | PASS, 392,666,206 steps |
| `library-applet-functional-contracts` | PASS, 4,958,842,557 steps |
| `library-projection-owner-contracts` | PASS, 10,913,254,088 steps |

Before the run, the narrow suites the rebase reaches passed under plain
pytest in slot 2, 224 tests: the refactor inventory, the checker ratchet,
packaging, the functional ledger, and the citations, delegated call, tool
scope and facet scope suites.

This slice then moved onto the runner's last two commits, its ledger fix
and its evidence note, which change no code; its commit is now fe5582f61.
Run 20261214-045131.459-9373 then ran 44 units in 193 s of wall time:
`test_interval_timers.py`; `test_daybook_owner_dependency.py`, which reads
every text file in the repository and so the runner's note; the 41 units
that always run, since the recorder cannot follow the programs they start;
and MegaPad's `test_live_net.py`. All passed but `test_live_net.py`, which
again skipped its tests.

## Journeys

The journeys ran one after another in slot 2 on 23e86bb1b, whose code
fe5582f61 keeps unchanged, in the form that ships: modules in token form
on the ext4 system volume, with the user volume. Each time includes the
image's build; each peak is the journey's aggregate resident memory.

| Journey | Result | Time | Memory peak |
|---|---|---:|---:|
| Desk with the Agent | PASS | 75.1 s | 882 MiB |
| Desk with Library | PASS | 37.7 s | 906 MiB |
| Everyday's journey through the command | PASS | 163.5 s | 860 MiB |
| The full physical Desktop | PASS | 127.8 s | 934 MiB |

Everyday's journey saves an Agent draft through `library.document.create`,
which now carries `CAP-F-LINEAGE`. The draft cites nothing, so the gateway
adds no lineage, and the review shows the operand as the model wrote it,
340 canonical bytes, before the person approves it and Library shows the
draft.

No journey shows a SOURCES card yet. Everyday's Agent reads the sample PDF
through File Explorer's `fexplorer.file.text`, whose files have no
revisions, so that read is no source; Desk with the Agent's journey drives
a chat-only run; and the full Desktop journey does not drive the Agent.
The card is an ordinary message of the transcript's card list, the one
list a rich terminal receives as an item view, and the transcript suite
checks it there; Study's journey (P6.13), the first whose run cites, is to
show it on the rich terminal.
