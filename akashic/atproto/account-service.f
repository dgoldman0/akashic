\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  account-service.f - the Bluesky account as Desk lends it
\ =====================================================================
\  Desk holds the Bluesky account owner (account.f) and its sign-in
\  sheet.  An applet borrows this service from Desk's endpoint under
\  ATAS-ID$ and asks it to show the sheet; the sheet, its prompts and
\  the owner stay Desk's.  The service holds no account state and
\  grants nothing: it carries the request to the holder, which decides.
\
\  It also carries a borrower's request for the signed-in session: the
\  holder lends the session to an XRPC exchange the borrower owns, which
\  the account binds to its session for the session's life, and the
\  borrower gives it back once done (account.f, ATACCT-LEND).  The
\  credentials never leave the account.  The holder names the signed-in
\  account's handle, so a borrower can say whose session it uses, and
\  its DID, which stays the account's when the handle changes.
\
\  Public API:
\    ATAS-ID$      ( -- a u )        the service's id at Desk's endpoint
\    ATAS-SIZE     ( -- u )
\    ATAS-INIT     ( open-xt context service -- )
\    ATAS-LENDER!  ( lend-xt return-xt handle-xt did-xt service -- )
\    ATAS-OPEN     ( service -- )    ask the holder to show the sheet
\    ATAS-LEND     ( exchange service -- status )
\    ATAS-RETURN   ( exchange service -- status )
\    ATAS-HANDLE$  ( service -- a u )  the handle, empty when signed out
\    ATAS-DID$     ( service -- a u )  the DID, empty when signed out
\
\  OPEN-XT ( context -- ) only records the request: the holder shows
\  the sheet from its own loop, once the asking applet's callback has
\  returned.  LEND-XT and RETURN-XT ( exchange context -- status ) answer
\  as ATACCT-LEND and ATACCT-RETURN do; HANDLE-XT and DID-XT ( context --
\  a u ).  A
\  holder that names no lender has no session to lend: ATACCT-S-SIGNED-OUT.
\ =====================================================================

PROVIDED akashic-at-acct-service

REQUIRE account-vocabulary.f

: ATAS-ID$  ( -- a u )  S" org.akashic.atproto.account" ;

 0 CONSTANT _ATAS-OPEN-XT
 8 CONSTANT _ATAS-CONTEXT
16 CONSTANT _ATAS-LEND-XT     ( holds: xt( exchange context -- status ) )
24 CONSTANT _ATAS-RETURN-XT   ( holds: xt( exchange context -- status ) )
32 CONSTANT _ATAS-HANDLE-XT   ( holds: xt( context -- a u ) )
40 CONSTANT _ATAS-DID-XT      ( holds: xt( context -- a u ) )
48 CONSTANT ATAS-SIZE

: ATAS-INIT  ( open-xt context service -- )
    DUP ATAS-SIZE 0 FILL
    TUCK _ATAS-CONTEXT + !  _ATAS-OPEN-XT + ! ;

: ATAS-LENDER!  ( lend-xt return-xt handle-xt did-xt service -- )
    TUCK _ATAS-DID-XT + !  TUCK _ATAS-HANDLE-XT + !
    TUCK _ATAS-RETURN-XT + !  _ATAS-LEND-XT + ! ;

: ATAS-OPEN  ( service -- )
    DUP _ATAS-CONTEXT + @ SWAP _ATAS-OPEN-XT + @ EXECUTE ;

: ATAS-LEND  ( exchange service -- status )
    DUP _ATAS-LEND-XT + @ ?DUP 0= IF 2DROP ATACCT-S-SIGNED-OUT EXIT THEN
    >R _ATAS-CONTEXT + @ R> EXECUTE ;

: ATAS-RETURN  ( exchange service -- status )
    DUP _ATAS-RETURN-XT + @ ?DUP 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    >R _ATAS-CONTEXT + @ R> EXECUTE ;

: ATAS-HANDLE$  ( service -- a u )
    DUP _ATAS-HANDLE-XT + @ ?DUP 0= IF DROP 0 0 EXIT THEN
    >R _ATAS-CONTEXT + @ R> EXECUTE ;

: ATAS-DID$  ( service -- a u )
    DUP _ATAS-DID-XT + @ ?DUP 0= IF DROP 0 0 EXIT THEN
    >R _ATAS-CONTEXT + @ R> EXECUTE ;
