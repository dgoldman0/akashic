<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Bluesky account owner

`akashic/atproto/account.f` signs one person in to their Bluesky account,
keeps the session, renews it and signs out. It is the AT OAuth profile's
localhost client (see [oauth-client.md](oauth-client.md)): its `client_id` is
`http://localhost?scope=atproto%20transition%3Ageneric`, its redirect is
`http://127.0.0.1/`, and nothing is hosted.

Such a client is the AT Protocol OAuth specification's development
exception, set out in its "Localhost Client Development" section: a
`client_id` of `http://localhost` stands for a client with no metadata
document, whose redirects go to the loopback address. The specification
offers it for development, and bsky.social accepts it (checked 2026-12-04):
its consent page names the client `http://localhost` and marks it
unverified. A server that stopped accepting it would need the client's
metadata document hosted at an HTTPS address, and the only way in with
nothing hosted would then be an app password, which the specification plans
to retire.

The owner composes the AT OAuth library: identity and
discovery over HTTP resources, PAR with a durable P-256 DPoP key, the
authorization link, the authorization transaction's callback checks, the
token exchange and its refresh, grant admission, the durable session in the
credential vault, getSession over the XRPC exchange, and the token's
revocation at the server when the person signs out. A signed-in account
keeps a record in its folder, so that after a restart it opens its session
again with nothing asked but the keyring's passphrase.

## Signing in

```forth
ATACCT-BEGIN  ( identifier-a identifier-u now-ms account -- status )
ATACCT-TICK   ( now-ms account -- changed? )
ATACCT-LINK$  ( account -- a u )
ATACCT-ANSWER ( a u now-ms account -- status )
```

`BEGIN` takes what the person typed: a handle, with or without its `@`, or a
DID. Blanks around it are trimmed and a handle's letters are taken in lower
case. The phases then follow as `TICK` steps them:

| Phase | What happens |
| --- | --- |
| `ATACCT-FINDING` | The handle's `_atproto` DNS TXT record is asked of the machine's name server, and its `/.well-known/atproto-did` is fetched when DNS has no record or fails; then the DID document, the PDS's protected-resource metadata and its authorization server's metadata are fetched and checked. A DID works for any account. |
| `ATACCT-ASKING` | A fresh DPoP key is made in the vault, the client selection is bound to it, and the pushed authorization request goes out. A first refusal carrying a DPoP nonce is the nonce challenge; the sole retry sends a fresh proof under it. |
| `ATACCT-WAITING` | `LINK$` is the browser link. The request it names lasts as long as the server says (bsky.social: 299 seconds). |
| `ATACCT-FINISHING` | The code is exchanged for DPoP-bound tokens (with the same one nonce retry), the session seals them in the vault, and getSession confirms them and the DID. |
| `ATACCT-SIGNED-IN` | `HANDLE$`, `DID$` and `SESSION-END@` describe the account. |
| `ATACCT-OPENING` | A session saved before a restart is opened from the vault; see "Across a restart". |

The person approves in a browser, anywhere, and the browser then goes to
`http://127.0.0.1/?state=…&iss=…&code=…`. Nothing listens there, so the page
does not load and its address stays in the address bar. The person pastes
that whole address into `ANSWER`. Blanks are trimmed and the scheme may be
left off; the address must be the redirect this sign-in sent, followed by its
query, which goes to `O2CODE-ACCEPT-CALLBACK`. That checks the state and the
issuer: an address that is not this sign-in's answers `ATACCT-S-ANSWER` and
leaves the sign-in waiting, so the person can paste again; a denial ends it
with `ATACCT-R-DECLINED`. The code alone is not taken, since that would need
an entry that skips the state and issuer checks.

## Checking, renewing and signing out

```forth
ATACCT-CHECK     ( now-ms account -- status )
ATACCT-SIGN-OUT  ( server? account -- status )
ATACCT-CANCEL    ( account -- idle? )
```

`CHECK` asks getSession again. When the access token has lapsed by the
caller's clock, the refresh token renews it first, through the session's
claim, expose and commit protocol and `AT-OAUTH-TOKEN-PREPARE-REFRESH`. The
session lends the refresh token once; if the renewal then fails in any way,
the account signs out with `ATACCT-R-RENEWAL`, as the protocol requires. An
untrusted public client's session lasts at most two weeks: a check after
`SESSION-END@` signs out with `ATACCT-R-ENDED`.

Signing out first asks the session's server to revoke its access token, as
the AT Protocol reference client does: a form POST of the token and the
`client_id` to the revocation endpoint (RFC 7009) that the authorization
server's metadata names, with a DPoP proof under the server's nonce and no
Authorization header ([oauth-revocation.md](oauth-revocation.md)). It is
best effort. An answer that is a nonce challenge gets the sole retry under
the new nonce, and the asking gives up once a step's time, 30 seconds, has
passed since it began. The session's sealed tokens are then wiped and the
DPoP key revoked, whatever the server answered, so a token the server still
holds, bound to that key, can no longer be used from this machine. RFC 7009
lets a server that revokes an access token keep its refresh token; a public
client's refresh token is bound to the same key (RFC 9449), so it cannot be
used from here either.

The reason then says what the server did: `OUT-REVOKED` when it answered
200, which RFC 7009 gives for a token it revoked and for one it no longer
held; `OUT-REFUSED` for any other answer; `OUT-UNANSWERED` when no answer
came; `OUT-NO-ENDPOINT` when its metadata names no revocation endpoint; and
`OUT-UNASKED` when it was not asked, because the caller passed false for
`SERVER?` (Desk does while the clock is not set or no request can go out),
the session was opened after a restart and this run has not found its
servers again, or the request could not be made. The owner's own
sign-outs, after a refused renewal, at the session's end or for a lost
session, do not ask the server, and a sign-in that fails after its key was
made revokes the key without asking it.

`CANCEL` stops the step under way: a sign-in is abandoned, a renewal whose
token was already lent signs out, a claim not yet lent is aborted, and a
check otherwise goes back to signed in.

## Lending the session

A signed-in account lends its session to an XRPC exchange another component
owns, initialized and idle (`ATACCT-LEND ( exchange account -- status )`),
as its own getSession exchange uses it: the exchange is bound to the
account's vault, client configuration, profile and session, and leases its
ports through the account's binding, so the borrower's requests carry the
session's DPoP-bound token and reach the same network, while the
credentials stay in the account. The borrower addresses the account's PDS
by the origin the bound exchange names (`AT-XRPC-EXCHANGE-RESOURCE@`). A
post Streams sends is such a request.
The account keeps the exchanges it lent, in a table that grows with them,
until each is given back (`ATACCT-RETURN ( exchange account -- status )`),
which unbinds it; an exchange the borrower already unbound is forgotten.
Lending answers `SIGNED-OUT` when there is no session, `BUSY` while the
account is not simply signed in, as while it renews the session, and
`OFFLINE` while it holds no port binding; giving back answers `BUSY` while
a request still holds the exchange.

A sign-out, or a renewal that fails, unbinds each lent exchange before the
session is wiped. The account's next ticks wait, one tick at a time, for an
exchange a request still holds, so no lent exchange ever names a wiped
session; `ATACCT-FINI` refuses with `BUSY` while one does.

## Across a restart

Once getSession has confirmed a sign-in, the account writes a record in its
folder, the file `account`, replaced whole through a checked replacement
([vfs-replace.md](../utils/fs/vfs-replace.md)): the DID and handle, the
session's end, the vault records of the DPoP key and the session, the issuer
of the authorization server that granted it, and that server's last DPoP
nonce. The tokens and the key stay sealed in the vault. The record is plain:
a handle and a DID are public names, and the record identifiers already name
the vault's files. The nonce is kept because a token request needs one from
the server it goes to; a stale one draws the server's nonce challenge, and
the sole retry carries the fresh nonce.

`ATACCT-INIT` reads the record. With one, the account starts in
`ATACCT-OPENING`: `HANDLE$`, `DID$` and `SESSION-END@` describe it at once,
and its ticks open the session from the vault, a vault read each, the DPoP
key and then the session. Opening needs the keyring alone, not the network.
While the keyring is locked, opening waits with `ATACCT-R-LOCKED`, as a
sign-in does, and the vault's asking has marked the keyring wanted. Then the
account is signed in. A renewal claimed before the restart is given back,
since no token was lent; one whose refresh token was already lent signs out
with `ATACCT-R-RENEWAL`. A session whose records are gone or were sealed
under another keyring, as after the keyring was started over, is lost: the
account signs out with `ATACCT-R-LOST`. Another vault failure leaves the
account opening with `ATACCT-R-STORE` until a check asks again.

A check asked for while the session opens follows the opening. The first
check of an opened session finds the account again from its DID: the DID
document and its handle, the PDS's metadata and the authorization server's,
whose issuer must still be the one that granted the session, or the session
is lost. A handle that changed is written to the record.

Signing out removes the record first, so a restart finds no session. A
session not yet opened is then opened, waiting for the keyring if it must,
so that its sealed tokens can be wiped and its key revoked; one that cannot
be opened is left in the vault as it is. Its server is not asked, since no
check has found it again.

## The caller's part

Desk is the caller in the Desktop: it holds the owner in a part of its own
that it loads the first time the account is asked for, with its sheet and
prompts ([desk.md](../tui/applets/desk/desk.md)).  The statuses, phases and
reasons below live in `atproto/account-vocabulary.f`, which account.f
loads, so that what shows the account names them without the owner.

```forth
ATACCT-INIT   ( vfs root-a root-u keyring account -- status )
ATACCT-BIND!  ( service owner-id owner-gen bind-ctx bind-xt release-xt
                account -- status )
ATACCT-FINI   ( account -- status )
```

The caller lends a volume and folder for the vault, the keyring the vault's
key comes from, its external I/O service with the owner identity the service
checks, and an HTTPS port binding as the HTTP resource contract states it (a
KDOS TLS lease's `KTLEASE-BIND` and `KTLEASE-RELEASE`, for example). Every
request goes out through that binding: the resources and posts take it, and
the XRPC exchange behind getSession leases its port from it too
(`AT-XRPC-EXCHANGE-PORTS!`). The
owner reads no clock but the monotonic one for step deadlines; the caller
passes calendar milliseconds, which proofs, tokens and the session's end are
stamped with. While the keyring is locked, the sign-in waits with
`ATACCT-R-LOCKED`: the vault asked the keyring for its key, and the keyring
says it is wanted, which Desk answers with its passphrase prompt. On a
machine with no keyring yet the vault has no key to name, so the sign-in
asks the keyring's resolver itself and waits the same way, and Desk has a
passphrase chosen.

Every network step is one external I/O operation: a handle's DNS query
through KDOS's DNS adapter to the name server the machine's network
configuration names, whose adapter and response arena come from the heap
for that exchange alone, since a response may take the largest message DNS
allows; every other request over HTTPS. Each tick makes at most one durable
vault write: a sealed write costs tens of millions of
instructions, and the caller's loop goes on between them. That is why
signing out is a phase of its own (`ATACCT-SIGNING-OUT`) and a renewal claims
and lends its token on separate ticks.

The objects a sign-in works with live in one heap block, taken when the
sign-in begins and kept while signed in; it is wiped before it is freed. The
request and response arenas are the caller's bound for one exchange (8 KiB of
request, 16 KiB of response); a resource's body grows within half the free
heap.

## Statuses and reasons

`ATACCT-PHASE@` and `ATACCT-REASON@` say where the account is and why the
last attempt stopped: `NOT-FOUND`, `SERVER`, `NETWORK`, `DECLINED`, `GRANT`
(the server granted another account than the one asked for, or less than
`atproto`), `RENEWAL`, `ANSWER`, `STORE`, `LOCKED`, `MEMORY`, `ENDED` and
`LOST` (a session saved before a restart could not be opened). After the
person signs out of a session, the reason says what its server did:
`OUT-REVOKED`, `OUT-REFUSED`, `OUT-UNANSWERED`, `OUT-NO-ENDPOINT` or
`OUT-UNASKED` (see above). `ATACC.DETAIL` keeps the lower status of the
last failure for diagnosis.

## Not yet

Signing in needs a browser beside the machine: the person opens the link
there and brings the address the browser ends on back. On the PC, MegaPad's
viewer copies the link from the screen and pastes the address into Desk's
prompt. A device has no browser beside it, so sign-in on hardware waits for
a browser inside the machine, whose redirect to `127.0.0.1` then lands on
the device itself.

Each sign-in makes a new key record and a new session record, and the vault
keeps a revoked record as a tombstone, so records accumulate by two per
sign-in. The vault has no delete by design: a tombstone keeps an old record
from being taken for the current one, and a record identifier is never used
again. A sign-in uses a DPoP key of its own, as a session's key should not
outlive the session.

## Qualification

`local_testing/test_at_account_vertical.py` runs the owner over a scripted
network, with the TLS adapter's port wired to a scripted server and
deterministic proofs: a handle typed with an `@`, blanks and capitals, on a
machine with no keyring until the sign-in asks for one; the nonce challenge
on both PAR and token requests; three wrong pastes and the
right one; a check; the session lent to a borrower's exchange, lent again,
given back and lent once more, which the refused renewal's sign-out
unbinds before it wipes the session, after which there is none to lend;
a renewal and a refused renewal; a denial; another
account's grant; a DID as identifier; a handle that only DNS verifies, as
bsky.app is, which signs in by handle with no HTTPS request for it, the
name server scripted too; the record written once the sign-in
is confirmed; a restart with the keyring locked, which shows the saved
account at once and waits for the keyring, then opens the session with no
request; the first check after it, which finds the account again from its
DID and renews the lapsed token; a restart with the keyring unlocked, which
opens without asking; a check after the session's two weeks, which signs
out and removes the record; a handle whose HTTPS address knows no account,
stopped after one request; a DID whose handle does not verify, as far as
its link; and signing out of a session saved before a restart and not yet
opened, which removes the record at once and wipes the session once the
keyring is unlocked without asking the server, after which the account set
up again finds nothing saved. Signing out of a signed-in session asks its
server first: after a nonce challenge the server takes the retry, both
requests carrying the access token, the `client_id` and a proof made for
the endpoint with no `ath`, sent before the session is wiped; a server that
refuses with 503 and one that closes the connection without an answer are
each asked once, and signing out goes on; a server whose metadata names no
revocation endpoint is not asked. Each stage stays within 180,000,000
steps. It passed in 141.3 seconds with a peak of 227 MiB.

Desk with Streams signs in end to end in the `account-signin` journey
(`physical_desktop_acceptance.py --applet account-signin`), over a recorded
network the composition lends Desk's account (`local_testing/
account-recorded.f`): Alt+B, a handle typed, a new keyring's passphrase
twice, the link read from the sheet's rows, the browser's address pasted,
the sheet saying the account is signed in until the session's end, then
Sign out, which asks the recorded authorization server, publishing a
revocation endpoint, to end the session, and the sheet saying the account
is signed out and that the server accepted the request. It passed in 154.1
seconds with a peak of 1,441 MiB.
