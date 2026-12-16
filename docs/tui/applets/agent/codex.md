<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Native Codex Account Provider

Akashic's Codex provider is a native, account-backed provider for MegaPad/KDOS.
It does not run Codex App Server, Codex CLI, Python, Node, or a Linux companion,
and it does not require an OpenAI API key. The user signs in with a ChatGPT
account and any resulting access remains behind the provider-neutral `AAUTH`
port.

The direct ChatGPT backend behavior is source-compatible rather than a
documented public integration contract. The implementation and deterministic
fixtures are pinned to official `openai/codex` commit
`5c19155cbd93bfa099016e7487259f61669823ff` from 2026-07-11. A staged live test
is required before treating a particular service behavior as compatible.

## Modules

```text
akashic/tui/applets/agent/providers/codex/config.f
akashic/tui/applets/agent/providers/codex/auth.f
akashic/tui/applets/agent/providers/codex/model-catalog.f
akashic/tui/applets/agent/providers/codex/provider.f
akashic/tui/applets/agent/providers/codex/source.f
```

`source.f` owns the complete provider construction environment: OAuth state,
separate KDOS TLS ports for authentication and model traffic, the bounded model
catalog, shared Responses configuration, and provider lifetime. Its hosts
verify against the machine's global root set; constructing or freeing a source
does not change machine trust. These renderer-free modules contain no TUI or emulator service,
but remain Agent applet-owned code inside the Desk ecosystem.

```forth
REQUIRE tui/applets/agent/providers/codex/source.f

: USE-CODEX  ( -- )
    CODEX-SOURCE-NEW
    0<> ABORT" Codex source allocation failed"
    AGENT-SOURCE! ;
```

## Account Flow

Agent's F9 account panel starts the native device flow. It displays
`https://auth.openai.com/codex/device` and a one-time code, polls without
blocking the TUI, shows account and plan metadata, and supports cancellation
and sign-out. The code is completed in any external browser; MegaPad does not
need a browser or receive browser cookies.

The auth owner handles PKCE exchange, JWT claim extraction, expiry,
refresh-token rotation, one-shot unauthorized recovery, cancellation, logout,
and zeroization. Tokens remain memory-only until a generic sealed secret store
and root-key lifecycle pass review; they live in the OAuth token set, which
keeps an access and an identity token of 8 KiB each and a refresh token of 4
KiB.

A login's or a refresh's work area sizes what its requests need to what they
hold: the request's head in a buffer that starts at 1 KiB and doubles until
the head fits, its body in a buffer as long as the body can be, lent to the
request, the response in a body buffer the exchange grows, the device
authorization ID in a copy of its own length, and a token's claims in a buffer
as long as the token. Each is wiped when it goes.

Device authorization polling reuses one authenticated HTTP/1.1 connection.
The buffered client preserves the transport after a complete response unless
the server requests `Connection: close`; a closed transport is reopened on the
next bounded poll. This avoids repeating native TLS setup for every pending
response without moving connection ownership out of the auth provider.

## Model Discovery

After authentication, the source requests the Codex catalog through a
separate authenticated transport. The catalog implementation:

- Is bounded by memory alone: it takes every listed model, with every
  reasoning level and service tier each one offers. The response arrives in a
  body buffer the exchange grows to what it holds
  ([`HBUF-INIT-GROWING`](../../../net/http-buffered.md)), and the request's
  head in a buffer that starts at 1 KiB and doubles until the head fits.
- Copies only model IDs, labels, descriptions, instructions, context limits,
  supported choices, and defaults, unescaped, into one text arena as long as
  the response, and frees the response once it is parsed. Each listed model
  has a record of its own, with blocks of efforts and tiers sized to the
  arrays the response gives; a refresh, a parse that fails, and the source's
  disposal free them.
- Filters non-list models and sorts listed models by provider priority.
- Applies the selected model's instructions, reasoning summary, service tier,
  verbosity, and ordinary or Responses Lite request mode to shared Responses
  configuration.
- Configures a designated turn's own configuration the same way, with
  `CDMC-DESIGNATE`, for the model, effort, tier and verbosity the designation
  names, and leaves the selection alone. The Codex source installs it as the
  provider's designator.
- Refreshes access and replays one catalog request after a 401; a repeated 401
  is terminal.

F8 shows the provider-neutral run settings in the transcript's place. Model,
reasoning, speed, and verbosity are canonical CHOICE fields: Up and Down move
between them, Left and Right or the wheel change the chosen one, and Enter or
a press on its value takes it to its next choice; a setting the model does not
offer is read-only. `R` refreshes the catalog and Escape returns to the
transcript. The fields go to a rich terminal as `FIELD` controls. The runtime
rejects selection changes while a run or approval review is active.

## Request Behavior

Codex reuses Akashic's native Responses engine. Account-backed requests add the
ChatGPT account header and honest Akashic originator/session metadata. The
selected catalog entry controls model instructions and whether the body uses
the exact Responses Lite projection. Tool calls still pass through the Agent's
tool gateway, Desk's policy and approval, and applet-owned capability handlers.

## Trust And Live Network

Both hosts, `auth.openai.com` and `chatgpt.com`, verify against the machine's
[global root set](../../../net/web-roots.md): the NSS roots Desk registers with
the [machine trust registry](../../../net/tls-trust-registry.md) from its
origin before it freezes the registry, once, before exposing external I/O.
The live profiles that run without Desk declare a place over the boot volume
and register the set themselves before they freeze. The provider registers no
anchor of its own, and the Codex source never installs or replaces a machine
bundle. A scoped anchor binds its host exclusively, so a pin for either host
would take the place of the root set for it.

The root set changes with NSS releases, through the reviewed refresh its
document describes; signed updates and rollback protection remain release
work. MegaPad permits an unusable non-leaf certificate to be ignored only after
its TLS entry bounds are validated. The leaf must parse, and every certificate
required to reach a trusted root must remain supported and valid.

`codex-live-tls` is an opt-in credential-free live profile that authenticates
both hosts without sending HTTP, a device code, a token, or an API key.
`codex-live-auth` performs the native device-code request and continues polling;
`desktop-codex-live` is the networked watchable Desk environment. All live
profiles require an explicitly supplied `--nic` (`slirp`, or `tap:IFNAME` for a
TAP device); normal profiles attach no real network.

The KDOS transport uses MegaPad's standard public ClientHello profile:
TLS 1.3 AES-128-GCM/SHA-256, X25519, HTTP/1.1 ALPN, and the one signature
scheme the native certificate path fully verifies. MegaPad's private hybrid
ML-KEM profile is never offered to these hosts. Failed opens preserve both the
provider-neutral transport error and the native TLS phase code for diagnosis.

## Verification

All normal profiles are native and offline:

- `codex-auth` covers device authorization, exchange, claims, refresh,
  cancellation, logout, zeroization, and stack balance, with a device
  authorization ID of 600 bytes and token responses of 40 KB, past the 512
  bytes and 32 KiB the login once held.
- `codex-catalog` covers request headers, parse/filter/sort, all run
  settings, ordinary and Lite projection, malformed recovery, and exact
  one-shot 401 retry. It also covers designations: each designated model's
  configuration, the selection's configuration left byte for byte as it was,
  and designations the catalog does not offer.
- `codex-source` also checks that the Codex headers follow a session's own
  configuration.
- `test_codex_catalog_bounds.py` runs natively: a catalog of 20 models, each
  with 10 efforts and 6 tiers, longer texts and instructions, about 640 KB in
  all, and a bearer token past the head buffer's first 1 KiB, taken whole.
- `codex-source` covers complete source/provider/catalog ownership and cleanup,
  proves source construction has no trust side effect, and verifies both exact
  Codex scopes without parent/suffix expansion after composition.
- `agent-device-ui` covers the full account/settings interaction using the
  renderer-free applet source under `tui/applets/agent/providers/devtools/`.
- `desktop-codex` boots all applets with the real Codex source in signed-out
  production shape.

Agent/Desk hardening also has an offline acceptance gate. A change is not
complete merely because a provider can return text:

- `agent` verifies that offline, scripted, and remote provider provenance is
  explicit metadata rather than an inference from provider IDs.
- `agent-applet-capabilities` verifies the bounded, idempotent observation
  descriptors exported by Pad and File Explorer, including exact IDs, effects,
  target requirements, result schemas, and size limits.
- `agent-access` freezes the three Desk access-preset budgets and effects, then
  proves that an exact target pin wins when a foreign instance registers the
  same operation ID first.
- `agent-security` exercises reviewed-action audit envelopes, recursively typed
  canonical operand fingerprints, same-payload type mutation before and after
  approval, durable approval failure, queued and approval-state teardown,
  cancellation races, event capacity, and idle provider failures.
- `agent-layout-ui` loads a durable pathological transcript and requires hard
  newlines, long soft wrapping, wide Unicode, visual-row scrolling, bottom
  anchoring, and resize reflow without dropped text.
- `agent-ui` requires unmistakable demo/provider/access identity, an honest
  empty-send error, provider-review details, a review dialog that keeps F6
  locked until its last row has been shown and locks again when the review
  changes, denial, cancellation, recovery, and transcript preservation across
  resize.
- `desktop-agent-hardening` drives Assist, Read only, and Chat only through the
  visible Access menu; validates each run's exact frozen operation set, flags,
  effects, and budgets; requires bounded multi-turn history made solely of
  same-run user/assistant pairs, structured local review details, approved and
  denied writes, rejection of capabilities outside the facet, ordinary chat
  with an empty tool facet, and conversation continuity after the Agent lens is
  closed and relaunched.
- `agent-device-ui` requires the selected model and reasoning choice to remain
  visible after the settings panel closes. `agent-persistence` retains the
  interrupted-run/reopen gate, and `openai-provider` exercises remote-provider
  provenance plus transport, tool, retry, and cancellation behavior.

These deterministic profiles must pass before a live run is useful evidence.
They deliberately use no network or account credential and do not substitute
for the live service gate below.

Live TAP runs have authenticated both source-pinned hosts and issued a real
device code from the native guest. During the first watched browser completion,
Desk stopped polling because MegaPad's 64-bit `MS@` reconstruction wrapped at
65.536 seconds. The BIOS fix and byte-complete clock regressions are present;
that interrupted run did not establish a guest token or account state.

The remaining live gate starts by repeating the watched login with the corrected
clock. It then requires account/plan and live catalog verification, a text turn,
one applet read, one reviewed persistent write, cancellation, logout, and
capture redaction. Failure must remain explicit; there is no API-key fallback.
