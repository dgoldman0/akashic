# Part 6's groundwork (2026-12-12)

Release plan Part 6's first four slices, P6.1 to P6.4 of the accepted
design of the sample configurations, build what all four configurations
rely on before any of their files is written. This note records what each
slice measured and checked, slice by slice, all on 2026-12-12.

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
