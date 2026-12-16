\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  schedule-broker.f - Desk's broker for scheduled actions
\ =====================================================================
\  The broker starts the scheduled work a source hands over, and only
\  work a user approved.  It keeps the schedule permissions
\  (runtime/schedule-permission.f) in Desk's Practice filesystem, and
\  has a dispatch client (interop/scheduled-dispatch.f), which Desk lends
\  to the sources of scheduled work its Practice names; through it a
\  source asks for approvals, hands runs over, and follows them to their
\  end.  A handler for each kind of action starts that action's runs: the
\  component the Practice names for the action registers it through Desk
\  (SBRK-HANDLER+).
\
\  A run is checked when it is handed over and again when it starts: its
\  request must be well formed and match exactly a permission Desk's
\  Practice holds.  The broker then compiles the run's authority.  An
\  Agent run's comes from that permission alone, never from a chat
\  preset: a child of the Practice's root Context, a capability facet
\  with no entries, and a read-only Mandate with the permission's time
\  and disclosure limits and no tool budget.  A Practice script's run
\  comes from the script's rows in the Practice's policy, which the
\  permission's digest binds, through the compile Desk uses for an
\  agent's preset (SBRK-SCRIPTS!): a policy that has changed since the
\  approval refuses the run.  The broker hands the authority to the
\  handler's START in an authority record with its release word
\  (SDSP-AUTH-*).  The broker owns the run's child Context: it frees it
\  once START answers when the run did not start, and when the handler
\  gives it back with the release word after a run that started has
\  ended, so it learns of every run's end (SBRK-LENT counts the Contexts
\  it waits for).
\
\  The script runner also asks, through the client, for the authority
\  under which it watches each trigger of an approved script: Desk
\  compiles it only while the script's permission stands, and lends its
\  child Context until the runner gives it back.
\
\  A run that names a document holds it only while it starts.  The
\  broker attaches the document through its owner with the root Context,
\  by the word Desk sets (SBRK-OWNERS!), lets the run's facet describe
\  and take a snapshot of that one document, and lends the handler's
\  START a resource client for it.  Once START answers, the broker
\  releases the document; one its owner will not release yet is asked
\  again each tick.  A document whose approved version is gone stops the
\  run for review, and one that cannot be attached blocks it.
\
\  Each handler runs one thing at a time.  A run its handler cannot start
\  yet waits in the broker, in the order runs were handed over, and the
\  handler keeps its place in line so nothing else goes first.  Each tick
\  starts the first waiting run of each action once that action's handler
\  is idle, checking it again, so revoking or changing its permission
\  meanwhile stops it.
\
\  The broker remembers the runs of this session until their source
\  hears how they ended; the handler keeps the record of each run it
\  started, and each handler is asked in turn about a run the broker no
\  longer remembers.
\  Revoking a permission cancels the runs in flight under it, and closing
\  the broker cancels every run in flight; Desk's shutdown question names
\  what is in flight (SBRK-IN-FLIGHT).
\
\  Approvals wait for Desk's user in the order they were asked for.  Desk
\  shows the oldest, with the reason the handler says it could not run
\  it, and the user's answer grants the permission or refuses it.  An
\  approval asked for again for the same schedule withdraws the one
\  before.
\
\  The broker is caller-serialized; Desk calls it from its own loop.
\
\  Public API:
\    SBRK-SIZE          ( -- bytes )
\    SBRK-INIT          ( place head context broker -- status )
\    SBRK-FINI          ( broker -- )
\    SBRK-VALID?        ( broker -- flag )
\    SBRK-STORE         ( broker -- store )
\    SBRK-CLIENT        ( broker -- client )
\    SBRK-HANDLER+      ( action handler owner broker -- status )
\    SBRK-HANDLER-      ( action owner broker -- )
\    SBRK-OWNERS!       ( xt context broker -- )
\    SBRK-SCRIPTS!      ( compile-xt say-xt context broker -- )
\    SBRK-TICK          ( broker -- )
\    SBRK-ASKING        ( broker -- id request | 0 0 )
\    SBRK-ANSWER        ( id allowed? now broker -- status )
\    SBRK-VET           ( request broker -- reason|0 )
\    SBRK-SAY-HELD      ( request index append context broker -- kind )
\    SBRK-REVOKE        ( rid broker -- status )
\    SBRK-IN-FLIGHT     ( action broker -- flag )
\    SBRK-ACTIVE?       ( broker -- flag )
\    SBRK-LENT          ( broker -- n )
\    SBRK-LABEL         ( rid broker -- address length )
\    SBRK-NOW           ( -- now )
\ =====================================================================

PROVIDED akashic-desk-sched-broker

REQUIRE ../../../runtime/schedule-permission.f
REQUIRE ../../../runtime/context.f
REQUIRE ../../../runtime/practice-head.f
REQUIRE ../../../interop/policy.f
REQUIRE ../../../interop/mandate.f
REQUIRE ../../../interop/capability-facet.f
REQUIRE ../../../interop/resource-client.f
REQUIRE ../../../interop/scheduled-dispatch.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../utils/datetime.f

\ =====================================================================
\  The handlers
\ =====================================================================
\  A handler record (interop/scheduled-dispatch.f) is registered for an
\  action kind with the owner that registered it, which alone may
\  withdraw it: a row each, in a record table that grows with them.

 0 CONSTANT _SBX-ACTION
 8 CONSTANT _SBX-HANDLER
16 CONSTANT _SBX-OWNER
24 CONSTANT _SBX-SIZE

\ =====================================================================
\  The broker
\ =====================================================================

0x524B52424B524253 CONSTANT _SBRK-MAGIC     \ "SBRKBRKR"

  0 CONSTANT _SBRK-MAGIC-OFF
  8 CONSTANT _SBRK-SELF
 16 CONSTANT _SBRK-HEAD        \ the Practice head
 24 CONSTANT _SBRK-ROOT        \ its root Context
 32 CONSTANT _SBRK-LENT        \ child Contexts started runs hold
 40 CONSTANT _SBRK-RUNS        \ the first run, or 0
 48 CONSTANT _SBRK-ASKS        \ the first approval, or 0
 56 CONSTANT _SBRK-ASK-ID      \ the latest approval's id
\ Scratch while an authority is compiled.
 64 CONSTANT _SBRK-CHILD
 72 CONSTANT _SBRK-P           \ the permission
 80 CONSTANT _SBRK-Q           \ the request
 88 CONSTANT _SBRK-CLIENT
_SBRK-CLIENT SDSP-CLIENT-SIZE + CONSTANT _SBRK-RESPONSE   \ with no summary
_SBRK-RESPONSE 0 SDSP-RESPONSE-SIZE + CONSTANT _SBRK-MANDATE
_SBRK-MANDATE MAND-SIZE + CONSTANT _SBRK-FACET
\ A run's facet holds at most its document's describe and snapshot.
_SBRK-FACET 2 CFACET-BYTES + 7 + -8 AND CONSTANT _SBRK-AUTHORITY
_SBRK-AUTHORITY SDSP-AUTHORITY-SIZE + CONSTANT _SBRK-HANDLERS
_SBRK-HANDLERS RTAB-SIZE + CONSTANT _SBRK-STORE
_SBRK-STORE SPERM-SIZE + CONSTANT _SBRK-OWNERS-XT
_SBRK-OWNERS-XT 8 + CONSTANT _SBRK-OWNERS-CX
_SBRK-OWNERS-CX 8 + CONSTANT _SBRK-RELEASING   \ documents to release again
_SBRK-RELEASING 8 + CONSTANT _SBRK-DOC         \ the document of the run starting
\ Desk's compile of a script's authority, its words for what a script
\ holds, and their context.
( kind: sbrk-compile xt( request trigger authority context -- outcome reason ) )
( kind: sbrk-say xt( request index append context desk-context -- held ) )
_SBRK-DOC 8 + CONSTANT _SBRK-COMPILER-XT  ( holds: sbrk-compile )
_SBRK-COMPILER-XT 8 + CONSTANT _SBRK-SAYER-XT  ( holds: sbrk-say )
_SBRK-SAYER-XT 8 + CONSTANT _SBRK-COMPILER-CX
_SBRK-COMPILER-CX 8 + CONSTANT _SBRK-SFACET    \ the facet it compiled last, or 0
_SBRK-SFACET 8 + CONSTANT SBRK-SIZE

: _SBRK.MAGIC     ( broker -- a ) _SBRK-MAGIC-OFF + ;
: _SBRK.SELF      ( broker -- a ) _SBRK-SELF + ;
: _SBRK.HEAD      ( broker -- a ) _SBRK-HEAD + ;
: _SBRK.ROOT      ( broker -- a ) _SBRK-ROOT + ;
: _SBRK.LENT      ( broker -- a ) _SBRK-LENT + ;
: _SBRK.RUNS      ( broker -- a ) _SBRK-RUNS + ;
: _SBRK.ASKS      ( broker -- a ) _SBRK-ASKS + ;
: _SBRK.ASK-ID    ( broker -- a ) _SBRK-ASK-ID + ;
: _SBRK.CHILD     ( broker -- a ) _SBRK-CHILD + ;
: _SBRK.P         ( broker -- a ) _SBRK-P + ;
: _SBRK.Q         ( broker -- a ) _SBRK-Q + ;
: SBRK-CLIENT     ( broker -- client ) _SBRK-CLIENT + ;
: _SBRK.RESPONSE  ( broker -- response ) _SBRK-RESPONSE + ;
: _SBRK.MANDATE   ( broker -- mandate ) _SBRK-MANDATE + ;
: _SBRK.FACET     ( broker -- facet ) _SBRK-FACET + ;
: _SBRK.AUTHORITY ( broker -- authority ) _SBRK-AUTHORITY + ;
: _SBRK.HANDLERS  ( broker -- table ) _SBRK-HANDLERS + ;
: SBRK-STORE      ( broker -- store ) _SBRK-STORE + ;
: _SBRK.OWNERS-XT ( broker -- a ) _SBRK-OWNERS-XT + ;
: _SBRK.OWNERS-CX ( broker -- a ) _SBRK-OWNERS-CX + ;
: _SBRK.RELEASING ( broker -- a ) _SBRK-RELEASING + ;
: _SBRK.DOC       ( broker -- a ) _SBRK-DOC + ;
: _SBRK.COMPILER-XT ( broker -- a ) _SBRK-COMPILER-XT + ;
: _SBRK.SAYER-XT  ( broker -- a ) _SBRK-SAYER-XT + ;
: _SBRK.COMPILER-CX ( broker -- a ) _SBRK-COMPILER-CX + ;
: _SBRK.SFACET    ( broker -- a ) _SBRK-SFACET + ;

: SBRK-VALID?  ( broker -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _SBRK.MAGIC @ _SBRK-MAGIC <> IF DROP 0 EXIT THEN
    DUP _SBRK.SELF @ = ;

\ The name a source that holds the broker's client gives schedule RID,
\ for the screens that show its permissions, or 0 0 (SDSP-LABEL).
: SBRK-LABEL  ( rid broker -- address length )
    DUP SBRK-VALID? 0= IF 2DROP 0 0 EXIT THEN
    SBRK-CLIENT SDSP-LABEL ;

\ The wall clock as the broker's screens take it: milliseconds since the
\ epoch, or -1 while the clock is not set.
: SBRK-NOW  ( -- now )
    DT-CLOCK-VALID? IF DT-NOW-MS ELSE -1 THEN ;

\ Desk's Practice.
: _SBRK-PRACTICE  ( broker -- rid ) _SBRK.HEAD @ PHEAD.ID ;

\ ---------------------------------------------------------------------
\  Registering handlers
\ ---------------------------------------------------------------------

: _SBRK-HROW  ( index broker -- row ) _SBRK.HANDLERS _SBX-SIZE RTAB-NTH ;

\ The index of ACTION's row, or -1.
: _SBRK-HINDEX  ( action broker -- index|-1 )
    DUP _SBRK.HANDLERS RTAB-COUNT@ 0 ?DO
        I OVER _SBRK-HROW _SBX-ACTION + @ 2 PICK = IF 2DROP I UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ The handler registered for ACTION, or 0.
: _SBRK-HANDLER-OF  ( action broker -- handler|0 )
    TUCK _SBRK-HINDEX DUP 0< IF 2DROP 0 EXIT THEN
    SWAP _SBRK-HROW _SBX-HANDLER + @ ;

VARIABLE _SBHA-ACTION  VARIABLE _SBHA-HANDLER  VARIABLE _SBHA-OWNER
VARIABLE _SBHA-B

\ Registers HANDLER for scheduled ACTION on behalf of OWNER, which alone
\ may withdraw it; OWNER registering again replaces its handler.  Desk
\ registers a handler only for the component its Practice names for the
\ action.  Refuses an action no handler runs, a record that is no
\ handler and an owner of 0 (INVALID), a closed broker (UNAVAILABLE) and
\ an action another owner holds (REFUSED); answers NOMEM when the rows
\ cannot grow.
: SBRK-HANDLER+  ( action handler owner broker -- status )
    _SBHA-B ! _SBHA-OWNER ! _SBHA-HANDLER ! _SBHA-ACTION !
    _SBHA-B @ SBRK-VALID? 0= IF SDSP-S-UNAVAILABLE EXIT THEN
    _SBHA-HANDLER @ SDSP-HANDLER-VALID? 0= _SBHA-OWNER @ 0= OR
    _SBHA-ACTION @ SACT-SCHEMA SACT-CLASS SACT-AUTOMATIC <> OR IF
        SDSP-S-INVALID EXIT
    THEN
    _SBHA-ACTION @ _SBHA-B @ _SBRK-HINDEX DUP 0< 0= IF
        _SBHA-B @ _SBRK-HROW
        DUP _SBX-OWNER + @ _SBHA-OWNER @ <> IF DROP SDSP-S-REFUSED EXIT THEN
        _SBHA-HANDLER @ SWAP _SBX-HANDLER + ! SDSP-S-OK EXIT
    THEN
    DROP
    _SBHA-B @ _SBRK.HANDLERS _SBX-SIZE RTAB-RESERVE IF SDSP-S-NOMEM EXIT THEN
    _SBHA-B @ _SBRK.HANDLERS RTAB-COUNT@
        _SBHA-B @ _SBRK.HANDLERS _SBX-SIZE RTAB-INSERT
    _SBHA-ACTION @ OVER _SBX-ACTION + !
    _SBHA-HANDLER @ OVER _SBX-HANDLER + !
    _SBHA-OWNER @ SWAP _SBX-OWNER + !
    SDSP-S-OK ;

\ Withdraws OWNER's handler for ACTION.  A closed broker, an action with
\ no handler and another owner's handler are left as they are.
: SBRK-HANDLER-  ( action owner broker -- )
    DUP SBRK-VALID? 0= IF DROP 2DROP EXIT THEN
    ROT OVER _SBRK-HINDEX DUP 0< IF 2DROP DROP EXIT THEN     ( owner broker index )
    2DUP SWAP _SBRK-HROW _SBX-OWNER + @ 3 PICK <> IF 2DROP DROP EXIT THEN
    SWAP _SBRK.HANDLERS _SBX-SIZE RTAB-DELETE DROP ;

\ ---------------------------------------------------------------------
\  Calling the handlers
\ ---------------------------------------------------------------------

\ Each calls the word of the handler registered for an action, the
\ request's or the run's, at its slot (SDSP-H-WORD).

\ Why a run of ACTION is blocked when its handler is not there: the
\ Agent, or the script runner, is unavailable.
: _SBRK-ABSENT  ( action -- reason )
    SACT-SCRIPT-RUN = IF SACT-R-RUNNER ELSE SACT-R-AGENT-UNAVAILABLE THEN ;

: _SBRK-H-START  ( request authority source response broker -- status )
    4 PICK SDSP-R.ACTION @ SWAP _SBRK-HANDLER-OF
    SDSP-H-START SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    2DROP 2DROP SDSP-S-UNAVAILABLE ;

: _SBRK-H-STATUS-OF  ( key response action broker -- status )
    _SBRK-HANDLER-OF SDSP-H-STATUS SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    2DROP SDSP-S-UNAVAILABLE ;

: _SBRK-H-CANCEL-OF  ( key reason action broker -- status )
    _SBRK-HANDLER-OF SDSP-H-CANCEL SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    2DROP SDSP-S-UNAVAILABLE ;

: _SBRK-H-IDLE?  ( action broker -- flag )
    _SBRK-HANDLER-OF SDSP-H-IDLE SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    0 ;

: _SBRK-H-VET  ( request broker -- reason|0 )
    OVER SDSP-R.ACTION @ SWAP _SBRK-HANDLER-OF
    SDSP-H-VET SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    SDSP-R.ACTION @ _SBRK-ABSENT ;

\ The models a schedule may name, which the handler of Agent runs lists:
\ the one kind of action that names a model.
: _SBRK-H-MODELS  ( buffer capacity broker -- bytes status )
    SACT-AGENT-RUN SWAP _SBRK-HANDLER-OF
    SDSP-H-MODELS SDSP-H-WORD ?DUP IF EXECUTE EXIT THEN
    2DROP 0 SDSP-S-UNAVAILABLE ;

\ A run the broker does not remember is asked about of each handler in
\ turn, until one knows it: a run of an earlier session lives only in its
\ handler's store.  The answer is the first that knows it, UNKNOWN when
\ none does, and UNAVAILABLE when none could answer.
VARIABLE _SBHY-ANSWER

\ Takes one handler's STATUS into the answer; true when it knows the run.
: _SBRK-H-KNOWS?  ( status -- known? )
    DUP SDSP-S-UNAVAILABLE = IF DROP 0 EXIT THEN
    DUP _SBHY-ANSWER ! SDSP-S-UNKNOWN <> ;

\ The action of the handler in row INDEX.
: _SBRK-HACTION  ( index broker -- action ) _SBRK-HROW _SBX-ACTION + @ ;

\ How the run with dispatch KEY stands, into RESPONSE, as the handlers say.
: _SBRK-H-STATUS-ANY  ( key response broker -- status )
    SDSP-S-UNAVAILABLE _SBHY-ANSWER !
    DUP _SBRK.HANDLERS RTAB-COUNT@ 0 ?DO
        2 PICK 2 PICK I 3 PICK _SBRK-HACTION 3 PICK _SBRK-H-STATUS-OF
        _SBRK-H-KNOWS? IF DROP 2DROP _SBHY-ANSWER @ UNLOOP EXIT THEN
    LOOP
    DROP 2DROP _SBHY-ANSWER @ ;

\ Cancels the run with dispatch KEY for REASON, as the handlers can.
: _SBRK-H-CANCEL-ANY  ( key reason broker -- status )
    SDSP-S-UNAVAILABLE _SBHY-ANSWER !
    DUP _SBRK.HANDLERS RTAB-COUNT@ 0 ?DO
        2 PICK 2 PICK I 3 PICK _SBRK-HACTION 3 PICK _SBRK-H-CANCEL-OF
        _SBRK-H-KNOWS? IF DROP 2DROP _SBHY-ANSWER @ UNLOOP EXIT THEN
    LOOP
    DROP 2DROP _SBHY-ANSWER @ ;

\ ---------------------------------------------------------------------
\  Lists
\ ---------------------------------------------------------------------
\  Runs and approvals are allocated nodes whose first cell links the
\  next, in the order they came.

\ Appends NODE to the list whose first node the cell at LIST holds.
: _SBRK-APPEND  ( node list -- )
    0 2 PICK !
    BEGIN DUP @ ?DUP WHILE NIP REPEAT
    ! ;

\ Takes NODE off the list at LIST, if it is on it.
: _SBRK-UNLINK  ( node list -- )
    BEGIN DUP @ ?DUP WHILE                       ( node cell next )
        DUP 3 PICK = IF DROP SWAP @ SWAP ! EXIT THEN
        NIP
    REPEAT
    2DROP ;

\ =====================================================================
\  Runs
\ =====================================================================

1 CONSTANT _SBRK-QUEUED      \ waits to start; the broker holds its request
2 CONSTANT _SBRK-STARTED     \ the handler has it
3 CONSTANT _SBRK-ENDED       \ the broker ended it; its source has not heard

\ A run:
\    +0 next   +8 state   +16 outcome   +24 reason   +32 dispatch key
\   +64 permission RID   +96 its revision   +104 a copy of the request
\       while it waits, or 0   +112 its action
: _SBR.STATE       ( run -- a ) 8 + ;
: _SBR.OUTCOME     ( run -- a ) 16 + ;
: _SBR.REASON      ( run -- a ) 24 + ;
: _SBR.KEY         ( run -- key ) 32 + ;
: _SBR.PERMISSION  ( run -- rid ) 64 + ;
: _SBR.REVISION    ( run -- a ) 96 + ;
: _SBR.REQUEST     ( run -- a ) 104 + ;
: _SBR.ACTION      ( run -- a ) 112 + ;
120 CONSTANT _SBR-SIZE

\ The run with dispatch KEY, or 0.
: _SBRK-RUN  ( key broker -- run|0 )
    _SBRK.RUNS @
    BEGIN DUP WHILE
        2DUP _SBR.KEY RID= IF NIP EXIT THEN
        @
    REPEAT
    NIP ;

\ A run for REQUEST's dispatch key and permission, on no list; 0 when
\ memory ran out.
: _SBRK-NEW-RUN  ( request -- run|0 )
    _SBR-SIZE ALLOCATE IF 2DROP 0 EXIT THEN        ( request run )
    DUP _SBR-SIZE 0 FILL
    OVER SDSP-R.KEY OVER _SBR.KEY RID-COPY
    OVER SDSP-R.PERMISSION OVER _SBR.PERMISSION RID-COPY
    OVER SDSP-R.ACTION @ OVER _SBR.ACTION !
    SWAP SDSP-R.PERMISSION-REVISION @ OVER _SBR.REVISION ! ;

\ A copy of REQUEST, or 0 when memory ran out.
: _SBRK-COPY  ( request -- copy|0 )
    DUP SDSP-REQUEST-U DUP ALLOCATE IF DROP 2DROP 0 EXIT THEN
    DUP >R SWAP MOVE R> ;

\ Takes RUN off the list and frees it, with the request it holds.
: _SBRK-DROP  ( run broker -- )
    OVER SWAP _SBRK.RUNS _SBRK-UNLINK
    DUP _SBR.REQUEST @ ?DUP IF FREE THEN
    FREE ;

\ Fills RESPONSE with a run the broker ended: OUTCOME for REASON, under
\ the permission at PERMISSION and REVISION, with no run and no summary.
: _SBRK-END!  ( outcome reason permission revision response broker -- )
    _SBRK-PRACTICE OVER SDSP-P.PRACTICE RID-COPY
    TUCK SDSP-P.PERMISSION-REVISION !
    TUCK SDSP-P.PERMISSION RID-COPY
    DUP SDSP-P.RUN RID-CLEAR
    0 OVER SDSP-P.SUMMARY-U !
    TUCK SDSP-P.REASON ! SDSP-P.OUTCOME ! ;

\ Ends REQUEST's run before it started, into RESPONSE: OUTCOME for
\ REASON, under the permission the request names.
: _SBRK-REFUSE  ( request response outcome reason broker -- status )
    >R 3 PICK SDSP-R.PERMISSION 4 PICK SDSP-R.PERMISSION-REVISION @
    4 PICK R> _SBRK-END! 2DROP SDSP-S-ENDED ;

\ Fills RESPONSE with how the broker ended RUN.
: _SBRK-TELL  ( run response broker -- )
    >R >R
    DUP _SBR.OUTCOME @ OVER _SBR.REASON @ 2 PICK _SBR.PERMISSION
    3 PICK _SBR.REVISION @ R> R> _SBRK-END! DROP ;

\ Ends RUN, which waits, at the broker: OUTCOME for REASON.  Its
\ action's handler gives up its place in line.
: _SBRK-QUIT  ( run outcome reason broker -- )
    >R ROT
    TUCK _SBR.REASON ! TUCK _SBR.OUTCOME !
    _SBRK-ENDED OVER _SBR.STATE !
    DUP _SBR.KEY OVER _SBR.REASON @ ROT _SBR.ACTION @ R> _SBRK-H-CANCEL-OF DROP ;

\ Stops RUN for REASON: one waiting ends at the broker with OUTCOME, and
\ its action's handler cancels one started.
: _SBRK-STOP  ( run outcome reason broker -- )
    3 PICK _SBR.STATE @ DUP _SBRK-QUEUED = IF DROP _SBRK-QUIT EXIT THEN
    _SBRK-STARTED = IF
        >R NIP OVER _SBR.KEY SWAP ROT _SBR.ACTION @ R> _SBRK-H-CANCEL-OF DROP EXIT
    THEN
    2DROP 2DROP ;

\ How RUN stands, into RESPONSE.  The source hears once how a run ended,
\ and the broker then forgets it.
: _SBRK-STANDS  ( run response broker -- status )
    >R OVER _SBR.STATE @
    DUP _SBRK-QUEUED = IF DROP 2DROP R> DROP SDSP-S-WAITING EXIT THEN
    _SBRK-ENDED = IF
        OVER SWAP R@ _SBRK-TELL R> _SBRK-DROP SDSP-S-ENDED EXIT
    THEN
    OVER _SBR.KEY SWAP 2 PICK _SBR.ACTION @ R@ _SBRK-H-STATUS-OF   ( run status )
    DUP SDSP-S-ENDED = OVER SDSP-S-UNKNOWN = OR IF
        SWAP R> _SBRK-DROP EXIT
    THEN
    NIP R> DROP ;

\ ---------------------------------------------------------------------
\  Standing
\ ---------------------------------------------------------------------

\ Whether the limits PERMISSION grants are those REQUEST's operands
\ carry.  The operand digest binds both, so they differ only when the
\ permission file was altered past its checks.
: _SBRK-LIMITS?  ( request permission -- flag )
    >R DUP SDSP-R.ACTION @ SWAP SDSP-OPERANDS$ DROP SACT-LIMITS
    R@ SPERM-P.OUTPUT @ =
    SWAP R@ SPERM-P.DISCLOSURE @ = AND
    SWAP R@ SPERM-P.TIME @ = AND
    SWAP R> SPERM-P.EFFECTS @ = AND ;

\ How REQUEST stands in Desk's Practice: as SPERM-MATCH answers, except
\ that a permission whose limits are not the request's has changed.
: _SBRK-STANDING  ( request broker -- standing )
    OVER OVER _SBRK-PRACTICE 2 PICK SBRK-STORE SPERM-MATCH
    DUP SDSP-A-APPROVED <> IF NIP NIP EXIT THEN
    DROP OVER SDSP-R.PERMISSION SWAP SBRK-STORE SPERM-FIND
    _SBRK-LIMITS? IF SDSP-A-APPROVED ELSE SDSP-A-CHANGED THEN ;

\ The reason a run of ACTION is blocked for, by a standing other than
\ approved.
: _SBRK-REFUSAL  ( standing action -- reason )
    SWAP CASE
        SDSP-A-NONE      OF DROP SACT-R-NOT-APPROVED ENDOF
        SDSP-A-WITHDRAWN OF DROP SACT-R-REVOKED ENDOF
        SDSP-A-CHANGED   OF DROP SACT-R-CHANGED ENDOF
        SDSP-A-PRACTICE  OF DROP SACT-R-PRACTICE ENDOF
        >R _SBRK-ABSENT R>
    ENDCASE ;

\ ---------------------------------------------------------------------
\  A run's document
\ ---------------------------------------------------------------------

\ A document attached for a run's start: the next one to release again,
\ the acquisition, its binding, and the resource client lent to START.
 0 CONSTANT _SBD-NEXT
 8 CONSTANT _SBD-RESULT
_SBD-RESULT RACQ-RESULT-SIZE + CONSTANT _SBD-BIND
_SBD-BIND LBIND-SIZE + CONSTANT _SBD-CLIENT
_SBD-CLIENT RCLI-SIZE + CONSTANT _SBD-SIZE

: _SBD.RESULT  ( doc -- result ) _SBD-RESULT + ;
: _SBD.BIND    ( doc -- binding ) _SBD-BIND + ;
: _SBD.CLIENT  ( doc -- client ) _SBD-CLIENT + ;

\ The word that attaches a locator through the owner it names, with its
\ context:  ( locator binding result context -- status ), an RACQ- one.
: SBRK-OWNERS!  ( xt context broker -- )
    TUCK _SBRK.OWNERS-CX ! _SBRK.OWNERS-XT ! ;

\ Releases DOC and frees it, or keeps it to release again.  A document
\ whose owner is gone has nothing left to release.
: _SBRK-RELEASE  ( doc broker -- )
    OVER _SBD.RESULT RACQ.RESULT-TOKEN DUP RACQ-TOKEN-ACTIVE? IF
        RACQ.TOKEN-ROOT @ RACQ-ROOT-VALID? IF
            OVER DUP _SBD.BIND SWAP _SBD.RESULT RACQ-DETACH RACQ-S-OK <> IF
                _SBRK.RELEASING _SBRK-APPEND EXIT
            THEN
        THEN
    ELSE
        DROP
    THEN
    DROP DUP _SBD-SIZE 0 FILL FREE ;

\ Releases the document of the run that was starting, if any.
: _SBRK-DETACH  ( broker -- )
    DUP _SBRK.DOC @ ?DUP IF OVER _SBRK-RELEASE THEN
    0 SWAP _SBRK.DOC ! ;

\ Asks again to release the documents whose owners would not.
: _SBRK-RELEASE-AGAIN  ( broker -- )
    DUP _SBRK.RELEASING @ 0 2 PICK _SBRK.RELEASING !      ( broker doc )
    BEGIN ?DUP WHILE
        DUP @ >R OVER _SBRK-RELEASE R>
    REPEAT
    DROP ;

\ Attaches the document LOCATOR names through its owner, with a resource
\ client for it on the root Context.  The attachment, or 0 and an RACQ-
\ status: UNAVAILABLE when Desk set no owners or the client cannot be
\ made, CAPACITY when there is no room for it.
: _SBRK-ATTACH-DOC  ( locator broker -- doc|0 status )
    >R
    R@ _SBRK.OWNERS-XT @ 0= IF DROP R> DROP 0 RACQ-S-UNAVAILABLE EXIT THEN
    _SBD-SIZE ALLOCATE IF 2DROP R> DROP 0 RACQ-S-CAPACITY EXIT THEN
    DUP _SBD-SIZE 0 FILL                             ( locator doc )
    TUCK _SBD.BIND 2 PICK _SBD.RESULT
    R@ _SBRK.OWNERS-CX @ R@ _SBRK.OWNERS-XT @ EXECUTE     ( doc status )
    ?DUP IF SWAP R@ _SBRK-RELEASE R> DROP 0 SWAP EXIT THEN
    DUP _SBD.RESULT OVER _SBD.BIND R@ _SBRK.ROOT @ DUP CTX.QUEUE @
    4 PICK _SBD.CLIENT RCLI-INIT IF
        R@ _SBRK-RELEASE R> DROP 0 RACQ-S-UNAVAILABLE EXIT
    THEN
    R> DROP RACQ-S-OK ;

\ How a run ends whose document could not be attached, for an RACQ-
\ STATUS: its approved version is gone, there is no room, or the
\ document is not there.
: _SBRK-ATTACH-END  ( status -- outcome reason )
    DUP RACQ-S-CAPACITY = IF DROP SACT-O-BLOCKED SACT-R-CAPACITY EXIT THEN
    DUP RACQ-S-REVISION-MISMATCH = OVER RACQ-S-DIGEST-MISMATCH = OR
    OVER RACQ-S-GONE = OR SWAP RACQ-S-PRUNED = OR IF
        SACT-O-STOPPED SACT-R-CONTEXT-STALE
    ELSE
        SACT-O-BLOCKED SACT-R-CONTEXT-UNAVAILABLE
    THEN ;

\ Attaches the document REQUEST names, if any, for its run's start, as
\ the broker's DOC.  0, or how the run ends when it cannot be attached.
: _SBRK-ATTACH  ( request broker -- 0 | outcome reason )
    >R 0 R@ _SBRK.DOC !
    DUP SDSP-R.ACTION @ SACT-AGENT-RUN <> IF DROP R> DROP 0 EXIT THEN
    SDSP-OPERANDS$ DROP SACT-O.CONTEXT ?DUP 0= IF R> DROP 0 EXIT THEN
    R@ _SBRK-ATTACH-DOC ?DUP IF NIP _SBRK-ATTACH-END R> DROP EXIT THEN
    R> _SBRK.DOC ! 0 ;

VARIABLE _SBDS-F  VARIABLE _SBDS-Q  VARIABLE _SBDS-DOC  VARIABLE _SBDS-S

\ The text or integer FIELD of the description.
: _SBRK-FACT  ( key-a key-u -- value ) _SBDS-Q @ CBR.RESULT CV-MAP-FIND ;

\ What the owner of the document LOCATOR names says of it now, into
\ FACTS (interop/scheduled-dispatch.f).  Desk asks for itself, and lets
\ the document go at once.
: _SBRK-DESCRIBE  ( locator facts broker -- status )
    >R _SBDS-F !
    DUP QLOC-VALID? 0= IF DROP R> DROP SDSP-S-INVALID EXIT THEN
    R@ _SBRK-ATTACH-DOC IF DROP R> DROP SDSP-S-UNAVAILABLE EXIT THEN
    _SBDS-DOC !
    CBR-NEW IF DROP _SBDS-DOC @ R@ _SBRK-RELEASE R> DROP SDSP-S-UNAVAILABLE EXIT THEN
    _SBDS-Q !
    CPRINC-SYSTEM _SBDS-Q @ _SBDS-DOC @ _SBD.CLIENT RCLI-DESCRIBE IF
        SDSP-S-UNAVAILABLE
    ELSE
        S" domain_revision" _SBRK-FACT CV-DATA@ _SBDS-F @ SDSP-F.REVISION !
        S" size" _SBRK-FACT CV-DATA@ _SBDS-F @ SDSP-F.SIZE !
        S" title" _SBRK-FACT DUP CV-DATA@ SWAP CV-LEN@ _SBDS-F @ SDSP-FACTS-TITLE!
    THEN
    _SBDS-S !
    _SBDS-Q @ CBR-FREE _SBDS-DOC @ R> _SBRK-RELEASE
    _SBDS-S @ ;

\ The resource client lent to the START of the run starting, or 0.
: _SBRK-SOURCE  ( broker -- client|0 )
    _SBRK.DOC @ DUP IF _SBD.CLIENT THEN ;

\ Lets the run's facet invoke operation OP of the document the broker
\ attached, automatically, for what the permission lets it disclose.
: _SBRK-DOCUMENT-ENTRY  ( op-a op-u broker -- status )
    >R R@ _SBRK.DOC @ _SBD.BIND DUP LBIND.TARGET-ID @ SWAP LBIND.TARGET-GEN @
    CAP-E-OBSERVE CFENTRY-F-INVOKE CFENTRY-F-AUTO-OBSERVE OR
    R@ _SBRK.P @ SPERM-P.DISCLOSURE @
    6 ROLL 6 ROLL R> _SBRK.FACET CFACET-ADD ;

\ ---------------------------------------------------------------------
\  A run's authority
\ ---------------------------------------------------------------------

\ The ID TAG names in the authority for the run with dispatch KEY in
\ CHILD, into DEST: SHA3-256 of the Practice, the activation's epoch, the
\ key, the child Context's identity, and the tag.
: _SBRK-ID!  ( tag-a tag-u key child broker dest -- )
    >R
    SHA3-256-BEGIN
    DUP _SBRK-PRACTICE RID-SIZE SHA3-256-ADD
    _SBRK.ROOT @ CTX.EPOCH 8 SHA3-256-ADD
    SWAP 32 SHA3-256-ADD
    CTX.ID 16 SHA3-256-ADD
    SHA3-256-ADD
    R> SHA3-256-END ;

\ Frees the child Context the broker compiled last, if it holds one.
: _SBRK-FREE-CHILD  ( broker -- )
    DUP _SBRK.CHILD @ ?DUP IF CTX-FREE THEN 0 SWAP _SBRK.CHILD ! ;

\ The release word a handler gives a started run's child Context back
\ with, once the run has ended and nothing of the handler's refers to
\ it: the broker frees it, whether it is still open or not.
: _SBRK-RELEASED  ( child broker -- )
    DUP SBRK-VALID? IF
        DUP _SBRK.LENT @ 0> IF -1 OVER _SBRK.LENT +! THEN
    THEN
    DROP DUP CTX-VALID? IF CTX-FREE ELSE DROP THEN ;

\ Compiles the authority for an Agent run REQUEST asks for from
\ PERMISSION alone into the broker's authority record: a child of the
\ Practice's root Context, a facet with no entries but the document the
\ broker attached for it, a read-only Mandate with the permission's
\ effects, time and disclosure limits and no tool budget, and the
\ broker's release word; no caller.  The broker holds the child
\ Context.  How the run ends when its authority cannot be compiled, or
\ 0 0.
: _SBRK-AGENT-COMPILE  ( request permission broker -- outcome reason )
    >R R@ _SBRK.P ! R@ _SBRK.Q !
    R@ _SBRK.HEAD @ PHEAD-VALID? 0= IF
        R> DROP SACT-O-FAILED SACT-R-INTERNAL EXIT
    THEN
    R@ _SBRK.ROOT @ CTX-CHILD-NEW ?DUP IF
        NIP R> DROP
        CTX-E-NOMEM = IF
            SACT-O-BLOCKED SACT-R-CAPACITY
        ELSE
            SACT-O-FAILED SACT-R-INTERNAL
        THEN EXIT
    THEN
    DUP R@ _SBRK.CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !

    R@ _SBRK.FACET 2 OVER CFACET-INIT
    S" desk.schedule.facet" R@ _SBRK.Q @ SDSP-R.KEY R@ _SBRK.CHILD @ R@
        5 PICK CFACET.ID _SBRK-ID!
    R@ _SBRK-PRACTICE OVER CFACET.PRACTICE-ID RID-COPY
    R@ _SBRK.ROOT @ CTX.EPOCH @ OVER CFACET.EPOCH !
    R@ _SBRK.CHILD @ CTX.ID @ OVER CFACET.CONTEXT-ID !
    R@ _SBRK.CHILD @ CTX.GENERATION @ OVER CFACET.CONTEXT-GEN !
    1 SWAP CFACET.REVISION !
    R@ _SBRK.DOC @ IF
        S" resource.describe" R@ _SBRK-DOCUMENT-ENTRY
        S" resource.snapshot" R@ _SBRK-DOCUMENT-ENTRY OR IF
            R> _SBRK-FREE-CHILD SACT-O-FAILED SACT-R-INTERNAL EXIT
        THEN
    THEN

    R@ _SBRK.MANDATE DUP MAND-INIT
    S" desk.schedule.mandate" R@ _SBRK.Q @ SDSP-R.KEY R@ _SBRK.CHILD @ R@
        5 PICK MAND.ID _SBRK-ID!
    R@ _SBRK-PRACTICE OVER MAND.PRACTICE-ID RID-COPY
    R@ _SBRK.FACET CFACET.ID OVER MAND.INPUT-FACET-ID RID-COPY
    R@ _SBRK.FACET CFACET.ID OVER MAND.DISCLOSURE-FACET-ID RID-COPY
    R@ _SBRK.ROOT @ CTX.EPOCH @ OVER MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT OVER MAND.PRINCIPAL !
    R@ _SBRK.CHILD @ CTX.ID @ OVER MAND.CONTEXT-ID !
    R@ _SBRK.CHILD @ CTX.GENERATION @ OVER MAND.CONTEXT-GENERATION !
    R@ _SBRK.P @ SPERM-P.EFFECTS @ OVER MAND.EFFECTS !
    MAND-D-READ-ONLY OVER MAND.DISPOSITION !
    R@ _SBRK.P @ SPERM-P.TIME @ OVER MAND.TIME-BUDGET-MS !
    R@ _SBRK.P @ SPERM-P.DISCLOSURE @ SWAP MAND.DISCLOSURE-BUDGET !

    R@ _SBRK.AUTHORITY
    R@ _SBRK.HEAD @ OVER SDSP-AUTH.HEAD !
    R@ _SBRK.CHILD @ OVER SDSP-AUTH.CHILD !
    R@ _SBRK.MANDATE OVER SDSP-AUTH.MANDATE !
    R@ _SBRK.FACET OVER SDSP-AUTH.FACET !
    ['] _SBRK-RELEASED OVER SDSP-AUTH.RELEASE-XT !
    0 OVER SDSP-AUTH.CALLER !
    R> SWAP SDSP-AUTH.RELEASE-CX !
    0 0 ;

\ ---------------------------------------------------------------------
\  A script's authority
\ ---------------------------------------------------------------------
\  Desk compiles a script's authority from the Practice's policy, with
\  the one compile it uses for an agent's preset, through the word it
\  sets with SBRK-SCRIPTS!: ( request trigger authority context --
\  outcome reason ).  It checks first that the policy holds the script
\  REQUEST names exactly as the request names it, which is what the
\  person approved; with AUTHORITY 0 it only checks.  For TRIGGER -1 it
\  then compiles a run of the script, its change rows marked as
\  committing within the approved permission; for a trigger, that
\  trigger's watch.  It fills AUTHORITY's child Context, facet and
\  caller, and the Mandate its MANDATE field points at; the broker owns
\  the child Context and the facet from then on.  On a failure Desk has
\  freed what it made and left both fields 0.
\
\  Desk's second word, ( request index append context desk-context --
\  kind ), says one operation the script holds, for the approval to
\  show (SBRK-SAY-HELD).

\ Sets Desk's compile of a script's authority and its words for what a
\ script holds, with their context.  A closed broker is left as it is.
: SBRK-SCRIPTS!  ( compile-xt say-xt context broker -- )
    DUP SBRK-VALID? 0= IF 2DROP 2DROP EXIT THEN
    >R R@ _SBRK.COMPILER-CX ! R@ _SBRK.SAYER-XT ! R> _SBRK.COMPILER-XT ! ;

\ Why the script REQUEST names cannot run as the policy holds it now,
\ or 0, as Desk's compile checks it.  Without Desk's compile no script
\ runs.
: _SBRK-SCRIPT-STANDS  ( request broker -- reason|0 )
    DUP _SBRK.COMPILER-XT @ 0= IF 2DROP SACT-R-INTERNAL EXIT THEN
    >R -1 0 R@ _SBRK.COMPILER-CX @ R> _SBRK.COMPILER-XT @ EXECUTE NIP ;

\ Says operation INDEX of those the script REQUEST names holds, through
\ APPEND ( a u context -- ), in Desk's words, for the approval to show:
\ 1 for an observation, 2 for a change, or 0 when there is none.
: SBRK-SAY-HELD  ( request index append context broker -- kind )
    DUP SBRK-VALID? 0= IF 2DROP 2DROP DROP 0 EXIT THEN
    DUP _SBRK.SAYER-XT @ 0= IF 2DROP 2DROP DROP 0 EXIT THEN
    DUP _SBRK.COMPILER-CX @ SWAP _SBRK.SAYER-XT @ EXECUTE ;

\ Frees the facet Desk compiled for the last script authority: a run's
\ once START has answered, a watch's at the broker's next compile, by
\ when its taker has copied it.
: _SBRK-FREE-SFACET  ( broker -- )
    DUP _SBRK.SFACET @ ?DUP IF FREE THEN 0 SWAP _SBRK.SFACET ! ;

VARIABLE _SBSA-A

\ Compiles the authority of trigger TRIGGER's watch, or of a run for
\ TRIGGER -1, of the script REQUEST names, through Desk's compile, into
\ AUTHORITY: the head, the child Context, which the broker holds, the
\ Mandate in the broker's scratch, the facet, the caller and the
\ broker's release word.  How it ends when it cannot be compiled, or
\ 0 0.
: _SBRK-SCRIPT-AUTH  ( request trigger authority broker -- outcome reason )
    >R _SBSA-A !
    R@ _SBRK-FREE-SFACET
    R@ _SBRK.HEAD @ PHEAD-VALID? 0= R@ _SBRK.COMPILER-XT @ 0= OR IF
        2DROP R> DROP SACT-O-FAILED SACT-R-INTERNAL EXIT
    THEN
    _SBSA-A @ SDSP-AUTHORITY-SIZE 0 FILL
    R@ _SBRK.MANDATE DUP MAND-INIT _SBSA-A @ SDSP-AUTH.MANDATE !
    _SBSA-A @ R@ _SBRK.COMPILER-CX @ R@ _SBRK.COMPILER-XT @ EXECUTE
    _SBSA-A @ SDSP-AUTH.FACET @ R@ _SBRK.SFACET !
    _SBSA-A @ SDSP-AUTH.CHILD @ R@ _SBRK.CHILD !
    OVER IF R@ _SBRK-FREE-CHILD R> _SBRK-FREE-SFACET EXIT THEN
    R@ _SBRK.HEAD @ _SBSA-A @ SDSP-AUTH.HEAD !
    ['] _SBRK-RELEASED _SBSA-A @ SDSP-AUTH.RELEASE-XT !
    R> _SBSA-A @ SDSP-AUTH.RELEASE-CX ! ;

\ Compiles the authority for the run REQUEST asks for into the broker's
\ authority record: a script run's through Desk's compile, any other
\ from PERMISSION alone.  How the run ends when its authority cannot be
\ compiled, or 0 0.
: _SBRK-COMPILE  ( request permission broker -- outcome reason )
    2 PICK SDSP-R.ACTION @ SACT-SCRIPT-RUN = IF
        NIP >R -1 R@ _SBRK.AUTHORITY R> _SBRK-SCRIPT-AUTH EXIT
    THEN
    _SBRK-AGENT-COMPILE ;

\ ---------------------------------------------------------------------
\  Starting runs
\ ---------------------------------------------------------------------

\ Tries to start the run REQUEST asks for: checks that its permission
\ stands, compiles its authority from that permission, and offers it to
\ the handler of its action.  Returns the handler's answer, which fills
\ RESPONSE, or ENDED with RESPONSE saying why the run got no further.
\ Once the handler has answered, the child Context goes with a run that
\ started, until the handler gives it back, and the broker frees it at
\ once for a run that did not.
: _SBRK-TRY  ( request response broker -- status )
    >R
    OVER R@ _SBRK-STANDING DUP SDSP-A-APPROVED <> IF
        2 PICK SDSP-R.ACTION @ _SBRK-REFUSAL SACT-O-BLOCKED SWAP R> _SBRK-REFUSE EXIT
    THEN
    DROP
    OVER R@ _SBRK-ATTACH ?DUP IF R> _SBRK-REFUSE EXIT THEN
    OVER DUP SDSP-R.PERMISSION R@ SBRK-STORE SPERM-FIND R@ _SBRK-COMPILE
    OVER IF R@ _SBRK-DETACH R> _SBRK-REFUSE EXIT THEN 2DROP   ( request response )
    OVER R@ _SBRK.AUTHORITY R@ _SBRK-SOURCE 3 PICK R@ _SBRK-H-START
    \ The run read its document while it started, or never will, and
    \ its handler has copied a script run's facet.
    R@ _SBRK-DETACH R@ _SBRK-FREE-SFACET
    DUP SDSP-S-STARTED = IF
        1 R@ _SBRK.LENT +! 0 R@ _SBRK.CHILD !
        NIP NIP R> DROP EXIT
    THEN
    R@ _SBRK-FREE-CHILD                             ( request response status )
    DUP SDSP-S-WAITING = OVER SDSP-S-RUNNING = OR
    OVER SDSP-S-ENDED = OR OVER SDSP-S-SMALL = OR IF NIP NIP R> DROP EXIT THEN
    DROP SACT-O-BLOCKED 2 PICK SDSP-R.ACTION @ _SBRK-ABSENT R> _SBRK-REFUSE ;

\ Offers RUN, which waits, to its action's handler again.  True when it
\ must wait on.  A run the handler refused without starting ends at the
\ broker.
: _SBRK-OFFER  ( run broker -- wait? )
    >R 0 R@ _SBRK.RESPONSE SDSP-RESPONSE-INIT
    DUP _SBR.REQUEST @ R@ _SBRK.RESPONSE R@ _SBRK-TRY       ( run status )
    DUP SDSP-S-WAITING = IF 2DROP R> DROP -1 EXIT THEN
    SDSP-S-ENDED = R@ _SBRK.RESPONSE SDSP-P.RUN RID-ZERO? AND IF
        R@ _SBRK.RESPONSE DUP SDSP-P.OUTCOME @ SWAP SDSP-P.REASON @
        R> _SBRK-QUIT 0 EXIT
    THEN
    _SBRK-STARTED OVER _SBR.STATE !
    DUP _SBR.REQUEST @ FREE 0 SWAP _SBR.REQUEST !
    R> DROP 0 ;

\ Whether a run of RUN's action waits ahead of RUN.
: _SBRK-AHEAD?  ( run broker -- flag )
    _SBRK.RUNS @
    BEGIN DUP WHILE                                  ( run node )
        2DUP = IF 2DROP 0 EXIT THEN
        DUP _SBR.STATE @ _SBRK-QUEUED =
        OVER _SBR.ACTION @ 3 PICK _SBR.ACTION @ = AND IF 2DROP -1 EXIT THEN
        @
    REPEAT
    2DROP 0 ;

\ Starts the waiting runs, first to last: each once no run of its action
\ waits ahead of it and its action's handler is idle.  Each is checked
\ again as it starts.  First, the documents whose owners would not
\ release them are asked again.
: SBRK-TICK  ( broker -- )
    DUP SBRK-VALID? 0= IF DROP EXIT THEN
    DUP _SBRK-RELEASE-AGAIN
    DUP _SBRK.RUNS @
    BEGIN DUP WHILE                                  ( broker run )
        DUP _SBR.STATE @ _SBRK-QUEUED = IF
            DUP 2 PICK _SBRK-AHEAD? 0= IF
                DUP _SBR.ACTION @ 2 PICK _SBRK-H-IDLE? IF
                    DUP 2 PICK _SBRK-OFFER DROP
                THEN
            THEN
        THEN
        @
    REPEAT
    2DROP ;

\ =====================================================================
\  The client a source of scheduled work holds
\ =====================================================================

\ Hands over the run REQUEST asks for, into RESPONSE.  A dispatch key the
\ broker knows is answered as STATUS answers it, so an occurrence handed
\ over twice is one run.
: _SBRK-SUBMIT  ( request response broker -- status )
    >R
    OVER -1 SDSP-REQUEST-OK? IF 2DROP R> DROP SDSP-S-INVALID EXIT THEN
    OVER SDSP-R.KEY R@ _SBRK-RUN ?DUP IF SWAP R> _SBRK-STANDS NIP EXIT THEN
    OVER _SBRK-NEW-RUN ?DUP 0= IF
        SACT-O-BLOCKED SACT-R-CAPACITY R> _SBRK-REFUSE EXIT
    THEN                                            ( request response run )
    2 PICK 2 PICK R@ _SBRK-TRY                      ( request response run status )
    DUP SDSP-S-ENDED = IF DROP FREE 2DROP R> DROP SDSP-S-ENDED EXIT THEN
    DUP SDSP-S-WAITING = IF
        3 PICK _SBRK-COPY ?DUP 0= IF
            DROP DUP _SBR.KEY SACT-R-CAPACITY 2 PICK _SBR.ACTION @
            R@ _SBRK-H-CANCEL-OF DROP FREE
            SACT-O-BLOCKED SACT-R-CAPACITY R> _SBRK-REFUSE EXIT
        THEN
        2 PICK _SBR.REQUEST ! _SBRK-QUEUED
    ELSE
        _SBRK-STARTED
    THEN
    2 PICK _SBR.STATE !
    SWAP R> _SBRK.RUNS _SBRK-APPEND NIP NIP ;

\ How the run with dispatch KEY stands, into RESPONSE.
: _SBRK-STATUS  ( key response broker -- status )
    >R OVER R@ _SBRK-RUN ?DUP IF ROT DROP SWAP R> _SBRK-STANDS EXIT THEN
    R> _SBRK-H-STATUS-ANY ;

\ Cancels the run with dispatch KEY, as the source's user asked.
: _SBRK-CANCEL  ( key broker -- status )
    2DUP _SBRK-RUN ?DUP IF                          ( key broker run )
        DUP _SBR.STATE @ _SBRK-QUEUED = IF
            SACT-O-CANCELLED SACT-R-USER 3 PICK _SBRK-QUIT 2DROP SDSP-S-OK EXIT
        THEN
        DUP _SBR.STATE @ _SBRK-ENDED = IF DROP 2DROP SDSP-S-OK EXIT THEN
        _SBR.ACTION @ SACT-R-USER SWAP ROT _SBRK-H-CANCEL-OF EXIT
    THEN
    SACT-R-USER SWAP _SBRK-H-CANCEL-ANY ;

\ How many times the permissions changed: the store's generation, which
\ moves on with each grant and revoke it writes (SDSP-GRANTS).
: _SBRK-GRANTS  ( broker -- n ) SBRK-STORE SPERM-GENERATION@ ;

\ How REQUEST, which names no occurrence, stands.
: _SBRK-CHECK  ( request broker -- standing status )
    OVER 0 SDSP-REQUEST-OK? IF 2DROP SDSP-A-UNAVAILABLE SDSP-S-INVALID EXIT THEN
    _SBRK-STANDING SDSP-S-OK ;

\ The status a watch that could not be compiled answers, for how its
\ compile ended.
: _SBRK-WATCH-FAILED  ( outcome reason -- status )
    NIP SACT-R-CAPACITY = IF SDSP-S-NOMEM ELSE SDSP-S-INVALID THEN ;

\ The watch authority of trigger TRIGGER of the script whose run
\ REQUEST, which names no occurrence, asks for: compiled into AUTHORITY
\ only while the request stands approved, and its child Context lent
\ until the runner gives it back with the release word.  The Mandate
\ and the facet stay the broker's scratch until its next call, so the
\ runner copies them.  How the request stands, and the status.
: _SBRK-WATCH  ( request trigger authority broker -- standing status )
    >R
    2 PICK 0 SDSP-REQUEST-OK?
    3 PICK SDSP-R.ACTION @ SACT-SCRIPT-RUN <> OR 2 PICK 0< OR IF
        2DROP DROP R> DROP SDSP-A-UNAVAILABLE SDSP-S-INVALID EXIT
    THEN
    2 PICK R@ _SBRK-STANDING DUP SDSP-A-APPROVED <> IF
        >R 2DROP DROP R> R> DROP SDSP-S-OK EXIT
    THEN DROP
    R@ _SBRK-SCRIPT-AUTH OVER IF
        _SBRK-WATCH-FAILED SDSP-A-APPROVED SWAP R> DROP EXIT
    THEN 2DROP
    1 R@ _SBRK.LENT +! 0 R> _SBRK.CHILD !
    SDSP-A-APPROVED SDSP-S-OK ;

\ ---------------------------------------------------------------------
\  Approvals
\ ---------------------------------------------------------------------
\  An approval's state is what ASKED answers: PENDING, ALLOWED, REFUSED
\  or GONE.

\ An approval:
\    +0 next   +8 id   +16 state   +24 the permission granted
\   +56 its revision   +64 a copy of the request
: _SBA.ID          ( ask -- a ) 8 + ;
: _SBA.STATE       ( ask -- a ) 16 + ;
: _SBA.PERMISSION  ( ask -- rid ) 24 + ;
: _SBA.REVISION    ( ask -- a ) 56 + ;
: _SBA.REQUEST     ( ask -- a ) 64 + ;
72 CONSTANT _SBA-SIZE

\ The approval with ID, or 0.
: _SBRK-FIND-ASK  ( id broker -- ask|0 )
    _SBRK.ASKS @
    BEGIN DUP WHILE
        2DUP _SBA.ID @ = IF NIP EXIT THEN
        @
    REPEAT
    NIP ;

\ Takes ASK off the list and frees it, with its request.
: _SBRK-FORGET  ( ask broker -- )
    OVER SWAP _SBRK.ASKS _SBRK-UNLINK
    DUP _SBA.REQUEST @ FREE
    FREE ;

\ Withdraws the approvals awaiting an answer for REQUEST's schedule.
: _SBRK-WITHDRAW  ( request broker -- )
    _SBRK.ASKS @
    BEGIN DUP WHILE                                  ( request ask )
        DUP _SBA.STATE @ SDSP-S-PENDING =
        OVER _SBA.REQUEST @ SDSP-R.STORE 3 PICK SDSP-R.STORE RID= AND
        OVER _SBA.REQUEST @ SDSP-R.SCHEDULE 3 PICK SDSP-R.SCHEDULE RID= AND
        IF SDSP-S-GONE OVER _SBA.STATE ! THEN
        @
    REPEAT
    2DROP ;

\ Asks Desk's user to approve REQUEST, which names no occurrence.  Only a
\ request the permissions could grant is asked about.
: _SBRK-ASK  ( request broker -- ask-id status )
    OVER OVER _SBRK-PRACTICE SPERM-GRANTABLE? 0= IF
        2DROP 0 SDSP-S-INVALID EXIT
    THEN
    OVER _SBRK-COPY ?DUP 0= IF 2DROP 0 SDSP-S-UNAVAILABLE EXIT THEN
    _SBA-SIZE ALLOCATE IF DROP FREE 2DROP 0 SDSP-S-UNAVAILABLE EXIT THEN
    DUP _SBA-SIZE 0 FILL TUCK _SBA.REQUEST !        ( request broker ask )
    SDSP-S-PENDING OVER _SBA.STATE !
    1 2 PICK _SBRK.ASK-ID +! OVER _SBRK.ASK-ID @ OVER _SBA.ID !
    2 PICK 2 PICK _SBRK-WITHDRAW
    DUP 2 PICK _SBRK.ASKS _SBRK-APPEND
    _SBA.ID @ NIP NIP SDSP-S-PENDING ;

\ The answer to approval ASK-ID: PENDING while it awaits the user; then,
\ once, ALLOWED with RESPONSE naming the permission, its revision and
\ the Practice, or REFUSED or GONE.
: _SBRK-ASKED  ( ask-id response broker -- status )
    ROT OVER _SBRK-FIND-ASK ?DUP 0= IF 2DROP SDSP-S-GONE EXIT THEN
    DUP _SBA.STATE @ SDSP-S-PENDING = IF DROP 2DROP SDSP-S-PENDING EXIT THEN
    DUP _SBA.STATE @ SDSP-S-ALLOWED = IF
        DUP _SBA.PERMISSION 3 PICK SDSP-P.PERMISSION RID-COPY
        DUP _SBA.REVISION @ 3 PICK SDSP-P.PERMISSION-REVISION !
        OVER _SBRK-PRACTICE 3 PICK SDSP-P.PRACTICE RID-COPY
    THEN
    DUP _SBA.STATE @ >R SWAP _SBRK-FORGET DROP R> ;

\ The oldest approval awaiting the user's answer: its id and request,
\ which stays put until the broker is next called; 0 0 when there is
\ none.
: SBRK-ASKING  ( broker -- id request | 0 0 )
    _SBRK.ASKS @
    BEGIN DUP WHILE
        DUP _SBA.STATE @ SDSP-S-PENDING = IF
            DUP _SBA.ID @ SWAP _SBA.REQUEST @ EXIT
        THEN
        @
    REPEAT
    0 ;

\ Why REQUEST, an approval's, could not run, or 0 when it could: Desk
\ shows it before its user answers.  A script must stand in the policy
\ as the request names it; then the handler of the request's action
\ says, and without a handler that can say, the handler is unavailable.
: SBRK-VET  ( request broker -- reason|0 )
    DUP SBRK-VALID? 0= IF DROP SDSP-R.ACTION @ _SBRK-ABSENT EXIT THEN
    OVER SDSP-R.ACTION @ SACT-SCRIPT-RUN = IF
        2DUP _SBRK-SCRIPT-STANDS ?DUP IF NIP NIP EXIT THEN
    THEN
    _SBRK-H-VET ;

\ Answers approval ID, which awaits the user.  ALLOWED? grants its
\ request in Desk's Practice at NOW, the wall clock in milliseconds or -1
\ when it is not set; otherwise the approval is refused.  A grant the
\ store refuses leaves the approval awaiting an answer, and the status
\ is the store's.
: SBRK-ANSWER  ( id allowed? now broker -- status )
    >R ROT R@ _SBRK-FIND-ASK                         ( allowed? now ask|0 )
    DUP 0= IF DROP 2DROP R> DROP SPERM-S-NOT-FOUND EXIT THEN
    DUP _SBA.STATE @ SDSP-S-PENDING <> IF
        DROP 2DROP R> DROP SPERM-S-NOT-FOUND EXIT
    THEN
    ROT 0= IF NIP SDSP-S-REFUSED SWAP _SBA.STATE ! R> DROP SPERM-S-OK EXIT THEN
    DUP _SBA.REQUEST @ R@ _SBRK-PRACTICE 3 PICK R> SBRK-STORE SPERM-GRANT
    ?DUP IF NIP NIP NIP EXIT THEN                    ( now ask permission )
    DUP SPERM-P.RID 2 PICK _SBA.PERMISSION RID-COPY
    SPERM-P.REVISION @ OVER _SBA.REVISION !
    SDSP-S-ALLOWED SWAP _SBA.STATE ! DROP SPERM-S-OK ;

\ =====================================================================
\  Lifecycle
\ =====================================================================

: _SBRK-PATH$  ( -- address length ) S" /schedule-perms.bin" ;

\ Opens a broker for the Practice HEAD, whose root Context is CONTEXT,
\ over the permissions in PLACE.  The broker works whatever state the
\ permissions are in, so a blocked store can say why; the status is the
\ store's.
: SBRK-INIT  ( place head context broker -- status )
    DUP 0= OVER 7 AND OR IF 2DROP 2DROP SPERM-S-INVALID EXIT THEN
    DUP SBRK-VALID? IF 2DROP 2DROP SPERM-S-STATE EXIT THEN
    2 PICK PHEAD-VALID? 0= IF 2DROP 2DROP SPERM-S-INVALID EXIT THEN
    OVER CTX-VALID? 0= IF 2DROP 2DROP SPERM-S-INVALID EXIT THEN
    OVER CTX.PRACTICE @ 3 PICK <> IF 2DROP 2DROP SPERM-S-INVALID EXIT THEN
    DUP SBRK-SIZE 0 FILL
    TUCK _SBRK.ROOT ! TUCK _SBRK.HEAD !             ( place broker )
    >R _SBRK-PATH$ R@ SBRK-STORE SPERM-INIT ?DUP IF R> SBRK-SIZE 0 FILL EXIT THEN
    R@ R@ SBRK-CLIENT SDSP-CLIENT-INIT
    ['] _SBRK-SUBMIT R@ SBRK-CLIENT SDSP-C.SUBMIT-XT !
    ['] _SBRK-STATUS R@ SBRK-CLIENT SDSP-C.STATUS-XT !
    ['] _SBRK-CANCEL R@ SBRK-CLIENT SDSP-C.CANCEL-XT !
    ['] _SBRK-ASK R@ SBRK-CLIENT SDSP-C.ASK-XT !
    ['] _SBRK-ASKED R@ SBRK-CLIENT SDSP-C.ASKED-XT !
    ['] _SBRK-CHECK R@ SBRK-CLIENT SDSP-C.CHECK-XT !
    ['] _SBRK-H-MODELS R@ SBRK-CLIENT SDSP-C.MODELS-XT !
    ['] _SBRK-DESCRIBE R@ SBRK-CLIENT SDSP-C.DESCRIBE-XT !
    ['] _SBRK-WATCH R@ SBRK-CLIENT SDSP-C.WATCH-XT !
    ['] _SBRK-GRANTS R@ SBRK-CLIENT SDSP-C.GRANTS-XT !
    R@ DUP _SBRK.SELF ! _SBRK-MAGIC R@ _SBRK.MAGIC !
    R> SBRK-STORE SPERM-OPEN ;

\ Revokes permission RID, and cancels the runs in flight under it.
: SBRK-REVOKE  ( rid broker -- status )
    2DUP SBRK-STORE SPERM-REVOKE ?DUP IF NIP NIP EXIT THEN
    DUP _SBRK.RUNS @
    BEGIN DUP WHILE                                  ( rid broker run )
        DUP _SBR.PERMISSION 3 PICK RID= IF
            DUP SACT-O-CANCELLED SACT-R-REVOKED 4 PICK _SBRK-STOP
        THEN
        @
    REPEAT
    DROP 2DROP SPERM-S-OK ;

\ Whether a run of ACTION, or of any action for 0, is in flight:
\ waiting, or started and not ended as far as its handler says.  A run
\ it cannot say about counts.
: SBRK-IN-FLIGHT  ( action broker -- flag )
    DUP SBRK-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _SBRK.RUNS @
    BEGIN DUP WHILE                                  ( action broker run )
        2 PICK 0= OVER _SBR.ACTION @ 4 PICK = OR IF
            DUP _SBR.STATE @ _SBRK-QUEUED = IF DROP 2DROP -1 EXIT THEN
            DUP _SBR.STATE @ _SBRK-STARTED = IF
                0 2 PICK _SBRK.RESPONSE SDSP-RESPONSE-INIT
                DUP _SBR.KEY 2 PICK _SBRK.RESPONSE 2 PICK _SBR.ACTION @ 4 PICK
                _SBRK-H-STATUS-OF
                DUP SDSP-S-ENDED = OVER SDSP-S-SMALL = OR SWAP SDSP-S-UNKNOWN = OR
                0= IF DROP 2DROP -1 EXIT THEN
            THEN
        THEN
        @
    REPEAT
    NIP NIP ;

\ Whether a scheduled run of any action is in flight.
: SBRK-ACTIVE?  ( broker -- flag ) 0 SWAP SBRK-IN-FLIGHT ;

\ How many child Contexts runs that started still hold: the broker frees
\ each once its handler gives it back.
: SBRK-LENT  ( broker -- n )
    DUP SBRK-VALID? IF _SBRK.LENT @ ELSE DROP 0 THEN ;

\ Cancels every run in flight, as Desk shuts down, and closes the
\ broker.  Handlers give back the Contexts of the runs it cancels as
\ those runs end, after it has closed.
: SBRK-FINI  ( broker -- )
    DUP SBRK-VALID? 0= IF DROP EXIT THEN
    DUP _SBRK.RUNS @
    BEGIN DUP WHILE
        DUP SACT-O-CANCELLED SACT-R-SHUTDOWN 4 PICK _SBRK-STOP
        @
    REPEAT
    DROP
    BEGIN DUP _SBRK.RUNS @ ?DUP WHILE OVER _SBRK-DROP REPEAT
    BEGIN DUP _SBRK.ASKS @ ?DUP WHILE OVER _SBRK-FORGET REPEAT
    \ The handlers' rows go; a run's Context given back later is freed
    \ by the release word all the same.
    DUP _SBRK.HANDLERS _SBX-SIZE RTAB-FREE
    \ A document its owner will still not release goes with Desk.
    DUP _SBRK-RELEASE-AGAIN
    BEGIN DUP _SBRK.RELEASING @ ?DUP WHILE
        DUP @ 2 PICK _SBRK.RELEASING ! DUP _SBD-SIZE 0 FILL FREE
    REPEAT
    DUP _SBRK-FREE-SFACET
    DUP SBRK-CLIENT SDSP-CLIENT-FINI
    DUP SBRK-STORE SPERM-FINI DROP
    SBRK-SIZE 0 FILL ;
