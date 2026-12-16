<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Merge sort

`akashic/utils/merge-sort.f` sorts cells in an order the caller gives, keeping
equal cells in their places.

```forth
( kind: msort-order xt( a: cell b: cell -- before: flag ) )

MSORT  ( base: addr scratch: addr n: u order: msort-order -- )
```

`MSORT` sorts the N cells at BASE, using N cells of SCRATCH the caller owns.
The order is a token of effect `( a b -- before? )`, true when A may come
before B. A later cell goes first only when the order says the earlier one may
not come before it, so cells the order calls equal keep their places. The sort
runs bottom up: it merges runs of one cell, then two, then four, back and
forth between BASE and SCRATCH, and copies the result home when the last pass
left it in SCRATCH. It takes N log N comparisons, no recursion and no memory of
its own beyond module scratch.

Calls are serialized, and an order must not itself sort.

The feed connector orders a feed's items by identity with it
([`feed-connector.md`](../tui/applets/streams/feed-connector.md)), and the feed
sources order their events newest first
([`feed-sources.md`](../tui/applets/streams/feed-sources.md)).
