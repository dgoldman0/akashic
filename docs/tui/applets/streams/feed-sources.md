<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams feed sources

`feed-sources.f` keeps a user's feed sources in the SR3 store in a folder of
the caller's ([`sr3-operational-durability.md`](sr3-operational-durability.md)).
Each source is an input connector of the syndication protocol whose record
carries its label and URL as its description, and whose subscription
checkpoint remembers what the feed last listed. The owner lists the sources
when it opens, changes them on the user's behalf, runs their refreshes one at
a time through the caller's external I/O service, each through its own feed
connector ([`feed-connector.md`](feed-connector.md)), and gathers the items
of their last refreshes into one list of events, newest first. Streams holds
one owner in each instance's state.

## Opening and closing

```forth
FEEDSRC-SIZE  ( -- bytes )

FEEDSRC-INIT   ( owner -- )
FEEDSRC-OPEN   ( folder-a folder-u vfs read-only? owner -- status )
FEEDSRC-CLOSE  ( owner -- status )
FEEDSRC-STORE@ ( owner -- spool work read-only? status )
```

`FEEDSRC-OPEN` composes the store's four files under FOLDER on VFS
(`streams-ops-p`, `streams-ops-s`, `streams-ops-ra` and `streams-ops-rb`),
makes the store when it is absent, opens it, and lists the sources: every
ingress connector of the syndication protocol, in identity order. Opening
needs no fetch: each source's card comes from its record and from the head
of its subscription, which holds the time and outcome of its last refresh,
how many items it listed and the newest one's title. A folder bound only for
reading opens an existing store for reading and refuses every change; an
absent store there stays absent and the owner is blocked. The audit span the
store's cold open needs grows with the store: when the open refuses for the
audit's room, the owner asks the store how much it needs, takes that span and
opens again.

The store is Streams' one operational store. `FEEDSRC-STORE@` lends its
open spool and work, and whether the folder is only to read, to Streams'
other connectors, such as the Bluesky destination's outbox
([post-destination.md](post-destination.md)), which keep their own records
in it; the listing of sources takes only the syndication connectors. A
borrower lets go of the store before the owner closes.

`FEEDSRC-CLOSE` gives back everything the owner holds: the store's working
memory, the source table, the events and each source's connector. A fetch
under way is cancelled first, and `FEEDSRC-CLOSE` answers `FEEDSRC-S-BUSY`
until the cancelled fetch's cleanup has run, so its caller asks again.

## Sources

```forth
FEEDSRC-COUNT@  ( owner -- count )
FEEDSRC-SOURCE  ( index owner -- source|0 )
FEEDSRC-FIND    ( rid owner -- index|-1 )

FSRC-ID  FSRC-REVISION  FSRC-ENABLED?  FSRC-REFRESH-ON-OPEN?  FSRC-PENDING?
FSRC-LABEL$  FSRC-URL$  FSRC-TITLE$
FSRC.HEAD-PRESENT  FSRC.ORDER  FSRC.COMMITTED-MS  FSRC.ITEM-COUNT
FSRC.LAST-OUTCOME  FSRC.LAST-DETAIL  FSRC.FEED
```

A source's label and URL come from its record's description; its title is
the newest item its subscription holds. `FSRC.ORDER` counts its content
refreshes, and `FSRC.LAST-OUTCOME` with `FSRC.LAST-DETAIL` says how this
session's last refresh of it ended, as a feed connector outcome, or
`FEEDSRC-O-START` when the fetch could not start. `FSRC.FEED` is the source's
feed connector, which holds the items of its last content refresh, or 0
before its first refresh in this session.

```forth
FEEDSRC-ADD     ( label-a label-u url-a url-u on-open? now-ms owner -- index status )
FEEDSRC-ADD-AS  ( label-a label-u url-a url-u on-open? now-ms id owner -- index status )
FEEDSRC-EDIT    ( label-a label-u url-a url-u on-open? now-ms index owner -- status )
FEEDSRC-ENABLE! ( enabled? now-ms index owner -- status )
FEEDSRC-REMOVE  ( index owner -- status )
```

A new source gets a random connector id, or the id its caller chose with
`FEEDSRC-ADD-AS`, which must be present and belong to no other source; the
connector's endpoint id is the same id, and its endpoint seal is the SHA3-256
of the URL. The URL must be one the HTTP resource takes. Every change is the
source's next revision: a new label, URL or refresh-on-open setting with
`FEEDSRC-EDIT`, and enabling or disabling it with `FEEDSRC-ENABLE!`. A
disabled source keeps its record and subscription, refreshes no more, and
loses a refresh it had queued. `FEEDSRC-REMOVE` removes the source's
connector, its subscription and its items. A new source takes the next place
in the source table, after the sources already listed; the next opening lists
every source in identity order again. The source fetching refuses every
change with `FEEDSRC-S-STATE`, so a fetch never commits under a revision it
did not start with.

## Refreshing

```forth
FEEDSRC-BINDING!        ( context bind-xt release-xt owner -- status )
FEEDSRC-SERVICE!        ( service owner-id owner-generation owner -- status )
FEEDSRC-REFRESH         ( index owner -- status )
FEEDSRC-REFRESH-ON-OPEN ( owner -- count )
FEEDSRC-TICK            ( now-ms owner -- changed? )
FEEDSRC-IDLE?           ( owner -- flag )
FEEDSRC-CANCEL          ( owner -- idle? )
FEEDSRC-ACTIVE@         ( owner -- index|-1 )
```

The caller lends the owner a port binding, as the HTTP resource contract
states it, and its external I/O service with the owner identity that service
checks. Without both, a refresh is refused with `FEEDSRC-S-OFFLINE`.
`FEEDSRC-REFRESH` queues a refresh of an enabled source, and
`FEEDSRC-REFRESH-ON-OPEN` queues every enabled source set to refresh when the
owner opens.

`FEEDSRC-TICK`, called from the caller's loop, advances the refreshes. When
the service is free and a source is queued, it prepares that source's feed
connector (made on its first refresh, or made again when the source has a new
revision), configures one external I/O operation over it with the source's
operation timeout, and submits it. When the operation has ended, it commits
the result through the connector before the service's owner gives the result
up, takes or resets the operation, reads the source's subscription head again
and gathers the events again. A refresh that fails, times out or is cancelled
records its outcome and leaves the subscription as it was. One refresh runs
at a time, and a refresh the user queued while another runs waits its turn.

`FEEDSRC-CANCEL` forgets the queue and cancels the fetch under way; it answers
true once no fetch holds the service.

## Events

```forth
FEEDSRC-EVENT-COUNT@  ( owner -- count )
FEEDSRC-EVENT         ( k owner -- source-index|-1 item|0 )
```

The events are the items of every source's last content refresh, in the
order their subscriptions first listed them, newest first; items first listed
at one time keep their sources' order and their feeds' order. An item that
repeats an earlier item's identity in the same feed is not an event. Each
item carries its mark against what its source listed before: New, Changed or
Seen.

## Memory

The owner's descriptor is the caller's. The store's working memory, the
source table, the events and each source's connector come from the heap as
they are needed and go back at `FEEDSRC-CLOSE`; the source table grows as
sources are added. Calls are serialized on the owning applet's thread.

## Qualification

[`test_streams_feed_sources.py`](../../../../local_testing/test_streams_feed_sources.py)
runs the owner on one guest core over the feed connector contract's scripted
port, RAM volume and recorded feeds: a first open that provisions the store,
sources added and one refused, two refreshes in turn with their events, a
change, a disabled source and a removal, a reopen whose cards need no fetch
and whose refresh on opening finds nothing new, and a folder bound only for
reading. It passes 112 checks in 606,854,500 guest steps and 48.94 seconds,
within its 5,000,000,000-step ceiling.
