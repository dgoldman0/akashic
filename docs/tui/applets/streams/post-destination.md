# Streams' Bluesky destination

`akashic/tui/applets/streams/post-destination.f` posts exact versions of
documents to the signed-in Bluesky account through Streams' outbox. The
outbox is the SR3 spool of Streams' operational store
([sr3-operational-durability.md](sr3-operational-durability.md)), the store
the feed sources open in Streams' folder and lend to Streams' other
connectors (`FEEDSRC-STORE@`, [feed-sources.md](feed-sources.md)). A post
reaches the destination only after the person sends it: Pad asks for
`resource.send`, Desk reviews the exact text with the person, and Streams
hands the confirmed version to `SPDEST-SEND`.

## The profile

The destination's profile is the post lexicon's: plain text of at most 300
characters and 3,000 bytes (`SPDEST-GRAPHEMES`, `SPDEST-BYTES`, from
`BSKY-TEXT-RECORD-GRAPHEME-MAX` and `BSKY-TEXT-RECORD-TEXT-MAX` in
[bluesky-text-record.md](../../../atproto/bluesky-text-record.md)). Its name,
`org.akashic.streams/bluesky.post` (`SPDEST-PROFILE$`), is what a Library
draft records as its destination, and its label is `Bluesky`. These names
and the destination's identity (`SPDEST-DESTINATION-ID`, the posting
connector's id) are defined in `bluesky-destination.f`, which Streams' realize
word shares to answer a Practice's binding of the destination. Characters are
counted as text is counted against a limit (`GR-TEXT-COUNT-WITH`,
[grapheme.md](../../../text/grapheme.md)), the same count Pad shows, and the
destination holds the text to the profile whatever offered it. The record a
post writes carries the text's links and tags as facets; mentions, images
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
`SPDEST-ATTEMPT` names the attempt `SEND` answered.

## Carrying posts out

`SPDEST-TICK ( now-ms owner -- changed? )` carries the outbox's oldest
queued post out through its dispatcher (`operational-dispatch.f`), one post
at a time. For each post the owner takes one block from the heap, sized for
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
`SPDEST-DELIVERY@ ( attempt-id owner -- d status )` answers how a post goes:
queued, sending, delivered, uncertain or failed.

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

## API

| Word | Stack | What it does |
|---|---|---|
| `SPDEST-INIT` | `( owner -- )` | Prepares a descriptor of `SPDEST-SIZE` bytes |
| `SPDEST-OPEN` | `( spool work read-only? account clock-xt clock-context recorder-xt recorder-context owner -- status )` | Opens on Streams' store, takes its working memory from the heap |
| `SPDEST-CLOSE` | `( now-ms owner -- status )` | Cancels the post under way and gives everything back; `SPDEST-S-STATE` while the cancelled post still cleans up |
| `SPDEST-SEND` | `( text-a text-u resource revision digest now-ms owner -- status )` | Admits a version, or answers or sends again the one admitted |
| `SPDEST-TICK` | `( now-ms owner -- changed? )` | Carries the post under way on, or starts the oldest queued one |
| `SPDEST-DELIVERY@` | `( attempt-id owner -- d status )` | How a post goes |
| `SPDEST-RECORD` | `( attempt-id owner -- status )` | Tells the recorder again of a finished post |
| `SPDEST-ATTEMPT`, `SPDEST-IDLE?`, `SPDEST-STORE-STATUS@` | | The attempt `SEND` answered; whether no post is under way; the outbox's last refusal |

## Tests and cost

`local_testing/test_streams_post_destination.py` runs the admission rules
natively over a RAM volume with an account that lends no session.
`local_testing/test_at_bidirectional_vertical.py` posts through the outbox
over the authenticated transport double: a post delivered with its receipt,
a post whose response is lost and whose retry sends the same request bytes
and is delivered, a post refused before anything is sent, and a delivered
version sent again, which sends nothing. In that vertical, admitting two
posts takes 115.6 million guest steps, starting a post 67.1 million and
carrying it to its recorded receipt 131.6 million.
