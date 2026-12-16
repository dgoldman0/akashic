<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams' Bluesky destination on first use: checks and costs (2026-12-14)

Streams stage 7 (Akashic 830fb77de) let a person post a Library draft to
Bluesky from Pad, and it made the posting path load at boot: post-destination.f
required the account service and handle resolution, and through them the XRPC
exchange, the OAuth, DPoP, JOSE and P-256 modules, DNS TXT, the record codecs
and the outbox's dispatcher. This change makes the destination a later root,
which Streams loads the first time a person sends a post or reads a delivery,
as Desk loads its Bluesky account part the first time the account is used.
This note records what the change does to the boot, what the first use costs
in guest steps, and the checks that ran.

## Commits

Akashic, branch streams-first-use on main 2bf725b7e:

| Commit | What it does |
|---|---|
| bef4d92aa | Streams' Bluesky destination loads on first use, as a later root it declares |
| 33ec8c3d1 | Tests that pin or pack Streams' closure follow its posting out of the boot |

This note, and local_testing/measure_first_use.py, which measured the first
use below, come in the commit after these.

## The change in brief

A later root is now its component's own declaration. `utils/later-root.f`
gives `LATER-ROOT`, which names a module by its path from the module source's
root. The image tool reads the same line (`toolchain/image/closure.py`'s
`later_roots`) and carries every later root that a boot's modules declare on
the system volume, in token form, without the boot loading any of it. Desk
declares its account part this way, so the image tool's list of Desk's later
roots and the boot script's naming of the part are gone, and `streams.f`
declares the destination. Streams calls the destination through a record of
entries (`streams/destination.f`), which `post-destination.f` fills as it
loads, and each Streams instance opens an owner of its own once the module is
there.

Desk's review asks Streams for its preview before the person can send, so the
preview asks for the load: a notice says that Bluesky posting is loading, the
next tick lets it be painted, and the tick after loads it while the review is
open. A send or a delivery read that comes first loads at once. A system
without the destination says so and shows no review. A load that fails is
rolled back by KDOS's loader, the send is refused with a notice, and the next
send loads again. A post an earlier run left in the outbox asks for the load
as Streams opens.

Everyday's journey, which posts end to end through the fantasy-engine
command, shows the notice: its frame at Desk's review of the post has
"Loading Bluesky posting" in Desk's bar below the review, and the post then
goes out. The frame is journeys/j1-everyday-desk-post-reviewed.png in
~/.cache/fantasy-engine/notes/streams-first-use-20261214/al-working-files,
beside the journeys' summary and the screen profiles' comparison.

## What the boot no longer loads

The Desktop journey's image, desktop-apt1 in the shipping form with the
scripted Agent provider, boots 402 modules from its system volume where main
boots 448, and carries 68 to load when first used where main carries 19. The
49 modules that left the boot are the posting path: the destination and its
dispatcher, the post connector, the record codecs, handle resolution, the XRPC
exchange, the OAuth, DPoP and JOSE modules, P-256 and ECDSA, DNS TXT, the
form-urlencoded codecs, the public-address check, the credential vault, the
fixed-snapshot store and the JSON writer, with the KDOS TLS transport and its
port, which nothing else in that image loads at boot. Three small modules
joined it: `utils/later-root.f`, `streams/destination.f` and
`atproto/bluesky-text-limits.f`, which holds the post lexicon's two bounds
apart from the record encoder so that Streams' names can state them.

Read statically from fantasy-engine 764fc29's configurations, the shipped
images lose the same path, less the TLS transport, which the Agent's real
providers load at boot in both trees:

| Image | Boot modules on main 2bf725b7e | With the change | Carried for first use, with the change |
|---|---|---|---|
| Everyday | 472 | 429 | 65 |
| Desktop | 449 | 406 | 65 |

The boot script mounts the volumes, loads every module of the boot from its
token form and configures Desk, up to the session entry that then runs Desk.
MegaPad's simulator bootstrap counts its guest steps, which depend only on the
image: on the journey's image built and booted the same way from each tree,
64,596,521 steps on main and 58,294,882 with the change, 6,301,639 or 9.8%
fewer, having loaded 453 and 407 modules.

The step count the journey's performance trace gives at the first offer starts
when the session's dispatch starts, which is when Desk begins to run: the
first screen-profile record of each run is already inside `APT1-DESK-RUN`, and
the counter stood at 2 to 5 million steps when the journey first read it.
That count therefore holds Desk's run up to its first frame and none of the
boot's module loading. Over three runs each, it was 227,542,452, 227,870,057
and 227,542,454 on main, and 228,197,743, 228,546,888 and 228,546,886 with
the change: 0.78 million more on average, or 0.34%. A pair of runs with the
screen profile, 2.1 million steps apart, shows where: more passes of the app
shell before the journey observed the offer, in the rich terminal's
publishing of frames and the ext4 driver's reading of blocks, neither of which
this change touches. Boot to Desk's first frame, the boot script and Desk's
run together, is then about 292.2 million steps on main and 286.7 million
with the change, 5.5 million or 1.9% fewer.

Stage 7's note read its 6.29 million more steps at the first offer
(221,971,806 on 240a2b239 against 228,263,229) as the cost of its 52 boot
modules. Since that count starts after the boot script, the difference arose
in Desk's run; the boot script's own count is what measures module loading.

## What the first use costs

`local_testing/measure_first_use.py` counts the semantic steps on MegaPad's
simulator, natively.

In the journey's image, whose system volume holds the destination in token
form, Streams' first use asks the module source whether it holds the
destination, 76,881 steps, and loads it, 6,256,236 steps for 49 modules; asked
again, the load takes 8,920 steps and loads nothing. Opening the instance's
owner on Streams' store takes about 3,000 steps (3,006 in the machine below).
The pause from a send to the destination being ready is therefore about 6.34
million steps, close to what the boot script saves: the work moved from every
boot to the first post. Desk's account part, loaded in the same image after
the destination, took 67,741 steps to find and 2,681,761 to load its remaining
19 modules.

In the posting suite's machine, whose system volume the image tool writes with
the destination as source, loading compiles it: the question took 251,833
steps, the load of 59 modules 23,276,161 and the owner 3,006. A person's first
send from nothing took 50,518,648 steps. Of those, 26,988,498 are the send
itself, since an account's first send also writes its connector and flow
records, as on main; the next send takes 9,467,419. On the review's path, the
preview that asks for the load took 541,883 steps, the tick that lets its
notice be painted 292, and the tick that loads 23,943,539.

A semantic step is one guest instruction or primitive the simulator counts.
The journeys ran Desk at about 82 million steps a second of host time, so on
the simulator the shipping form's first-use pause lasts under a tenth of a
second; on the target chip it lasts as long as its clock takes for the same
steps.

## Tests that fail without the change

- `test_image_configuration.py`'s
  `test_each_component_carries_its_own_later_roots` checks that a Desktop
  with Streams boots Streams' destination names but none of the eleven
  posting modules it names, which the later roots' closure carries, and that a
  configuration without Streams carries Desk's later root alone. On main's
  image tool it fails at once, since there is no `later_roots`, and main's
  boot loads all eleven. `test_the_desktop_composes_desk_in_the_order_given`
  fails there too, since main's boot script names the account part.
- `test_streams_posting.py`'s first-use checks run on a machine whose system
  volume carries the destination (`native_forth.py`'s `carry_later`): the
  first send loads the 59 modules the destination needs and a second send
  loads none; a delivery read before any send loads it; the review's preview
  loads it the tick after its notice; a medium whose read fails partway
  through the load refuses the send with the notice, leaves the module count
  where it was, and the next send loads the destination whole; a system
  without it shows no review and refuses the send; and a post left in the
  outbox asks for the load as Streams opens. Copied with the harness onto
  main's product code, all seven fail at the suite's prelude, which names the
  instance's owner cell (`_STM-DEST`) that main's Streams lacks: main opens the
  destination with Streams at boot.

## Checks

- Test tool run 20261214-225236.712-0a78, the narrow units: 11 passed. The
  packaging suite and the refactor inventory passed alone once their
  expectations of the boot closure were brought to the change during the run.
- Closing run 20261214-230436.887-3602 on bef4d92aa, every recorded unit
  whose inputs changed: 563 units ran in 2 h 7 min, three at a time; 560
  passed, test_live_net skipped all its tests for want of a network, and two
  failed at their first assertion: test_bluesky_text_record and
  test_streams_atproto_text_post pin the closure of the record encoder, which
  now requires the limits module. 33ec8c3d1 adds it to their lists and
  returns the AT XRPC feed vertical and the Streams burrow lifecycle to the
  sizes they had before stage 7, since Streams' closure no longer holds the
  posting modules (three modules to a bundle take 120 of MP64FS's 128
  entries; Streams' linked closure leaves 1,263 of 8,192 sectors free). Runs
  20261215-011214.327-f777 and 20261215-011252.770-f961 pass the four.
- The dry run after them, 20261215-011326.810-fc3d on 33ec8c3d1, selects 43
  units: the 42 that run every time, and test_daybook_owner_dependency, which
  reads the feed vertical's file and passes in 20261215-011338.616-fd1f.
- The journeys, in slot 2, in the shipping form unless named, each with no
  stack fault in the app shell:

| Journey | Tree | Result | Time | Peak |
|---|---|---|---|---|
| Desk with Streams | bef4d92aa | pass | 45.3 s | 916 MiB |
| Everyday through the command | bef4d92aa | pass | 308.9 s | 888 MiB |
| The full Desktop | bef4d92aa | pass | 136.3 s | 933 MiB |
| The full Desktop, linked | bef4d92aa | pass | 156.5 s | 577 MiB |
| The full Desktop | main 2bf725b7e | pass | 134.3 s | 954 MiB |
| The full Desktop, again and with the screen profile, twice on each tree | bef4d92aa, main | pass | 134.7 to 135.8 s | 926 to 941 MiB |

  Times include the image's build; peaks are the resident memory of the
  journey's processes as a sampler saw it. Slot 1's closing run shared the
  machine with the runs of the full Desktop.
- Uroko's checker over the library: every new definition is inferred but
  `LATER-LOAD`, which evaluates its REQUIRE as Desk's load did; not inferred
  falls from 1,150 to 1,147, and no name is new to any category.

## Choices and limits

Desk's review surface stays at boot: it reviews any lens's request for an
operation that leaves the machine, it adds only itself to the boot, and loading
it with Streams' destination would tie Desk to one applet's later root.

A delivery read before any send loads at once, without first painting a
notice. Only Pad reads deliveries in the product, and only of posts it sent in
the same run, so the case is rare; deferring the answer until the notice was
painted would add a held request and its cancellation for it.

The check for a post an earlier run left in the outbox asks the spool for a
ready attempt. A post whose attempt was under way when the machine stopped is
not ready, so it waits for the person's next send or delivery read.
