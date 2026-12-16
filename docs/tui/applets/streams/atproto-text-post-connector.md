<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams AT Protocol text-post connector

`atproto-text-post-connector.f` is the caller-owned Streams output adapter for
one authenticated Bluesky text-post path. Its egress event's payload is a
post's **envelope**, which the side that admits the post fixes once: when the
post was made, Unix epoch milliseconds in eight little-endian bytes; its
record key, a 13-byte TID; the length of its mention list in four
little-endian bytes, then the list, the DIDs its mentions name as the record
encoder takes them; then its text (`AT-TEXT-POST-ENVELOPE!`,
`AT-TEXT-POST-ENVELOPE-PARTS`, `AT-TEXT-POST-ENVELOPE-HEADER`, 25 bytes).
`START` copies the envelope to the heap in exactly its length, encodes the
`app.bsky.feed.post` record of its text with its links, mentions and tags as
facets and its creation time
([bluesky-text-record.md](../../../atproto/bluesky-text-record.md)), on the heap
in exactly the record's length, and prepares one already-bound `createRecord`
owner under the envelope's record key. createRecord takes its own copy, and
the envelope and the record are wiped and given back at once. Every attempt
of one post therefore writes the same record under the same key, with the
same DIDs: a retry of an attempt whose first try may have reached the server
cannot make a second post, and makes no lookup of its own. The
caller-injected trusted clock is sampled once per start, only for the
request's proof.

```forth
AT-TEXT-POST-ENVELOPE!
  ( created-ms rkey-a dids-a dids-u text-a text-u destination capacity
    -- u status )
AT-TEXT-POST-ENVELOPE-PARTS
  ( envelope-a envelope-u -- created-ms rkey-a dids-a dids-u text-a text-u
    status )
```

`AT-TEXT-POST-MENTIONS-MAX` bounds the mention list a text of the profile can
need: a mention is `@` and a handle of at least three bytes, and the next
follows a blank, so the 3,000-byte text holds at most one in five bytes, each
with the longest DID and its two bytes of length. `AT-TEXT-POST-ENVELOPE-MAX`,
the header, the text and that bound, 1,233,025 bytes, is the payload limit
the outbox's records state; each post's envelope is as long as its own text
and DIDs.

The connector owns its Streams descriptor, a copied createRecord HTTPS
target, and all transient envelope, TID, record, and encoder storage. The
caller continues to own the trusted-clock context and the complete
authenticated createRecord graph. Consequently there is no module-global
owner selector, instance pool, slot count, or live-connector limit. The
envelope's 3,000-byte text, its mention list bound and its 13-byte key are
protocol geometry rather than product concurrency limits.

## Construction and inspection

```forth
AT-TEXT-POST-CONNECTOR-SIZE  ( -- bytes )

AT-TEXT-POST-CONNECTOR-INIT
  ( id endpoint revision clock-context clock-xt target create-owner
    owner -- status )

AT-TEXT-POST-CONNECTOR-VALID?          ( owner -- flag )
AT-TEXT-POST-CONNECTOR-CONNECTOR@      ( owner -- connector status )
AT-TEXT-POST-CONNECTOR-LAST-STATUS@    ( owner -- status )
AT-TEXT-POST-CONNECTOR-CLEANUP-ERROR@  ( owner -- error )
AT-TEXT-POST-CONNECTOR-CREATE-OUTCOME@ ( owner -- outcome status )
AT-TEXT-POST-CONNECTOR-URI@            ( owner -- address length status )
AT-TEXT-POST-CONNECTOR-CID@            ( owner -- address length status )
AT-TEXT-POST-CONNECTOR-LAST-EPOCH-MS@  ( owner -- epoch-ms status )
```

`clock-xt` has stack effect `( clock-context -- epoch-ms status )`. It is a
trusted wall-clock boundary and may throw; a nonzero status, throw, negative
time, or out-of-range time fails before createRecord can send. The connector
never derives record identity or `createdAt` from `SEVT.RECEIVED-MS`, which is
only Streams flow time.

Initialization is destination-atomic for rejected geometry. It requires an
idle, cleanup-clean createRecord owner, the exact
`com.atproto.repo.createRecord` target, present connector identities, and a
complete non-aliasing ownership graph. The target is copied during successful
initialization; the caller's target argument is not retained.

## Output lifecycle

The sealed Streams connector uses `XIO-OP-SIZE` operation storage. `START`
admits the complete event, operation, result, and dependency ownership graph,
then initializes the supplied operation before connector-local work. It copies
the envelope, checks its record key, samples time once for the proof, encodes
the record, calls `AT-CREATE-RECORD-PREPARE`, wipes and gives back its
transient storage, and delegates to createRecord. An envelope too short for
its header or its mention list, whose record key is no TID, or whose mention
list does not give each mention one DID, fails before anything is sent.

Only one flow operation may own a connector at a time. A second start reports
`BUSY` without disturbing the active operation, and cleanup for a mismatched
operation is a no-op. Distinct caller-owned connector instances remain
independent and may be interleaved.

createRecord truth maps directly onto Streams:

| createRecord outcome | Streams completion | Streams effect |
| --- | --- | --- |
| `PENDING` | `PENDING` | `UNCERTAIN` |
| `CREATED` | `DELIVERED` | `APPLIED` |
| `NO-EFFECT` | `FAILED`, or `CANCELLED` after cancellation | `NOT-APPLIED` |
| `UNCERTAIN` | `INDETERMINATE` | `UNCERTAIN` |

The connector does not retry a generally uncertain repository write. Cleanup
is separate from delivery truth: it wipes request and connector scratch,
records a cleanup throw independently, and releases the active operation.
The createRecord result owns the copied URI/CID receipt, so successful
inspection remains available after ordinary cleanup.

Streams' Bluesky destination ([post-destination.md](post-destination.md))
makes one connector for each post it carries out of the outbox, over an
exchange the account lends its session to, and keeps the URI and CID as the
attempt's receipt. A retry the person asks for sends the stored envelope
again, so it writes the same record under the same key.
