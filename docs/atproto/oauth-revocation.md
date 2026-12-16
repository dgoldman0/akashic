<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AT Protocol token revocation with durable P-256 DPoP

`akashic/atproto/oauth-revocation.f` builds one token revocation request
(RFC 7009) for a session's access token, the way the AT public client signs
out, and reads the server's answer. The AT Protocol OAuth specification does
not name a revocation endpoint; RFC 8414 metadata may, and bsky.social's does.
The reference client (`@atproto/oauth-client`) signs out by posting the access
token there through its DPoP-bound fetch, with its `client_id`, and ignores
the answer. This module sends the same request; what to do with the answer is
the caller's, and the account owner ([account.md](account.md)) wipes the
session whatever it is.

The module keeps no state, reads no clock and owns no transport: the caller
binds a port to the sealed POST and drives it under its own deadline.

## Building

```forth
AT-OAUTH-REVOKE-INPUT-SIZE
AT-OAUTH-REVOKE-INPUT-CLEAR  ( input -- status )
AT-OAUTH-REVOKE-I.IAT  .VAULT  .CONFIG  .PROFILE  .SESSION  .NONCE-OWNER
AT-OAUTH-REVOKE-I.POST  .REQUEST-A  .REQUEST-CAP  .FORM-A  .FORM-CAP
AT-OAUTH-REVOKE-I.RESPONSE-A  .RESPONSE-CAP
AT-OAUTH-REVOKE-WORKSPACE-SIZE
AT-OAUTH-REVOKE-BUILD  ( input workspace -- status )
```

The caller fills the input with a trusted DPoP `iat`, the live credential
vault, the client configuration, a ready AT OAuth profile
([oauth-profile.md](oauth-profile.md)) with a revocation target, the opened
durable session whose access token is revoked, the authorization server's
issuer-bound nonce owner, a fresh POST (all zero, or `EMPTY` after
`OAUTH2-HTTP-POST-WIPE`) and its request, form and response arenas. The
input, workspace and every object are eight-byte-aligned and qualified as
caller spans before anything is written; once the POST is configured, the
objects and the workspace must lie apart from it and its arenas.

`BUILD` then:

1. takes the profile's revocation target, answering `S-ABSENT` when the
   server publishes none and `S-PROFILE` when the profile is not ready;
2. borrows the client selection and admits it as the profile's AT client,
   authenticating with `none`, with no client-authentication algorithm,
   DPoP-bound, and with a key binding that holds the DPoP role alone
   (`S-CONFIG` otherwise);
3. borrows the nonce for the profile's exact issuer (`S-NONCE` when the
   owner is missing, busy or another server's);
4. configures the POST for the revocation target and signs a proof with the
   durable key: method `POST`, the target's `htu`, the caller's `iat`, the
   nonce, and no `ath`, since a request to the authorization server presents
   no access token as its credential (`S-DPOP` when the proof cannot be
   made);
5. begins an `OAUTH2-HTTP-POST-KIND-REVOCATION` operation and writes the
   form while the session lends its access token: `token`, then
   `client_id` (`S-SESSION` when the session lends no token, `S-POST` when
   the form does not fit or the POST refuses it);
6. seals the POST with the proof as its `DPoP` header and no
   `Authorization`.

The POST is sealed and not started. The token travels in its form and
request arenas only, which the POST scrubs on every certain end; the
workspace holds the proof, the copied key binding and the borrowed client
view while `BUILD` runs, and is wiped on every return, including a caught
throw, which answers `S-INTERNAL`.

## Reading the answer

```forth
AT-OAUTH-REVOKE-ACCEPT  ( post profile nonce-owner -- outcome )
```

| Outcome | When |
|---|---|
| `AT-OAUTH-REVOKE-O-REVOKED` | the server answered 200, which RFC 7009 gives for a token it revoked and for one it no longer held; the body is not read |
| `AT-OAUTH-REVOKE-O-CHALLENGE` | a 400 or 401 carrying a `DPoP-Nonce`: the nonce replaces the owner's, so a request built next carries it |
| `AT-OAUTH-REVOKE-O-REFUSED` | any other answer, including 503, which RFC 7009 says leaves the token in place |
| `AT-OAUTH-REVOKE-O-UNANSWERED` | no answer: the connection failed, closed early or was cancelled, or the POST did not finish |

A nonce the owner cannot take makes a challenge a refusal. Whether to retry
after a challenge is the caller's: the account owner retries once.

## Statuses

| Status | Meaning |
|---|---|
| `AT-OAUTH-REVOKE-S-OK` | the POST is sealed and ready to start |
| `AT-OAUTH-REVOKE-S-INVALID` | an object or span is malformed, or overlaps the POST or its arenas |
| `AT-OAUTH-REVOKE-S-ABSENT` | the authorization server publishes no revocation endpoint |
| `AT-OAUTH-REVOKE-S-PROFILE` | the profile is not ready |
| `AT-OAUTH-REVOKE-S-CONFIG` | the client selection is not the profile's public DPoP-bound client |
| `AT-OAUTH-REVOKE-S-SESSION` | the session lent no access token |
| `AT-OAUTH-REVOKE-S-NONCE` | no nonce for this server could be borrowed |
| `AT-OAUTH-REVOKE-S-DPOP` | the proof could not be made |
| `AT-OAUTH-REVOKE-S-POST` | the POST was not fresh, or could not be configured, written or sealed |
| `AT-OAUTH-REVOKE-S-INTERNAL` | an impossible result or a caught throw |

## Qualification

The account owner's vertical (`local_testing/test_at_account_vertical.py`)
runs the module over a scripted network with deterministic proofs: the
requests' form, their proof's method, target, nonce and missing `ath`, a
nonce challenge and its retry, a refusal, a connection closed without an
answer, and a server that publishes no endpoint. The generic POST's
revocation kind has its own admission cases in
`local_testing/test_oauth2_http_post.py`.
