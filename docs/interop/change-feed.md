<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Change feeds

```forth
REQUIRE interop/change-feed.f
```

A change feed is an observation an owner publishes over one resource it
holds: asked for the changes after a cursor, it lists them, and it may hold
the request open until the next change commits. A Practice's script follows
a feed through the script runner ([script-runner.md](../runtime/script-runner.md)),
which keeps the cursor, so the owner keeps its own history and a script
reads it only through an operation its rows grant. Every feed follows one
contract, `org.akashic.interop.change-feed.v1`, defined in
`akashic/interop/change-feed.f`, so the runner names no owner. A feed is an
ordinary operation that any Practice may grant or withhold, an Agent's
preset among its holders, and its owner states its largest result as it
does for any operation (`CAP.MAX-RESULT`).

## The request

The input is a map. The owner's scope key names the one resource the feed
follows, such as a collection, and a Practice's scope fills it; the owner
adds the keys of that resource's exact state where it needs them. Beside
it the contract fixes three keys:

| Key | Value |
|---|---|
| `after` | a cursor, or null for the start of the owner's sequence |
| `limit` | the most changes to answer, a whole number; 0 asks where the feed ends and is answered at once, with no change |
| `wait` | true to hold the request, while nothing follows the cursor, until a change commits |

A cursor is an integer or a string that only its owner reads: a place in
the owner's own sequence, never a storage address. An owner may answer
fewer changes than the limit, as many as one answer of its own holds, and
the asker follows on from `next`.

## The answer

The answer is a map of exactly four keys:

| Key | Value |
|---|---|
| `changes` | at most `limit` changes, oldest first |
| `next` | the cursor to follow from: at or after the last change's `at`, or where the request started when there is none |
| `end` | the cursor after the last change the owner holds, where the feed ends now |
| `gap` | true when the owner no longer keeps changes after `after` |

Each change is a map that names its `kind`, a name by the place-name rule
such as `added`; `at`, its cursor, after which the changes that follow it
come; the exact locator of the resource it concerns, under `resource`, and
that resource's domain revision with the change, under `domain_revision`,
the keys [exact-version.md](exact-version.md) defines. Beside them the
owner adds its own short summary fields.

## Holding a request

With `wait` true and nothing after the cursor, the owner answers
`CBUS-S-ACCEPTED` and keeps the request, which the request bus lets an
observation alone do ([request-bus.md](request-bus.md#deferred-completion)).
It completes the request with `CBUS-COMPLETE-DEFERRED` once a change
commits, as cancelled when its asker cancels it, which it learns by
polling `CBR-CANCEL-REQUESTED?` on its tick, and before it closes.

## The feeds

Library's `library.collection.changes` follows one collection's
membership: a member added or removed, with the member's exact version and
the collection's revision with the change, numbered from 1, so its cursor
is a whole number ([library.md](../tui/applets/library/library.md#public-capability-surface)).

Streams' `streams.delivery.query` follows one bound destination's finished
deliveries (`delivered`, `failed`, or `indeterminate`), backed by a durable
per-connector delivery log (`delivery-log.f`) in Streams' home place so
watching it does not trigger first-use loading of either destination module
([streams.md](../tui/applets/streams/streams.md#capabilities)).

## The words

An owner builds its operation's schemas from the contract's fields, so the
contract's keys and their kinds are written once:

- `CFEED-INPUT-FIELDS ( fields -- )` writes the three fields of a request,
  `CFEED-INPUT-N` of them, each required; the owner adds its scope key's
  field and makes the closed map of them all.
- `CFEED-CHANGE-FIELDS ( fields -- )` writes the four fields of a change,
  `CFEED-CHANGE-N` of them; the owner adds its summary fields and makes the
  closed map.
- `CFEED-ANSWER-SCHEMA ( change-schema most fields list schema -- )` makes
  the answer's closed map over the owner's change map, with at most MOST
  changes in one answer, the owner's own bound, in the `CFEED-ANSWER-N`
  fields and the list schema the owner keeps.

The schemas take only what the plain JSON codec reads
(`IVJSON-SCHEMA-COMPATIBLE?`), so an Agent's run can call a feed as a tool.
`CFEED-REQUEST ( args -- after limit wait? )` reads a request: its cursor
value, or 0 for null, its limit and whether it waits.

A consumer checks every answer with `CFEED-CHECK ( answer limit -- ior )`
against the limit its request asked: the answer's four keys and nothing
else, at most that many changes, each carrying the contract's keys beside
any of the owner's. It answers 0, or the schema error that refuses the
answer: `CS-E-TYPE`, `CS-E-MISSING`, `CS-E-UNKNOWN`, `CS-E-MIN`, or
`CS-E-LENGTH` for more changes than were asked. The script runner blocks a
watch whose feed answers outside the contract, rather than read it.
`CFEED-CONTRACT$` gives the contract's id, and the `CFEED-*$` words its
keys.

## Qualification

`local_testing/test_change_feed.py` checks answers against the contract,
one refusal for each way an answer can break it, an owner's schemas built
from the contract's fields, and a request read back.
`test_script_runner.py` follows a test owner's feed whose schemas are built
so, and blocks the watch when an owner that states no answer schema
answers a change that names no resource.
`test_library_collection_changes.py` checks Library's feed: its answers
against the contract and its own schema, a page, a probe, the requests it
refuses, a held request completed by the next change, cancelled by its
asker and closed with its holder, removals, and its largest result.
`test_streams_delivery_query.py` checks Streams' delivery log and
`streams.delivery.query` feed: per-connector sequences, dedup, retention
eviction and gap signaling, reopen persistence, tamper rejection, lazy-load
invariance, held waits waking on publish, cancellation, and worst-case
encoded answer size against `CAP.MAX-RESULT`.
