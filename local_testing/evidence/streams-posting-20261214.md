<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams stage 7: posting from Pad, checks and costs (2026-12-14)

Stage 7 of the Streams plan lets a person post an exact version of a Library
draft to Bluesky from Pad. The post passes through Desk's review of what leaves
the machine and through Streams' outbox, and Streams' private draft store is
retired. This note records what the stage's checks ran and showed, what posting
costs in guest steps, how the outbox's page file behaves under the commits
posts make, and the data stack leak the Everyday journey uncovered on the way.

## Commits

Akashic, branch streams-s7 on main 240a2b239:

| Commit | What it does |
|---|---|
| c187dee1d | A Library document keeps the destination it is written for and its deliveries |
| 4db36df14 | Pad edits a document another owner keeps, counts it against a destination, and posts it |
| 6d037fa78 | Desk reviews what leaves the machine, and routes requests to owners |
| 261374a3f | The Bluesky account lends its session to a borrower's exchange |
| a248572b3 | A post's record carries its links and tags, and its attempts one key |
| d256f4dec | Streams' Bluesky destination posts through the outbox |
| 9e4ce0429 | Streams posts what the person sends, and its drafts are Library's |
| 00307890c | A Practice binds the Bluesky destination, and Everyday's journey posts |
| 28985a79e | The image tool's configuration images carry Desk's Bluesky account part |
| 8d5f99273 | A post's mentions name the DIDs its account's PDS resolves |
| 030ee7da0 | Pad leaves an owner's release to its tick when the request bus runs its handler |
| ae213a91f, 5863eab16 | Ratchet files for that change |
| fd44c8abb | Everyday's journey reads Pad's counter from its status bar |
| 0b00abc91 | Pad follows a post and makes a due release while it has nothing to draw |
| 2e51cdb2a | The UIDL architecture test counts Pad's Post action |
| 3f2b837f0 | Rich frames leave core 0's data stack as they found it |
| 9ea1f53c5 | Streams' tests follow its posting: capabilities, clock reads and image size |
| b80ccaee4 | Tests count Pad's Post and the development Practice's lending to Pad |
| c959ce222 | Tests that boot or pack Streams' closure fit its posting modules |

This note, and local_testing/measure_posting.py, which measured the costs
below, come in the commit after these. fantasy-engine, branch streams-s7 on
master 7b3d49a: 2fe1526, Everyday's `bluesky` binding and the owner
directory's lending row to Pad.

## The data stack leak

Everyday's journey stopped at stage 74 with an unknown execution token at
YIELD?. Core 0's data stack had grown down through KDOS's dictionary and
overwritten the body of the DEFER CORE-CHECKPOINT at 0x14755, the word
YIELD? executes. A trace of the stack's depth at each pass of the app
shell's loop, on a debug branch that was never merged, showed 1,395 cells at
boot and 54,863 at stage 74. The depth rose by about 411 for each frame built
afresh and nowhere else.

Three words of the producer's frame build left the cells. _RUCP-TEXT-FIELD?
left two per menu record, _RTHP-W-COLLECTION-CONTENT one per text collection,
and _RTHP-STAGE-BANK one per frame built; the content step's refusal for want
of text room also took a cell that belonged to its caller. Main has all three,
from commits of 2026-08-28, 08-31 and 10-29. Akashic 3f2b837f0 fixes them.
test_rich_frame_stack_balance.py runs each step several times and requires the
stack to hold exactly the step's results each time; its 21 cases fail on
main's tree (run 20261214-140755.697-18cf) and on this branch before the fix
(20261214-140655.933-1593), and pass after it (20261214-140939.705-1d64).

Session AJ's per-phase stack check of the app shell (Akashic 4ea1c8fed and
2cf7ff994, on AJ's branch) was the acceptance run. On a throwaway branch that
adds those two commits to 3f2b837f0, the Everyday journey through the command
passed all 74 stages (14:12 to 14:17). The shell found no phase of any pass
that left or took a cell: its final record reads 0 faults, 0 data cells and 0
return cells. A watcher read the shell's stack base eleven times from 14:12:32
to 14:17:32, and each time core 0's data stack held 1 cell at the start of a
pass, against 1,395 at boot before the fix.

## Checks

Each commit's message names the checks that ran for it. The closing checks
ran on 3f2b837f0. The tests' fixes that the closing checks called for change
no product code; the Desktop journey's rerun ran with its own fix, and the
second run with all of them:

| Check | Run | Result |
|---|---|---|
| The leak's test, before the fix | 20261214-140655.933-1593 | 21 cases fail, each on the stack |
| The same test on main's tree 240a2b239 | 20261214-140755.697-18cf | the same 21 failures |
| The fix's narrow units and ratchets | 20261214-140939.705-1d64 | 10 passed, 1 unchanged |
| Everyday under AJ's stack check | journey-sc-sc1, 14:12-14:17 | 74 stages pass, no stack fault |
| Everyday through the command (j4) | j4e, 14:17:52-14:23:26 | 74 stages pass, 334 s, peak 915 MiB |
| Closing run, --recorded and 197 patterns | 20261214-141216.528-25bf, 14:12-15:45 | 449 ran: 444 passed, 3 failed and 1 unsettled on stage 7's stale test expectations, test_live_net all skipped |
| Second run, after those expectations' fixes | 20261214-154659.121-6f42, 15:47-17:17 | 242 ran: 241 passed, test_live_net all skipped |
| Dry run on c959ce222 | 20261214-171823.554-de46 | would run 42 units: those that run every time, as on main |
| Desk with Streams | fin-streams | pass, 51 s, peak 912 MiB |
| Desk with Pad | fin-pad | pass, 78 s, peak 883 MiB |
| Desk with the Agent | fin-agent | pass, 82 s, peak 890 MiB |
| Desk with the account's sign-in | fin-account-signin | pass, 183 s, peak 942 MiB |
| Desk with Library | fin-library | pass, 42 s, peak 907 MiB |
| The full physical Desktop | fin-desktop | fails at 26 s: Pad's File menu has Post, which the journey's list lacked |
| The full physical Desktop, with that list | dk-desktop, 14:38-14:40 | pass, 145 s, peak 955 MiB |
| AT bidirectional vertical, for its figures | pytest -s, 14:27-14:29 | 32 stages pass |

The Everyday journeys ran in the configuration fantasy-engine ships, built
for a journey and served through the command; the others ran in the shipping
form, modules from the system volume in their token forms with a 64 MiB user
volume. Peaks are the resident memory of the journey's processes together.

## What posting costs

A semantic step is one guest instruction or primitive the MegaPad simulator
counts; the figures depend on the texts and the store, not on the host. They
come from local_testing/measure_posting.py on 3f2b837f0, in the machines the
posting suites build.

Pad's counter costs each keystroke a walk over the tab's text that takes one
character step for each character. A key typed at the end of a tab opened for
Bluesky, against the same key in a tab opened for no destination:

| Text | Bytes | Key, Bluesky | Key, none | The walk |
|---|---|---|---|---|
| 42 characters | 42 | 15,861 | 9,848 | 5,654 |
| 152 characters | 152 | 48,251 | 26,600 | 20,394 |
| 282 characters | 282 | 85,635 | 46,360 | 37,814 |
| 152 characters, 139 of them two-byte | 291 | 379,707 | 226,886 | 149,946 |

The walk costs about 134 steps for each ASCII character and about 1,070 for
each two-byte one: GR-TEXT-LEN takes an ASCII byte followed by another ASCII
byte on a short path, and runs the grapheme cursor for anything else. The
count Pad shows matched the characters in every case.

Opening the review costs Streams' preview of the longest post, 94,587 steps;
binding Desk's review screen, 29,304; and drawing its card list once, about
155,000.

A send of a post with no mention, which the outbox admits at once, costs 9.46
to 9.72 million steps, most of them the admission's commit. A send of a post
with a mention, which waits in Streams' memory while its handles are looked up,
costs about 1.30 million, and a delivery.read of a queued post 1.54 million.

Pad's service costs nothing while no post is under way: Pad asks a host for no
service when nothing is pending, nor once its post has gone out, and a host
that asks an instance asking for none spends 27 steps on it. While a post's
delivery is followed and its next question is not yet due, a pass costs 1,585
steps; the pass that asks Streams after the delivery costs 127,284, and the
one that reads the answer 33,345.

The posting path also costs the boot. Streams loads its destination at
boot, and with it the XRPC exchange, handle resolution and the OAuth, DPoP,
JOSE and P-256 modules, which Desk's account part loads only when the account
is first used. The physical Desktop journey's image, in the shipping form,
boots 448 modules from its system volume where main's boots 396, and Desk's
first frame comes at 228,263,229 guest steps against main's 221,971,806, 2.8%
more (journey dk-desktop, and main-desktop on main's 240a2b239). Images that name the
Agent's real providers already load the TLS transport at boot, so theirs grow
by two modules fewer.

Posts going out over the network, with their lookups, run on the emulator in
test_at_bidirectional_vertical.py, whose stages count their own steps: on
3f2b837f0 a post's admission stage took 115.6 million, its start 67.1 million
and its delivery 131.6 million; a mention's lookup took 62.1 million. Those
stages include their fixtures' work as well as posting.

## The outbox's reclaim backlog

The Streams plan expected Streams' page file to grow without bound under its
real commit pattern, since its spool takes one reclaim maintenance step per
commit and the radio mailbox's rework had measured that rate falling behind
(the plan's note of 2026-12-05). The measurement ran twenty rounds of a post
admitted by the destination, activated, and finished as delivered with its
receipt, as the dispatcher does: the three commits a post makes.

| After round | Retired pages | Reusable pages | Pages in the file |
|---|---|---|---|
| 0 | 0 | 0 | 1 |
| 1 | 18 | 0 | 29 |
| 2 | 31 | 0 | 44 |
| 5 | 63 | 0 | 81 |
| 10 | 105 | 0 | 130 |
| 15 | 197 | 0 | 242 |
| 20 | 230 | 0 | 276 |

The retired backlog grew by about 11.5 pages a post, no retired page became
reusable except one in round 4, and the page file grew by about 13.7 pages a
post. Each commit's cost grew with the backlog: from round 2 to round 20 the
admission rose from 8.95 to 9.97 million steps, the activation from 7.49 to
8.28 million and the finish from 7.62 to 8.77 million. So the plan's
expectation holds for posts as well. The measurement does not show whether
more maintenance steps per commit would keep up, as about two did for the
mailbox; stage 7 leaves the rate as it is.

## Open

- Streams' outbox page file grows without bound under posts, as above.
- Images with alt text wait on blob upload (SR4 landing 4); Reply waits on
  stage 5.
- Desk's review shows the post's text, not the DIDs its mentions resolve to.
- A post with mentions is not durable until its lookups end: closing Streams
  or a stop drops it, unsent.
- The stand-in owner the native suites share (doc_owner_fixture.py) lets an
  attachment go during a bus dispatch, which Desk's resource-owner pool
  refuses; a suite that relies on it may hide a release that would hang under
  the real owner, as Pad's did.
- Nothing stands between core 0's data stack and KDOS's dictionary, so an
  overflow overwrites the dictionary and fails far from its cause.
