<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Handle lookup on the account's PDS

`akashic/atproto/resolve-handle.f` asks the PDS that one bound, authenticated
XRPC exchange addresses for `com.atproto.identity.resolveHandle`, and keeps
the DID it answers. Streams' Bluesky destination uses it to give each
mention in a post the DID its handle names
([post-destination.md](../tui/applets/streams/post-destination.md)).

The lookup goes to the signed-in person's own server, which receives the post
anyway. It reaches no mentioned person's domain: the machine makes no DNS or
HTTPS request to the place a handle names, and the PDS answers from its own
resolution.

## The request and its answers

`PREPARE` takes a handle, checks it against the handle syntax
(`AT-HANDLE-VALIDATE`, [handle.md](handle.md)) and builds the request's
target from the origin of the PDS the exchange's bound profile names
(`AT-XRPC-EXCHANGE-RESOURCE@`):

```text
GET <origin>/xrpc/com.atproto.identity.resolveHandle?handle=<handle>
```

The handle goes in lower case (`AT-HANDLE-NORMALIZE`), which handle syntax
allows in every position, so it needs no percent-encoding. The exchange adds
the session's access token and DPoP proof as for any authenticated query
([xrpc.md](xrpc.md)); the lookup sends no proxy header, since the PDS itself
answers.

What the lookup found, `AT-RESOLVE-HANDLE-RESULT@`, is one of three outcomes:

| Outcome | When |
|---|---|
| `AT-RESOLVE-HANDLE-RESOLVED` | The PDS answered 200 with a JSON object whose `did` member is a string that is a DID (`DID-VALIDATE`, [did.md](did.md)); the DID is kept in the owner |
| `AT-RESOLVE-HANDLE-UNKNOWN` | The PDS answered 400: the handle names no account |
| `AT-RESOLVE-HANDLE-FAILED` | The exchange failed, the PDS answered anything else, its answer was no such object, or the lookup was cancelled |

An answer longer than `AT-RESOLVE-HANDLE-ANSWER-MAX` bytes is not one: the
longest DID, escaped at most six bytes a byte, with room for the object around
it, 12,544 bytes. A caller sizes the exchange's body arena to that bound.

## Caller-owned storage

The caller owns the exchange, bound to the account's session, its request
arena of at least `AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN` bytes, its body
arena of `AT-RESOLVE-HANDLE-ANSWER-MAX` bytes, the XIO operation, and the
owner itself, `AT-RESOLVE-HANDLE-SIZE` eight-byte-aligned bytes. The owner
holds the request's target, its URI, at most `HTARGET-URI-CAPACITY` bytes, and
the DID it read, at most `DID-LENGTH-MAX` bytes. It keeps no clock: the caller
passes the time the request's proof is stamped with.

The exchange stays bound between lookups. `XIO-WIPE` wipes the exchange's
request and answer, the target, the URI and the DID, and leaves the owner
ready for the next `PREPARE`, so one owner looks up a post's mentions one
after another.

## API

| Word | Stack | What it does |
|---|---|---|
| `AT-RESOLVE-HANDLE-INIT` | `( exchange owner -- status )` | Prepares an owner over a valid exchange |
| `AT-RESOLVE-HANDLE-PREPARE` | `( iat handle-a handle-u owner -- status )` | Prepares the lookup of a handle, its proof stamped IAT, in seconds |
| `AT-RESOLVE-HANDLE-XIO-START` | `( operation owner -- step-status )` | Starts the prepared lookup |
| `AT-RESOLVE-HANDLE-XIO-POLL` | `( operation owner -- step-status )` | Carries it on; a 400 ends the step as succeeded, with the outcome unknown |
| `AT-RESOLVE-HANDLE-XIO-CANCEL` | `( operation owner -- )` | Cancels it; the outcome is failed |
| `AT-RESOLVE-HANDLE-XIO-WIPE` | `( operation owner -- )` | Wipes the lookup and readies the owner for the next |
| `AT-RESOLVE-HANDLE-RESULT@` | `( owner -- did-a did-u outcome )` | What the lookup found, its DID while resolved |

`PREPARE` answers `AT-RESOLVE-HANDLE-S-OK`, `-S-INVALID` for an owner that is
not one, `-S-STATE` for one with a lookup in hand, `-S-HANDLE` for text that
is no handle, `-S-TARGET` when the exchange names no PDS or the URI would not
fit, and `-S-XRPC` when the exchange refuses the request. A step that fails
records its reason in the operation's error field: `-XERR-STATE`,
`-XERR-XRPC` or `-XERR-ANSWER`.

## Tests

`local_testing/test_at_bidirectional_vertical.py` looks handles up over the
authenticated transport double: a handle the PDS resolves, whose exact request
the vertical compares byte for byte; a handle the PDS says names no account;
and a lookup the peer never answers, which the destination cancels once its
time is up.
