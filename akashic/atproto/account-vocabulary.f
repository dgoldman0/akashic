\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  account-vocabulary.f - the Bluesky account owner's statuses, phases
\  and reasons
\ =====================================================================
\  The words account.f answers with and reports, apart from the owner,
\  so that what shows the account, such as Desk's sheet, names them
\  without loading the owner.
\ =====================================================================

PROVIDED akashic-at-acct-vocab

0 CONSTANT ATACCT-S-OK
1 CONSTANT ATACCT-S-INVALID
2 CONSTANT ATACCT-S-BUSY         \ another step is under way, or wrong phase
3 CONSTANT ATACCT-S-NOMEM
4 CONSTANT ATACCT-S-OFFLINE      \ no I/O service or port binding lent
5 CONSTANT ATACCT-S-ANSWER       \ that address is not this sign-in's
6 CONSTANT ATACCT-S-SIGNED-OUT   \ no session to lend

\ Phases.
0 CONSTANT ATACCT-SIGNED-OUT
1 CONSTANT ATACCT-FINDING
2 CONSTANT ATACCT-ASKING
3 CONSTANT ATACCT-WAITING
4 CONSTANT ATACCT-FINISHING
5 CONSTANT ATACCT-SIGNED-IN
6 CONSTANT ATACCT-CHECKING
7 CONSTANT ATACCT-SIGNING-OUT   \ wiping the session, then the key
8 CONSTANT ATACCT-OPENING       \ opening a session saved before a restart

\ Why the last attempt stopped, or what a waiting step waits for.
0  CONSTANT ATACCT-R-NONE
1  CONSTANT ATACCT-R-NOT-FOUND   \ no such account, or its server unknown
2  CONSTANT ATACCT-R-SERVER      \ the server refused or answered wrongly
3  CONSTANT ATACCT-R-NETWORK     \ the network failed or timed out
4  CONSTANT ATACCT-R-DECLINED    \ the person declined in the browser
5  CONSTANT ATACCT-R-GRANT       \ another account, or less than asked
6  CONSTANT ATACCT-R-RENEWAL     \ renewal refused: signed out
7  CONSTANT ATACCT-R-ANSWER      \ a pasted address not of this sign-in
8  CONSTANT ATACCT-R-STORE       \ the vault failed
9  CONSTANT ATACCT-R-LOCKED      \ waiting for the keyring's passphrase
10 CONSTANT ATACCT-R-MEMORY      \ no memory
11 CONSTANT ATACCT-R-ENDED       \ the two-week session ended
12 CONSTANT ATACCT-R-LOST        \ a saved session could not be opened
\ What signing out found at the session's server; this machine wipes the
\ session and revokes its key whatever the server did.
13 CONSTANT ATACCT-R-OUT-REVOKED      \ the server took the revocation
14 CONSTANT ATACCT-R-OUT-REFUSED      \ the server refused it
15 CONSTANT ATACCT-R-OUT-UNANSWERED   \ no answer came in a step's time
16 CONSTANT ATACCT-R-OUT-NO-ENDPOINT  \ the server publishes no endpoint
17 CONSTANT ATACCT-R-OUT-UNASKED      \ the server was not asked
