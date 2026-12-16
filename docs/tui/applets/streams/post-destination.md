<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams' Bluesky destination

`akashic/tui/applets/streams/post-destination.f` posts exact versions of
documents to the signed-in Bluesky account through Streams' outbox. The
outbox is the SR3 spool of Streams' operational store
([sr3-operational-durability.md](sr3-operational-durability.md)), the store
the feed sources open in Streams' folder and lend to Streams' other
connectors (`FEEDSRC-STORE@`, [feed-sources.md](feed-sources.md)). A post
reaches the destination only after the person sends it: Pad asks for
`resource.send`, Desk reviews the exact text with the person, and Streams
hands the confirmed version to `SPDEST-SEND`. The destination is a later
root ([later-root.md](../../../utils/later-root.md)), which Streams loads
the first time a person sends a post or reads a delivery
([streams.md](streams.md#posting)) and then calls through a record of
entries the module fills as it loads.

## The profile

The destination's profile is the post lexicon's: plain text of at most 300
characters and 3,000 bytes (`SPDEST-GRAPHEMES`, `SPDEST-BYTES`, from
`BSKY-TEXT-RECORD-GRAPHEME-MAX` and `BSKY-TEXT-RECORD-TEXT-MAX`, which
`atproto/bluesky-text-limits.f` holds for
[bluesky-text-record.md](../../../atproto/bluesky-text-record.md)). Its name,
`org.akashic.streams/bluesky.post` (`SPDEST-PROFILE$`), is what a Library
draft records as its destination, and its label is `Bluesky`. These names,
the profile's limits and the destination's identity
(`SPDEST-DESTINATION-ID`, the posting connector's id) are defined in
`bluesky-destination.f`, which the boot loads with Streams and which
Streams' realize word shares to answer a Practice's binding of the
destination. Characters are
counted as text is counted against a limit (`GR-TEXT-COUNT-WITH`,
[grapheme.md](../../../text/grapheme.md)), the same count Pad shows, and the
destination holds the text to the profile whatever offered it. The record a
post writes carries the text's links, mentions and tags as facets; images
and replies are not offered yet.

## Sending a version

`SPDEST-SEND ( text-a text-u resource revision digest now-ms owner -- status )`
takes a document's version by its resource id, domain revision and content
digest, with the version's text. It refuses text that is empty, past the
profile or not UTF-8 (`SPDEST-S-LIMIT`), text whose SHA3-256 is not the
digest (`SPDEST-S-VERSION`), a store only to read (`SPDEST-S-READ-ONLY`) and
an account that is signed out (`SPDEST-S-SIGNED-OUT`).

A version goes out once for an account. Its key is the SHA3-256 of the
account's endpoint, the resource, the revision and the digest, and the
destination first asks the outbox for the attempt admitted under that key
(`STREAMS-SPOOL-ADMITTED@`). An attempt that is queued, under way or
delivered is answered as it is. One that failed before any effect, or whose
outcome is not known, is queued again (`STREAMS-SPOOL-REQUEUE-SAFE`), with
the same payload, while the connector's retries last; once they are spent,
or when the attempt went stale or was cancelled, the version cannot be sent
again (`SPDEST-S-SPENT`) and the person posts a new version.

A version the outbox does not hold becomes a new post. Its envelope
(`AT-TEXT-POST-ENVELOPE!`, [atproto-text-post-connector.md](atproto-text-post-connector.md))
fixes when it was made, read from the caller's wall clock, its record key,
a TID minted then from a clock whose id is drawn at random as the owner
opens, and its text. Every attempt of the post therefore writes the same
record under the same key: a retry after a lost response either creates the
record or meets the one the first attempt created. The attempt's origin is
the resource id, and its correlation id is the version: the domain revision
in eight little-endian bytes, then the first 24 bytes of the content digest,
which the text's own SHA3-256 completes when the post is read back.
`SPDEST-KEY` names the post `SEND` took by its key, the version's for the
account, which `SPDEST-POST@ ( key owner -- d status )` reads before and
after the outbox admits it; Streams names a post's delivery by that key.
`SPDEST-ATTEMPT` names the attempt `SEND` answered, for a post the outbox
admitted at once.

## Posts with mentions

A version whose text has a mention (`BSKY-TEXT-RECORD-MENTION`) cannot be
admitted at once. Its record names each mentioned account's DID, which only a
lookup over the network gives, and the outbox admits a post's envelope once
and never rewrites it, while the person's send itself cannot wait on the
network. `SEND` therefore keeps such a version in memory, with its text, its
record key minted then and the endpoint of the account it was sent as, and
`SPDEST-POST@` answers it as looking up mentions (`SPDEST-D-LOOKING`).
Sending it again while it waits changes nothing.

While no post is under way, `TICK` looks the waiting posts' handles up, one
at a time and oldest post first, for the account signed in now: each through
`com.atproto.identity.resolveHandle`
([resolve-handle.md](../../../atproto/resolve-handle.md)) on an exchange the
account lends its session to, in a block of about 258 KB taken from the heap
for a post's lookups and given back after them. The lookups reach only the
account's own PDS. Each has the time a post's exchange has, 60 seconds, and
one with no answer by then is cancelled. Once every handle has resolved, the
post's envelope, with the DIDs in the order the mentions come, goes to the
outbox under the version's key and the record key minted at the send,
provided the account signed in is still the one it was sent as; otherwise
the post waits for that account, and its handles are looked up afresh. From
then on it goes out as any other post, and each attempt, a retry included,
sends the same DIDs with no lookup of its own.

A handle the PDS says names no account (`SPDEST-WHY-UNKNOWN`), or a lookup
with no answer in time (`SPDEST-WHY-NO-ANSWER`), fails the post before
anything reaches the outbox: `SPDEST-POST@` answers failed, `SPDEST-WHY`
says why, and `SPDEST-UNRESOLVED$` names `@` and the handle. Nothing of the
post has left the machine but its lookups. A post the destination could not
keep, for want of memory or because the outbox refused it, fails the same
way with `SPDEST-WHY-STORE` and no handle. Sending the version again looks
its handles up afresh.

Until the outbox admits it, such a post is not durable. Closing the
destination, as Streams does when it closes, cancels the lookup under way,
gives its session back and drops every post still waiting; a machine that
stops loses them too. Nothing of a dropped post has left the machine, and
once the destination opens again `SPDEST-POST@` holds no such post
(`SPDEST-S-NOT-FOUND`): the post reads as not sent, and the person sends it
again.

## Carrying posts out

`SPDEST-TICK ( now-ms owner -- changed? )` carries the outbox's oldest
queued post out through its dispatcher (`operational-dispatch.f`), one post
at a time, when no lookup holds it. For each post the owner takes one block from the heap, sized for
the post's length: an XRPC exchange, the createRecord owner over it with its
result, the post connector, the createRecord target, the codec's workspace,
a response arena of the most the receipt codec reads, and a request arena
and record body sized from the longest record the post's text can encode
(`BSKY-TEXT-RECORD-MAX`). The account lends its signed-in session to the
block's exchange (`ATAS-LEND`, [account.md](../../../atproto/account.md)),
whose bound profile names the PDS the createRecord target addresses
(`AT-XRPC-EXCHANGE-RESOURCE@`). While the account lends no session the post
stays queued, and the destination asks again after a short wait. Once the
attempt is terminal, its cell goes back to the pool, the session goes back
to the account, and the block is wiped and freed.

The dispatcher's receipt hook (`STREAMS-OPDISPATCH-RECEIPT!`) puts the
record's URI and CID into the outbox as the delivered attempt's receipt.
When an attempt is delivered, or whether it arrived cannot be known, the
owner's recorder hears of it, `RECORDER-XT ( owner context -- )`, and reads
the finished post through `SPDEST-F-ATTEMPT`, `-RESOURCE`, `-REVISION`,
`-DIGEST`, `-OUTCOME`, `-URI$` and `-CID$`, the version rebuilt from the
stored envelope and the receipt read back from the outbox. Streams' recorder
records the delivery on the document in Library. `SPDEST-RECORD` tells the
recorder again of a finished attempt, so a delivery whose recording was
interrupted reaches the document when the post is next followed or sent.
`SPDEST-DELIVERY@ ( attempt-id owner -- d status )` answers how an attempt
goes: queued, sending, delivered, uncertain or failed. `SPDEST-POST@` answers
the same by the post's key, and `SPDEST-FOUND` names the attempt it found.

## The account behind the records

The destination keeps three records in the store: the documents a person
sends, as the posting flow's input; the account's posting connector, egress
over the AT protocol with exact idempotency, a bounded receipt and the
envelope's largest length as its payload limit; and the flow between them.
The connector's endpoint is the SHA3-256 of a fixed name and the account's
DID, its seal the DID's own digest, and its description names the DID. A
change of account writes the connector's and the flow's next revisions, and
the outbox marks a post queued for the other account stale when it comes up,
so a post never leaves as an account it was not sent as. A reopened store's
records are adopted as they are when they declare what the destination
does.

## The record of entries Streams calls

Streams' boot holds none of this module, so Streams calls it through a
record of entries, `SPDE-SIZE` bytes that `streams/destination.f` lays out
and the module fills as it loads; the module then leaves the record in
`SPDEST-ENTRIES`, a cell of `bluesky-destination.f`, which holds 0 until
then. The record's first cell, `SPDE-OWNER-SIZE`, is the size of the
owner's descriptor, `SPDEST-SIZE`, which Streams takes from the heap for
each instance; each other cell holds the token of one word of the API
below, each taking the owner last: `SPDE-INIT`, `-OPEN`, `-OPEN?`, `-TICK`,
`-IDLE?`, `-CLOSE`, `-SEND`, `-KEY`, `-POST@`, `-FOUND`, `-WHY`,
`-UNRESOLVED$`, `-FINISHED@` and the finished post's `-F-ATTEMPT`,
`-F-RESOURCE`, `-F-REVISION`, `-F-DIGEST`, `-F-OUTCOME`, `-F-URI$` and
`-F-CID$`. Each cell declares the effect of the token it holds, so the
checker follows every call through it. `destination.f` also holds the
vocabulary the entries answer in: the statuses (`SPDEST-S-`), how a post
goes (`SPDEST-D-`) and why it failed before the outbox (`SPDEST-WHY-`). A
second destination fills a record of its own in the same layout and answers
in the same vocabulary.

## API

| Word | Stack | What it does |
|---|---|---|
| `SPDEST-INIT` | `( owner -- )` | Prepares a descriptor of `SPDEST-SIZE` bytes |
| `SPDEST-OPEN` | `( spool work read-only? account clock-xt clock-context recorder-xt recorder-context owner -- status )` | Opens on Streams' store, takes its working memory from the heap |
| `SPDEST-CLOSE` | `( now-ms owner -- status )` | Cancels the post under way and the lookup under way, drops the posts waiting for lookups, and gives everything back; `SPDEST-S-STATE` while a cancelled post or lookup still cleans up |
| `SPDEST-SEND` | `( text-a text-u resource revision digest now-ms owner -- status )` | Admits a version, keeps one with mentions for its lookups, or answers or sends again the one admitted |
| `SPDEST-TICK` | `( now-ms owner -- changed? )` | Carries the post under way on; else looks up the oldest waiting post's mentions; else starts the oldest queued post |
| `SPDEST-KEY` | `( owner -- rid )` | The key of the post `SEND` took last |
| `SPDEST-POST@` | `( key owner -- d status )` | How the post under a key goes, from its lookups to its outcome |
| `SPDEST-FOUND`, `SPDEST-WHY`, `SPDEST-UNRESOLVED$` | | What `POST@` read last: the attempt it found; why the post failed before the outbox, or -1; `@` and the handle that did not resolve |
| `SPDEST-DELIVERY@` | `( attempt-id owner -- d status )` | How an attempt goes |
| `SPDEST-RECORD` | `( attempt-id owner -- status )` | Tells the recorder again of a finished post |
| `SPDEST-ATTEMPT`, `SPDEST-IDLE?`, `SPDEST-STORE-STATUS@` | | The attempt `SEND` answered; whether no post is under way; the outbox's last refusal |

## Tests and cost

`local_testing/test_streams_posting.py` loads the destination as Streams
does, from a system volume the image tool writes, the first time a post is
sent or a delivery read, and checks that a second send loads nothing, that
the review's preview loads it the tick after its notice is painted, that a
load that fails refuses the send with a notice and the next send loads it,
and that a system without the destination shows no review.
`local_testing/test_streams_post_destination.py` runs the admission rules
natively over a RAM volume with an account that lends no session, among them
a post with a mention waiting for its lookups and dropped when the
destination closes.
`local_testing/test_at_bidirectional_vertical.py` posts through the outbox
over the authenticated transport double: a post delivered with its receipt,
a post whose response is lost and whose retry sends the same request bytes
and is delivered, a post refused before anything is sent, and a delivered
version sent again, which sends nothing. Its mention stages look a handle up,
compare the lookup's request byte for byte, admit the post with the DID, lose
its first attempt's response and deliver its retry with the same bytes and
no second lookup; a handle the PDS says names no account and a lookup the
peer never answers fail their posts naming the handle; and closing while a
lookup is under way drops its post, which the destination, opened again,
does not hold. In that vertical, admitting two
posts takes 115.6 million guest steps, starting a post 67.1 million and
carrying it to its recorded receipt 131.6 million.
