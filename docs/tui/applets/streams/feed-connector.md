<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams feed connector

`feed-connector.f` is the Streams input connector for RSS 2.0, Atom 1.0 and
JSON Feed sources. One caller-owned instance fetches one configured feed over
HTTPS through the general HTTP resource exchange
([`net/http-resource.f`](../../../net/http-resource.md)), decodes it with the
syndication codecs, and remembers what it listed in its connector's
subscription checkpoint in the SR3 store
([`sr3-operational-durability.md`](sr3-operational-durability.md)). The
connector owns no transport and no store: its caller lends the port binding,
the spool and the spool work.

## Construction

```forth
FEED-CONNECTOR-SIZE  ( -- bytes )

FEEDC-INIT     ( id endpoint revision connector -- status )
FEEDC-TARGET!  ( url-a url-u byte-limit connector -- status )
FEEDC-BINDING! ( context bind-xt release-xt connector -- status )
FEEDC-RELEASE  ( connector -- status )
```

`FEEDC-INIT` makes the instance an input connector of the syndication
protocol with the given identity, endpoint and configuration revision; the
revision must match the ingress connector record the SR3 store holds.
`FEEDC-TARGET!` takes the feed's HTTPS URL and the user's limit on a
response, 0 for none. `FEEDC-BINDING!` takes the callbacks that lease a port
for each hop, as the HTTP resource contract states them, and seals the
request. The request accepts the three syndication media types, generic JSON
and generic XML; a response of another type, or with a charset other than
UTF-8, is refused before its body is read. A redirect to another HTTPS
origin is followed, since a moved feed is still the feed the user chose; the
resource has already refused anything but HTTPS, a loop, or more redirects
than it follows.

`FEEDC-RELEASE` gives back everything the instance holds once its last fetch
has ended and its owner has taken the result.

## A refresh

```forth
FEEDC-PREPARE  ( now-ms spool work connector -- status )
FEEDC-XIO-START  FEEDC-XIO-POLL  FEEDC-XIO-CANCEL  FEEDC-XIO-WIPE
FEEDC-COMMIT   ( connector -- status )
FEEDC-OUTCOME@ ( connector -- outcome detail )
```

`FEEDC-PREPARE` reads the subscription's head: the latest items, against
which the refresh's marks are made, and the validators and effective URI of
the last content. While the instance still holds that content's items, the
request offers the validators with `If-None-Match` and `If-Modified-Since`,
bound to the exact URI they came from. An instance that holds no items, as
after a cold start, asks for the whole feed, because a 304 would leave it
nothing to show; its marks still come out against the stored latest items,
so a reopened subscription sees nothing new that it saw before.

The fetch runs as an external I/O operation over the resource, through the
four `FEEDC-XIO-` words. `FEEDC-COMMIT` is called once the operation has its
result and before its owner takes it, and turns the result into the
subscription's next publication:

- a feed is decoded by its media type; a generic XML type is read as Atom
  and else as RSS, since publishers serve both under it;
- each item gets an identity and a fingerprint, is marked New, Changed or
  Seen, and the latest items, the items the feed no longer lists and the
  departed items it lists again are committed with the head as one
  publication;
- a 304 keeps the items and records the refresh's time and the validators
  the answer carried.

A refresh that fails at any step leaves the subscription and the items as
they were. `FEEDC-OUTCOME@` then names the step: `FEEDC-O-HTTP` with the
resource's outcome for a failed fetch, `FEEDC-O-MEDIA`, `FEEDC-O-DECODE`
with the codec's status, `FEEDC-O-CAPACITY` with the bytes the store needed
when the volume lacked room, `FEEDC-O-STORE` with the spool's status, or
`FEEDC-O-MEMORY`. A successful refresh ends `FEEDC-O-CONTENT` or
`FEEDC-O-NOT-MODIFIED`.

## Items

```forth
FEEDC-ITEM-COUNT@  ( connector -- count )
FEEDC-ITEM         ( index connector -- item | 0 )
FEEDC-ITEM.MARK  FEEDC-ITEM.IDENTITY  FEEDC-ITEM.FINGERPRINT
FEEDC-ITEM.FIRST-MS  FEEDC-ITEM.ORDER
FEEDC-ITEM.TITLE$  FEEDC-ITEM.LINK$  FEEDC-ITEM.TIME$  FEEDC-ITEM.BODY$
FEEDC-ITEM-EVENT   ( index event connector -- status )
```

The items of the last content refresh stay in feed order until the next
content refresh or `FEEDC-RELEASE`. An item's identity is the SHA3-256 of its
Atom id, RSS guid or JSON Feed id, else of its link, else its fingerprint.
Its fingerprint is the SHA3-256 of its title, summary, content, link,
published and modified texts, each preceded by its length, so that no two
different items share one. An item is New when neither the latest items nor
the departed rows know its identity, Changed when they know it with another
fingerprint, and Seen otherwise; its first-listed time comes from whichever
knew it, or is the refresh's. A later item that repeats an earlier identity
is marked a duplicate and is not listed. An item's body is its content, else
its summary, as the feed carries it: text that the feed's format lets hold
HTML markup.

`FEEDC-ITEM-EVENT` builds an item's ingress event in the caller's envelope.
Its identity is the SHA3-256 of the connector, the item's identity and its
fingerprint, so a refresh that lists the item unchanged builds the same
event, and the event's idempotency and correlation identities are the same.
Its sequence is the item's place in the feed, its time the refresh's, its
media `STREAMS-MEDIA-FEED-ITEM`, and it borrows the item's body; the flow
that admits it seals it.

## Memory

The response body grows to what the feed holds within the connector's byte
limit, or half the heap's free bytes when the user set none, and the decode
takes another such share in a chunk arena that holds the decoded model, the
item table and the items' strings. A content refresh adopts that arena for
its items and frees the previous one. The tables a refresh builds, its sort
arrays, latest items, departures, returns and resume cursor, take one
allocation sized to the feed and the previous latest items, given back at
the end of the commit.

## Qualification

[`test_streams_feed_connector.py`](../../../../local_testing/test_streams_feed_connector.py)
refreshes feeds over a scripted port into an SR3 store on one guest core:
the recorded RSS, Atom and JSON Feed documents across new, changed,
unchanged, departing and returning items; a 304 to the conditional request;
a damaged feed and a media type no format names; a generated 1,000-item feed
whose window then moves by a hundred items, which takes several
transactions of departures; a refresh refused for room with its bytes named
and departed rows retired after it; the items' events; and a cold reopen
whose unconditional refresh finds nothing new. It passes 270 checks in
3,744,580,085 guest steps and 192.83 seconds, within its 5,000,000,000-step
ceiling.

Streams' feed sources ([`feed-sources.md`](feed-sources.md)) refresh
through the connector: each source makes its connector at its first refresh,
and the owner runs the sources' fetches one at a time on the external I/O
service of the applet's host.
