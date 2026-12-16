<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams SR4 — AT Protocol/PDS participation

**Prepared:** 2026-07-29; updated 2026-07-31

**Status:** active for the broad six-landing program. The authenticated
Streams applet slice (`fdcd023`, `f4579b4`) was removed as Streams' sources
moved to the SR3 store: its provider seam, the concrete account owner and
their two gates took their sources from the source registry, which that move
retires, and no shipped composition installed them. The account-owner slice and Bluesky
sources on the runtime rebuild sign-in, the signed-in timeline and posting
from git history, starting from the account descriptor, the exact-revision
checks on refresh and publish, and the gates' cases. The AT connectors, the
XRPC, OAuth and DPoP stack and their own gates remain. The
`sr4-bidirectional` branch and `akashic-sr4-active` checkout named below have
since been retired.
Landings 1 and 2 remain complete, landings 3 and 4 remain broad programs in
progress, landing 5 is not started, and landing 6 now has qualified applet and
concrete-provider ingress-to-egress paths. The branch composes durable
DPoP/session ownership, caller-owned authenticated XRPC, PDS-proxied
`app.bsky.feed.getAuthorFeed`, exact Bluesky text-record/TID construction, and
authenticated `createRecord` behind a transport-neutral Streams provider seam.

Two focused single-core source-mode gates now pass. The applet gate drives
authenticated source creation, retained feed presentation, explicit draft
publication, truthful delivered/no-effect/uncertain UI state, stale-source
recovery, close-time cancellation, persistence, and cold relaunch through a
deterministic provider. The concrete-provider gate drives the production
author-feed presenter and text-post/createRecord graph against a deterministic
PDS peer, including repeated and stale feeds, signed publication,
second-operation cancellation, teardown, and exact heap restoration. This is
not yet a live-network or complete launched-Desk claim: production account
selection/bootstrap, default Desk composition, a combined shell/TAP witness,
live DNS/socket/TLS/PDS execution, refresh/logout, durable outbox/receipt
storage, blob and broader repository/applyWrites operations, pagination/rate
policy, raw sync, subscriptions, and recorded broad matrices remain.

**Continuation authority:**
[Streams architectural reset handoff](../../../../../prototype_archive/STREAMS_ARCHITECTURAL_RESET_HANDOFF.md)

This is the tracked continuation record for SR4. It records the settled
architecture, landing sequence, completed evidence, current dirty work, and
the next safe actions. A fresh implementation session should read this file
and the current `atproto/xrpc.f` contract rather than treating the removed
AT-local session/repository prototypes or rejected Streams L13 code as the
target architecture.

## Fixed decisions

1. OAuth is generic Akashic infrastructure. Provider-neutral OAuth, JOSE,
   credential, and session mechanisms belong under `akashic/security/` (with
   neutral HTTP encoding/transport helpers under `akashic/net/`). They must
   not depend on AT Protocol or Streams.
2. General client-side AT Protocol/PDS participation belongs under
   `akashic/atproto/`. That layer applies AT identity, OAuth, XRPC, repository,
   blob, sync, and subscription policy over the generic libraries.
3. Streams owns only configured AT Protocol connector instances and their
   event, queue, retry, cursor, cleanup, and delivery composition. General
   OAuth and AT Protocol libraries must remain usable without Streams.
4. The raw AT Protocol sync/subscription stream is normative. Jetstream is a
   separately qualified convenience adapter over that model, not the core
   event or durability contract.
5. The repository is unreleased. Replace the process-global prototype
   `xrpc.f`, `session.f`, and `repo.f` surfaces directly with caller-owned
   production contracts, port their callers/tests/docs in the same landing,
   and remove displaced implementations. Do not add `v2`, compatibility
   aliases, dual implementations, or a deprecation ladder.
6. Durable credentials are referenced by opaque RIDs resolved by the generic
   credential-vault/session owner. Sessions are designed to survive reboot
   when their credential root and retained records are available. Revocation,
   lost recovery material, an unusable refresh grant, or a failed binding
   check must become truthful reauthorization rather than credential
   resurrection.
7. Deterministic fake-PDS qualification is required and must cover exact
   protocol, restart, retry, cancellation, corruption, cleanup, and
   indeterminate-effect behavior. Optional live-account evidence is useful but
   does not replace deterministic qualification. A live witness will require
   the user to provide or authorize an account, endpoint, client deployment,
   and credential handoff when that capstone is ready; no such input is needed
   for the current implementation work.
8. SR4 should use the machine's existing cryptographic facilities through the
   generic checked security libraries. AES, entropy, P-256/ECDSA, JWS, DPoP,
   HMAC, sealing, and credential ownership were built as neutral components;
   AT Protocol must compose them rather than duplicate them. RTL changes and
   new chip design are outside this phase.
9. The SR4 output acceptance target is a generic repository/blob operation.
   Bluesky post and reply behavior are adapters above that primitive and are
   not the definition of a production AT Protocol write.

## Six-landings ledger

A landing is a coherent review boundary and may contain several independently
useful commits. Meaningful generic-library or protocol milestones should be
committed when qualified instead of accumulating until the landing closes.

| Landing | Scope | State |
| --- | --- | --- |
| 1 | Generic checked crypto, JOSE, OAuth transactions/token handling, durable credential vault, and reboot-capable provider-neutral session ownership | Complete |
| 2 | Production AT syntax, DID documents, handle/DID/PDS discovery, generic DNS/HTTPS composition, and shared network ownership | Complete |
| 3 | AT OAuth discovery, client deployment selection, authorization/token composition, durable session install/recovery/refresh/logout | In progress |
| 4 | Caller-owned XRPC, structured protocol errors, pagination/rate/retry evidence, repository operations, blob upload/reference, and atomic/batch writes; hard-replace the old global APIs | In progress |
| 5 | Raw sync/repository export and subscription input, durable cursors, reconnect/cancellation/backpressure, then a Jetstream adapter | Not started |
| 6 | Streams ingress/egress connectors over SR2/SR3, cold-restart qualification, generic record/blob output, and deterministic fake-PDS capstone; optional live evidence afterward | In progress (useful authenticated applet and concrete text-post slice complete; production account/Desk composition and broader generic output remain) |

Landing 1 is represented by the production security/OAuth sequence beginning
at `f6bfec4` and reaching the durable generic session qualification at
`46cf857`, with later generic additions where demanded by AT composition.
Landing 2 begins with the identifier replacement at `601c322` and reaches
shared KDOS network ownership at `b5729e1`.

The current SR4 sequence includes:

- `e5cd4a4` — generic OAuth protected-resource metadata;
- `caf50fb` — AT identity-to-OAuth discovery profile;
- `561d5d0` — AT OAuth discovery over generic HTTP resources;
- `e3d43c7` — AT token-grant admission against a ready profile;
- `c47e829` — immutable generic OAuth client configurations;
- `6a5f176` — AT OAuth client-selection policy;
- `b1bb0ad` — generic single-validation OAuth client views;
- `3cedab0` — single-validation AT OAuth client selection;
- `a88a655` — structural OAuth Client ID Metadata Document parsing;
- `ff5bbbd` — caller-owned AT OAuth deployment binding;
- `73ba6a3` — checked public P-256 JWK Set selection;
- `66e603f` — credential-vault external composition-span admission;
- `9e518e5` — compact SR4 security module-key normalization;
- `2ae49bc` — durable OAuth client-authentication and DPoP P-256 key
  ownership;
- `5ea452f` — confidential inline AT OAuth deployment/key composition;
- `79c2c03` — retained Client Identifier Metadata provenance for the inline
  deployment;
- `bcb04b4` — provider-neutral published P-256 key ownership extracted from
  the AT inline composition;
- `18d5e72` — retained two-resource provenance and remote `jwks_uri`
  composition over that generic owner;
- `0194dc0` — provider-neutral durable P-256 DPoP proof construction;
- `2f5c887` — provider-neutral POST correlation and authorization-transaction
  PAR provenance;
- `e992c5e` — focused raw AT public-client PAR/PKCE composition through
  strict successful-response acceptance;
- `d302ccb` — configuration-bound durable P-256 proof composition for public
  AT PAR;
- `c389e2c` — provenance-bound AT browser authorization through strict
  generic callback acceptance and the one-shot grant loan;
- `2000c30` — issuer, issuer-policy, state, binding, code, and verifier
  provenance carried together through that terminal grant loan;
- `3ad9b0a` — provider-neutral protected token-attempt and issuer-bound DPoP
  nonce ownership;
- `a04a843` — the raw AT token adapter and durable P-256 composition
  through one exact nonce challenge, sole retry, accepted grant, and terminal
  secret cleanup;
- `bd58d1f` — the accepted AT grant installed into the existing generic
  durable session owner and ordinarily reopened by distinct session/vault
  objects against the retained deterministic store;
- `50e3b24` — bounded generic HTTP Authorization construction without
  AT-specific policy in the network layer;
- `ef53918` — generic cached/READDIR VFS lookup for bindings without targeted
  lookup;
- `bcb1bc1` — simultaneous production RAM-VFS persistence of the bound DPoP
  key and session, hard replacement of the global XRPC/session/repository
  prototypes, and the first caller-owned authenticated request plus synthetic
  buffered read; and
- `919f9b8` — a caller-owned cooperative XRPC exchange, PDS DPoP nonce
  ownership and bounded retry, terminal secret cleanup, and strict
  `getSession` identity admission;
- `51ead3a` — generalized `getAuthorFeed` target construction, strict
  `400`/`401 use_dpop_nonce` retry, and one per-instance authenticated Streams
  connector carrying a decoded feed and validated raw page through the compact
  flow boundary;
- `42c15a9` — the authenticated ingress evidence and next vertical boundary
  recorded for continuation; and
- `63c6636` — applet-local authenticated feed presentation into bounded
  Streams state with exact connector/event/body provenance, retained revision
  and sequence, and stale or duplicate same-connector delivery rejection.

The isolated `sr4-bidirectional` continuation at the merged `a63af04`
baseline adds:

- `5cfe4b4` and `b15d8db` — caller-selected authenticated XRPC methods and
  exact JSON procedure bodies;
- `8342c6f`, `a7a3880`, and `1691252` — caller-owned exact AT codecs and the
  authenticated createRecord owner with detached result storage;
- `b45b166`, `e37afbe`, and `d29fe58` — checked state-free UTC conversion,
  caller-owned monotonic TID clocks, and exact Bluesky text records;
- `3576725` and `89f6ee6` — measurable atomic createRecord body publication
  and admitted composition geometry;
- `221901e` — the caller-owned Streams Bluesky text-post connector; and
- `757b47f` — the authenticated bidirectional source-mode capstone with two
  live output graphs, exact created/uncertain/no-effect truth, ordered release,
  and detached receipt inspection;
- `fdcd023` — the transport-neutral authenticated provider seam and useful
  Streams applet workflow, including source creation/refresh, explicit draft
  publication, receipt-state UI, safe close, persistence, and cold relaunch;
  and
- `f4579b4` — the concrete authenticated AT account owner plus a deterministic
  source-mode gate through the production presenter, text-post connector,
  createRecord operation, and serialized external-I/O service.

These commits do not close landing 3. `ff5bbbd` completes the local
AT-specific deployment binder: one validated immutable client configuration,
one ready AT OAuth profile, and one structural Client ID Metadata Document are
bound under a single callback-scoped view. The binder enforces byte-exact
client identity, application defaults, exact grant and response sets,
selected and all-declared redirects, scope subsets, explicit authentication,
ES256, DPoP, and inline-versus-remote key-source policy.

`73ba6a3` completes the generic checked JWK Set boundary. It validates the
complete bounded set, rejects private, symmetric, certificate-linked, and
uninterpreted time/revocation metadata, enforces the public ES256 profile,
selects one globally unique decoded `kid`, and publishes the public key plus
RFC 7638 thumbprint from caller-owned scratch.

`66e603f` gives higher-level owners a checked way to reject caller spans that
alias a live credential vault or any of its private dependencies before a
borrow begins. `2ae49bc` uses that boundary to provision role-bound P-256
records, publish canonical RID/generation/thumbprint slots, reconstruct those
slots after reboot, and resolve copied public identity only after the
credential-vault borrow has ended. Client-authentication and DPoP keys have
distinct kinds and authenticated roles; their binding requires distinct RIDs
and RFC 7638 thumbprints.

`5ea452f` closes the local confidential inline-key boundary. Its state-free
wrapper admits the complete outer workspace and every caller input before the
first write, requires the exact two-role durable binding, selects the client
key from the deployment binder's borrowed inline `jwks`, compares both the
public point and RFC 7638 thumbprint with authenticated local ownership, then
resolves the distinct DPoP identity through a completed second owner call.
The final callback runs only after both vault borrows have returned and
retains no private scalar or process-global operation state.

`79c2c03` closes the retained-HTTP-resource path for the Client
Identifier Metadata Document. `AT-OAUTH-INLINE-HRES-WITH` binds the configured
`client_id` to exact requested and effective targets, status 200, zero
redirects, accepted JSON media, complete response-storage ownership, and the
existing confidential inline composition. The shared state-free HRES policy
now lives in `atproto/oauth-hres.f`; the profile and inline adapters consume it
without moving generic transport ownership into AT-specific code.

`bcb04b4` moves checked published-key selection, durable
client-authentication ownership, sequential DPoP ownership, public-identity
comparison, and final callback containment into the provider-neutral
`security/oauth2/published-key-p256.f` module. The AT inline composition now
retains only deployment and inline-source policy before delegating to that
generic owner. Its public status/API and 111,928-byte workspace remain stable;
the reusable 58,056-byte key owner is shared by both AT key-source paths
without duplicating selector or vault logic.

`18d5e72` closes the AT-side retained-result boundary for remote
`jwks_uri`. `AT-OAUTH-REMOTE-HRES-JWKS-TARGET!` transactionally exports a
normalized HTTPS target from exact retained Client Identifier Metadata, and
`AT-OAUTH-REMOTE-HRES-WITH` freshly reparses that metadata before binding a
second exact retained JSON result to both requested and effective targets.
Only remote-only `private_key_jwt` metadata is admitted; there is no fallback
to inline `jwks`. The used set, configuration binding, checked client key,
durable local public identity, and distinct DPoP identity are delegated to
the generic published-P256 owner.

`0194dc0` adds proof construction to the provider-neutral durable P-256 key
owner. The operation authenticates the exact DPoP slot and generation, keeps
the private scalar and proof staging inside its exclusive workspace, releases
the vault borrow, then publishes the compact proof to caller-owned storage
under complete cleanup and throw preservation.

`2f5c887` gives the generic HTTP POST owner a bounded opaque correlation slot
and a public way for composition code to qualify storage against its complete
descriptor and request/form/response arenas. O2CODE now loans its retained
issuer policy with state and challenge, and accepts a PAR result only when the
returned issuer policy and constant-time correlation match the still-prepared
transaction before mutation.

`e992c5e` adds the state-free `atproto/oauth-par.f` policy adapter. Its public
path prepares O2CODE from one admitted immutable AT client and ready profile,
serializes exact AT PAR fields into the generic POST owner, retains the
outgoing state as local request provenance, accepts only an exact terminal
201 JSON result with a DPoP nonce, and moves the same transaction to
`PAR-READY`. Its focused vertical uses real production entropy, PKCE, form,
HTTP, parser, profile, client, transaction, and response-decoder code; only
the deterministic server bytes and the then-opaque compact DPoP proof are
fixture inputs.

`d302ccb` adds the state-free public-client composition in
`atproto/oauth-par-p256.f`. It revalidates one admitted public AT client,
requires its canonical DPoP-only durable binding, configures the generic POST
against the ready profile's exact PAR target and caller-owned request, form,
and response arenas, and constructs the mandatory `POST` proof through the
provider-neutral durable P-256 owner before delegating form policy to
`atproto/oauth-par.f`. The proof uses caller-supplied trusted time, an optional
authorization-server nonce, the exact normalized post `htu`, and no access
token or `ath`. Proof staging is wiped after the raw adapter has sealed its
copy. The wrapper accepts only all-zero POST storage or the canonical `EMPTY`
owner before its first write, so a live descriptor cannot hide an old arena
outside the vault-exclusion graph. Transport, deadlines, nonce
retention/retry policy, and response acceptance remain caller-owned
continuations. The public BUILD takes one 128-byte caller descriptor and one
symbolically sized workspace whose child region is the maximum of AT-client
admission, durable DPoP proof, and raw PAR workspaces. It reuses the closed
`AT-OAUTH-PAR-S-*` vocabulary: invalid canonical key shape is `BINDING`,
selected durable-key lifecycle/proof-policy failure is `DPOP`, and capacity,
alias, entropy, crypto, and platform-memory classes remain distinct.

`c389e2c` extends the provider-neutral O2CODE launch loan with
the exact retained issuer policy and adds the state-free
`atproto/oauth-authorization.f` adapter. The generic transaction continues to
own the `PAR-READY`/`AWAITING`/`CODE-READY`/`SPENT` lifecycle, issuer and state
checking, PKCE material, and callback/grant containment. The AT-specific layer
freshly revalidates the selected immutable client and ready profile, matches
their binding and issuer inside the one-shot loan, and writes only the exact
form-encoded `client_id` and opaque `request_uri` against the profile's
authorization endpoint. Its destination honors any positive caller-provided
bound; the symbolic 19,480-byte allocation is sufficient for every admitted
input rather than a required exact capacity. An undersized destination
discovered after the loan begins is terminal because O2CODE has already
published `AWAITING` and consumed the request URI.

Browser launch, redirect-route admission, durable ordering, and token
transport remain explicit caller continuations. The focused vertical passes
the raw redirect query directly to generic `O2CODE-ACCEPT-CALLBACK` and then
uses `O2CODE-WITH-GRANT`; there is no AT-specific duplicate parser or token
owner hidden in this checkpoint.

`2000c30` completes the grant-loan provenance needed by that token
continuation. `O2CODE-WITH-GRANT` now lends the retained issuer bytes,
issuer-required policy, attempt-unique state, exact client binding, code, and
PKCE verifier together before publishing `SPENT` and wiping the transaction.

`3ad9b0a` keeps the reusable continuation provider-neutral under
`security/oauth2/`. `O2TREQ` owns one address-free authorization-code token
attempt, captures the consumed authorization-code provenance and exact token
endpoint, permits one explicit nonce retry, guards build/provenance loans, and
terminally wipes its secrets. The separate issuer-bound nonce owner validates
strict NQCHAR bytes, tracks replacement generations, and lends the latest
nonce without placing AT or Streams policy in the generic library.

`a04a843` composes those owners in `akashic/atproto/`: the raw AT adapter
admits the exact DPoP challenge and token success contracts, binds the first
and retry POSTs to one authorization state plus attempt number, and rejects
proof/request aliasing; the P-256 wrapper obtains a fresh durable proof for
each send. The focused vertical reaches an accepted AT grant after exactly one
nonce retry and then proves callback completion and terminal secret cleanup.

`bd58d1f` adds no new production owner. The token-success continuation passes
its ephemeral accepted grant directly to the existing provider-neutral
`O2SESSION-INSTALL`, preserving the exact client binding, AT issuer, and
caller-owned session RID. It then closes and finalizes the first session/vault
objects, constructs genuinely distinct objects, and reaches `ACTIVE` through
ordinary `O2SESSION-OPEN`; access token, DPoP token type, scope, binding,
issuer, RID, and generation are checked through public loans, while the
transient record is shown wiped.

That checkpoint's qualification boundary was intentionally narrow. Its
deterministic vault seam persisted one record, so the fixture released the
completed DPoP-key vault before installing the session record. It proved
initial session durability and same-process reconstruction against retained
fake-VFS state, not a cold reboot or simultaneous DPoP-key/session
persistence.

`bcb1bc1` closes that immediate limitation with the exact production RAM VFS
and one credential vault large enough for distinct durable key and session
RIDs. After provisioning and install, it finalizes the first vault/session
owners, constructs distinct owners over the retained VFS, reloads the P-256
slot and active session, and seals one authenticated
`com.atproto.server.getSession` request. The hard-replaced state-free
`atproto/xrpc.f` borrows the access token synchronously, constructs the
matching vault-backed DPoP proof, and leaves transport and response ownership
with its caller.

`919f9b8` attaches that request builder to a reusable caller-owned operation
over the cooperative KDOS-TLS/HBUF contracts. It copies one exact PDS target
and optional AT proxy service, keys a distinct nonce owner to the PDS, accepts
one strict `use_dpop_nonce` retry, retains only a bounded detached JSON body,
and wipes request, builder, receive, and response scratch at their terminal
ownership boundaries. Its endpoint adapter requires valid `handle` and `did`
members and accepts only the DID already bound into the ready profile.

That was the first complete landing-4 authenticated read gate rather than a
live connector. Its focused witness uses deterministic P-256 and lower KDOS
transport seams while exercising the production exchange, HBUF, durability,
response provenance, and semantic admission code.

`51ead3a` advances that operation through an actual authenticated ingress
slice. The state-free `atproto/get-author-feed.f` builder owns only general AT
endpoint and query policy. The per-instance
`streams/atproto-author-feed-connector.f` owner binds the durable session,
builds the exact PDS-proxied request, delegates cooperative exchange, decodes
the bounded feed model, seals the source event, and admits the validated raw
page through the existing compact Streams flow. Its focused serial witness
covers an exact `400 use_dpop_nonce` response and sole retry, nonce rollover
into the second proof, owner restart, two decoded feed items, cursor and reply
data, and flow-carrier survival after XRPC response cleanup.

`63c6636` adds the narrow applet composition edge. The presenter revalidates a
real Streams instance, the connector and current source event, prior bounded
feed admission, and the exact response-body digest before transactionally
decoding the page into existing Streams presentation state. It retains the
connector ID, revision, and sequence, rejects stale or duplicate same-connector
delivery, and prevents the legacy public refresher from overwriting an
authenticated page. This is deliberately applet-local composition over the
general AT connector; it adds no OAuth, transport, XRPC, or PDS primitive to
Streams.

At that checkpoint this did not claim a complete configured-source lifecycle,
publication UI, cancellation, or terminal teardown. `fdcd023` and `f4579b4`
now close those applet and concrete-provider boundaries under deterministic
seams. Live DNS, sockets, TLS or PDS execution, production account bootstrap,
a combined launched-Desk journey, refresh rotation, logout,
revocation/reauthorization, pagination/rate behavior, and the broader deferred
matrices remain unclaimed.

## Historical visible Streams vertical checkpoint

Before the isolated bidirectional branch, the first visible multiprotocol
slice was accelerated without waiting for all six landings. Commit `d503a84`
changes the focused Desk profile from the offline
`STREAMS-ENTRY` to `STREAMS-ONLINE-ENTRY`. A launched instance therefore owns
the existing production public-AT provider factory and the configured
syndication-provider seam while remaining empty until the user selects an
actor or creates a source.

The working vertical adds two qualification profiles:

- `streams-multiprotocol-composition` registers the reviewed trust
  contributions, admits one exact RSS endpoint, constructs and configures the
  production syndication provider, and constructs and configures the
  production public Bluesky provider without doing network I/O.
- `desktop-streams-vertical` supplies the same exact host policy to
  `STREAMS-ONLINE-ENTRY-WITH-CONFIGURED`. Its one Desk-hosted TAP journey
  creates and refreshes the reviewed RSS source, proves a retained observation
  is visible in Sources, refreshes a public Bluesky actor through
  `app.bsky.feed.getAuthorFeed`, proves timeline rows are visible, returns to
  Sources to prove the RSS result remains visible, and closes the instance.

This was intended as an interim product vertical: real RSS over HTTPS plus
real credential-free Bluesky AppView XRPC in one Streams applet. The newer
authenticated provider and applet gates now prove configured-source
activation, retained presentation, explicit publication, receipt-state UI,
cancellation, teardown, and cold relaunch under deterministic seams. A single
launched Desk/TAP journey combining that app workflow with the concrete
provider remains. Neither slice claims a raw AT repository/sync connector, a
unified cross-protocol event timeline, or completion of landing 3 or landing
6. The exact-host demo authorization
remains in the qualification composition; no provider-specific trust or demo
policy was moved into the general Streams, HTTP, syndication, or AT libraries.

Evidence recorded for that historical checkpoint is deliberately narrow:

- the focused online-entry and dependency-boundary packaging checks pass;
- both new linked images build successfully;
- the no-network composition smoke reached 355,500,000 guest steps at its
  180-second wall bound without reaching autoexec or emitting guest output, so
  it is recorded as **not yet executed to its marker**, not as a pass or a
  product failure; and
- the combined TAP journey has not yet been run. The prior separate public-AT
  and configured-syndication live witnesses remain useful component evidence
  but do not substitute for the combined product witness.

The combined witness command is:

```text
python3 local_testing/akashic_tui.py smoke \
  --profile desktop-streams-vertical --nic tap:mp64tap0 \
  --max-steps 9000000000 --timeout 300
```

### Work still required after this slice

The following debt is explicit so it can be sequenced without blocking the
first visible slice:

1. **Finish production account/Desk composition:** select or construct the
   retained authenticated account outside Streams, inject its factory through
   the landed online seam, and add one launched Desk/TAP witness combining the
   concrete provider with the visible applet lifecycle. Keep credentials,
   discovered PDS state, and account policy outside persisted Streams sources.
2. **Continue landing 4:** add the general structured XRPC error projection,
   pagination/rate/retry evidence, repository-operation and blob contracts,
   and atomic/batch writes over caller-owned operation state. The obsolete
   global XRPC/session/repository surfaces have already been removed.
3. **Build landing 5:** implement raw repository export/sync and subscription
   input, CAR/DAG-CBOR handling where required, durable cursors, reconnect,
   cancellation, backpressure, and only then the separately qualified
   Jetstream convenience adapter.
4. **Complete landing 6:** the useful applet and concrete text-post slice is
   green. Add the combined production account/Desk composition witness, then
   continue broader generic repository/blob output and durable operational
   delivery as separately scoped landings. A live-account capstone is
   optional and requires explicit account/credential handoff.
5. **Converge the applet presentation:** project durable configured-source
   observations and AT items through a common bounded row/event view with
   truthful source attribution, ordering, search, context/thread behavior,
   and refresh state. The interim slice intentionally shows AT on Timeline and
   syndication in Sources instead of delaying the slice for that convergence.
6. **Review deferred qualification:** complete the recorded broad parser,
   alias/canary, subordinate-status, retry, corruption, cancellation, and
   cleanup matrices at the landing that claims the corresponding production
   boundary. They are documented debt, not silently covered behavior.

## Current repository handoff

At the 2026-07-31 isolated checkpoint (since retired):

```text
repository: isolated Akashic worktree akashic-sr4-active
branch:     sr4-bidirectional
code base:  f4579b4 useful applet plus concrete authenticated AT provider
record:     source/refresh/publish/receipt UI, cold relaunch, concrete teardown
baseline:   a63af04 merged sandbox architecture baseline
evidence:   fake-provider app vertical + concrete-provider source-mode PASS
closure:    delivered/uncertain/no-effect, stale revision, close/release, heap
capacity:   caller-selected provider arenas; no production pool/count added
not claimed: production account bootstrap/default Desk wiring, live TLS/PDS,
             durable outbox/receipts, generic record/blob output
pending:    combined launched-Desk witness and broader Landing 4/6 work
```

The useful applet landing passed these focused gates sequentially:

```text
python3 local_testing/test_streams_authenticated_applet.py --static-only
STREAMS AUTH APPLET STATIC PASS

python3 local_testing/test_streams_authenticated_applet.py --vertical
Streams authenticated applet vertical: PASS

python3 local_testing/test_at_authenticated_provider_vertical.py --static-only
AT AUTH PROVIDER STATIC PASS

python3 local_testing/test_at_authenticated_provider_vertical.py --vertical --timeout 180
AT authenticated provider vertical: PASS

python3 local_testing/refactor_functional_baseline.py --check
L1 functional baseline OK: 129 evidence references

python3 -m pytest -q local_testing/test_refactor_functional_baseline.py
8 passed

python3 -m pytest -q local_testing/test_akashic_tui_packaging.py
63 passed
```

Five in-scope Desk Gate-0 tests also pass. The parent-contract pin was
deselected because another worktree changed the parent-level contract it
hashes; this branch neither edits nor claims that external file. The existing
9-billion-step Desktop smoke profiles were not run without explicit resource
approval. Both verticals load production dependencies from source with one
core, 128 MiB external memory, and the unchanged 180,000,000-step phase
ceiling; no compiled Forth cache or weakened timing mode was used. Their
12-KiB compile checkpoints and physical source bundles are test-runner staging
under MP64FS's existing image-entry bound, not production execution limits.

The latest SR4 and vertical-acceleration commits are:

```text
2ae49bc Add durable OAuth P-256 key ownership
baa640b Advance SR4 to deployment key composition
5ea452f Compose confidential inline AT OAuth keys
79c2c03 Bind retained client metadata to inline OAuth
bcb04b4 Extract generic OAuth published P-256 ownership
18d5e72 Bind retained remote AT OAuth keys
0194dc0 Bind durable OAuth DPoP proofs to P-256 keys
2f5c887 Bind generic PAR results to initiating requests
e992c5e Compose AT OAuth pushed authorization requests
d302ccb Compose durable DPoP proofs into public AT PAR
c389e2c Bind AT browser authorization to PAR provenance
2000c30 Carry token provenance through the grant loan
d503a84 Launch focused Streams through its online composition
10458f6 Add a reviewed multiprotocol Streams vertical
19e52bb Record the accelerated Streams vertical and remaining SR4 debt
3ad9b0a Add protected OAuth token-attempt and DPoP nonce owners
a04a843 Complete the protected public AT OAuth token exchange
bd58d1f Carry the accepted AT grant into durable session ownership
50e3b24 Generalize bounded HTTP Authorization construction
ef53918 Let VFS lookup fall back to complete READDIR
bcb1bc1 Replace global AT XRPC with durable authenticated reads
919f9b8 Drive authenticated AT XRPC reads through HBUF
d263e05 Advance the SR4 handoff past authenticated getSession
51ead3a Carry authenticated AT feeds into Streams
42c15a9 Record the authenticated Streams ingress vertical
63c6636 Present authenticated AT feeds in Streams state
fdcd023 Add the authenticated Streams applet workflow
f4579b4 Compose the concrete authenticated AT provider
```

`2ae49bc` added `OAUTH2-P256-KEY-PROVISION-*`,
`OAUTH2-P256-KEY-SLOT-LOAD-*`, and `OAUTH2-P256-KEY-WITH-*` over a
caller-owned 17,879-byte workspace. Its canonical 192-byte binding fits the
immutable generic client configuration, retains no private scalar, pins each
role to one credential RID/generation/thumbprint, snapshots caller identity
before durable access, and invokes application code only after the exact
vault borrow has returned and wiped. The deployment binder still does not
invoke this owner or the JWK Set selector by itself.

`5ea452f` added `AT-OAUTH-INLINE-WITH` over one 111,928-byte caller-owned
workspace. It composes the deployment binder, checked P-256 JWK Set selector,
and durable client/DPoP owner for confidential inline deployments, performs
the owner calls sequentially, copies only public identity into outer scratch,
and rejects public or `jwks_uri` deployments as a separate key-source
boundary.

`79c2c03` adds the state-free shared AT OAuth HRES policy and
`AT-OAUTH-INLINE-HRES-WITH`. The adapter independently rechecks status,
redirect, requested/effective URI and JSON-media provenance, admits the
complete caller-owned response storage before any workspace write, and then
borrows the exact retained body into the existing inline deployment. It does
not own DNS, sockets, TLS, deadlines, leases, or response cleanup.

`bcb04b4` adds `OAUTH2-P256-PUBLISHED-WITH` under
`akashic/security/oauth2/` and refactors `AT-OAUTH-INLINE-WITH` to consume it.
The generic module has no AT, HTTP, token, session, XRPC, Streams, or
application-state dependency. AT remains responsible for exact Client
Metadata source selection and deployment policy; the generic owner proves
that one checked published set agrees with durable local client ownership and
then lends distinct client/DPoP public identity.

`18d5e72` adds the state-free
`akashic/atproto/oauth-remote-hres.f` adapter over one 115,336-byte
caller-owned workspace. The AT-specific layer owns only metadata/source
policy, transactional target export, and two-resource canonical provenance.
Generic HRES retains transport and response ownership, `HTARGET` retains URI
normalization, and `security/oauth2/published-key-p256.f` retains checked set
and durable P-256 ownership.

`0194dc0` extends `security/oauth2/key-p256.f` with a provider-neutral durable
DPoP proof operation. `2f5c887` extends only the generic OAuth transaction and
HTTP POST owners needed to correlate one returned PAR result with its
initiating issuer and state. Neither module depends on AT Protocol or Streams.

`e992c5e` adds `akashic/atproto/oauth-par.f`, its focused documentation, and a
staged public-client fixture. The raw adapter owns AT form and successful
response policy only; generic O2CODE retains state/PKCE/issuer lifecycle,
generic HTTP owns form serialization and transport evidence, and the generic
PAR decoder owns successful-response schema validation.

`d302ccb` adds `akashic/atproto/oauth-par-p256.f` and its focused
documentation and fixture. The wrapper owns only the AT public-client
composition: exact PAR POST setup, immutable configuration revalidation,
selection of the configuration-bound durable DPoP identity, exact proof
inputs, and prompt proof cleanup. Credential-vault, P-256 key, and generic
DPoP ownership remain under `akashic/security/oauth2/`; the raw AT form and
response policy remains in `akashic/atproto/oauth-par.f`; transport remains
with the caller.

`c389e2c` changes the generic
`security/oauth2/authorization-code.f` callback loan only by adding its
already-retained issuer bytes and policy. Exact AT endpoint, client, and
profile binding stays in the new `akashic/atproto/oauth-authorization.f`
adapter. That adapter owns no provider-neutral transaction, browser, redirect
listener, token request, nonce cache, or application state. Its focused
fixture continues the existing durable public PAR transaction through one
exact browser URI, strict generic callback acceptance, and a grant callback;
the generic and AT layers remain usable without Streams.

`2000c30` extends the same terminal loan with exact issuer, issuer policy,
state, binding, code, and verifier provenance so a protected token attempt can
retain everything it needs before O2CODE wipes the spent transaction.

`bd58d1f` carries that accepted grant directly into the generic durable
session owner and proves an ordinary reopen through distinct session/vault
objects. `50e3b24` adds the provider-neutral bounded Authorization-field
builder required by DPoP without placing AT token policy in `akashic/net/`.

`ef53918` supplies the general cached/complete-READDIR lookup semantics needed
by the production RAM-VFS-backed vault without adding AT policy to the VFS.
The current checkpoint hard-replaces the obsolete process-global XRPC client,
AT-local session singleton, and repository wrapper. The new
`AT-XRPC-AUTH-REQUEST-BUILD` is a state-free AT composition over caller-owned HTTP
target/request storage plus the generic OAuth client, durable session,
credential vault, and P-256 key owners. The supporting VFS change is likewise
general rather than Streams- or AT-specific. Streams policy and UI code are
not part of that checkpoint. `919f9b8` adds only general AT protocol operation
and endpoint-admission code under `akashic/atproto/`; it leaves transport,
OAuth, credential, session, and cryptographic policy in their existing generic
repositories and adds no Streams or applet dependency.

`51ead3a` keeps the same placement boundary. General author-feed target and
query construction lives under `akashic/atproto/` and depends on neutral
URI/form/HTTP-target libraries. The only new applet-specific module is the
per-instance owner under `akashic/tui/applets/streams/`; it composes the
general AT exchange and bounded feed model with the existing Streams
connector/event/flow contracts. No OAuth, credential, cryptographic,
transport, XRPC, or feed-model primitive moved into applet code.

`63c6636` preserves that boundary. The new
`streams/atproto-author-feed-present.f` is an applet-local admission edge over
the already-general connector and existing bounded feed model. Its second
transactional decode intentionally reuses the established Streams replacement
and navigation boundary until a separately checked generic BFM model-copy API
exists. Connector ID/revision/sequence retention and overwrite policy are
Streams concerns; OAuth, PDS, XRPC, transport, and feed parsing remain outside
the applet.

The authenticated presentation files are committed. A historical main-tree
checkpoint also listed seven unrelated dirty runtime/source-owner paths; that
list does not describe this isolated branch and is intentionally omitted here.
Do not stage, restore, rewrite, or delete unrelated changes if work later
returns to the main checkout.

## Qualification and accelerator facts

### Vertical-slice qualification policy

While live AT OAuth/PDS and outer production account/Desk composition remain,
qualification effort is intentionally weighted toward the shortest
production-shaped vertical slice. The useful applet integration itself is now
complete through `f4579b4`.
Each new boundary is gated now by static and compile checks, one deterministic
happy path, and the failures that protect transport provenance, security,
ownership, callback containment, and truthful cleanup. Tests remain
sequential, and checked-in resource ceilings remain authoritative.

Exhaustive edge-case matrices are not gating the next vertical step. Broad
media and parser permutations, every subordinate-status permutation, repeated
alias/canary variants, and other non-gating combinatorics may be deferred when
the focused gates establish the boundary needed by the end-to-end path. Each
deferral must be recorded beside the affected boundary rather than silently
treated as covered.

This is a sequencing decision, not a relaxation of the production contract.
Before landing 3 or the corresponding production boundary is declared closed,
the recorded deferrals must be reviewed and either qualified or explicitly
assigned to a later acceptance boundary with rationale. Deterministic fake-PDS
integration and the security, cancellation, corruption, and cleanup behavior
required by the six-landings ledger remain final acceptance requirements.

Current exact-single-full-core, zero-cluster qualification automatically uses
MegaPad `79dedba`'s timing-correct native scheduler fast path. `MachineSession`
still constructs `MegapadSystem`, and Python orchestrates native batches plus
exceptional/MMIO continuations rather than interpreting the normal CPU path
instruction by instruction. This is independent of userland compilation:
source-mode evidence still loads and compiles the Forth sources and does not
claim a precompiled module cache.

The guest Forth compiler JIT is a separate mechanism. KDOS enables it while
compiling KDOS and disables it at the end. The staged AT OAuth runner enters
userland and loads Akashic modules without re-enabling that JIT. Enabling it
could change compilation and guest-step cost, but it is not an emulator
backend switch and must be measured and qualified before changing the runner.
Do not claim a JIT speedup without evidence.

Completed evidence:

- The committed `6a5f176` AT client-policy lifecycle passed all staged groups
  before the current scan optimization: about 1.1909 billion guest
  instructions in 16 minutes 52 seconds, one core, 116,924 KiB peak RSS, and
  no test-attributed swaps.
- The final generic view implementation committed at `b1bb0ad` passed its
  bounded linked suite in 144,652,928 guest steps with zero test-attributed
  swaps.
- The optimized AT adapter committed at `3cedab0` passed its static gate and
  completed all 17 linked load stages, 14 contract groups, and the finish
  marker in 979,786,924 guest steps and 13 minutes 17.81 seconds. The
  monitored process reached 117,120 KiB peak RSS and incurred no
  process-attributed swaps. Host-wide `vmstat` changed by +336 `pswpin` and
  +5,205 `pswpout` pages during the run, so do not misstate that result as a
  system-wide no-swap interval.
- The generic Client ID Metadata parser committed at `a88a655` passed its
  static gate and a 480-assertion linked matrix in 366,109,694 guest steps and
  286.94 seconds, below its checked-in 500,000,000-step ceiling and the
  300-second test wall.
- The final AT client regression for `ff5bbbd` passed its static gate and all
  17 staged loads, 15 contract groups, and finish marker in 1,022,855,732
  guest steps and 871.78 summed stage seconds. The new direct borrowed-view
  group covered semantic success and rejection, invalid spans and alignment,
  capacity, aliasing, preflight ownership, full cleanup, and source
  immutability. Every phase stayed below its checked-in 180,000,000-step
  ceiling.
- The final deployment lifecycle for `ff5bbbd` passed its static gate and all
  19 staged loads, 9 contract groups, and finish marker in 1,175,466,705 guest
  steps and 998.08 summed stage seconds on one core with 128 MiB of external
  machine memory. It covered public and confidential success, exact metadata
  policies and precedence, present-empty redirects, callback corruption and
  throws, exact borrowed config/JWKS spans, input immutability, workspace
  canaries, preflight contents, and full cleanup. Its largest phase was
  authentication/DPoP/key-source policy at 136,751,108 steps, below the same
  checked-in ceiling.
- The exact source committed at `73ba6a3` passed the new JWK Set static gate,
  the existing JWK codec static gate, all 9 staged loads, 6 contract groups,
  and the finish marker in 584,366,923 guest steps and 498.30 summed stage
  seconds on one core with 128 MiB of external machine memory. It covered
  independent key/thumbprint vectors, first/middle/last and escaped-`kid`
  selection, nested JSON traps, full-set late rejection, current
  sensitive/unsupported parameter policy, decoded-`kid` ambiguity, alias and
  protected-span admission, input/output canaries, mandatory cleanup, exact
  32-key success, and 33-key capacity rejection. Every phase stayed below its
  checked-in 300,000,000-step ceiling.
- The exact credential-vault source committed at `66e603f` passed its static
  gate and 268-assertion lifecycle in 202,519,471 guest steps and 132.93
  seconds. The added cases covered complete external-span admission,
  dependency-private aliases, and a dynamic partial AES-GCM workspace
  overlap.
- The final P-256 owner source committed at `2ae49bc` passed the repository
  module-key gate, its static contract gate, all staged loads, six behavior
  groups, and the finish marker in 243,389,294 guest steps and 149.84 summed
  stage seconds on one core with 128 MiB of external machine memory. It
  covered canonical binding roles and distinctness, client and DPoP
  provisioning, reboot-style slot reconstruction, stale generation and
  thumbprint mismatch, role substitution, public callback timing, callback
  throw/stack containment, protected-span precedence, complete cleanup,
  staged-binding validation, and adversarial mutation of the caller RID after
  snapshot.
- The confidential inline composition committed at `5ea452f` passed its
  static gate, all 27 staged loads, nine behavior groups, and the finish marker
  in 1,297,257,153 guest steps and 972.60 summed stage seconds on one core with
  128 MiB of external machine memory. It covered exact inline JWK selection,
  public and remote key-source rejection, canonical binding failures,
  public-key and thumbprint mismatch, client and DPoP owner failures,
  identity distinctness, callback throw/stack containment, complete composed
  caller/vault admission, input immutability, child and outer workspace
  cleanup, and rejection-before-write preflight preservation. Its largest
  phase was callback containment at 96,802,324 steps, below the checked-in
  180,000,000-step ceiling.
- The retained Client Identifier Metadata adapter committed at `79c2c03`
  passed its static gate and the complete sequential staged lifecycle in
  1,326,867,836 guest steps and 856.64 summed stage seconds. Its focused
  adapter groups cover shared policy, one exact confidential-inline success,
  wrong target, redirect, media and HTTP-status provenance, and full
  response-storage alias preflight. The linked HRES, profile, deployment, and
  inline fixture loads also passed; their broader behavior remains supported
  by the separately recorded suites rather than being duplicated here.
- The generic published-key extraction passed both inline-consumer static
  gates. A sequential diagnostic run compiled the full 28-module graph and
  passed contracts, success, key-source, binding, mismatch, owner, and
  distinctness groups before exposing a missing nested guard around the AT
  nine-argument callback. After that guard was restored, a focused
  success-and-callback run passed in 948,770,399 guest steps and 650.25 summed
  stage seconds, and a focused rejection-before-write preflight run passed in
  877,258,595 guest steps and 533.40 summed stage seconds. Both used one core,
  128 MiB of external machine memory, and the checked-in 180,000,000-step
  phase ceiling.
- The retained remote-JWKS adapter passed its static gate, all 42 sequential
  staged loads, four focused behavior groups, and the finish marker in
  1,399,394,735 guest steps and 869.79 summed stage seconds on one core with
  128 MiB of external machine memory. The groups covered the exact shared
  HRES policy, transactional normalized-target derivation, one remote-only
  checked-key and durable-identity success, public-identity mismatch, callback
  containment, wrong metadata and JWK Set targets, inline-source rejection,
  overlapping response storage, and an unused JWK-buffer tail containing the
  outer workspace. The largest phase was the HRES fixture load at 113,934,407
  steps; the focused remote success phase used 97,927,300. Every phase stayed
  below the checked-in 180,000,000-step ceiling.
- The durable P-256 DPoP operation committed at `0194dc0` passed its focused
  exact-vault lifecycle and a separate real production-dependency compile
  gate. It covered exact role/generation pinning, private-scalar confinement,
  internal proof staging, post-borrow publication, mapped failure, and
  complete owner-workspace cleanup without duplicating the constructor's
  cryptographic vector matrix.
- The generic provenance seam committed at `2f5c887` passed both static gates.
  The focused HTTP POST runtime loaded 15 modules and passed in 240,304,263
  guest steps across load and entry; the complete authorization-code
  lifecycle passed in 191,068,273 guest steps. Both ran sequentially on one
  core with 128 MiB of external machine memory and unchanged checked-in
  ceilings.
- The raw AT PAR checkpoint committed at `e992c5e` passed its static gate and
  all 34 sequential
  production-module loads, four fixture loads, four focused runtime groups,
  and the finish marker in 858,463,933 guest steps and 489.35 summed stage
  seconds on one core with 128 MiB of external machine memory. It covers one
  real public-client PREPARE/BUILD/201-plus-nonce/ACCEPT path through
  `PAR-READY`, exact wire bytes, binding and issuer cross-wire rejection, a
  POST-arena alias canary, correlation continuity, nonce borrowing, and
  workspace/request/form cleanup. Its largest phase was the first dependency
  load at 89,641,539 steps, below the checked-in 180,000,000-step ceiling.
- The durable public PAR checkpoint passed its static gate and all 34 raw AT
  production-module loads, four composition loads (the deterministic seam,
  exact vault, exact key owner, and exact wrapper), six fixture loads, three
  focused runtime groups, and the finish marker in
  1,152,238,842 guest steps and 645.21 summed stage seconds on one core with
  128 MiB of external machine memory. Its largest phase was the first raw
  dependency at 89,889,525 steps, below the unchanged 180,000,000-step
  ceiling. The deterministic proof-bearing gate uses the exact production
  credential-vault and durable P-256 key-owner bodies, with the independently
  qualified subordinate P-256/JWK/DPoP cryptographic seam made deterministic
  for composition assertions. It covers one client-only binding rejection
  before POST mutation or vault resolution and one exact configuration-bound
  proof flowing through the sealed request, fake 201-plus-nonce response, and
  correlated `PAR-READY` transition. Exact `POST`, `htu`, trusted time,
  absent initial nonce/token/`ath`, no Authorization header, and complete
  wrapper/key/request/form cleanup were observed. The fresh-or-`EMPTY` POST
  requirement and complete arena/vault admission order are also enforced by
  the static source gate. This does not claim another real-cryptography vector
  run.
- The authorization checkpoint passed both static gates. The generic
  authorization-code linked suite loaded 12 modules and passed in 191,292,455
  guest steps and 104.79 seconds. The combined durable public AT OAuth
  vertical then passed 54 sequential phases: 34 raw production-module loads,
  five composition loads, seven fixture loads, seven focused runtime groups,
  and finish. It completed in 1,205,055,297 guest steps and 677.68 summed stage
  seconds on one core with 128 MiB of external machine memory. Its largest
  phase used 90,150,958 steps, below the unchanged 180,000,000-step ceiling.
  Starting from the exact proof-bearing PAR success, the focused authorization
  groups cover the exact `client_id`/`request_uri` browser URI, transition to
  `AWAITING`, request-URI consumption, workspace and output cleanup, one
  wrong-issuer callback preserving the genuine attempt, one exact callback to
  `CODE-READY`, and one guarded grant loan exposing the exact durable binding,
  authorization code, and valid PKCE verifier before `SPENT` and secret
  cleanup. Browser launch, redirect routing, and token transport are not
  claimed by this state-free gate.
- The protected public AT token-to-session checkpoint passed its static gate
  and 70 sequential emulator phases: 34 raw production-module loads, five
  owner/composition loads, nine token-path module loads, nine fixture loads,
  12 focused runtime groups, and the final teardown/report marker. The valid
  run used one core, 128 MiB of external machine memory, and the approved
  180,000,000-step ceiling for every phase. It completed 1,895,083,466 guest
  steps in 1,172.29 summed stage seconds; the largest phase used 90,808,173
  steps. Its session setup, accepted-grant install, distinct-owner ordinary
  reopen, and final teardown used 12,218,536, 53,285,547, 51,327,331, and
  70,880,295 steps respectively. In addition to the exact protected token
  retry evidence, it proves one `O2SESSION-INSTALL`, active public loans,
  transient-record wiping, first-owner close/finalize, and one
  `O2SESSION-OPEN` through distinct vault/session objects. The one-record
  deterministic seam cannot prove simultaneous durable DPoP-key/session
  ownership, cold reboot, refresh/logout, or authenticated XRPC readiness.
- The authenticated-read checkpoint passed its static gate and all 55 serial
  phases on one core with 128 MiB of external machine memory and the unchanged
  180,000,000-step phase ceiling. It compiles the production RAM VFS,
  credential vault, P-256 key owner, OAuth session owner, authenticated XRPC
  builder, HTTP request/stream/buffered stack, and their real dependency
  bodies. Only the already-qualified P-256/JWK/DPoP mathematical constructors
  and the remote peer are deterministic seams. Runtime setup, key provision,
  session install, distinct-owner reopen, request build, buffered read, and
  final cleanup used 15,912,128, 24,845,869, 28,687,952, 73,000,000,
  34,780,832, 425,729, and 18,500,000 guest steps respectively. The exact
  sealed request and synthetic `200 {}` response passed with clean stacks and
  complete final owner cleanup. Separately, the focused VFS READDIR-fallback
  lookup contract passed in 117,914,562 guest steps. This evidence does not
  claim live DNS, sockets, TLS, a PDS response, semantic session-DID
  validation, or visible Streams admission.
- The authenticated feed-to-flow checkpoint at `51ead3a` passed its static
  gate and complete sequential vertical on one core with 128 MiB of external
  machine memory and unchanged checked-in phase ceilings. The production
  target builder, authenticated exchange, bounded feed decoder, per-instance
  connector, source event, compact flow, transform, and output sink all
  execute in the witness. The deterministic peer returns one strict
  `400 use_dpop_nonce` challenge and then one exact `200` feed page; the
  second proof receives the first nonce, the request uses the exact
  `did:web:api.bsky.app#bsky_appview` proxy, two items and the cursor decode,
  and the flow-owned raw JSON remains valid after XRPC wipe. This does not
  claim a live account, DNS/socket/TLS/PDS execution, or full applet
  presentation integration.
- The authenticated state-presentation checkpoint at `63c6636` passes Python
  compilation and the clean-index static gate. Before teardown was separated
  into shutdown, applet free, fixture release, and authentication finish, a
  serial development run passed prepare, authenticated exchange,
  presentation, and close. It installed two items in a real Streams instance,
  retained truthful `PDS-authenticated / AppView proxy requested` provenance
  plus connector ID/revision/sequence, rejected duplicate delivery, and kept
  the applet state valid after XRPC response wiping. The subsequent
  teardown-staged rerun was stopped after bundle 101 of 103, before fixture
  loads or runtime. This is useful functional-phase evidence, but it is not a
  terminal full pass by itself. The later `fdcd023` applet vertical and
  `f4579b4` concrete-provider vertical supersede that gap with clean close,
  relaunch, provider release, and exact heap-restoration evidence.

Recorded, non-gating deferrals for this retained-HRES boundary are the broad
HRES header/outcome/media cross-product, every inline-status pass-through
permutation, and canonical-target spelling/fuzz cases beyond the focused
provenance gate. Real DNS, public-address/SSRF, authenticated TLS, deadline,
cancellation and lease-cleanup evidence is deferred to the generic
transport-owner/fake-PDS vertical slice rather than duplicated in this
state-free retained-result adapter. Review these items before declaring the
affected production boundaries finally closed.

Recorded, non-gating deferrals for the provider-neutral published-key owner
are a standalone direct-API matrix, every subordinate-status permutation, the
full protected-alias/canary/capacity cross-product, and concurrent
caller-mutation experiments. A second complete nine-group inline rerun was
also not performed after the isolated callback-bridge correction: all
unchanged groups had already passed, while patched focused runs covered the
changed success/callback path and the security-relevant preflight/cleanup
path. The remote consumer must still gate two-resource provenance and body
ownership rather than treating these deferrals as remote-source evidence.

Recorded, non-gating deferrals for the durable P-256 DPoP operation are every
subordinate-status permutation beyond the focused HTU mapping, the full
capacity/alias/protected-span cross-product, injected terminal `MOVE` faults,
and concurrent caller-mutation experiments. The focused gate covers a real
production dependency compile plus deterministic role/generation pinning,
private-key confinement, internal proof staging, post-borrow publication, and
complete owner-workspace cleanup. The standalone DPoP constructor retains its
own direct cryptographic qualification; this owner seam does not duplicate
that matrix.

Recorded, non-gating deferrals for the remote retained-result adapter are the
full HRES outcome/status/media/redirect matrix, broad canonical-URI spelling
and parser fuzz, every published-key and vault subordinate status, the full
capacity/alias/canary cross-product, and concurrent caller-mutation
experiments. The focused fixture uses two separately acquired stable
retained-result snapshots to qualify the AT adapter without duplicating the
generic transport suite; simultaneous live-resource ownership, DNS and
public-address/SSRF admission, authenticated TLS, deadlines, cancellation,
and truthful lease cleanup remain gates for the deterministic fake-PDS
transport vertical slice.

Recorded, non-gating deferrals for the raw AT PAR adapter are the confidential
`private_key_jwt` path, broad login-hint and malformed-response matrices, the
full media/header/capacity/protected-alias/canary cross-product, durable
restart, and live TLS/browser integration. Direct durable-key proof
composition is no longer deferred: the current public-client wrapper supplies
it while leaving the lower-level raw BUILD usable for other admitted AT
client-authentication profiles. Token-endpoint nonce retry is now covered by
the separate focused token checkpoint rather than the PAR adapter.

Recorded, non-gating deferrals for the durable public PAR composition are
every subordinate key/vault/raw-PAR status permutation beyond the focused
security-relevant gate, broad request/form/response/vault alias and canary
cross-products, small and boundary capacity matrices, nonce syntax and
challenge/retry combinations, and repeated real-cryptography vectors. The
focused gate composes the exact production vault and key-owner bodies with an
already-qualified deterministic subordinate crypto seam; the standalone
generic DPoP constructor retains its own real cryptographic qualification.
Authorization-server nonce ownership and retry orchestration are supplied by
the separate DPoP-aware token continuation rather than hidden state in this
state-free wrapper.

Recorded, non-gating deferrals for the AT browser-authorization boundary are
authorization endpoints with preexisting query/separator variants, broad
percent-encoding and boundary-capacity matrices, cross-wired
configuration/profile/binding and expiry matrices, and the full alias,
protected-span, canary, subordinate-status, callback-denial, and
malformed-query cross-products. The generic O2CODE suite retains its broader
parser, denial, throw, and callback stack-containment evidence rather than
duplicating it here. Live browser and redirect-route integration plus durable
restart remain later vertical gates. A too-small caller destination is already
defined as a terminal post-loan result, but the broad capacity matrix is not
claimed by the focused success gate. The separate token checkpoint now covers
the retained grant's protected token transport, and the session checkpoint
covers initial install plus same-process distinct-owner reopen. The current
authenticated-read checkpoint adds simultaneous key/session persistence and
request construction; refresh/logout and live transport remain.

Recorded, non-gating deferrals for the authenticated XRPC checkpoint are the
broad target/nonce/proxy/capacity/alias/subordinate-status matrices, repeated
real-cryptography vectors, the general structured XRPC error projection, the
optional `getSession` account-usability fields, cancellation, and live
DNS/socket/TLS/PDS execution. The strict first-response
`400 use_dpop_nonce` challenge and sole retry are now witnessed by the
feed-to-flow checkpoint; the accepted `401` branch and broad
status/challenge permutations remain deferred.
The cooperative-port preflight currently relies on the production adapter
contract for send/receive/close callbacks, and the proxy/framing capacities
still use named conservative allowances rather than exact interface-derived
bounds; both require review before the boundary is declared complete. The
focused success gate proves the production durability, ownership,
request/response, nonce, cleanup, and semantic DID path needed for the
authenticated connector without claiming those deferred matrices.

Recorded, non-gating deferrals for the authenticated author-feed connector
are broad actor/cursor/filter/capacity/alias and malformed-feed matrices,
general XRPC error projection, pagination and rate policy, and broad concurrent
mutation experiments. The focused connector gate covers the exact happy path
plus the security-relevant nonce retry, owner reconstruction, response
ownership transfer, cleanup, and flow-carrier lifetime. The later applet and
concrete-provider gates add repeated refresh, stale-source rejection,
configured-source activation, visible presentation state, cancellation, and
terminal teardown without pretending to cover the remaining broad matrices.

Only the focused VFS lookup contract was rerun after adding the generic
READDIR fallback; the full VFS suite is deferred. A pre-existing
`VFS-CACHE-DROP` invariant also remains: dropping a child from a READDIR-only
parent can leave the parent's complete-children flag set, so a later lookup
can return stale `NOENT` without re-enumeration. This is recorded in the VFS
documentation and must be corrected and broadly qualified before the VFS
cache boundary is declared closed; it does not gate the current append-only
credential-vault vertical.

The 19-minute-32-second summed-stage result is a complete staged module-load
and contract qualification, not the measured latency of one OAuth admission or
one network operation. Its cost exposed repeated full-record scans and heavy
fixture construction; it does not establish that the production API is
intrinsically that slow.

All smoke, integration, linked, and persistence tests remain sequential.
Before a heavyweight rerun, inspect available memory/swap, announce the run,
keep the checked-in step ceilings, and monitor elapsed time, RSS, CPU, and swap
delta. Do not run another suite or a test subagent concurrently.

## Exact next actions

1. Do not reopen datetime, TID, encoding or createRecord without a
   demonstrated defect.
2. Build the account owner outside Streams, with sign-in, as its own slice;
   Streams' sources keep only an actor identity and an opaque account
   binding.
3. Rebuild the signed-in timeline as an input connector beside the feeds,
   with a launched-Desk witness of sign-in, refresh, close and relaunch, in
   exact single-core source-mode execution and checked-in limits.
4. Scope durable outbox/receipt retention and generic repository/blob output
   separately; do not turn the current immediate text-post path into an
   implicit general retry service.
5. Keep refresh/logout policy, broad pagination/rate matrices, applyWrites,
   raw sync, subscriptions, Jetstream, and live-account evidence deferred
   unless one is a demonstrated blocker to the selected next boundary.
6. Return for a landing-boundary review before broad Landing 4 or Landing 5
   expansion.

No live credential, account, public client metadata deployment, redirect
registration, or user secret is needed for the next actions. Ask for those
only when optional live-account qualification becomes actionable.
