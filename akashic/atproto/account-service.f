\ =====================================================================
\  account-service.f - the Bluesky account as Desk lends it
\ =====================================================================
\  Desk holds the Bluesky account owner (account.f) and its sign-in
\  sheet.  An applet borrows this service from Desk's endpoint under
\  ATAS-ID$ and asks it to show the sheet; the sheet, its prompts and
\  the owner stay Desk's.  The service holds no account state and
\  grants nothing: it only carries the request.
\
\  Public API:
\    ATAS-ID$   ( -- a u )        the service's id at Desk's endpoint
\    ATAS-SIZE  ( -- u )
\    ATAS-INIT  ( open-xt context service -- )
\    ATAS-OPEN  ( service -- )    ask the holder to show the sheet
\
\  OPEN-XT ( context -- ) only records the request: the holder shows
\  the sheet from its own loop, once the asking applet's callback has
\  returned.
\ =====================================================================

PROVIDED akashic-at-acct-service

: ATAS-ID$  ( -- a u )  S" org.akashic.atproto.account" ;

0 CONSTANT _ATAS-OPEN-XT
8 CONSTANT _ATAS-CONTEXT
16 CONSTANT ATAS-SIZE

: ATAS-INIT  ( open-xt context service -- )
    TUCK _ATAS-CONTEXT + !  _ATAS-OPEN-XT + ! ;

: ATAS-OPEN  ( service -- )
    DUP _ATAS-CONTEXT + @ SWAP _ATAS-OPEN-XT + @ EXECUTE ;
