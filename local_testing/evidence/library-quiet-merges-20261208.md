<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Library merge steps that keep the logical generation: page reuse

Date: 2026-12-08. Akashic agent-desk at 525f16b7a, MegaPad e7c491cc, the
emulator through the search contracts' machine (256 MiB, the same step
budget and wall-clock guard as `test_library_search_l12.py`).

## Question

Merge steps used to publish a logical generation each, which moved the
generation a client passes back as its optimistic lock whenever upkeep
merged between two of its calls. Publishing them quietly keeps the
generation, but the pages a quiet commit retires wait until both root
slots hold the next logical generation, which only the next client
mutation publishes. The question was whether those pages are reused in
time, or whether the page file grows with every merge.

## Probe

A debug entry on the search contracts' fixture, not part of the suite: eight
documents of 120 bytes each, created and merged; then eight rounds, each
editing three of them to the other of two bodies and merging until no run
waits. After every round's edits and after its merge the probe printed the
store's page count (the current root's `PROOTV.PAGE-COUNT`), the logical
generation, and the reclaim state's retired (waiting for the fence) and
reusable counts. Each merge took two steps. The same probe ran on the tree
before the change and on an export of it with the change applied, each as
the search contracts' profile with `lib-search-l12.f` and this file loaded
and `_LSE-RUN-REUSE` run:

```forth
\ Debug probe: the pages the store's file holds after each round of edits
\ and the merge that follows, with the logical generation and the reclaim
\ state's retired and reusable counts.

PROVIDED akashic-library-reuse-dbg

CREATE _LRU-body 120 ALLOT
VARIABLE _LRU-seed

: _LRU-pages  ( -- n ) _LSE-store PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ ;

: _LRU-show  ( -- )
    ." LRU pages " _LRU-pages .
    ." gen " _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@ .
    ." retired " _LSE-work _LIBPIX.RECLAIM RECLAIM-RETIRED-COUNT@ .
    ." reusable " _LSE-work _LIBPIX.RECLAIM RECLAIM-REUSABLE-COUNT@ .
    ." steps " _LSE-steps @ . CR ;

\ Document N's body in variant V: 120 bytes of a rotated alphabet.
: _LRU-gen  ( n v -- a u )
    + 3 * _LRU-seed !
    120 0 DO
        I 6 MOD 5 = IF BL ELSE I 7 * _LRU-seed @ + 26 MOD [CHAR] a + THEN
        _LRU-body I + C!
    LOOP
    _LRU-body 120 ;

: _LRU-docs  ( -- )
    9 1 DO S" doc" I 0 _LRU-gen I _LSE-create LOOP ;

: _LRU-cycle  ( v -- )
    4 1 DO I OVER _LRU-gen I _LSE-edit LOOP DROP
    _LRU-show _LSE-merge-all _LRU-show ;

: _LSE-RUN-REUSE  ( -- )
    _LSE-begin
    _LRU-docs _LRU-show _LSE-merge-all _LRU-show
    8 0 DO I 1 AND 1+ _LRU-cycle LOOP
    _LSE-end ;
```

## Results

Pages in the file after each round's merge:

| Round | Merges publish a generation | Merges publish quietly |
| --- | --- | --- |
| created, merged | 112 | 112 |
| 1 | 112 | 119 |
| 2 | 121 | 127 |
| 3 | 123 | 133 |
| 4 | 127 | 137 |
| 5 | 129 | 141 |
| 6 | 131 | 142 |
| 7 | 132 | 144 |
| 8 | 134 | 145 |

The logical generation after the eight rounds was 50 with merges
publishing one (one per edit, two per merge) and 32 with quiet merges (one
per edit). After every merge from round 3 on, the reclaim state held 15
retired pages with merges publishing a generation and 14 with quiet ones;
the reusable pages after a merge rose from 74 to 81 and from 74 to 91.

## Reading

Quiet merges cost the file a one-time step: the pages a pass retires wait
for the next save, so the allocations of the first rounds grow the file
instead. Over the first five rounds the quiet file grew by 29 pages and the
other by 17; over the last three, by 4 and 5, which is about what the kept
history of the edits adds. The retired count after a merge stays level, so
the waiting pages do not pile up: each round's saves let the previous
pass's pages pass the fence, and later allocations take them. After the
eight rounds the quiet file is 11 pages (44 KiB at 4 KiB a page) larger and
holds 9 more reusable pages.

On a full volume the waiting pages are the cost: the reclaim round frees
retired pages with a fence commit that publishes no generation, so pages a
quiet commit retired stay waiting until a client mutation publishes one.
The round's age and drain batches publish one, so a round that has kept
revisions to let go or a pack to drain frees them; a round with neither
answers NO-SPACE while they wait. Packing and settling have had the same
property since they began publishing quietly.

## Later the same day: the full volume's round publishes the generation

The waiting pages above were the cost of quiet upkeep on a full volume.
The round now ends, once no batch is left, by letting both root slots pass
the pages that wait for them: a fence commit after a commit that published
a generation, and an empty logical generation followed by a fence commit
when upkeep has committed since the last one (the root's QUIET-WAITING
flag). A batch that finds no room partway through a round uses the same
fence before it runs again, so drains now keep the generation too.

`_LF12-RUN-QUIET` in `local_testing/lib-full-l12.f` sets up the case: a
Library whose kept revisions rounds have already let go and whose search
runs the merge has folded, quietly, on a volume then made full.

The first version of the round stopped there, and the case showed that
letting both slots pass the pages is not enough on a full volume. A debug
copy of the contract printed the reclaim state before the save: 40 pages
reusable, 41 retired and due, and a pool of 45, which ordinary commits
keep. A reclaim step makes due pages reusable by writing a bucket page,
and that page, like every page an ordinary commit takes, comes from the
reusable ones only above the floor; at or below it, it takes the
high-water id, which a full volume cannot give. The save's step promoted
nothing, and the save answered NO-SPACE.

Reclaim transactions therefore state a refill besides the floor
(`RECLAIM-TX-REFILL!`, `docs/persistence/storage.md`): steps promote until
the higher of the two, plus a step's batch, are reusable, while allocation
keeps only the floor. Every Library commit sets the refill to the pool, so
the round's commits, which may spend the pool, ready its replacement as
the fence passes; and once no batch is left the round commits reclaim
steps alone, rotating pending buckets and promoting due pages, until no
waiting page is due. It answers OK only when more pages are then reusable
than the pool and than before, so a save that cannot fit ends in NO-SPACE
instead of running rounds without end.

With that, the debug copy showed 66 pages reusable after the round (pool
45). The save took 8 of them without the page file growing, and the next
round, which needed only a fence commit for the pages the save retired,
made 10 more reusable and kept the generation. The contract asserts that
the round answers OK with no file freed, publishes one generation that
both root slots then hold, clears the flag and leaves more pages reusable
than the pool; that the round after it answers NO-SPACE and keeps the
generation; that the save then succeeds with the page file unchanged; and
that the round after the save answers OK, keeps the generation the save
published, and the one after that answers NO-SPACE. A second save in the
debug copy needed more pages than the pool left and answered NO-SPACE
after one more round: on this page file of 103 pages the pool of 45 is a
large share, and the pool then decides, not the round. The contract makes
one save.

`test_persistence_reclaim.py` checks the refill on its own: with as many
pages reusable as a step requests, a step at a floor of zero moves none,
and with a refill above that it promotes a page a fence passed.
