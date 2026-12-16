\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  change-feed.f - The change-feed contract
\ =====================================================================
\  org.akashic.interop.change-feed.v1.  A change feed is an observation
\  an owner publishes: it lists what changed in one resource the owner
\  holds, after a cursor, and its owner may hold a request open until
\  the next change commits.  A Practice's script follows one through the
\  script runner (runtime/scripts/runner.f), which keeps the cursor and
\  checks every answer against this contract, so the runner names no
\  owner.  A feed is an ordinary operation that any Practice may grant
\  or withhold, and its owner states its largest result as for any.
\
\  Its input is a map: the owner's scope key, naming the one resource
\  the feed follows, which a Practice's scope fills, with the keys of
\  that resource's exact state where the owner needs them; and
\    after   a cursor, or null for the start of the owner's sequence;
\    limit   the most changes to answer, a whole number; 0 asks where the
\            feed ends, and is answered at once with no change;
\    wait    true to hold the request, while nothing follows the cursor,
\            until a change commits.
\  Its answer is a map of four keys:
\    changes  at most limit changes, oldest first, each a map;
\    next     the cursor to follow from: at or after the last change's
\             at, or where the request started when there is none;
\    end      the cursor after the last change the owner holds, where
\             the feed ends now;
\    gap      true when the owner no longer keeps changes after after.
\  A change names its kind, a name by the place-name rule such as added;
\  at, its cursor, after which the changes that follow it come; the
\  exact locator of the resource it concerns, under resource, and that
\  resource's domain revision with the change, under domain_revision,
\  the keys exact-version.f defines; and beside them the owner's own
\  short summary fields.  A cursor is an integer or a string that only
\  its owner reads: a place in the owner's own sequence, never a
\  storage address.
\
\  With wait true and nothing after the cursor, the owner answers
\  CBUS-S-ACCEPTED and completes the request once a change commits, as
\  the request bus lets an observation do.  It completes a request it
\  holds as cancelled when its asker cancels it, which it learns from
\  CBR-CANCEL-REQUESTED?, and before it closes.
\
\  An owner builds its operation's schemas from the contract's fields:
\  CFEED-INPUT-FIELDS writes the three of the input, before which or
\  after which the owner adds its scope key's; CFEED-CHANGE-FIELDS the
\  four of a change, beside the owner's summary fields; and
\  CFEED-ANSWER-SCHEMA makes the answer's map over the owner's change
\  map.  The schemas take what the plain JSON codec reads, so an Agent's
\  preset may hold a feed too.  A consumer reads a request with
\  CFEED-REQUEST and checks an answer with CFEED-CHECK.
\
\  Public API:
\    CFEED-CONTRACT$       ( -- a u )
\    CFEED-AFTER$ CFEED-LIMIT$ CFEED-WAIT$           ( -- a u )
\    CFEED-CHANGES$ CFEED-NEXT$ CFEED-END$ CFEED-GAP$ ( -- a u )
\    CFEED-KIND$ CFEED-AT$                           ( -- a u )
\    CFEED-INPUT-N CFEED-CHANGE-N CFEED-ANSWER-N     ( -- n )
\    CFEED-INPUT-FIELDS    ( fields -- )
\    CFEED-CHANGE-FIELDS   ( fields -- )
\    CFEED-ANSWER-SCHEMA   ( change-schema most fields list schema -- )
\    CFEED-REQUEST         ( args -- after limit wait? )
\    CFEED-CHECK           ( answer limit -- ior )
\ =====================================================================

PROVIDED akashic-interop-change-feed

REQUIRE schema.f
REQUIRE schema-common.f
REQUIRE exact-version.f
REQUIRE resource.f
REQUIRE ../utils/fs/place-name.f

: CFEED-CONTRACT$  ( -- a u ) S" org.akashic.interop.change-feed.v1" ;

\ The keys of a request, of an answer and of a change.  A change names
\ the resource it concerns under XVER-RESOURCE$ and its revision under
\ XVER-REVISION$.
: CFEED-AFTER$    ( -- a u ) S" after" ;
: CFEED-LIMIT$    ( -- a u ) S" limit" ;
: CFEED-WAIT$     ( -- a u ) S" wait" ;
: CFEED-CHANGES$  ( -- a u ) S" changes" ;
: CFEED-NEXT$     ( -- a u ) S" next" ;
: CFEED-END$      ( -- a u ) S" end" ;
: CFEED-GAP$      ( -- a u ) S" gap" ;
: CFEED-KIND$     ( -- a u ) S" kind" ;
: CFEED-AT$       ( -- a u ) S" at" ;

\ How many fields of each map the contract fixes.
3 CONSTANT CFEED-INPUT-N
4 CONSTANT CFEED-CHANGE-N
4 CONSTANT CFEED-ANSWER-N

\ The contract's own schemas, made once as the module loads and never
\ changed after: owners' fields borrow them.
CREATE _CFEED-CURSOR-S CS-SIZE ALLOT     \ a cursor: an integer or a string
CREATE _CFEED-AFTER-S CS-SIZE ALLOT      \ null, or a cursor
CREATE _CFEED-LIMIT-S CS-SIZE ALLOT      \ a whole number
CREATE _CFEED-BOOL-S CS-SIZE ALLOT
CREATE _CFEED-KIND-S CS-SIZE ALLOT       \ a name's text
CREATE _CFEED-RESOURCE-S CS-SIZE ALLOT   \ a resource's locator
CREATE _CFEED-REVISION-S CS-SIZE ALLOT   \ a domain revision, from 1
\ The check's answer: its four keys, its changes a list of maps of any
\ keys, whose own keys the check reads one by one.
CREATE _CFEED-OPEN-S CS-SIZE ALLOT
CREATE _CFEED-LIST-S CS-SIZE ALLOT
CREATE _CFEED-SHELL-F CS-FIELD-SIZE CFEED-ANSWER-N * ALLOT
CREATE _CFEED-SHELL-S CS-SIZE ALLOT

\ Makes FIELD the required field of key A U, of SCHEMA.
: _CFEED-FIELD  ( key-a key-u schema field -- )
    >R R@ CS-FIELD-SIZE 0 FILL CSF-F-REQUIRED R@ CSF.FLAGS !
    R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R> CSF.KEY-A ! ;

\ Makes SCHEMA the closed map of the N fields at FIELDS.
: _CFEED-MAP  ( fields n schema -- )
    >R R@ CS-INIT CV-T-MAP R@ CS-ALLOW! DUP R@ CS-MAX-LEN!
    R@ CS.FIELD-N ! R> CS.FIELDS ! ;

\ Field I of the fields at FIELDS.
: _CFEED-NTH  ( i fields -- field ) SWAP CS-FIELD-SIZE * + ;

: _CFEED-SCALARS  ( -- )
    CV-T-INT CS-TYPE-BIT CV-T-STRING CS-TYPE-BIT OR
        DUP _CFEED-CURSOR-S DUP CS-INIT CS-ALLOW-MASK!
    CV-T-NULL CS-TYPE-BIT OR _CFEED-AFTER-S DUP CS-INIT CS-ALLOW-MASK!
    _CFEED-LIMIT-S CSC-NONNEG-INT!
    _CFEED-BOOL-S CSC-BOOL!
    PLACE-NAME-MAX _CFEED-KIND-S CSC-UTF8!
    _CFEED-RESOURCE-S CS-INIT CV-T-RESOURCE _CFEED-RESOURCE-S CS-ALLOW!
    IRES-VFS-URI-MAX _CFEED-RESOURCE-S CS-MAX-LEN!
    _CFEED-REVISION-S CSC-POSITIVE-REVISION! ;

\ The answer the check reads first: four keys, its changes maps of any
\ keys.
: _CFEED-SHELL  ( -- )
    _CFEED-OPEN-S CS-INIT CV-T-MAP _CFEED-OPEN-S CS-ALLOW!
    _CFEED-LIST-S CS-INIT CV-T-LIST _CFEED-LIST-S CS-ALLOW!
    _CFEED-OPEN-S _CFEED-LIST-S CS.ITEM !
    CFEED-CHANGES$ _CFEED-LIST-S 0 _CFEED-SHELL-F _CFEED-NTH _CFEED-FIELD
    CFEED-NEXT$ _CFEED-CURSOR-S 1 _CFEED-SHELL-F _CFEED-NTH _CFEED-FIELD
    CFEED-END$ _CFEED-CURSOR-S 2 _CFEED-SHELL-F _CFEED-NTH _CFEED-FIELD
    CFEED-GAP$ _CFEED-BOOL-S 3 _CFEED-SHELL-F _CFEED-NTH _CFEED-FIELD
    _CFEED-SHELL-F CFEED-ANSWER-N _CFEED-SHELL-S _CFEED-MAP ;

_CFEED-SCALARS
_CFEED-SHELL

\ ---------------------------------------------------------------------
\  An owner's schemas
\ ---------------------------------------------------------------------

\ Writes the contract's fields of a request into FIELDS, CFEED-INPUT-N
\ of them: after, limit and wait, each required.  The owner adds its
\ scope key's field, and those of its exact state where it needs them,
\ and makes the closed map of them all.
: CFEED-INPUT-FIELDS  ( fields -- )
    >R
    CFEED-AFTER$ _CFEED-AFTER-S 0 R@ _CFEED-NTH _CFEED-FIELD
    CFEED-LIMIT$ _CFEED-LIMIT-S 1 R@ _CFEED-NTH _CFEED-FIELD
    CFEED-WAIT$ _CFEED-BOOL-S 2 R> _CFEED-NTH _CFEED-FIELD ;

\ Writes the contract's fields of a change into FIELDS, CFEED-CHANGE-N
\ of them: kind, at, resource and domain_revision, each required.  The
\ owner adds its summary fields and makes the closed map of them all.
: CFEED-CHANGE-FIELDS  ( fields -- )
    >R
    CFEED-KIND$ _CFEED-KIND-S 0 R@ _CFEED-NTH _CFEED-FIELD
    CFEED-AT$ _CFEED-CURSOR-S 1 R@ _CFEED-NTH _CFEED-FIELD
    XVER-RESOURCE$ _CFEED-RESOURCE-S 2 R@ _CFEED-NTH _CFEED-FIELD
    XVER-REVISION$ _CFEED-REVISION-S 3 R> _CFEED-NTH _CFEED-FIELD ;

VARIABLE _CFAS-F
VARIABLE _CFAS-L

\ Makes SCHEMA the closed map of an answer whose changes CHANGE-SCHEMA
\ describes, at most MOST of them in one answer, the owner's own bound,
\ with FIELDS (CFEED-ANSWER-N fields) and LIST (CS-SIZE bytes), which the
\ owner keeps as long as the schema.
: CFEED-ANSWER-SCHEMA  ( change-schema most fields list schema -- )
    >R _CFAS-L ! _CFAS-F !
    _CFAS-L @ CS-INIT CV-T-LIST _CFAS-L @ CS-ALLOW!
    _CFAS-L @ CS-MAX-LEN! _CFAS-L @ CS.ITEM !
    CFEED-CHANGES$ _CFAS-L @ 0 _CFAS-F @ _CFEED-NTH _CFEED-FIELD
    CFEED-NEXT$ _CFEED-CURSOR-S 1 _CFAS-F @ _CFEED-NTH _CFEED-FIELD
    CFEED-END$ _CFEED-CURSOR-S 2 _CFAS-F @ _CFEED-NTH _CFEED-FIELD
    CFEED-GAP$ _CFEED-BOOL-S 3 _CFAS-F @ _CFEED-NTH _CFEED-FIELD
    _CFAS-F @ CFEED-ANSWER-N R> _CFEED-MAP ;

\ ---------------------------------------------------------------------
\  A request and its answer
\ ---------------------------------------------------------------------

\ The value at key A U of map M when it has type T, else 0.
: _CFEED-OF  ( a u m t -- v | 0 )
    >R CV-MAP-FIND DUP IF DUP CV-TYPE@ R@ <> IF DROP 0 THEN THEN R> DROP ;

\ What request ARGS asks: AFTER, its cursor value, or 0 for null; the
\ LIMIT of changes; and whether it waits.  A key the request lacks reads
\ as null, 0 and false.
: CFEED-REQUEST  ( args -- after limit wait? )
    >R
    CFEED-AFTER$ R@ CV-MAP-FIND DUP IF DUP CV-TYPE@ CV-T-NULL = IF DROP 0 THEN THEN
    CFEED-LIMIT$ R@ CV-T-INT _CFEED-OF DUP IF CV-DATA@ THEN
    CFEED-WAIT$ R> CV-T-BOOL _CFEED-OF DUP IF CV-DATA@ 0<> THEN ;

\ Whether change C carries the contract's own keys: a kind, a name by the
\ place-name rule; at, a cursor; resource; and domain_revision.  0, or
\ the schema error that refuses it.
: _CFEED-CHANGE?  ( c -- ior )
    >R
    CFEED-KIND$ R@ CV-MAP-FIND ?DUP 0= IF R> DROP CS-E-MISSING EXIT THEN
    DUP _CFEED-KIND-S CS-VALIDATE ?DUP IF NIP R> DROP EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ PLACE-NAME-VALID? 0= IF R> DROP CS-E-TYPE EXIT THEN
    CFEED-AT$ R@ CV-MAP-FIND ?DUP 0= IF R> DROP CS-E-MISSING EXIT THEN
    _CFEED-CURSOR-S CS-VALIDATE ?DUP IF R> DROP EXIT THEN
    XVER-RESOURCE$ R@ CV-MAP-FIND ?DUP 0= IF R> DROP CS-E-MISSING EXIT THEN
    _CFEED-RESOURCE-S CS-VALIDATE ?DUP IF R> DROP EXIT THEN
    XVER-REVISION$ R> CV-MAP-FIND ?DUP 0= IF CS-E-MISSING EXIT THEN
    _CFEED-REVISION-S CS-VALIDATE ;

\ Checks ANSWER, an owner's answer to a request for at most LIMIT
\ changes, against the contract: a map of exactly changes, next, end and
\ gap, with at most LIMIT changes, each a map carrying the contract's
\ own keys beside any of the owner's.  0, or the schema error that
\ refuses it: CS-E-TYPE, CS-E-MISSING, CS-E-UNKNOWN, CS-E-MIN, or
\ CS-E-LENGTH for more changes than were asked.
: CFEED-CHECK  ( answer limit -- ior )
    >R
    DUP 0= IF R> 2DROP CS-E-TYPE EXIT THEN
    DUP _CFEED-SHELL-S CS-VALIDATE-DEEP ?DUP IF NIP R> DROP EXIT THEN
    CFEED-CHANGES$ ROT CV-MAP-FIND
    DUP CV-LEN@ R> > IF DROP CS-E-LENGTH EXIT THEN
    DUP CV-LEN@ 0 ?DO
        I OVER CV-LIST-NTH _CFEED-CHANGE? ?DUP IF NIP UNLOOP EXIT THEN
    LOOP
    DROP 0 ;
