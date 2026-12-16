<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Commit IDs before and after the landing's rebase — 2026-12-10

On 2026-12-10 the fifth and sixth limits batches, the ext4 save traffic and
journal, Streams on the SR runtime, the Bluesky account's steps and
server-side revocation, the Agent and Desk work and Practice enrollment
reached the mains by a rebase and a fast-forward. Akashic's streams-sr,
agent-desk and ext4-journal branches went onto main 52c84b7e as one line, in
that order, and MegaPad's agent-desk branch went onto main 39dbaaea. A
rebase gives every commit a new ID, and the messages kept their words, so a
message that names another commit of these branches names it by its ID
before the rebase, and the figures and checks a message reports were
measured on that earlier commit. The tables below map each earlier ID to
the commit it became; twelve Akashic messages cite such an ID.

Two merge commits had no place in a single line. Akashic 5882bae9 merged
limits5-core into limits5-apps; its commits now follow the apps side's, and
the merge's resolution, which kept both sides' removals in Grid's constants
and in the capacity ledger, became that of the commit that first meets it,
c3b82513 (after, d6214e6f), whose grid.f is the merge's byte for byte.
MegaPad a6ef26fd merged the old main into limits5-core with no resolution.

Each rebased commit changes the files outside three ratchet files exactly
as its earlier commit did, except four that met the other branches' changes
and kept both sides: Grid's constants at c3b82513 (after, d6214e6f), as the
dropped merge kept them; Desk's account part's header comment at 15c23e62
(after, 62969c16), with the commit's wording and streams-sr's later
sentences; the token equivalence check's MAY_AGREE list at a4af8a47 (after,
59c837ad), with agent-desk's form and ext4-journal's four words; and
desk.f's REQUIRE list and tick at 675ae0fd (after, 0634fd6a), with
agent-desk's requires and resident tick and ext4-journal's places.f and
settle tick. The rebased Akashic line ends at 07c222f4, which equals a merge
of main with the three earlier tips everywhere outside the ratchet files and
those four files.

The ratchet files, `local_testing/language_checker_counts.json`,
`local_testing/refactor_architecture.json` and the expected summary in
`local_testing/test_refactor_inventory.py`, carry in each rebased commit its
rebased parent's figures plus the commit's own change, with hashes taken
from the commit's own tree, so they describe that tree; where an earlier
commit left its counts file behind its tree, the rebased commit leaves it
behind by the same amount. An absolute total a message states was measured
on the earlier tree: Akashic 0df762b8 (after, 3084277b), for one, states 702
modules and 2,674 edges, which its rebased tree holds as 773 and 2,828;
twelve messages state such totals. MegaPad's simulator tests pin kdos.f by
line and digest; each rebased commit's pins and fixtures describe its own
kdos.f, and the rebased tip c7d7dff3 equals a merge of main with e7c491cc
everywhere outside those pins and fixtures.

The landing added commits of its own after the rebased line, which keep
their IDs: Akashic c7e50b7d (the enrollment image holds the settings
module, where agent-desk's enrollment met ext4-journal's user-volume boot
lines), 95cee731 (the modules that bind MegaPad's networking words directly
load it), 25f0e24b (the sign-in journey's recorded server takes the
revocation request) and this note; fantasy-engine a5acc50 and c28d27f.

## MegaPad agent-desk, onto main 39dbaaea

| Before | After | Subject |
|---|---|---|
| 3fffab70 | c7d8a3ce | Keep a KDOS path whole up to the 256 bytes a parsed name can hold |
| e2159916 | 3e34b05d | Grow the ARP cache in chunks while memory allows |
| 1389dbf9 | dc2f976f | Match no MP64FS entry by a longer name's first 23 bytes |
| 5474fa78 | e9d8d447 | Roll a failed load back in both dictionaries |
| c3cfd5d0 | 006e0d81 | Viewer: copy text from the screen and paste the host's clipboard |
| 3fc3ea49 | fe2f8caa | Viewer: mark text in reading order within its panel, and words on a double click |
| 760e35f8 | 4b4a3301 | Viewer: put and read the clipboard's text under the type SDL2's pygame takes |
| e7c491cc | c7d7dff3 | Servers: start the wall clock at a given instant with --epoch-ms |
| a6ef26fd | (dropped) | Merge main into limits5-core for the TLS dispatch test |

## Akashic streams-sr

Onto main 52c84b7e. The limits5-apps commits come first, then limits5-core's.

| Before | After | Subject |
|---|---|---|
| da144eb1 | 8ad9845d | Keep undo history by memory and replace a selection as one edit |
| ed93f917 | 9859f5b1 | Keep clipboard copies while memory allows |
| 9c971115 | 39cb13e4 | Let command bars grow and say why an input refuses text |
| 6e768f91 | 3bda3c01 | Size Pad's output, search texts and capability answers to what they hold |
| d0c3c462 | 98cc520e | Grow Desk's queues, tiles, taskbar labels and screen texts with their contents |
| be8653fa | 222b4bbd | Answer File Explorer's whole file and read its settings whole |
| 38075cca | ac82d984 | Preview a Library document's whole content |
| 1e865e1f | 0d7df021 | Size the Agent's history pairs by the access profile |
| c6925e03 | bdf13cb0 | Report a replacement's memory refusal as memory |
| e65e7b60 | 9411ccb0 | Keep every Library revision while the volume has room |
| 1cff4e03 | d92bb7c5 | Let LEL's values, strings and paths grow past their first buffers |
| ab8583d0 | 3f1d8142 | Let the state tree's journal keep entries while its arena has room |
| 9008d439 | 356d557b | Grow the app shell's deferred actions with what is queued |
| fa3df747 | fd5c4ba2 | Grow the focus chain past 32 widgets and refuse visibly |
| c63e7cd0 | b5398f3a | Draw the media widget's kind and size without a line buffer |
| d5be9f90 | 0170ce2b | Hand out the refresh check's element id whole |
| 8ab86856 | 549fca3c | Give the evaluator back to its caller after an app build |
| fe5f2817 | 4f758373 | Start the shared-resource smoke's clock on the sample Daybook's day |
| c3b82513 | d6214e6f | Keep Grid's sheet in records sized to its cells |
| a59b175d | 7d8fba69 | Keep the full refresh report's title and id whole |
| ec02c648 | 281d8a9e | Size the safe-mode notice to its parts |
| 8d2a7599 | 360e94ef | Show a fixed notice when memory cannot hold a notice's copy |
| 2a161488 | dad3731b | Set the build's diagnostics where Pad's contracts read them |
| f83f6d06 | 18eb997d | Link the image tool test's app shell into chunks |
| d23e5739 | 1a4e7e20 | List the ext4 bitmap check's bit run among the token test's state words |
| 85e20302 | b4e4a259 | Count the sandbox's three rows in the burrow's static contract |
| 4ea3c73b | e361b848 | Give the two Library contract profiles the budgets their notes document |
| 71107551 | 7da8eb99 | Add an object store that keeps texts in files named by their digest |
| d8dfca63 | 9eb12966 | Keep Library revision texts in the object store (format v2) |
| 62c4eb91 | 09a19438 | Settle released Library texts and sweep crash leftovers at open |
| ff7261dd | 13ff8914 | Library: reuse pages under staged mutations |
| 40d95433 | 9b2d0fd5 | Library: free space on a full volume |
| 29b24fe8 | f391b7cf | Persistence: replace a B-tree row in place |
| 00de9073 | 330d9672 | Library: compact search index with waiting runs (AKLPA016) |
| 6bb6bac8 | 0eb35dd9 | VFS: a volume asks its owners to free space for a failed save |
| 25aad1b3 | f7527af4 | Library: compaction as a maintenance step |
| 58ee59f3 | a90c7a34 | Library: inspection and raw export cover the text files |
| d458895a | 5fd96fd2 | Library: split merged search blocks evenly |
| 890f6148 | 716365c9 | Persistence: delta records and temporary packs in the object store |
| 097470db | 3ddbca44 | Library: pack old loose texts as deltas (AKLPA017) |
| 3f52a562 | 048b1cbc | Library: size packs by the texts it holds, with a volume floor (AKLPA018) |
| 5a68b701 | f6927b9c | Library: a packing run on the ext4 user volume |
| f90f49cd | 14831659 | Library: the ext4 packing contract as it runs |
| c3f2136c | d9c8fe69 | Library: the MP64FS pack size as the burrow journey measures it |
| c87dd5e9 | a2eabd23 | Syndication: decode feeds sized to their content in a caller's arena |
| 9dc228ef | 7a564bfc | AT feed model: decode timeline pages sized to their content |
| 2f9cf5fb | 5ff88f47 | Streams: remove the halted L13 repository cutover |
| d4c37cf9 | 008636de | Library: take the pack floor again as each pack is cut |
| 9e4404ce | 087990c0 | AT feed vertical: three modules a bundle, so its image fits MP64FS |
| 461eb51a | a85a8ea8 | Public author feed: ask for the page its caller chooses |
| b7c50f7d | ccaa96a8 | Public author feed: size its request and body buffers to each request |
| cf604f18 | 4803ae46 | Streams live connector contract: a refresh in flight holds its request |
| 45b78bfb | 5fb3a156 | Library projection: follow a root's pointers only after its header matches |
| dbe86fda | 337cb06e | Network hostname capacity test: find MegaPad where the harness does |
| 96489183 | 6d7ff8f2 | ext4: read the ownership checks' bitmaps and descriptor blocks through views |
| 38573f23 | 024098d4 | Token equivalence test: the ext4 views are volume state |
| 987e20e6 | ac9e57a8 | Streams payload carrier: grow to what it carries, within a budget |
| 9cfbdefe | e581acaf | Streams runtime: cells take the geometry their callers give, without profiles |
| 19562571 | c6d07987 | Streams flows: any positive timeout, refused only where its deadline would wrap |
| 7e71d70d | 5a36bc8b | Composed SR3 contract: open its disk from zeroed descriptors |
| f0c7b72e | 42ff8d45 | Streams execution pool: cells made for whoever asks, freed when the transfer ends |
| 3c055525 | 023cd790 | Contract scripts run under pytest, and their images follow TMPDIR |
| 8f303aaf | 92192519 | Streams outbox: the volume's room bounds it, the user's caps lower it |
| 8bbeaa57 | 65af63a3 | Streams outbox: the user's caps and a full volume make room needed too |
| 80ca34f3 | 69841d39 | Security contracts run again: JWS keeps its status, spans refused as documented |
| 06ba46a3 | 48dba693 | Rabbit landing 3 fixture: take the journal's oldest event by unsigned order |
| fb57e12d | a20ed875 | HTTP resource: a body that grows within a budget, and conditional requests |
| 3363f87c | 1fbaeeb5 | Streams SR3: subscription checkpoints for ingress connectors |
| e4c7eb4d | 3e44dda3 | Streams: a feed connector for RSS, Atom and JSON Feed |
| bd277b3d | a7f261f4 | Streams: remove the signed-in path ahead of the move to the SR3 store |
| dd21423c | 84c421a4 | utils: a stable merge sort of cells, which the feed connector uses |
| 6bdd9952 | dba5f4ee | Streams SR3: connector descriptions, listing, removal and the audit's need |
| a6afb7ff | 321e89cc | net: a KDOS TLS lease that lends HTTP resources one port at a time |
| efe43cca | c7c8f2c8 | Streams: feed sources kept in the SR3 store and refreshed one at a time |
| 59151e3a | f97cc5d0 | Streams: feed sources and events, hosted by Desk, replace the registry |
| cf321a3e | 09e2c90f | OAuth grant gate: the real platform modules and a vault double of its own |
| 80dbdec4 | b8379a00 | Packaging test: Desk with Streams alone ships three files to its origin |
| a97fd8f3 | b6940021 | Interval timers: Streams reads the wall clock for its feeds' stamps |
| 60f4509c | be185341 | Streams: remove the watched-page and notification fixtures nothing reads |
| 47726231 | c365fd4d | AT OAuth: admit localhost clients, bound to their derived metadata |
| 2f9c5ce1 | 4b644149 | OAuth: refresh grants through the protected token request |
| 29e5b990 | daa7937e | AT: an account owner that signs in to Bluesky as a localhost client |
| 8431a5cb | 69f46755 | Desk: the Bluesky account's sheet, loaded the first time it is used |
| 5796f9d0 | 63ce48b7 | Desk with Pad: a paste from the host's clipboard into Pad |
| cc09d29c | 4468c9e1 | Images: a machine with a network card brings its link up at boot |
| 6e7e1168 | 5d1c31d5 | Desk: a sign-in with no way out to the network is refused at once |
| 7f8f3c2c | 8c0f40dc | Token modules test: the account part's modules stay as source |
| 0ab96901 | 132a4019 | AT account: an identity answer the resolver cannot take fails its action |
| f8cc5a85 | e77119c4 | AT account docs: handles that only DNS verifies, and the vertical's new stages |
| d0f4b896 | bc4d3ee0 | AT account: a first sign-in on a machine with no keyring asks for one |
| 95ee5a0d | 1acddedc | Bluesky sheet: the link's rows fill the list, so a copy takes it whole |
| 8784c294 | d20d0cf3 | AT account: a signed-in session survives a restart |
| 6605df69 | c22bd6db | AT account: a handle's _atproto DNS record finds its account |
| bea25fd1 | d96e4f21 | SIMD: strided 2D load and store keep the tile on the data stack |
| d5442c37 | 0f56dc1b | List: inert rows, which the selection passes over |
| 62a0e468 | 95b92a5b | Image: modules loaded after the boot get token forms too |
| 988809f8 | b89594f9 | Desk: find the account part's token form, as KDOS's loader does |
| 4ec1a9a1 | cf05771d | Desk: a sign-in journey over a recorded network, and the account's docs |
| b5fd401f | 732821ea | AT account: signing out asks the server to revoke the session's token |
| 5882bae9 | (dropped) | Merge limits5-core into limits5-apps for the fifth limits batch |

## Akashic agent-desk

Onto the rebased streams-sr, from the commit after 95ee5a0d (after, 1acddedc).

| Before | After | Subject |
|---|---|---|
| 057ad69d | 44f707c5 | Agent applet capabilities: a path too long for File Explorer again overflows its buffer |
| 7980e280 | 7afb8724 | Desk service table contracts: look services up as an applet does, and check the account's lending |
| 752b5615 | 223caba4 | Agent: ask for a review only once the runtime holds the request for it |
| 950dfb5b | 3a180f06 | Desktop Agent hardening: wait for the Agent's own state, and run the journey as a test |
| 6829daff | a29685ca | Desk with Daybook alone: start its clock on the sample day, where Daybook opens |
| eb0df3b6 | eea46f71 | Agent run store: keep every transcript while the store can grow |
| dec76b02 | e4c8759f | Desk: a service registry that grows, lending by owner and then by rule |
| 0df762b8 | 3084277b | Practice: a policy record that the head pins, and the development Practice |
| c99af2e8 | 5fa4902c | Desk: compile the Agent's run authority from the Practice's policy |
| 525f16b7 | 6e28f6f7 | Agent run store: a file for each run, and an index in memory |
| 1bf78ae4 | 1182b25f | Token equivalence: the boot's Practice provisioning grows a file |
| 7743ba56 | fd1abc4d | Library: merge steps keep the logical generation |
| a7c0aea4 | 7f8c9bbc | Library: a full volume's round publishes the generation it needs |
| 2d7ec3fd | 3d47dded | Give back review and draw scratch after its use |
| 8ddf8ab2 | 480d2985 | Give the burrow capstone a wall-clock guard of its own |
| 223107a1 | 3aebe9fc | Burrow journeys: measure what the run gives back, not what the boot keeps |
| aa06af8e | 2c77f577 | Residents: Daybook's document and reminders run in Daybook's package |
| 2ee941fc | 5a7e44c7 | Burrow allocation record: how the witness now counts the boot's state |
| 12a2e685 | 8473bf19 | Give the Library L12 scale contracts a 900-second wall guard |
| 2bfd4a91 | 8abca05a | Broker: a handler for each action kind, and the child Context stays its own |
| 7cf6a31d | 7a275a0a | The Agent runs as a resident; Desk keeps only general hooks |
| 15c23e62 | 62969c16 | Desk lends and lets owners publish only as the Practice's policy says |
| 46999ee4 | a007988e | Schedule screens name the Practice's agent by its built-in's title |
| 7bf15ce1 | 75a75686 | Enrollment: the guest writes a Practice once, from its description |
| 62f9f32f | a8f357a9 | Enrollment: an update compares the records, and presets write every number |

## Akashic ext4-journal

Onto the rebased agent-desk, from the commit after 38573f23 (after, 024098d4).

| Before | After | Subject |
|---|---|---|
| 743e566a | a6db238c | ext4: keep each group's bitmap checksum check until a write reaches its bitmaps |
| 78b122aa | dd923e83 | ext4: inode loads read the inode bitmap through the views, which grow to six |
| a4af8a47 | 59c837ad | ext4: keep committed transactions in the journal, behind a private switch |
| c97327cf | 74c2abed | ext4: keep every generic transaction in the journal until a checkpoint |
| 493bc2c5 | 972d7231 | Journey user volume check: replay the journal before reading the volume |
| 721c65b8 | db3a2fb8 | VFS: split atomic from durable mutations, and publish saves by rename on atomic bindings |
| 252100b7 | 5ac3795f | ext4: normal mode folds callbacks into an open transaction that a sync commits |
| 675ae0fd | 0634fd6a | User volume: normal mode by default, and Desk settles volumes when input is quiet |
| 75b75986 | a58e406d | User volume tests: read the game save and the packed volume with the journal replayed |
| 5e67909a | 77a192f1 | ext4: run the checks that can only find a bug in safe mode, and latch it on a failure |
| 7210e163 | 07c222f4 | Desk: how long input must be quiet before Desk settles the volumes is a system setting |
