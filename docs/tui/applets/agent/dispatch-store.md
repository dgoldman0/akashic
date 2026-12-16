<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The Agent's run store

`akashic/tui/applets/agent/storage/dispatch-store.f` (`ADST-`) is the
Agent's record of the scheduled runs Desk's
[broker](../desk/schedule-broker.md) hands it. The Agent's
[dispatcher](dispatch.md) records a run before its provider starts, so a
run that may have started is never forgotten, and records how it ended,
with its transcript.

A run is the Agent's answer to one occurrence's
[hand-over](../../../interop/scheduled-actions.md#requests): its dispatch
key names the run for good. Handing the same occurrence over again finds
the same run instead of starting another.

## What a run keeps

| Field | Meaning |
|---|---|
| serial | The run's place in the store's count, from 1; its file's name |
| phase | Accepted (in flight: its provider may have started) or ended |
| outcome, reason | How it ended, as a pair the [catalog](../../../interop/scheduled-actions.md#outcomes) allows; 0 while in flight |
| run RID | SHA3-256 of `akashic.agent.dispatch-run.v1`, the store's identity, the Practice and the dispatch key |
| dispatch key | The occurrence's key, from its request |
| request digest | SHA3-256 of `akashic.agent.dispatch-request.v1` and the request's bytes |
| Practice | The Practice its request names |
| permission, revision | The permission its request names, at that revision |
| accepted, ended | Wall-clock milliseconds, or 0 when the clock was not set or the run has not ended |
| reply bytes | How much reply the run kept |
| flags | Whether its file still keeps its request and transcript |
| title, model | The schedule's title and the model its request names |
| request | The request the run ran, byte for byte |
| transcript | The run's conversation as `ATHREAD-ENCODE` wrote it; the store keeps it opaque |

## Files and memory

Each run is a file of its own in the store's folder, `/agent-runs` in the
Agent's home, named `r` and its serial in decimal. A run writes only its
own file, replaced atomically through
[vfs-replace](../../../utils/fs/vfs-replace.md), so recording a run costs
the same however many runs came before it.

Memory holds an index: each run's row and key, and its title and model,
which the [scheduled runs view](scheduled-runs.md) lists. A run in flight also
holds its request and its transcript so far, which are written with its
end. An ended run's transcript stays on disk and is read when it is asked
for, by `ADST-TRANSCRIPT@`, into a copy its caller owns.

Ended runs keep their request and transcript while the volume has room.
A write the volume has no room for, once its
[reclaim hooks](../../../utils/fs/vfs-reclaim.md) freed what they could,
lets the oldest ended runs go, one at a time: each one's file is rewritten
with its row, title and model alone, and the write is tried again. When
no ended run is left to let go, or letting one go finds no room either,
the write is refused with `ADST-S-FULL`: a new run is then not recorded
and does not start, and an end leaves its run in flight. A run in flight
is never trimmed. Rows are kept for good: how long the Agent keeps its
history belongs to the Practice's log and retention settings, which are
not yet built. A trimmed run's request digest still tells a later
hand-over with the same key apart.

## Operations

```forth
ADST-INIT         ( place path path-u store -- status )
ADST-OPEN         ( store -- status )
ADST-CLOSE        ( store -- status )
ADST-FINI         ( store -- status )
ADST-STATE@       ( store -- state )
ADST-REASON@      ( store -- reason )
ADST-GENERATION@  ( store -- n )
ADST-IDENTITY     ( store -- id )
ADST-COUNT@       ( store -- n )
ADST-NTH          ( index store -- run )
ADST-FIND         ( key store -- run|0 )
ADST-KEPT?        ( run -- flag )
ADST-TITLE$       ( run -- address length )
ADST-MODEL$       ( run -- address length )
ADST-TRANSCRIPT@  ( run store -- address length status )
ADST-DIGEST       ( request dest -- )
ADST-ACCEPT       ( request now store -- run status )
ADST-TRANSCRIPT!  ( address length run store -- status )
ADST-FINISH       ( outcome reason reply-u now run store -- status )
ADST-RECONCILE    ( now store -- n status )
```

`ADST-INIT` takes the folder's path in the place; the folder is made with
the first run. `now` is the wall clock in milliseconds, or -1 when it is
not set. `ADST-GENERATION@` counts the writes since OPEN, so a list of the
runs knows when it is stale.

`ADST-ACCEPT` records the run a request asks for, writing its file before
it returns, before the provider starts. The request must be an
occurrence's hand-over that `SDSP-REQUEST-OK?` accepts, naming a
permission at a revision; anything else is `ADST-S-INVALID` and writes
nothing. When a run with its dispatch key is already recorded, that run
is returned unchanged: `ADST-S-EXISTING` when it was accepted for exactly
this request, byte for byte, and `ADST-S-CONFLICT` when not.

`ADST-TRANSCRIPT!` sets the transcript of a run in flight to its own copy
of the bytes, written with the run's end.

`ADST-FINISH` ends a run in flight with an outcome and reason the catalog
pairs, and the reply bytes it kept, and writes its file with its request
and transcript; memory then lets both go. A run its provider refused to
start ends blocked. None ends as not started, which only Daybook records,
for a run it never handed over. A write that fails leaves the run in
flight, its transcript still in memory, for whoever retries the end.

`ADST-TRANSCRIPT@` gives a copy of a run's transcript, which its caller
owns, wipes and frees: of a run in flight's from memory, of an ended
run's read from its file, and none, 0 0, once its file let it go. A file
that no longer holds the run the index has is `ADST-S-INVALID`.

`ADST-RECONCILE` ends every run still in flight as indeterminate,
interrupted. Those are runs the Agent was running when it last stopped,
which may or may not have reached their provider. The Agent calls it once
when it opens the store, before it runs anything; each run's file is
rewritten, and a write that fails stops there.

A run a word returns stays put until the next operation.

| Status | Meaning |
|---|---|
| `ADST-S-OK` | Done |
| `ADST-S-INVALID` | A bad argument, request or end, a write whose file would break a rule, or a run's file that no longer holds it |
| `ADST-S-NOMEM` | Memory ran out; nothing was recorded or changed |
| `ADST-S-IO` | The disk refused a write or a read; the file is as it was |
| `ADST-S-BLOCKED` | The store is blocked; see `ADST-REASON@` |
| `ADST-S-STATE` | The store, or the run, is in the wrong state for the call |
| `ADST-S-ENTROPY` | No identity could be drawn |
| `ADST-S-EXISTING` | The key's run was accepted for exactly this request |
| `ADST-S-CONFLICT` | The key's run was accepted for another request |
| `ADST-S-READ-ONLY` | The store's place takes no changes |
| `ADST-S-FULL` | The volume has no room for the file, with no ended run left that could be let go |

The caller owns the `ADST-SIZE`-byte, cell-aligned store and serializes
all calls. The store does not limit how many runs are in flight. The
Agent's one-run-at-a-time rule is its dispatcher's.

## A run's file

A run's file is a checked record
([checked-record](../../../utils/checked-record.md)) with magic
`AKAGDRUN`, format 1, and the run's serial as its tag. Its payload is:
- the store's identity, 32 bytes, the same in every run's file;
- the run's 296-byte row;
- a blob region ([blob-slot](../../../utils/blob-slot.md)) holding the
  title, the model, and, while the file keeps them, the request and the
  transcript, each padded to a cell.

OPEN lists the folder and reads every run's file, in serial order, into
the index; the next serial follows the last. A folder that is not there is
an empty store, and a name that is not `r` and a serial without leading
zeros is left alone. When the listing finds a replacement's companions,
OPEN first finishes or undoes each replacement cut off: of every listed
run's file, and of each serial up to the one after the last, so a file a
replacement had moved aside comes back.

OPEN refuses a file unless every rule holds, and each write checks its
file the same way first:
- Its tag is the serial its name gives, and its row's serial is the tag.
- It carries the store's identity, and the run's RID is the one that
  identity, the Practice and the key give.
- The run has a key, a request digest, a Practice and a permission at a
  revision. Its times and reply bytes are not negative, and it has no
  flag but the one that says its file keeps its request.
- A run in flight has no outcome, reason, end time or reply bytes, and its
  file keeps its request; it may hold its transcript so far.
- An ended run has an end a recorded run may have.
- A kept request is a hand-over `SDSP-REQUEST-OK?` accepts, exactly as
  long as its header says, with its run's digest, key, Practice,
  permission and revision, and the title and model are the ones it names.
  A file that let its request go holds no transcript either.
- The region holds each part where its slot says, and nothing else.
- No two files hold one key.

A file the store cannot trust blocks it, with a reason, instead of opening
without the run. Damage never reads as a run not had, which would let a
repeated hand-over start the run again.

| Reason | Cause |
|---|---|
| `ADST-R-CORRUPT` | A bad CRC, truncation, a broken rule, or an older format |
| `ADST-R-FUTURE` | A format newer than this code reads |
| `ADST-R-UNCERTAIN` | A replacement whose outcome nobody can tell |
| `ADST-R-IO` | The folder could not be listed, or a file read into memory |
| `ADST-R-READ-ONLY` | A replacement cut off waits for a writable place |

A replacement that may or may not have reached the disk blocks the store
until the next OPEN recovers whichever file survived.

## Qualification

`local_testing/test_agent_dispatch_store.py` runs on the native simulator
over a RAM filesystem whose operations the test can replace. It checks:
- the lifecycle and its refusals, and a read-only place, where a run is
  refused and nothing reaches the disk;
- accepting a run, the same hand-over again, a conflicting one, and the
  index rebuilt by a cold start, which counts on from the last serial;
- RIDs, keys and request digests against hashlib;
- 9 accept refusals, each before any edit or write;
- a transcript and an end, memory letting the request and transcript go,
  and the transcript read back from the file; end and transcript
  refusals; each of 8 ends a recorded run may have;
- 33 ended runs all keeping their request and transcript on disk, and
  memory holding none of them;
- a volume with no room letting the oldest ended runs go before an end and
  before a new run, and, with no room even to let one go, FULL: nothing
  recorded, and an end leaving its run in flight;
- memory refusing a new run or a transcript, recording nothing;
- reconciling runs left in flight across a cold start;
- a run's file, byte for byte;
- 15 edits a write must refuse, each leaving both files as they were, and
  3 it accepts;
- 10 kinds of damage on disk, each blocking the store;
- names that are not runs left alone, and a transcript whose file no
  longer holds its run refused;
- sync faults while accepting and while ending, a read fault at open, and
  a fault at a replacement's commit point recovered at the next open.
