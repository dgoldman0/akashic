<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Bounded HTTPS resource acquisition

`akashic/net/http-resource.f` is the transport-neutral boundary for fetching
one configured HTTPS resource. It owns the canonical target chain, exact GET
request, cooperative buffered exchange, sealed final-status/media/redirect
policy, header admission, opaque validators, and terminal acquisition outcome.
It does not depend on KDOS, AT Protocol, Desk, Streams, trust anchors,
credentials, or a payload decoder.

The response body goes one of two ways, chosen at `HRES-CONFIGURE`. Given a
buffer, the resource borrows that positive buffer of at most `HRES-BODY-MAX`
bytes while configured. Given none, it grows a buffer of its own to what the
body holds, twice the size or the need at each step, within a budget the
caller sets; the budget may be any positive number of bytes, so a whole
feed fits when memory allows. Either way the body is wiped on cancellation,
release, and every outcome which is not admitted by the sealed final-status
policy, and a grown buffer is also freed then and at the next start or
deconfiguration.

The copied target admits a DNS hostname through the complete generic
`HTARGET-HOST-CAPACITY` bound. Request staging therefore reserves
`HRES-HOST-VALUE-MAX` (259) bytes for a 253-byte host followed by `:` and the
largest five-digit TCP port. `HRES-HOST-VALUE-STORAGE` is the aligned
264-byte internal span. This storage is part of `HTTP-RESOURCE-SIZE`; callers
must always allocate and clear resources through that public size rather than
embedding internal offsets.

## Frozen specification

A specification is built and sealed before it is copied into a resource:

```forth
CREATE spec HRES-SPEC-SIZE ALLOT

spec HRES-SPEC-INIT
S" https://feeds.example.test/feed.xml" spec HRES-SPEC-TARGET! THROW
S" application/rss+xml, application/atom+xml" spec HRES-SPEC-ACCEPT! THROW
3 spec HRES-SPEC-REDIRECT-MAX! THROW
bind-context ['] bind-target ['] release-port
    spec HRES-SPEC-BINDING! THROW
media-context ['] admit-media spec HRES-SPEC-MEDIA! THROW
spec HRES-SPEC-SEAL THROW
```

`HRES-SPEC-INIT` defaults to the deliberately strict profile used above:
exactly status `200`, required media admission, and same-origin redirects.
Before sealing, a generic caller may instead configure an inclusive success
range within `200..299`:

```forth
200 299 spec HRES-SPEC-SUCCESS-RANGE! THROW
```

`HRES-MEDIA-REQUIRED spec HRES-SPEC-MEDIA-MODE!` requires the configured
media callback and preserves the strict default. `HRES-MEDIA-IGNORED` makes
Content-Type non-authoritative: the field is neither counted nor parsed, no
media callback is required or invoked, and `HRES-MEDIA@` reports no model.
Malformed or duplicate Content-Type fields therefore cannot affect a result
whose consumer parses the body under some stronger protocol authority.

`bind-target` has stack effect
`( target bind-context -- port provider-status )`. It receives the exact
admitted `HTARGET` for every physical hop and may only configure and lease a
cooperative NIO port; it must not perform network I/O. Zero provider status
with a nonzero port means success and transfers one lease. The returned port
must be cooperative, closed, detached, and free of prior cancellation or close
errors. A zero port with zero status is an invariant fault and must not hide an
acquired lease. A nonzero provider status must return port zero and transfer
no lease. A returned port
which violates either contract is treated as a provisional bad lease and the
provider violation faults the resource. A structurally safe detached lease is
released; a cooperative non-detached lease is first cancelled and released
only after the cancelled state is proved. If the handle overlaps protected
resource memory, is noncooperative and non-detached, or otherwise cannot be
proved detached, cleanup is poisoned and the lease remains retained rather
than risking release of an active connection. A thrown bind callback likewise
must not have acquired or transferred a lease: no port handle has crossed the
callback boundary, so the resource has nothing it can safely release.

`release-port` has stack effect
`( port bind-context -- provider-status )`. It is provider bookkeeping only.
The resource calls it exactly once and only after `HBUF.PORT` is zero and the
lower open, close, or cancellation path has proved detachment. It is not called
when that proof is unavailable. A callback failure or uncertain retained port
poisons cleanup rather than being reported as an ordinary HTTP outcome.

In required mode, `admit-media` has stack effect
`( media-model media-context -- media-status )`. It receives the resource-owned,
syntax-valid `MTYPE` for a final success status. Zero admits it; a nonzero
status is a retained media rejection, and a throw is a callback fault. The
callback is a pure policy check and must not mutate the media model or perform
I/O.

Cross-origin redirects require an explicit authority callback installed with:

```forth
authority-context ['] admit-redirect-authority
    spec HRES-SPEC-REDIRECT-AUTHORITY! THROW
```

The callback has stack effect
`( current-target candidate-target authority-context -- policy-status )`.
It receives borrowed, callback-lifetime scratch copies of two canonical, valid
HTTPS `HTARGET` records after syntax resolution and loop checking but before
the candidate enters the public chain. Mutating those copies cannot alter the
live target chain, and both copies are scrubbed immediately after return.
Zero admits the new authority. A nonzero result becomes an exact retained
`HRES-O-AUTHORITY-REQUIRED` diagnostic; a throw or stack-shape violation faults
the resource. Every rejected candidate slot is cleared before the outcome is
published. With no callback, every cross-origin candidate is rejected.
This callback must be pure and non-reentrant. It can constrain canonical host
and port, but it cannot replace the binding provider's per-hop DNS result,
public-address, and TLS-name admission.

The module is single-threaded and non-reentrant. Its implementation shares
module-level scratch across resources, so bind, release, media, and redirect
authority callbacks must not call any `HRES-*` operation, even for a different
resource. Owners may drive multiple resources cooperatively, but each public
call must return before another resource is entered.

This lease boundary lets a KDOS composition configure its TLS adapter from
the supplied canonical host and port without making the generic resource know
about KDOS. It also forces a fresh bind, DNS resolution, address admission,
and physical connection for each accepted redirect hop.

## Resource lifecycle

```forth
CREATE resource HTTP-RESOURCE-SIZE ALLOT
CREATE body 131072 ALLOT

resource HRES-INIT
spec body 131072 resource HRES-CONFIGURE THROW
\ Or, with no buffer, a body that grows within a budget of BYTES:
\ spec 0 bytes resource HRES-CONFIGURE THROW

resource HRES-START
\ Poll HRES-POLL until it is not HRES-S-PENDING.
\ Or install HRES-XIO-START/POLL/CANCEL/WIPE on an owner XIO operation.
```

The public state is idle, configured, active, result, released, or fault. The
active implementation uses separate prepare, exchange, and admit phases. One
poll never completes one hop and starts the next physical open: terminal HBUF
work advances to admission, admission releases and accepts the redirect, and a
later prepare poll binds the next hop.

Cleanup poison is a terminal quarantine, not a retry state. `HRES-POLL`,
`HRES-CANCEL`, `HRES-WIPE`, `HRES-START`, and `HRES-DECONFIGURE` continue to
return `HRES-S-CLEANUP`; none retries cancellation or provider release. The
owner must keep the resource, its bind context, and the retained lease storage
alive and must not call `HRES-INIT`, reuse, or free them. Disposition requires a
provider-specific out-of-band recovery which can prove what happened to that
lease; the generic resource deliberately cannot guess.

Cleanly detached HTTP, redirect, media, encoding, capacity, protocol, and
transport failures are retained acquisition results. Inspect them with
`HRES-OUTCOME@`, `HRES-DETAIL@`, `HRES-HTTP-STATUS@`, and the exact
`HRES-PROVIDER-STATUS@`, `HRES-TRANSPORT-STATUS@`, `HRES-PARSER-STATUS@`,
`HRES-POLICY-STATUS@`, and `HRES-EXCHANGE-STATUS@` fields. This lets an owner
record a truthful failed attempt.
`HRES-XIO-*` reports such a retained result as a successful external operation;
invalid state and callback or provider-invariant faults fail the XIO operation,
while cleanup uncertainty fails it with a distinct cleanup error. Exact media
callback and lower-port diagnostics remain available through
`HRES-MEDIA-STATUS@` and `HRES-LOWER-ERROR@`. The semantic acquisition result is
never inferred from the XIO state alone.

An XIO deadline is retained as `HRES-O-TIMED-OUT`, distinct from explicit
cancellation. Automatic cancellation and wipe remove body, request, parser,
validator, and lower-port material while retaining the outcome, canonical
target chain, effective target, and per-hop statuses until the next start or
deconfiguration.

An admitted result provides:

- exact requested and effective canonical URI;
- up to four retained targets and per-hop HTTP statuses;
- one final status in the sealed inclusive success range;
- in required mode, one owned, syntax-valid and caller-admitted `MTYPE` model;
- in ignored mode, an intentionally absent media model;
- optional singleton, nonempty `ETag` and `Last-Modified` copies;
- the exact admitted body, in the caller's buffer or the grown one; and
- separate primary, transport/parser/policy/provider, and cleanup diagnostics.

`HRES-BODY@` returns only the admitted body bytes. `HRES-BODY-STORAGE@`
returns the complete memory that holds the body: the caller's buffer and its
configured capacity, or the grown buffer and its size, none before a body
arrives. `HRES-BODY-GROWS?` tells the two apart. Protocol adapters which own
mutable parser or scratch storage must use the storage view when proving
complete ownership disjointness; checking only the used body bytes can miss an
alias in the unused tail. Both views are valid only while the configured
resource and its body buffer remain alive, and a grown body only until the
next start, cancel, wipe or deconfiguration.

## Conditional requests

An owner that retains a representation can ask whether it is still current.
Before a start, it binds the validators of that representation to the exact
effective URI they came from, as `HRES-EFFECTIVE-URI$` reported it:

```forth
etag-a etag-u date-a date-u uri-a uri-u resource HRES-CONDITION! THROW
```

Either validator may be absent with a length of zero; both absent with no URI
clears the condition. The entity tag is at most `HRES-ETAG-MAX` bytes and the
date at most `HRES-LAST-MODIFIED-MAX`, as the resource captures them, and all
three are header field values. The resource borrows the three spans until the
operation's result; cancel, wipe and deconfigure forget them, so an owner
binds them again for each start.

The hop whose canonical target equals the bound URI asks with
`If-None-Match` and `If-Modified-Since`. Other hops, including the earlier
hops of a redirect chain that ends at that target, ask unconditionally. A
`304` to the conditional hop is the result `HRES-O-NOT-MODIFIED`, which
`HRES-NOT-MODIFIED?` reports: no body, no media model, and the `ETag` and
`Last-Modified` the 304 sent, which may update the retained ones. A `304` to
any other hop remains an HTTP outcome.

The consuming protocol adapter still owns payload syntax, charset policy, and
any durable commit. Required media mode is appropriate when Content-Type is
part of that protocol's admission contract. Ignored mode is appropriate only
when some other protocol rule authoritatively identifies the body.

## Admission policy

Every request is an exact origin-form `GET` with canonical `Host` (including a
non-default port), caller-bounded `Accept`, `Accept-Encoding: gzip`, the
bound validators on the conditional hop, a fixed user agent, and
`Connection: close`. No authorization, cookie, or provider-specific header is
accepted from configuration.

Only `301`, `302`, `303`, `307`, and `308` redirect.
`HTARGET-REDIRECT-RESOLVE` canonicalizes an absolute HTTPS or
origin-relative Location without deciding authority; HRES then compares the
candidate with the complete retained chain. Same-origin candidates need no
extra callback. Cross-origin candidates require the sealed authority callback,
and every admitted hop receives a fresh bind. The configured redirect limit
cannot exceed three. Network-path, path-relative, and query-only Location
references are currently rejected rather than resolved ambiguously. `304` is
an HTTP outcome unless it answers the conditional hop (see "Conditional
requests").

Before any response is used, the resource rejects duplicate Content-Length,
Content-Encoding, Location, ETag, or Last-Modified fields, Trailer
declarations, and actual chunked trailers. Content-Encoding must be absent,
singleton `identity`, or singleton `gzip`. The buffered exchange inflates a
gzip body into the response buffer as it arrives (see
[http-buffered](http-buffered.md)), so the admitted body is always the
representation itself. A gzip body that is damaged, cut short, or followed by
more bytes is `HRES-O-CONTENT-ENCODING` with `HRES-D-CONTENT-DAMAGED`; any other
coding is `HRES-O-CONTENT-ENCODING` with `HRES-D-CONTENT-ENCODING-MISMATCH`. Required media mode additionally rejects duplicate
Content-Type, requires exactly one syntactically valid value, invokes the
sealed media callback, and rejects duplicate media parameter names
case-insensitively. Ignored mode does not inspect Content-Type.

The body bound is the aggregate transfer-decoded body budget across redirect
hops, not a total on-wire byte counter. A hop's body counts as sent or as
inflated, whichever is larger, so the budget bounds both what arrives and what
is stored; a gzip body that inflates past the remaining budget is
`HRES-O-BODY-OVERFLOW` with `HRES-D-BODY-BUDGET`. Redirect responses are fully consumed
and closed before their Location is admitted, so an oversized redirect body
fails capacity rather than being followed. Starting every followed hop also
requires at least one byte of remaining body capacity; exact exhaustion on a
redirect therefore terminates with `HRES-O-BODY-OVERFLOW` even if the next
response might have an empty body. Header, line, trailer, redirect, body, and
XIO deadline bounds still cap the current implementation, but early header-only
redirect handling and exact whole-wire accounting would require a lower-layer
extension.

Run the deterministic fake-transport gate with:

```sh
python3 -B local_testing/test_http_resource.py --static-only
python3 -B local_testing/test_http_resource.py --lifecycle
```

The lifecycle driver stages each dependency, source, fixture, and execution
phase behind a key gate with a hard 120-million-step ceiling. This avoids
turning a large transitive `REQUIRE` closure into one opaque, unbounded boot
phase.
