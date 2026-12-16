<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Public author-feed exchange

`akashic/atproto/public-author-feed.f` is a per-instance provider for one
credential-free Bluesky public author-feed request. It owns request
construction, a KDOS TLS adapter, the cooperative buffered HTTP/XIO exchange,
and the transient response allocation. It deliberately stops at wire admission:
it does not decode JSON, mutate a feed model, commit Streams state, own an XIO
service, or act as a general AT Protocol session.

Ordinary `streams.f` depends only on the app-local `public-provider.f` seam.
`bluesky-public.f` explicitly adapts this concrete provider into Streams. The
provider supplies no TLS trust; the machine's does, as the next section
describes.

The request, for the page the caller asks for at `PAF-CONFIGURE`, is:

```text
GET /xrpc/app.bsky.feed.getAuthorFeed?actor=<percent-encoded actor>&limit=<page>&filter=posts_no_replies&includePins=false HTTP/1.1
Host: public.api.bsky.app
Accept: application/json
Accept-Encoding: gzip
User-Agent: Akashic-Streams/0.3
Connection: close
```

There is no `Authorization` header or credential input. The configured actor
must be a valid DNS handle or a nonempty, syntactically bounded `did:plc` or
`did:web` identifier. Query encoding is provider-owned and accepts only ASCII
actor syntax before applying RFC 3986 unreserved-byte rules. Actor storage is
2048 bytes, the longest DID. Each request's path and wire buffers are
allocated at the size that request needs, the path at three bytes for each
actor byte, which percent-encoding may take, and freed when the operation is
wiped. The response body grows to what it holds, within the budget the caller
gives at `PAF-CONFIGURE`.

## Trust

`public.api.bsky.app` verifies against the machine's
[global root set](../net/web-roots.md), the NSS roots Desk registers with the
machine trust registry from its origin before it freezes the registry. A boot
composition without Desk registers the set itself, as the `streams-live-public`
profile does. Provider construction registers no anchor and does not change
KDOS trust. A scoped anchor binds its host exclusively, so a composition that
pinned this host would take the place of the root set for it.

## Lifecycle and XIO boundary

Allocate `PUBLIC-AUTHOR-FEED-SIZE` bytes, call `PAF-INIT`, then call
`PAF-CONFIGURE ( actor-a actor-u limit budget provider -- status )` with the
actor, the page size, from `PAF-LIMIT-MIN` to `PAF-LIMIT-MAX`, getAuthorFeed's
1 to 100, and the most bytes the response body may take, as sent and as
inflated. A budget of 0 leaves the parser's default body limit, 64 MiB as
sent, and memory to bound the body, and a budget below zero is refused with
`PAF-CODE-BUDGET`. Streams asks for
`STREAMS-PAGE-ITEMS` and gives half the heap's free bytes at each configure.
Configure an external operation with these callbacks and the provider as its
context:

```forth
['] PAF-XIO-START
['] PAF-XIO-POLL
['] PAF-XIO-CANCEL
['] PAF-XIO-WIPE
```

`PAF-XIO-START` first requires nonzero `NIO.OPEN-START-XT`,
`NIO.OPEN-POLL-XT`, and `NIO.CANCEL-XT` callbacks on the embedded port. It
never falls back to the legacy blocking open callback. The shipped KDOS adapter
supplies those callbacks. Because the request declares `Connection: close`, a
successful buffered exchange does not publish completion until its
`NIO-CLOSE-START`/`NIO-CLOSE-POLL` sequence reports successful lower
detachment, either through graceful close or the connector's bounded abort
fallback. A successful operation then retains the admitted bytes at
`PAF-BODY@` until the owner calls `XIO-RESET`; decoding and committing those
bytes belong to the caller. In-flight cancellation and abnormal transport or
parser failure use XIO's exact-once cancel/wipe lifecycle and `NIO-CANCEL`.
Wipe resets the parser, zeros the receive scratch, wipes and frees the path
and wire buffers, and has the exchange wipe and free the body buffer it grew.

The provider admits only HTTP 200 with exactly one `Content-Type` whose media
type is `application/json` (case-insensitive, with optional safe parameters).
`Content-Encoding` may be absent, exactly `identity`, or `gzip`, and duplicate
encoding headers are rejected. A gzip body is inflated into the transient body
as it arrives, the buffer growing as it fills (see
[http-buffered](../net/http-buffered.md)); the body as sent and as inflated
each count against the budget, so a body past it fails with
`PAF-CODE-BODY-OVERFLOW`, and a gzip body that is damaged, cut short or
followed by more bytes fails with `PAF-CODE-CONTENT-ENCODING-DAMAGED`. HTTP,
media, encoding, capacity, and transport failures
remain distinguishable through `PAF.ERROR-KIND`, `PAF.ERROR-CODE`, and
`XIOO.ERROR`. Cleanup failure is retained separately in
`PAF.CLEANUP-ERROR`; a poisoned provider remains failed and refuses
reconfiguration instead of claiming release.

`PAF-DECONFIGURE` returns a status while moving an unpoisoned `IDLE`,
`CONFIGURED`, or `RELEASED` provider with no live body to the defined idle
state. It clears the actor, page and budget, frees the path and wire
buffers, and clears flags and ordinary error metadata while preserving the
initialized transport descriptor; active,
retained-body, failed, cancelled, and cleanup-poisoned providers refuse this
transition.

## Transport and qualification

The public provider and Codex sources both reach the same cooperative
`kdos-tls.f` connector; the provider does not carry an app-specific DNS/TCP/TLS
bypass. The `public-author-feed` profile passes with deterministic NIO callbacks
covering request bytes, partial send/receive, HTTP admission, cooperative open,
normal-close selection, XIO lifecycle, cancellation, and cleanup.
`http-buffered` covers delayed asynchronous close, `tls-port` independently
passes the native connector's phase, cancellation, and
graceful-close/abort-fallback contracts, and `test_tls_trust_contracts.py` and
`test_web_roots.py` check the trust registry and the root set.

These are deterministic offline gates. They do not establish that the complete
public request succeeds through a real TAP interface, that Desk remains
responsive throughout a live exchange, or that every certificate/signature
cryptographic leaf has a measured per-poll CPU bound. Connector and TLS-context
cleanup also does not yet prove sanitization of KDOS's machine-global TLS and
cryptographic scratch.

Run the focused contract with:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile public-author-feed --max-steps 3000000000 --timeout 180
```
