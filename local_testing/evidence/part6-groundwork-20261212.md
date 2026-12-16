<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Part 6's groundwork (2026-12-12)

Release plan Part 6's first four slices, P6.1 to P6.4 of the accepted
design of the sample configurations, build what all four configurations
rely on before any of their files is written. This note records what each
slice measured and checked, slice by slice, on 2026-12-12 and 2026-12-13.

## P6.1: the image tool, the Agent's Access menu and journey builds

The slice keys the image tool's choice of realize modules on each
package's main module; makes the Agent's Access menu offer the presets
the Practice's policy holds; adds builds for a journey, through the image
tool and the fantasy-engine command, with the scripted provider and
recorded networks lent; and gives the Study and Publishing configurations
their first sample folders. Library was already among the image tool's
applets, since bindings slice B6.

### The Desktop's enrollment boot

The enrollment boot loads the realize module of each package whose main
module the image holds, the module named after the package's folder, or
whose realize module the image names itself. The Desktop holds Library's
pack size setting, which Desk reads, but not Library's own module, so its
enrollment boot no longer loads Library's realize module. Each figure
enrolls the development Practice with the user volume's documents binding
through the image tool's `enroll()` on a fresh 64 MiB user volume, counting
the enrollment boot's guest steps in MegaPad's simulator:

| Enrollment boot | Modules | Steps | Time | Boot alone |
|---|---:|---:|---:|---:|
| Daybook's and Streams' realize modules, as the rule now chooses | 117 | 56,868,957 | 3.1 s | 2.6 s |
| With Library's as well, as the rule keyed on any module chose | 143 | 59,984,798 | 3.7 s | 3.0 s |

So every build of the Desktop, and of each configuration that holds a
module of a package without its main module, saves 3.1 million steps and
0.6 s, and its enrollment image 26 modules, the figures bindings slice B6
measured for what Library's realize module had added
([bindings-owners-20261212.md](bindings-owners-20261212.md)).

### The Agent's Access menu

The Agent's lens asks its runtime, as it opens, whether the Practice's
policy holds each of the four presets the Access menu authors
(`ARUNTIME-ACCESS-OFFERS?`), and removes the items of the presets the
policy lacks. The runtime's two slots that hold the policy's words now
declare their effects to Uroko's checker, which then infers the words that
run them: the ratchet's count of definitions not inferred fell from 1,160
to 1,158 (`language_checker_counts.json`).

| Check | Result |
|---|---|
| `agent` harness profile (the runtime's contracts), with the offers of the development policy, of one without Library Burrow, and of no policy | PASS, 144,708,748 steps |
| `agent-access` harness profile | PASS, 131,037,582 steps |
| Desk with the Agent's journey structure, whose Practice holds three presets and whose Access menu the journey opens | 78 passed (`test_rich_terminal_applet_journeys.py`) |

### Narrow checks while the slice was built

| Check | Result |
|---|---|
| 13 suites: the image tool's and configuration reader's, packaging, Agent overlays, review timing and tool scope, Desk bindings, service endpoints, retained UIDL, the two ratchets, both journey modules' structure | 530 passed, 2 failed: the packaging check of every Desk profile's development Practice, which Desk with the Agent's three presets changed, and the Desk bindings smoke, whose image named a module of Daybook's package to bring Daybook's realize module in; both now take the slice's rules |
| The two after their change, with the realize rule's own check | 161 passed |
| fantasy-engine's command, machines and configurations suites | 17 passed |

### Closing checks

The closing run 20261212-182714.292-0cd3 took every unit on record whose
inputs the slice changed, with --jobs 3 --memory 3.5: 537 units in
129.1 minutes, 19,834 s of unit work, all passing but test_live_net,
whose tests all skipped as they do without the network. The image tool's
package module, which almost every Forth suite imports through the
closure, put most units in. The burrow journey took 519.0 s and its
capstone 652.6 s, each alone, inside their 900 s guards.

### Journeys on the commit

The journeys ran on Akashic d85cb22d9 and fantasy-engine 1d1e039, in the
shipping form, each passing: Desk with the Agent, which opens the Access
menu and finds the sample configurations' three presets and no fourth, in
79.3 s at 875 MiB; Desk with Library in 49.0 s at 866 MiB; and the Desktop
journey through the command, which built the Desktop that fantasy-engine
ships for a journey (`--through-command --journey-build`) and served it
from the workspace, in 132.3 s at 828 MiB.

## P6.2: a named file's text for the Agent

File Explorer gains `fexplorer.file.text`, which reads the file a request
names, `{ resource }`, a file's locator in a place of the instance's set,
rather than the selection, so a Practice's scope term on `resource` that
names place bindings narrows the Agent's reads to the places it binds. A
text, Markdown or HTML file comes whole, as the preview reads it; a PDF's
text comes through Akashic's PDF reader by `media/document-text.f`, whose
`DOC-TEXT-EACH` gives each block's text, a blank line between blocks and a
line `[page LABEL]` at each page's start. The text must be valid UTF-8 and
no longer than a string value holds.

| Check | Result |
|---|---|
| The document text suite: DOC-TEXT-EACH against the PDF reader's own blocks for numbered and labelled pages, a caller that stops the reading, a locked file and a file that is no PDF; the facet scope suite, now with a place term on a locator inside a map; the Agent's applet capability profile, reading a text, a PDF's text with its page line and each refusal; packaging, the refactor inventory and the language ratchet | 198 passed |

The checker's counts do not move: its definitions grow by 17, every one
inferred, since the caller's word the document text module runs sits in a
slot that declares its effect. The refactor inventory gains the module:
790 modules and 2,947 edges.

### Closing checks

The closing run 20261213-034047.442-8363 took every unit on record whose
inputs the slice changed, with --jobs 3 --memory 3.5: 253 units in 107.7
minutes, 14,565 s of unit work, most of them because they import the
harness module. All passed but two: test_live_net, whose tests all
skipped as they do without the network, and the functional ledger's
check, since File Explorer's exact capability IDs now include
`fexplorer.file.text`, which the ledger (`refactor_functional_baseline.json`)
now lists. The stage suite's crash test ran out its 400 s wall-clock guard
beside three other units and passed alone in 311.8 s. The burrow journey
took 566.5 s and its capstone 669.4 s, each alone in its slot while the
other slot ran Library's suites, inside their 900 s guards.

## P6.3: a reminder the Agent sets, with exact operands

Daybook gains `daybook.reminder.create`, whose operands name every fact a
reminder takes and nothing from the selection: the calendar, the local date
and time it first comes due, its zone (empty for the automations'
default), its repeat by name, its title and a create key the caller
chooses, whose SHA3-256 under a tag of its own is the automation owner's
create key, so a retry answers the reminder it made. The repeat names'
spelling moved from the automations view into the automation owner, one
definition for both.

| Check | Result |
|---|---|
| The reminder create suite, which drives the operation over an automation owner on a RAM volume with explicit clock values: the reminder its operands describe, the same request again, the same key with another request, another calendar, the default zone, each refusal and the schemas; Daybook's automation owner, view, view create, view details and shared lens suites; packaging, the refactor inventory and the language ratchet | 256 passed |

The checker's counts do not move: its definitions grow by 20, every one
inferred. The refactor inventory gains the reminder create module and
seven edges, its own five requires, Daybook's of it and the automation
owner's of the string utilities: 791 modules and 2,954 edges. The
functional ledger lists `daybook.reminder.create` among Daybook's exact
capability IDs.

The closing run 20261213-054006.506-8234 took every unit on record whose
inputs the slice changed, with the reminder create suite, which git
tracks before the run so that the tool lists it: 77 units in 7.7
minutes, 1,269 s of unit work, all passing but test_live_net, whose tests
all skipped as they do without the network.

## One whole store check a call

Library's repository and service accessors each checked the store's whole
structure before they answered, about 1.7 million cycles a check, so one
call checked the same store again at every accessor it reached. A call now
checks it once, at its start: LIBRARY-REPOSITORY-CALL-BEGIN and
LIBRARY-REPOSITORY-CALL-END bracket every service operation, every service
accessor, an upkeep look and a capability handler, and the checks after
the first inside a call answer from it until the outermost call ends. An
operation that works on the structure itself (the store's load,
provisioning, bootstrap, inspection, raw export, compaction, root mirror
repair and the read-only mark) makes the next check within its call whole
again, and the next call checks the
store anew, so a structure damaged between two calls is refused at the
second's start. LIBRARY-REPOSITORY-CHECKS counts the whole checks.

Measured with `test_library_store_checks.py` in the native simulator, over
the resident suite's realized store, as whole checks and cycles (PERF-CYCLES)
a call. Before is Library at Akashic b324dd71d with only the counter added;
after is this change.

| Call | Before | After |
|---|---|---|
| Upkeep look, upkeep under way | 16, 39.63 M | 1, 15.98 M |
| Upkeep look, the next | 16, 43.20 M | 1, 19.55 M |
| Upkeep look, idle | 12, 21.03 M | 1, 3.69 M |
| Collection create | 7, 27.22 M | 1, 17.76 M |
| Corpus query, first page | 11, 28.16 M | 1, 12.40 M |
| Collection read | 7, 11.93 M | 1, 2.47 M |
| Logical generation read | 2, 3.56 M | 1, 1.99 M |

| Check | Result |
|---|---|
| The store checks suite: each call checks the store once (the code before fails it, 16, 12, 7 and 11 checks a call); calls nest, the next call checks again, the read-only mark makes the next check whole, a call that throws ends; a structure damaged between calls or within one, and a blocked store, are refused as before | 3 passed |
| In the same run, in slot 2 while slot 1 ran P6.2's closing run, Library's other 29 suites, L1 and L12, the store's persistence, repository, restore, maintenance and compaction suites among them; the language ratchet, the refactor inventory, packaging, the applet journeys' structure, and Desk with Library's burrow journey and its capstone | 308 passed, 1 failed: the stage suite's crash test ran out its 400 s wall-clock guard while slot 1 ran three units; it loads only the persistence adapter, which this change leaves as it was, and passed alone in 311.8 s in P6.2's closing run |

So a Desk holding Library idles on about a sixth of the upkeep look's
former cost, and every Library operation saves about 1.7 million cycles
for each check it no longer repeats. The language checker's count of
definitions not inferred rises from 1,158 to 1,165: the checker took the
repository work's shape check for always false, so it never followed the
owner scope past its validity checks, and the checks' new path that
answers from the call's check lets it reach the owner scope's CATCH, so
the owner scope and the service runs that hand it their body now count as
words that run the token they are given (five CATCH and two EXECUTE of an
input token). The refactor inventory's state digest takes the new counter.

## P6.4: Library's collections open, take creates, and answer with the lens closed

A posted intent goes to the one handler that can serve what its request's
locator names: `interop/intent-locator.f` fills the selector from the
request's arguments (a VFS locator names the kind file, a qualified
locator its owner, a resource reference the component of the live
instance projecting it), and Desk builds every posted intent's selector
that way, so a second applet that maps `resource.open` no longer makes
File Explorer's and Daybook's opens ambiguous. Library maps
`resource.open` on a collection, by owner and kind, to
`library.collection.open`, and Desk with Library's Practice binds its
corpus on Library's lens row, so the journey opens on the collection.
`library.document.create` takes an optional collection, which the new
service operation LIBRARY-SERVICE-ADD-COLLECTION-MEMBER joins after the
create, and an optional lineage of exact Library versions, each recorded
as a derived-from fact. Library's resident answers Library's operations
itself (RES-F-ANSWERS), so an Agent's run needs no Library lens open.

### What the per-request paths cost

Measured in the native simulator with the cycle counter. Library's
capability calls through the resident, over the resident suite's realized
store after three upkeep looks, as whole store checks and cycles, before
the store's one check a call and after it:

| Call | Before | After |
|---|---|---|
| Create into a collection | 23, 85.34 M | 1, 50.65 M |
| Collection query | 17, 36.70 M | 1, 11.47 M |
| Status | 2, 3.64 M | 1, 2.07 M |

A posted intent's choice of handler, in the intent locator suite's router
of two `resource.open` handlers, in cycles: by the intent alone, as Desk
chose before, 5,326; from a VFS locator 5,886; from a live resource
reference 11,958, to which Desk's resolver adds its registry lookup; from
a qualified locator 81,087, since QLOC-VALUE@ checks the locator against
its schema in full, which the owner's handler does again as it opens what
the locator names. Each is paid once a posted intent, never a frame.

### Profiles run by hand

The harness profiles that no pytest file runs and whose module closure
holds a module this slice changes, run through the harness's smoke loop
on the emulator:

| Profile | Result |
|---|---|
| `library-applet-contracts`, with the intent table and the tick in its descriptor checks | PASS, 391,083,826 steps |
| `library-applet-functional-contracts` | PASS, 5,795,168,371 steps |
| `library-projection-owner-contracts` | PASS, 12,683,011,053 steps |
| `agent-control-plane` | PASS, 273,959,654 steps |
| `agent-layout-ui` | PASS, 1,421,417,545 steps |
| `sandbox-capability-contracts` | PASS, 319,216,844 steps |

The Desktop's emulator smokes (`desktop-agent`, `desktop-resource`,
`desktop-local-applet`, `desktop-daybook-agent`), whose closures hold
modules of P6.2, P6.3 and this slice, were not run: they failed before
this work and stay deferred, and the physical Desktop journey is the gate
for the Desktop.

### Narrow checks

| Check | Result |
|---|---|
| The intent locator and resident answers suites; the store checks suite; Library's resident, realize, UI and capability L1 suites; the intent negotiation, practice manifest, Desk, Desk bindings, entry lenses, recovery and service table suites; the scoped authority journey; the applet journeys' structure; packaging, the functional ledger and both ratchets | 322 passed, 1 failed: the resident record check named flag 2 as an unknown flag, and flag 2 is RES-F-ANSWERS now; the check names flag 4 and checks a record with RES-F-ANSWERS, and its suite passes (8 passed) |

The checker's counts do not move: its definitions grow by 71, every one
inferred. The refactor inventory gains the intent locator module and ten
edges, its own five requires, Desk's of it, Library's capabilities' of
Library's resident, the intents and the qualified locators, and Library's
resident's of its capability work: 792 modules and 2,964 edges.

### Closing checks

The closing run 20261213-055120.328-ac7e took every unit on record whose
inputs the slice changed, with the intent locator and resident answers
suites, which git tracks before the run so that the tool lists them: 274
units in 88.4 minutes, 12,408 s of unit work. All passed but two:
test_live_net, whose tests all skipped as they do without the network, and
the practice manifest suite's resident record check, which the narrow run
had found and which now names flag 4. The burrow journey took 547.0 s and
its capstone 644.7 s, each alone, inside their 900 s guards, and the L12
scale suite 490.8 s, alone.

### Journeys on the commit

The journeys ran on Akashic 28b03b2ab in the shipping form, one after
another, each passing: Desk with Library in 49 s with its build, at a
peak of 863 MiB; Desk with Pad in 73 s at 831 MiB; and the full physical
Desktop journey in 142 s at 869 MiB.
