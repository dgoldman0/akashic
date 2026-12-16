\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripts/runner.f - The runner of a Practice's scripts
\ =====================================================================
\  A Practice may add scripts (release plan item 5f, runtime/practice-
\  script.f).  The runner is the component that runs them: Desk hosts its
\  resident (resident.f) as it hosts any, the Practice's manifest names
\  it, and its policy names it as a source of scheduled work, as the
\  handler of the action practice.script.run, and as the component a
\  lending row gives the view of the policy's scripts (PSCRIPT-VIEW$).
\  Each script runs here, with an identity, an authority and a state of
\  its own: its RID, the rows its policy holds and the permission the
\  person granted, and its cursors and runs in the runner's store
\  (store.f).  The Practice holds no run, cursor, queue or result.
\
\  A script is a step function.  The runner calls it with one value,
\  { trigger, state, result, left }: what started the run, the state the
\  script kept at its last step, the result of the call it asked for at
\  its last step, and what the run's budgets have left.  It answers
\  { state, call, done, note }: the state it keeps, the operation it asks
\  for next, by its place among the rows it holds, with its input, or
\  none, whether the run is over, and a line for the run's history.  The
\  script calls nothing itself: the runner makes each call through the
\  shared call path (interop/delegated-call.f) under the run's authority,
\  which Desk's broker compiled from the script's rows while its
\  permission stands, so the call's operands are filled, sealed, granted
\  and checked as an Agent's tool call's are.
\
\  The person approves each script once, through Desk's broker: the
\  runner asks when it opens and finds a script with no standing
\  permission, and asks again when what the person approved changed.
\  While the permission stands, the runner follows each of the script's
\  triggers: it holds one request of the trigger's change feed open
\  under a watch authority the broker compiles for that trigger alone,
\  and each change of a kind the trigger names, once the owner completes
\  the request, becomes an occurrence, a run recorded waiting in the
\  store, before the broker sees it.  The trigger's cursor moves on once
\  they are recorded.  The runner hands the broker one occurrence at a
\  time, the oldest first, once the run before it has ended: one run goes
\  at a time across the Practice's scripts.  Run now records an
\  occurrence by hand; Run again records a new one of an earlier run's
\  change, so every call repeats its invocation id and an owner answers
\  a repeated create as a no-effect replay.
\
\  A run ends completed when its script says it is done; failed when
\  its step traps, answers a value outside the contract or names an
\  operation it does not hold; ran out of its steps, calls, changes,
\  time or disclosure; cancelled when the person stops it, revokes its
\  permission or Desk shuts down; and indeterminate when a change it
\  asked for was cut off.  Nothing is retried on its own.  A call the
\  owner or the grant refuses reaches the script in its next step's
\  result, { ok: false, status, error }, and a call that succeeds as
\  { ok: true, value }.  A run's history keeps each call's operation,
\  status and whether it changed something, never content.
\
\  The runner says what it does through the notice role: a run that
\  changed something, with its note; a run that stopped, with why; a
\  trigger whose binding or owner cannot be used; and, as it opens, how
\  many scripts wait for the person's approval.
\
\  The runner is caller-serialized: Desk calls its resident's words and
\  its handler's from its own loop.
\
\  Public API:
\    PSRN-SIZE          ( -- bytes )
\    PSRN-OPEN          ( activation runner -- status )
\    PSRN-TICK          ( runner -- changed? )
\    PSRN-CLOSE         ( runner -- )
\    PSRN-VALID?        ( runner -- flag )
\    PSRN-STORE         ( runner -- store )
\    PSRN-SCRIPT-COUNT  ( runner -- n )
\    PSRN-APPROVAL      ( i runner -- approval why )
\    PSRN-APPROVE       ( i runner -- status )
\    PSRN-ENABLE        ( on? i runner -- status )
\    PSRN-RUN-NOW       ( i runner -- status )
\    PSRN-RUN-AGAIN     ( serial runner -- status )
\    PSRN-STOP          ( runner -- status )
\    PSRN-SKIP          ( i runner -- status )
\ =====================================================================

PROVIDED akashic-pscript-runner

REQUIRE store.f
REQUIRE ../practice-script.f
REQUIRE ../practice-policy.f
REQUIRE ../practice-binding.f
REQUIRE ../practice-head.f
REQUIRE ../registry.f
REQUIRE ../resident.f
REQUIRE ../../interop/delegated-call.f
REQUIRE ../../interop/service-endpoint.f
REQUIRE ../../interop/scheduled-dispatch.f
REQUIRE ../../interop/capability-facet.f
REQUIRE ../../interop/change-feed.f
REQUIRE ../../interop/schema.f
REQUIRE ../../interop/codecs/json-value.f
REQUIRE ../../utils/fs/places.f
REQUIRE ../../utils/datetime.f

\ A script's approval, as the runner last saw it.
0 CONSTANT PSRN-A-UNKNOWN      \ not asked about yet
1 CONSTANT PSRN-A-APPROVED     \ its permission stands
2 CONSTANT PSRN-A-ASKING       \ an approval waits for the person
3 CONSTANT PSRN-A-NEEDED       \ it needs the person's approval; WHY says why
4 CONSTANT PSRN-A-UNAVAILABLE  \ it cannot run here; WHY says why

\ A trigger's watch.
0 CONSTANT PSRN-W-CLOSED       \ no request is held
1 CONSTANT PSRN-W-HELD         \ a request of the feed is with its owner
2 CONSTANT PSRN-W-BLOCKED      \ its binding or owner cannot be used; WHY says why
3 CONSTANT PSRN-W-CLOSING      \ a request it gave up waits for its owner's end
4 CONSTANT PSRN-W-FULL         \ its script's backlog is full

\ The run in progress.
0 CONSTANT _PSRN-P-IDLE
1 CONSTANT _PSRN-P-STEP        \ its next step is due
2 CONSTANT _PSRN-P-CALL        \ the call it asked for is with its owner
3 CONSTANT _PSRN-P-ENDING      \ ended; a call it gave up waits for its end

\ Why a script cannot run here, beside the catalog's reasons.
101 CONSTANT PSRN-R-REFUSED    \ the person refused it
102 CONSTANT PSRN-R-NO-STEP    \ no module of the image registers its code at its version
103 CONSTANT PSRN-R-STORE      \ the runner's store cannot be used
104 CONSTANT PSRN-R-FEED       \ a feed answered what the runner cannot read

\ How long a notice stays, as Daybook's do.
8000 CONSTANT _PSRN-NOTICE-MS
0 CONSTANT _PSRN-NEUTRAL
3 CONSTANT _PSRN-WARNING

\ =====================================================================
\  Records
\ =====================================================================

\ A script, as the runner follows it: its place in the policy's Scripts
\ table, its RID, its approval and why, the approval asked for, the
\ operands of a run of it and their digest, the digest of its triggers,
\ its step word, and flags.
  0 CONSTANT _PSRS-INDEX
  8 CONSTANT _PSRS-RID
 40 CONSTANT _PSRS-APPROVAL
 48 CONSTANT _PSRS-WHY
 56 CONSTANT _PSRS-ASK
 64 CONSTANT _PSRS-OPS-A
 72 CONSTANT _PSRS-OPS-U
 80 CONSTANT _PSRS-DIGEST
112 CONSTANT _PSRS-TRIGGERS
144 CONSTANT _PSRS-STEP  ( holds: xt( input -- output status ) )
152 CONSTANT _PSRS-FLAGS
160 CONSTANT _PSRS-SIZE
: _PSRS.INDEX     ( s -- a ) _PSRS-INDEX + ;
: _PSRS.RID       ( s -- rid ) _PSRS-RID + ;
: _PSRS.APPROVAL  ( s -- a ) _PSRS-APPROVAL + ;
: _PSRS.WHY       ( s -- a ) _PSRS-WHY + ;
: _PSRS.ASK       ( s -- a ) _PSRS-ASK + ;
: _PSRS.OPS-A     ( s -- a ) _PSRS-OPS-A + ;
: _PSRS.OPS-U     ( s -- a ) _PSRS-OPS-U + ;
: _PSRS.DIGEST    ( s -- digest ) _PSRS-DIGEST + ;
: _PSRS.TRIGGERS  ( s -- digest ) _PSRS-TRIGGERS + ;
: _PSRS.STEP      ( s -- a ) _PSRS-STEP + ;
: _PSRS.FLAGS     ( s -- a ) _PSRS-FLAGS + ;

\ A trigger's watch: its script's place, the first of its rows in the
\ policy's Triggers table, its key, its state and why, its run record,
\ the count of its requests, flags, and its call.
  0 CONSTANT _PSRW-SCRIPT
  8 CONSTANT _PSRW-ROW
 16 CONSTANT _PSRW-KEY
 48 CONSTANT _PSRW-STATE
 56 CONSTANT _PSRW-WHY
 64 CONSTANT _PSRW-RUN
 72 CONSTANT _PSRW-SENT
 80 CONSTANT _PSRW-FLAGS
 88 CONSTANT _PSRW-CALL
_PSRW-CALL DCALL-SIZE + 7 + -8 AND CONSTANT _PSRW-SIZE
: _PSRW.SCRIPT  ( w -- a ) _PSRW-SCRIPT + ;
: _PSRW.ROW     ( w -- a ) _PSRW-ROW + ;
: _PSRW.KEY     ( w -- key ) _PSRW-KEY + ;
: _PSRW.STATE   ( w -- a ) _PSRW-STATE + ;
: _PSRW.WHY     ( w -- a ) _PSRW-WHY + ;
: _PSRW.RUN     ( w -- a ) _PSRW-RUN + ;
: _PSRW.SENT    ( w -- a ) _PSRW-SENT + ;
: _PSRW.FLAGS   ( w -- a ) _PSRW-FLAGS + ;
: _PSRW.CALL    ( w -- call ) _PSRW-CALL + ;

\ A watch's flags.
1 CONSTANT _PSRW-F-PROBE       \ its request asks where the feed ends
2 CONSTANT _PSRW-F-NOTICED     \ the person was told it cannot be sent

0x524E5552524353 CONSTANT _PSRN-MAGIC   \ "SCRRUNR"

\ The runner.
  0 CONSTANT _PSRN-MAGIC-OFF
  8 CONSTANT _PSRN-SELF
 16 CONSTANT _PSRN-ACTIVATION
 24 CONSTANT _PSRN-POLICY       \ the view of the policy's scripts, or 0
 32 CONSTANT _PSRN-CLIENT       \ the broker's client, or 0
 40 CONSTANT _PSRN-REGISTRY
 48 CONSTANT _PSRN-BUS
 56 CONSTANT _PSRN-BINDINGS     \ the bindings view, or 0
 64 CONSTANT _PSRN-GRANTS       \ the grants' generation seen, plus one
 72 CONSTANT _PSRN-INSTANCES    \ the registry's instances seen, plus one
 80 CONSTANT _PSRN-HANDLED      \ whether the broker took the handler
 88 CONSTANT _PSRN-REVISION     \ moves when what the runner shows changes
 96 CONSTANT _PSRN-SCRIPTS      \ RTAB-SIZE bytes
120 CONSTANT _PSRN-WATCHES      \ RTAB-SIZE bytes
144 CONSTANT _PSRN-FLAGS
152 CONSTANT _PSRN-REQ          \ the request buffer, or 0
160 CONSTANT _PSRN-REQ-ROOM
168 CONSTANT _PSRN-TEXT         \ the text buffer: address, room, used
192 CONSTANT _PSRN-NOTE         \ the notice's text: address, room, used
216 CONSTANT _PSRN-HEAR         \ RTAB-SIZE bytes: keys the broker must hear of
240 CONSTANT _PSRN-RESPONSE     \ a response with no summary room
_PSRN-RESPONSE 0 SDSP-RESPONSE-SIZE + CONSTANT _PSRN-AUTH
_PSRN-AUTH SDSP-AUTHORITY-SIZE + CONSTANT _PSRN-MANDATE
_PSRN-MANDATE MAND-SIZE + 7 + -8 AND CONSTANT _PSRN-HANDLER
_PSRN-HANDLER SDSP-HANDLER-SIZE + CONSTANT _PSRN-RUN
\ The run in progress.
_PSRN-RUN CONSTANT _PSRN-R-PHASE
_PSRN-RUN  8 + CONSTANT _PSRN-R-SERIAL
_PSRN-RUN 16 + CONSTANT _PSRN-R-SCRIPT    \ its script's place
_PSRN-RUN 24 + CONSTANT _PSRN-R-MRUN      \ its run record
_PSRN-RUN 32 + CONSTANT _PSRN-R-STEP      \ its step word
_PSRN-RUN 40 + CONSTANT _PSRN-R-STEPS
_PSRN-RUN 48 + CONSTANT _PSRN-R-CALLS     \ calls made, which names the next's place
_PSRN-RUN 56 + CONSTANT _PSRN-R-CHANGES
_PSRN-RUN 64 + CONSTANT _PSRN-R-OP        \ the place of the operation called
_PSRN-RUN 72 + CONSTANT _PSRN-R-CHANGE?   \ whether it changes something
_PSRN-RUN 80 + CONSTANT _PSRN-R-DONE      \ the script said it is done
_PSRN-RUN 88 + CONSTANT _PSRN-R-STOP      \ why the run must stop, 0 for none
_PSRN-RUN 96 + CONSTANT _PSRN-R-KEY       \ 32 bytes: its dispatch key
_PSRN-RUN 128 + CONSTANT _PSRN-R-IDENTITY \ 32 bytes: the change it serves
_PSRN-RUN 160 + CONSTANT _PSRN-R-OUTCOME
_PSRN-RUN 168 + CONSTANT _PSRN-R-REASON
_PSRN-RUN 176 + CONSTANT _PSRN-R-TRIGGER  \ CV-SIZE bytes: what started it
_PSRN-R-TRIGGER CV-SIZE + CONSTANT _PSRN-R-STATE
_PSRN-R-STATE CV-SIZE + CONSTANT _PSRN-R-RESULT
_PSRN-R-RESULT CV-SIZE + CONSTANT _PSRN-R-NOTE   \ CV-SIZE bytes: its last note
_PSRN-R-NOTE CV-SIZE + CONSTANT _PSRN-R-CALL
_PSRN-R-CALL DCALL-SIZE + 7 + -8 AND CONSTANT _PSRN-STORE
_PSRN-STORE PSST-SIZE + CONSTANT PSRN-SIZE

: _PSRN.MAGIC       ( runner -- a ) _PSRN-MAGIC-OFF + ;
: _PSRN.SELF        ( runner -- a ) _PSRN-SELF + ;
: _PSRN.ACTIVATION  ( runner -- a ) _PSRN-ACTIVATION + ;
: _PSRN.POLICY      ( runner -- a ) _PSRN-POLICY + ;
: _PSRN.CLIENT      ( runner -- a ) _PSRN-CLIENT + ;
: _PSRN.REGISTRY    ( runner -- a ) _PSRN-REGISTRY + ;
: _PSRN.BUS         ( runner -- a ) _PSRN-BUS + ;
: _PSRN.BINDINGS    ( runner -- a ) _PSRN-BINDINGS + ;
: _PSRN.GRANTS      ( runner -- a ) _PSRN-GRANTS + ;
: _PSRN.INSTANCES   ( runner -- a ) _PSRN-INSTANCES + ;
: _PSRN.HANDLED     ( runner -- a ) _PSRN-HANDLED + ;
: _PSRN.REVISION    ( runner -- a ) _PSRN-REVISION + ;
: _PSRN.SCRIPTS     ( runner -- table ) _PSRN-SCRIPTS + ;
: _PSRN.WATCHES     ( runner -- table ) _PSRN-WATCHES + ;
: _PSRN.FLAGS       ( runner -- a ) _PSRN-FLAGS + ;
: _PSRN.REQ         ( runner -- a ) _PSRN-REQ + ;
: _PSRN.REQ-ROOM    ( runner -- a ) _PSRN-REQ-ROOM + ;
: _PSRN.TEXT        ( runner -- buffer ) _PSRN-TEXT + ;
: _PSRN.NOTE        ( runner -- buffer ) _PSRN-NOTE + ;
: _PSRN.HEAR        ( runner -- table ) _PSRN-HEAR + ;
: _PSRN.RESPONSE    ( runner -- response ) _PSRN-RESPONSE + ;
: _PSRN.AUTH        ( runner -- authority ) _PSRN-AUTH + ;
: _PSRN.MANDATE     ( runner -- mandate ) _PSRN-MANDATE + ;
: _PSRN.HANDLER     ( runner -- handler ) _PSRN-HANDLER + ;
: _PSRN.R-PHASE     ( runner -- a ) _PSRN-R-PHASE + ;
: _PSRN.R-SERIAL    ( runner -- a ) _PSRN-R-SERIAL + ;
: _PSRN.R-SCRIPT    ( runner -- a ) _PSRN-R-SCRIPT + ;
: _PSRN.R-MRUN      ( runner -- a ) _PSRN-R-MRUN + ;
: _PSRN.R-STEP      ( runner -- a ) _PSRN-R-STEP + ;
: _PSRN.R-STEPS     ( runner -- a ) _PSRN-R-STEPS + ;
: _PSRN.R-CALLS     ( runner -- a ) _PSRN-R-CALLS + ;
: _PSRN.R-CHANGES   ( runner -- a ) _PSRN-R-CHANGES + ;
: _PSRN.R-OP        ( runner -- a ) _PSRN-R-OP + ;
: _PSRN.R-CHANGE?   ( runner -- a ) _PSRN-R-CHANGE? + ;
: _PSRN.R-DONE      ( runner -- a ) _PSRN-R-DONE + ;
: _PSRN.R-STOP      ( runner -- a ) _PSRN-R-STOP + ;
: _PSRN.R-KEY       ( runner -- key ) _PSRN-R-KEY + ;
: _PSRN.R-IDENTITY  ( runner -- digest ) _PSRN-R-IDENTITY + ;
: _PSRN.R-OUTCOME   ( runner -- a ) _PSRN-R-OUTCOME + ;
: _PSRN.R-REASON    ( runner -- a ) _PSRN-R-REASON + ;
: _PSRN.R-TRIGGER   ( runner -- value ) _PSRN-R-TRIGGER + ;
: _PSRN.R-STATE     ( runner -- value ) _PSRN-R-STATE + ;
: _PSRN.R-RESULT    ( runner -- value ) _PSRN-R-RESULT + ;
: _PSRN.R-NOTE      ( runner -- value ) _PSRN-R-NOTE + ;
: _PSRN.R-CALL      ( runner -- call ) _PSRN-R-CALL + ;
: PSRN-STORE        ( runner -- store ) _PSRN-STORE + ;

\ The runner's flags.
1 CONSTANT _PSRN-F-OPENED      \ the first look, which asks for approvals, is done
2 CONSTANT _PSRN-F-WAITING-SAID \ the approvals' notice was given

: PSRN-VALID?  ( runner -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _PSRN.MAGIC @ _PSRN-MAGIC <> IF DROP 0 EXIT THEN
    DUP _PSRN.SELF @ = ;

\ What the runner shows changed.
: _PSRN-CHANGED  ( runner -- ) 1 SWAP _PSRN.REVISION +! ;

\ The wall clock in milliseconds, or -1 while it is not set.
: _PSRN-NOW  ( -- now ) DT-CLOCK-VALID? IF DT-NOW-MS ELSE -1 THEN ;

\ =====================================================================
\  Text
\ =====================================================================
\  A buffer is three cells: an address, its room and the bytes used.  It
\  grows to what it holds, doubling, so only memory bounds it.

: _PSRB-CLEAR  ( buffer -- ) 0 SWAP 16 + ! ;
: _PSRB$  ( buffer -- a u ) DUP @ SWAP 16 + @ ;
: _PSRB-FREE  ( buffer -- )
    DUP @ ?DUP IF DUP 2 PICK 8 + @ 0 FILL FREE THEN 24 0 FILL ;

\ Appends A U to BUFFER; false when memory refused room.
: _PSRB+  ( a u buffer -- ok? )
    >R DUP R@ 16 + @ + R@ 8 + @ > IF
        DUP R@ 16 + @ + R@ 8 + @ 2* MAX 64 MAX DUP ALLOCATE IF
            2DROP 2DROP R> DROP 0 EXIT
        THEN                                       ( a u room new )
        R@ _PSRB$ 2 PICK SWAP MOVE
        R@ @ ?DUP IF R@ 8 + @ 2DUP 0 FILL DROP FREE THEN
        R@ ! R@ 8 + !
    THEN
    R@ @ R@ 16 + @ + SWAP DUP R> 16 + +! MOVE -1 ;

\ The runner's text buffer, cleared, for one line it builds.
: _PSRN-TEXT0  ( runner -- ) _PSRN.TEXT _PSRB-CLEAR ;
: _PSRN-TEXT+  ( a u runner -- ) _PSRN.TEXT _PSRB+ DROP ;
: _PSRN-TEXT$  ( runner -- a u ) _PSRN.TEXT _PSRB$ ;

\ =====================================================================
\  The policy's scripts
\ =====================================================================
\  The runner reads the policy's script tables in place, through the view
\  Desk lends it; it holds no copy of them.

: _PSRN-RECORD  ( runner -- record ) _PSRN.POLICY @ ;
: _PSRN-PSCRIPT  ( index runner -- entry )
    PPOL-SCRIPTS SWAP _PSRN-RECORD PPOL-ENTRY ;
: _PSRN-PSTR  ( field runner -- a u ) _PSRN-RECORD PPOL-STR ;
: _PSRN-NAME$  ( index runner -- a u )
    TUCK _PSRN-PSCRIPT PPOL-SCRIPT.NAME SWAP _PSRN-PSTR ;
: _PSRN-LABEL$  ( index runner -- a u )
    TUCK _PSRN-PSCRIPT PPOL-SCRIPT.LABEL SWAP _PSRN-PSTR ;
: _PSRN-CODE$  ( index runner -- a u )
    TUCK _PSRN-PSCRIPT PPOL-SCRIPT.CODE SWAP _PSRN-PSTR ;
: _PSRN-PTRIGGER  ( row runner -- entry )
    PPOL-TRIGGERS SWAP _PSRN-RECORD PPOL-ENTRY ;
: _PSRN-POP  ( op runner -- entry )
    PPOL-OPERATIONS SWAP _PSRN-RECORD PPOL-ENTRY ;

\ The place among the policy's operations of operation N of those script
\ INDEX holds, in the policy's order, or -1.
: _PSRN-HELD  ( n index runner -- op | -1 )
    PPOL-OPERATIONS OVER _PSRN-RECORD PPOL-COUNT 0 ?DO
        OVER I 2 PICK _PSRN-RECORD PPOL-HOLDS? IF
            ROT ?DUP 0= IF 2DROP I UNLOOP EXIT THEN 1- -ROT
        THEN
    LOOP
    2DROP DROP -1 ;

\ Whether trigger row ROW is the first of its trigger: no row before it
\ of its script follows the same operation over the same binding.
: _PSRN-FIRST-ROW?  ( row runner -- flag )
    OVER 0 ?DO
        I OVER _PSRN-PTRIGGER 2 PICK 2 PICK _PSRN-PTRIGGER  ( row runner e r )
        OVER PPOL-TRIGGER.SCRIPT @ OVER PPOL-TRIGGER.SCRIPT @ =
        2 PICK PPOL-TRIGGER.OPERATION @ 2 PICK PPOL-TRIGGER.OPERATION @ = AND IF
            PPOL-TRIGGER.BINDING 2 PICK _PSRN-PSTR
            ROT PPOL-TRIGGER.BINDING 3 PICK _PSRN-PSTR STR-STR= IF
                2DROP 0 UNLOOP EXIT
            THEN
        ELSE
            2DROP
        THEN
    LOOP
    2DROP -1 ;

\ Whether trigger row ROW names the kind A U for its trigger: one of the
\ rows of its script that follow its operation over its binding does.
: _PSRN-KIND?  ( a u row runner -- flag )
    PPOL-TRIGGERS OVER _PSRN-RECORD PPOL-COUNT 0 ?DO
        I OVER _PSRN-PTRIGGER 2 PICK 2 PICK _PSRN-PTRIGGER   ( a u row runner e r )
        OVER PPOL-TRIGGER.SCRIPT @ OVER PPOL-TRIGGER.SCRIPT @ =
        2 PICK PPOL-TRIGGER.OPERATION @ 2 PICK PPOL-TRIGGER.OPERATION @ = AND IF
            OVER PPOL-TRIGGER.BINDING 3 PICK _PSRN-PSTR
            2 PICK PPOL-TRIGGER.BINDING 5 PICK _PSRN-PSTR STR-STR= IF
                DROP PPOL-TRIGGER.KIND OVER _PSRN-PSTR 5 PICK 5 PICK STR-STR= IF
                    2DROP 2DROP -1 UNLOOP EXIT
                THEN
            ELSE
                2DROP
            THEN
        ELSE
            2DROP
        THEN
    LOOP
    2DROP 2DROP 0 ;

: _PSRN-TAG-TRIGGER$  ( -- a u ) S" org.akashic.practice.script.trigger" ;
: _PSRN-TAG-TRIGGERS$  ( -- a u ) S" org.akashic.practice.script.triggers" ;
: _PSRN-TAG-CHANGE$  ( -- a u ) S" org.akashic.practice.script.change" ;
: _PSRN-TAG-CALL$  ( -- a u ) S" org.akashic.practice.script.call" ;
: _PSRN-TAG-WATCH$  ( -- a u ) S" org.akashic.practice.script.watch" ;
: _PSRN-TAG-BY-HAND$  ( -- a u ) S" org.akashic.practice.script.by-hand" ;

CREATE _PSRN-U64 8 ALLOT

\ Adds the length of A U as a u64 and then its bytes to the digest.
: _PSRN-ADD$  ( a u -- ) DUP _PSRN-U64 ! _PSRN-U64 8 SHA3-256-ADD SHA3-256-ADD ;
\ Adds N as a u64.
: _PSRN-ADD#  ( n -- ) _PSRN-U64 ! _PSRN-U64 8 SHA3-256-ADD ;

\ The trigger's feed, by its operation's component and id, and its
\ binding, into the open digest.
: _PSRN-ADD-FEED  ( row runner -- )
    TUCK _PSRN-PTRIGGER                        ( runner e )
    DUP PPOL-TRIGGER.OPERATION @ 2 PICK _PSRN-POP
    DUP PPOL-OP.COMPONENT 3 PICK _PSRN-PSTR _PSRN-ADD$
    PPOL-OP.ID 2 PICK _PSRN-PSTR _PSRN-ADD$
    PPOL-TRIGGER.BINDING SWAP _PSRN-PSTR _PSRN-ADD$ ;

\ The key of the trigger whose first row is ROW, at DST: SHA3-256 of a
\ tag, its feed's component and operation, and its binding.  A trigger
\ whose feed, component or binding changed is a new trigger, with a
\ cursor of its own; one whose kinds changed keeps its cursor.
: _PSRN-KEY!  ( row runner dst -- )
    >R SHA3-256-BEGIN _PSRN-TAG-TRIGGER$ SHA3-256-ADD _PSRN-ADD-FEED
    R> SHA3-256-END ;

\ The digest of script INDEX's triggers, at DST, which its permission
\ binds as when it runs: a tag, then each of its trigger rows' feed,
\ binding and kind, in the policy's order.
: _PSRN-TRIGGERS!  ( index runner dst -- )
    >R SHA3-256-BEGIN _PSRN-TAG-TRIGGERS$ SHA3-256-ADD
    PPOL-TRIGGERS OVER _PSRN-RECORD PPOL-COUNT 0 ?DO
        I OVER _PSRN-PTRIGGER PPOL-TRIGGER.SCRIPT @ 2 PICK = IF
            I OVER _PSRN-ADD-FEED
            I OVER _PSRN-PTRIGGER PPOL-TRIGGER.KIND OVER _PSRN-PSTR _PSRN-ADD$
        THEN
    LOOP
    2DROP R> SHA3-256-END ;

\ The label the Practice's bindings give the binding NAME names, or NAME.
: _PSRN-BINDING$  ( name-a name-u runner -- a u )
    _PSRN.BINDINGS @ ?DUP 0= IF EXIT THEN
    PBVIEW-RECORD ?DUP 0= IF EXIT THEN
    >R 2DUP R@ PBND-FIND DUP 0< IF 2DROP R> DROP EXIT THEN
    2SWAP 2DROP SWAP R> PBND-LABEL$ ;

\ =====================================================================
\  Notices
\ =====================================================================

\ Shows the notice the runner's notice buffer holds, at SEVERITY; the
\ text stays put until the next notice, as a toast may point at it.
: _PSRN-SAY  ( severity runner -- )
    >R R@ _PSRN.NOTE _PSRB$ _PSRN-NOTICE-MS 3 ROLL R> _PSRN.ACTIVATION @ RES-NOTICE ;

\ Starts a notice: the buffer cleared.
: _PSRN-NOTE0  ( runner -- ) _PSRN.NOTE _PSRB-CLEAR ;
: _PSRN-NOTE+  ( a u runner -- ) _PSRN.NOTE _PSRB+ DROP ;

\ =====================================================================
\  The scripts and their watches
\ =====================================================================

105 CONSTANT PSRN-R-BROKER     \ Desk's broker cannot be reached

: _PSRN-SCOUNT  ( runner -- n ) _PSRN.SCRIPTS RTAB-COUNT@ ;
: _PSRN-SNTH  ( i runner -- s ) _PSRN.SCRIPTS _PSRS-SIZE RTAB-NTH ;
: _PSRN-WCOUNT  ( runner -- n ) _PSRN.WATCHES RTAB-COUNT@ ;
: _PSRN-WNTH  ( i runner -- w ) _PSRN.WATCHES _PSRW-SIZE RTAB-NTH ;

\ The script whose RID is at RID, or 0.
: _PSRN-SBY-RID  ( rid runner -- s | 0 )
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH DUP _PSRS.RID 3 PICK RID= IF NIP NIP UNLOOP EXIT THEN DROP
    LOOP
    2DROP 0 ;

\ The store's record of script S.
: _PSRN-STORED  ( s runner -- script|0 ) SWAP _PSRS.RID SWAP PSRN-STORE PSST-SCRIPT-FIND ;

VARIABLE _PSMK-R
VARIABLE _PSMK-S
VARIABLE _PSMK-I

\ Fills the row S for the policy's script INDEX: its RID, the operands
\ of a run of it and their digest, the digest of its triggers, and its
\ step word, which a module of the image registers at the version the
\ policy names; without one, it cannot run here.  False when memory
\ refused the operands.
: _PSRN-SCRIPT!  ( index s -- ok? )
    _PSMK-S ! _PSMK-I !
    _PSMK-S @ _PSRS-SIZE 0 FILL
    _PSMK-I @ _PSMK-S @ _PSRS.INDEX !
    _PSMK-R @ _PSRN.ACTIVATION @ RACT.HEAD @ PHEAD.ID _PSMK-I @ _PSMK-R @ _PSRN-NAME$
        _PSMK-S @ _PSRS.RID PSCRIPT-RID
    _PSMK-I @ _PSMK-R @ _PSRN-RECORD 0 0 PPOL-SCRIPT-OPERANDS DROP   ( bytes )
    DUP ALLOCATE IF 2DROP 0 EXIT THEN                   ( bytes block )
    TUCK _PSMK-S @ _PSRS.OPS-A ! DUP _PSMK-S @ _PSRS.OPS-U !
    _PSMK-I @ _PSMK-R @ _PSRN-RECORD 2SWAP PPOL-SCRIPT-OPERANDS 2DROP
    SACT-SCRIPT-RUN SACT-SCHEMA _PSMK-S @ _PSRS.OPS-A @ _PSMK-S @ _PSRS.OPS-U @
        _PSMK-S @ _PSRS.DIGEST SACT-DIGEST
    _PSMK-I @ _PSMK-R @ _PSMK-S @ _PSRS.TRIGGERS _PSRN-TRIGGERS!
    _PSMK-I @ _PSMK-R @ _PSRN-CODE$ PSCRIPT-FIND           ( version xt )
    OVER _PSMK-I @ _PSMK-R @ _PSRN-PSCRIPT PPOL-SCRIPT.VERSION @ = OVER 0<> AND IF
        _PSMK-S @ _PSRS.STEP ! DROP
    ELSE
        2DROP PSRN-A-UNAVAILABLE _PSMK-S @ _PSRS.APPROVAL !
        PSRN-R-NO-STEP _PSMK-S @ _PSRS.WHY !
    THEN
    -1 ;

\ Adds a watch for each trigger of script INDEX: false when memory
\ refused one.
: _PSRN-WATCHES+  ( index runner -- ok? )
    PPOL-TRIGGERS OVER _PSRN-RECORD PPOL-COUNT 0 ?DO
        I OVER _PSRN-PTRIGGER PPOL-TRIGGER.SCRIPT @ 2 PICK =
        I 2 PICK _PSRN-FIRST-ROW? AND IF
            DUP _PSRN.WATCHES _PSRW-SIZE RTAB-RESERVE IF 2DROP 0 UNLOOP EXIT THEN
            DUP _PSRN-WCOUNT OVER _PSRN.WATCHES _PSRW-SIZE RTAB-INSERT   ( index runner w )
            DUP _PSRW-SIZE 0 FILL
            2 PICK OVER _PSRW.SCRIPT ! I OVER _PSRW.ROW !
            I 2 PICK ROT _PSRW.KEY _PSRN-KEY!
        THEN
    LOOP
    2DROP -1 ;

\ Makes the scripts' rows and their watches from the policy.  False when
\ memory refused one; what was made stays, for CLOSE to free.
: _PSRN-SCRIPTS-MAKE  ( runner -- ok? )
    DUP _PSMK-R !
    PPOL-SCRIPTS OVER _PSRN-RECORD PPOL-COUNT 0 ?DO
        DUP _PSRN.SCRIPTS _PSRS-SIZE RTAB-RESERVE IF DROP 0 UNLOOP EXIT THEN
        DUP _PSRN-SCOUNT OVER _PSRN.SCRIPTS _PSRS-SIZE RTAB-INSERT
        I SWAP _PSRN-SCRIPT! 0= IF DROP 0 UNLOOP EXIT THEN
        I OVER _PSRN-WATCHES+ 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ Frees the scripts' rows; their watches are closed already.
: _PSRN-SCRIPTS-FREE  ( runner -- )
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH _PSRS.OPS-A @ ?DUP IF FREE THEN
    LOOP
    DUP _PSRN.SCRIPTS _PSRS-SIZE RTAB-FREE
    _PSRN.WATCHES _PSRW-SIZE RTAB-FREE ;

\ =====================================================================
\  The store, brought to the policy
\ =====================================================================
\  As it opens, the runner brings its store to the policy: each script
\  the policy holds has its record, whose revision moves on when what the
\  person approves of it changed; each trigger has its cursor; and a
\  script or trigger the policy dropped goes, with a dropped script's
\  runs.

\ Whether the store's trigger T belongs to one of the watches.
: _PSRN-WATCHED?  ( t runner -- flag )
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH                              ( t runner w )
        DUP _PSRW.KEY 3 PICK PSST-T.KEY RID=
        SWAP _PSRW.SCRIPT @ 2 PICK _PSRN-SNTH _PSRS.RID 3 PICK PSST-T.SCRIPT RID= AND IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

\ Drops the store's triggers no watch follows, and the scripts the policy
\ dropped with their runs.
: _PSRN-DROP-GONE  ( runner -- )
    BEGIN
        0 OVER PSRN-STORE PSST-TRIGGER-COUNT@ 0 ?DO
            I 2 PICK PSRN-STORE PSST-TRIGGER-NTH DUP 3 PICK _PSRN-WATCHED? 0= IF
                NIP LEAVE
            THEN
            DROP
        LOOP
        ?DUP
    WHILE
        OVER PSRN-STORE PSST-TRIGGER-
    REPEAT
    BEGIN
        0 OVER PSRN-STORE PSST-SCRIPT-COUNT@ 0 ?DO
            I 2 PICK PSRN-STORE PSST-SCRIPT-NTH DUP PSST-S.RID 3 PICK _PSRN-SBY-RID 0= IF
                NIP LEAVE
            THEN
            DROP
        LOOP
        ?DUP
    WHILE
        \ Its runs go first, then the script.
        BEGIN
            0 2 PICK PSRN-STORE PSST-RUN-COUNT@ 0 ?DO
                I 3 PICK PSRN-STORE PSST-RUN-NTH DUP PSST-R.SCRIPT 3 PICK PSST-S.RID RID= IF
                    NIP LEAVE
                THEN
                DROP
            LOOP
            ?DUP
        WHILE
            2 PICK PSRN-STORE PSST-RUN-DROP DROP
        REPEAT
        PSST-S.RID OVER PSRN-STORE PSST-SCRIPT-
    REPEAT
    DROP ;

\ Whether run RUN made a change, or sent one whose end it has not
\ recorded.
: _PSRN-CHANGED?  ( run -- flag )
    DUP PSST-R.CHANGES @ 0<> SWAP PSST-R.FLAGS @ PSST-RF-CHANGING AND 0<> OR ;

\ Ends run RUN, an earlier session's, which never recorded its end: one
\ that made a change, or sent one, is indeterminate; one that made none
\ was cut off as Desk stopped, and may be run again.
: _PSRN-UNFINISHED  ( run runner -- )
    OVER _PSRN-CHANGED? IF
        SACT-O-INDETERMINATE SACT-R-INTERRUPTED
    ELSE
        SACT-O-CANCELLED SACT-R-SHUTDOWN
    THEN
    3 PICK PSST-R.REASON ! 2 PICK PSST-R.OUTCOME !
    PSST-ENDED 2 PICK PSST-R.PHASE !
    OVER PSST-R.FLAGS DUP @ PSST-RF-CHANGING INVERT AND SWAP !
    _PSRN-NOW 0 MAX 2 PICK PSST-R.ENDED !
    PSRN-STORE PSST-RUN-PUT DROP ;

\ Brings the store to the policy, saves it, which draws its identity the
\ first time, and ends the runs an earlier session left started.  False
\ when the store cannot be used.
: _PSRN-RECONCILE  ( runner -- ok? )
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH                              ( runner s )
        DUP _PSRS.RID I 3 PICK _PSRN-NAME$ 4 PICK PSRN-STORE PSST-SCRIPT+
        IF 2DROP DROP 0 UNLOOP EXIT THEN               ( runner s stored )
        DUP PSST-S.DIGEST 2 PICK _PSRS.DIGEST RID= 0= IF
            DUP PSST-S.DIGEST RID-ZERO? 0= IF 1 OVER PSST-S.REVISION +! THEN
            OVER _PSRS.DIGEST OVER PSST-S.DIGEST RID-COPY
        THEN
        2DROP
    LOOP
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH DUP _PSRW.SCRIPT @ 2 PICK _PSRN-SNTH _PSRS.RID
        SWAP _PSRW.KEY 2 PICK PSRN-STORE PSST-TRIGGER+ NIP IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DUP _PSRN-DROP-GONE
    DUP PSRN-STORE PSST-SAVE IF DROP 0 EXIT THEN
    DUP PSRN-STORE PSST-RUN-COUNT@ 0 ?DO
        I OVER PSRN-STORE PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-STARTED = IF
            OVER _PSRN-UNFINISHED
        ELSE
            DROP
        THEN
    LOOP
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH _PSRS.RID OVER PSRN-STORE PSST-PRUNE DROP
    LOOP
    DROP -1 ;

\ =====================================================================
\  Requests
\ =====================================================================

\ When script INDEX runs, in words, into the text buffer: each trigger,
\ "When <binding> reports <kind> or <kind>", and "By hand" for a script
\ the person may run by hand; "Never" for one with neither.
VARIABLE _PSWH-R
VARIABLE _PSWH-FIRST
: _PSRN-WHEN  ( index runner -- )
    DUP _PSWH-R ! _PSRN-TEXT0 -1 _PSWH-FIRST !
    _PSWH-R @ _PSRN-WCOUNT 0 ?DO
        I _PSWH-R @ _PSRN-WNTH DUP _PSRW.SCRIPT @ 2 PICK = IF
            _PSWH-FIRST @ IF S" When " ELSE S" ; when " THEN _PSWH-R @ _PSRN-TEXT+
            0 _PSWH-FIRST !
            _PSRW.ROW @ _PSWH-R @ _PSRN-PTRIGGER
            DUP PPOL-TRIGGER.BINDING _PSWH-R @ _PSRN-PSTR _PSWH-R @ _PSRN-BINDING$
                _PSWH-R @ _PSRN-TEXT+
            S"  reports " _PSWH-R @ _PSRN-TEXT+
            \ Each kind its trigger's rows name.
            -1 PPOL-TRIGGERS _PSWH-R @ _PSRN-RECORD PPOL-COUNT 0 ?DO   ( index e first )
                I _PSWH-R @ _PSRN-PTRIGGER
                DUP PPOL-TRIGGER.SCRIPT @ 3 PICK PPOL-TRIGGER.SCRIPT @ =
                OVER PPOL-TRIGGER.OPERATION @ 4 PICK PPOL-TRIGGER.OPERATION @ = AND
                OVER PPOL-TRIGGER.BINDING _PSWH-R @ _PSRN-PSTR
                    5 PICK PPOL-TRIGGER.BINDING _PSWH-R @ _PSRN-PSTR STR-STR= AND IF
                    SWAP 0= IF S"  or " _PSWH-R @ _PSRN-TEXT+ THEN
                    PPOL-TRIGGER.KIND _PSWH-R @ _PSRN-PSTR _PSWH-R @ _PSRN-TEXT+ 0
                ELSE
                    DROP
                THEN
            LOOP
            2DROP
        ELSE
            DROP
        THEN
    LOOP
    _PSWH-R @ _PSRN-PSCRIPT PPOL-SCRIPT.FLAGS @ PPOL-SCRIPT-F-RUN-NOW AND IF
        _PSWH-FIRST @ IF S" By hand" ELSE S" ; by hand" THEN _PSWH-R @ _PSRN-TEXT+
        0 _PSWH-FIRST !
    THEN
    _PSWH-FIRST @ IF S" Never" _PSWH-R @ _PSRN-TEXT+ THEN ;

\ The request buffer with room for BYTES, or 0 when memory refused it.
: _PSRN-REQ-ROOM  ( bytes runner -- request | 0 )
    2DUP _PSRN.REQ-ROOM @ > OVER _PSRN.REQ @ 0= OR IF
        DUP _PSRN.REQ @ ?DUP IF FREE THEN 0 OVER _PSRN.REQ ! 0 OVER _PSRN.REQ-ROOM !
        OVER ALLOCATE IF 2DROP DROP 0 EXIT THEN        ( bytes runner new )
        OVER _PSRN.REQ ! TUCK _PSRN.REQ-ROOM !
    ELSE
        NIP
    THEN
    _PSRN.REQ @ ;

VARIABLE _PSRQ-S
VARIABLE _PSRQ-RUN
VARIABLE _PSRQ-R

\ The request for script S's runs: one that names no occurrence, for an
\ approval, a standing or a watch, for RUN 0; the hand-over of RUN, one
\ of its runs, otherwise.  It names the Practice, the runner's store,
\ the script's RID and revision, the permission the store records for
\ it, the digests of its operands and triggers, its label as its title,
\ when it runs, and its operands.  It stays put until the next request;
\ 0 when memory refused it.
: _PSRN-REQUEST  ( s run runner -- request | 0 )
    _PSRQ-R ! _PSRQ-RUN ! _PSRQ-S !
    _PSRQ-S @ _PSRS.INDEX @ _PSRQ-R @ _PSRN-WHEN
    _PSRQ-S @ _PSRS.INDEX @ _PSRQ-R @ _PSRN-LABEL$ NIP
    _PSRQ-R @ _PSRN-TEXT$ NIP _PSRQ-S @ _PSRS.OPS-U @ SDSP-REQUEST-SIZE
    DUP _PSRQ-R @ _PSRN-REQ-ROOM ?DUP 0= IF DROP 0 EXIT THEN
    TUCK SDSP-REQUEST-INIT >R
    SACT-SCRIPT-RUN R@ SDSP-R.ACTION ! SACT-SCHEMA R@ SDSP-R.SCHEMA !
    _PSRQ-R @ _PSRN.ACTIVATION @ RACT.HEAD @ PHEAD.ID R@ SDSP-R.PRACTICE RID-COPY
    _PSRQ-R @ PSRN-STORE PSST-IDENTITY R@ SDSP-R.STORE RID-COPY
    _PSRQ-S @ _PSRS.RID R@ SDSP-R.SCHEDULE RID-COPY
    _PSRQ-S @ _PSRQ-R @ _PSRN-STORED ?DUP IF
        DUP PSST-S.REVISION @ R@ SDSP-R.REVISION !
        DUP PSST-S.PERMISSION R@ SDSP-R.PERMISSION RID-COPY
        PSST-S.PREVISION @ R@ SDSP-R.PERMISSION-REVISION !
    THEN
    _PSRQ-S @ _PSRS.DIGEST R@ SDSP-R.OPERANDS-DIGEST RID-COPY
    _PSRQ-S @ _PSRS.TRIGGERS R@ SDSP-R.TRIGGER-DIGEST RID-COPY
    _PSRQ-RUN @ ?DUP IF
        DUP PSST-R.SERIAL @ R@ SDSP-R.OCCURRENCE !
        DUP PSST-R.KIND @ R@ SDSP-R.KIND !
        PSST-R.KEY R@ SDSP-R.KEY RID-COPY
    THEN
    _PSRQ-S @ _PSRS.INDEX @ _PSRQ-R @ _PSRN-LABEL$ R@ SDSP-TAIL+
    _PSRQ-R @ _PSRN-TEXT$ R@ SDSP-TAIL+
    _PSRQ-S @ _PSRS.OPS-A @ _PSRQ-S @ _PSRS.OPS-U @ R@ SDSP-TAIL+
    R> ;

\ A response with no summary room, cleared.
: _PSRN-RESPONSE0  ( runner -- response )
    _PSRN.RESPONSE 0 OVER SDSP-RESPONSE-INIT ;

\ =====================================================================
\  Approvals
\ =====================================================================

\ How script S stands, as the broker answers: unavailable without one.
: _PSRN-STANDING  ( s runner -- standing )
    DUP _PSRN.CLIENT @ 0= IF 2DROP SDSP-A-UNAVAILABLE EXIT THEN
    TUCK 0 SWAP _PSRN-REQUEST ?DUP 0= IF DROP SDSP-A-UNAVAILABLE EXIT THEN
    SWAP _PSRN.CLIENT @ SDSP-CHECK IF DROP SDSP-A-UNAVAILABLE THEN ;

\ Asks the broker to have the person approve script S.
: _PSRN-ASK  ( s runner -- )
    2DUP 0 SWAP _PSRN-REQUEST ?DUP 0= IF 2DROP EXIT THEN
    OVER _PSRN.CLIENT @ SDSP-ASK                       ( s runner id status )
    DUP SDSP-S-PENDING = OVER SDSP-S-ALLOWED = OR IF
        DROP 2 PICK _PSRS.ASK ! PSRN-A-ASKING 2 PICK _PSRS.APPROVAL !
        0 ROT _PSRS.WHY ! _PSRN-CHANGED EXIT
    THEN
    NIP SDSP-S-INVALID = IF SACT-R-INVALID ELSE PSRN-R-BROKER THEN
    2 PICK _PSRS.WHY ! PSRN-A-NEEDED ROT _PSRS.APPROVAL ! _PSRN-CHANGED ;

\ Takes STANDING, how script S stands now.  ASK? asks the person again
\ for a script that has no standing permission, as the runner does when
\ it opens; otherwise only a script whose approved form changed is
\ asked about again, and one revoked or refused waits for the person.
: _PSRN-STOOD  ( standing ask? s runner -- )
    >R >R
    OVER SDSP-A-APPROVED = IF
        2DROP PSRN-A-APPROVED R@ _PSRS.APPROVAL ! 0 R> _PSRS.WHY ! R> _PSRN-CHANGED EXIT
    THEN
    SWAP DUP SDSP-A-CHANGED = ROT OR                  ( standing ask-again? )
    OVER SDSP-A-PRACTICE <> AND OVER SDSP-A-UNAVAILABLE <> AND IF
        DROP R> R> _PSRN-ASK EXIT
    THEN
    CASE
        SDSP-A-NONE OF SACT-R-NOT-APPROVED PSRN-A-NEEDED ENDOF
        SDSP-A-WITHDRAWN OF SACT-R-REVOKED PSRN-A-NEEDED ENDOF
        SDSP-A-CHANGED OF SACT-R-CHANGED PSRN-A-NEEDED ENDOF
        SDSP-A-PRACTICE OF SACT-R-PRACTICE PSRN-A-NEEDED ENDOF
        >R PSRN-R-BROKER PSRN-A-UNAVAILABLE R>
    ENDCASE
    R@ _PSRS.APPROVAL ! R> _PSRS.WHY ! R> _PSRN-CHANGED ;

\ Asks the broker how the approval asked for script S was answered, and
\ takes the answer: a permission granted is recorded in the store.
: _PSRN-ASKED  ( s runner -- )
    OVER _PSRS.ASK @ OVER _PSRN-RESPONSE0 2 PICK _PSRN.CLIENT @ SDSP-ASKED
    CASE
        SDSP-S-PENDING OF 2DROP ENDOF
        SDSP-S-ALLOWED OF
            2DUP _PSRN-STORED ?DUP IF
                OVER _PSRN.RESPONSE SDSP-P.PERMISSION OVER PSST-S.PERMISSION RID-COPY
                OVER _PSRN.RESPONSE SDSP-P.PERMISSION-REVISION @ SWAP PSST-S.PREVISION !
                DUP PSRN-STORE PSST-SAVE IF
                    PSRN-R-STORE 2 PICK _PSRS.WHY ! PSRN-A-UNAVAILABLE ROT _PSRS.APPROVAL !
                    _PSRN-CHANGED EXIT
                THEN
            THEN
            \ The permission stands only as the broker says it does.
            OVER OVER _PSRN-STANDING 0 3 PICK 3 PICK _PSRN-STOOD 2DROP
        ENDOF
        SDSP-S-REFUSED OF
            PSRN-R-REFUSED 2 PICK _PSRS.WHY ! PSRN-A-NEEDED ROT _PSRS.APPROVAL !
            _PSRN-CHANGED
        ENDOF
        >R SACT-R-NOT-APPROVED 2 PICK _PSRS.WHY ! PSRN-A-NEEDED ROT _PSRS.APPROVAL !
        _PSRN-CHANGED R>
    ENDCASE ;

\ =====================================================================
\  Values
\ =====================================================================

\ VALUE's typed form (IVJSON-TYPED-ENCODE) into BUFFER, which grows until
\ it fits: its address and length, and 0, or an IVJSON- error.
: _PSRN-ENCODE  ( value buffer -- a u ior )
    BEGIN
        OVER OVER @ 2 PICK 8 + @ IVJSON-TYPED-ENCODE
        DUP IVJSON-E-CAPACITY =
    WHILE
        2DROP DUP 8 + @ 2* 256 MAX DUP ALLOCATE IF
            2DROP 2DROP 0 0 IVJSON-E-NOMEM EXIT
        THEN                                          ( value buffer room new )
        2 PICK @ ?DUP IF 3 PICK 8 + @ 2DUP 0 FILL DROP FREE THEN
        2 PICK ! OVER 8 + !
    REPEAT                                            ( value buffer u ior )
    ?DUP IF >R 2DROP DROP 0 0 R> EXIT THEN
    OVER 16 + ! NIP DUP @ SWAP 16 + @ 0 ;

\ A string value of A U into VALUE: false when memory refused it.
: _PSRN-STRING!  ( a u value -- ok? ) CV-STRING! 0= ;

\ The text of string value V, or 0 0 for another type.
: _PSRN-TEXT@  ( v -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

\ =====================================================================
\  Watches
\ =====================================================================
\  A watch holds one request of its trigger's change feed open, under the
\  watch authority Desk's broker compiles for that trigger while its
\  script's permission stands.  A feed follows the change-feed contract
\  (interop/change-feed.f): it takes { after, limit, wait } and the
\  operands its scope fills, and answers { changes, next, end, gap },
\  each change a map with its kind, its cursor at, the resource it
\  concerns and that resource's revision.  Every answer is checked
\  against the contract before the runner reads it.  A trigger without
\  its first place asks first where the feed ends (limit 0, no wait),
\  and starts there: from now.

: _PSRN-WSCRIPT  ( w runner -- s ) SWAP _PSRW.SCRIPT @ SWAP _PSRN-SNTH ;

\ The store's trigger of watch W.
: _PSRN-WTRIGGER  ( w runner -- t | 0 )
    2DUP _PSRN-WSCRIPT _PSRS.RID ROT _PSRW.KEY ROT PSRN-STORE PSST-TRIGGER-FIND ;

\ How many of script S's runs wait.
: _PSRN-WAITING  ( s runner -- n )
    0 SWAP PSRN-STORE DUP PSST-RUN-COUNT@ 0 ?DO
        I OVER PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-WAITING =
        SWAP PSST-R.SCRIPT 4 PICK _PSRS.RID RID= AND IF SWAP 1+ SWAP THEN
    LOOP
    DROP NIP ;

\ Script S's backlog, as the policy states it.
: _PSRN-BACKLOG  ( s runner -- n ) SWAP _PSRS.INDEX @ SWAP _PSRN-PSCRIPT PPOL-SCRIPT.BACKLOG @ ;

\ Whether script S may be followed: approved, with a step word, and not
\ disabled by the person.
: _PSRN-LIVE?  ( s runner -- flag )
    OVER _PSRS.APPROVAL @ PSRN-A-APPROVED <> IF 2DROP 0 EXIT THEN
    OVER _PSRS.STEP @ 0= IF 2DROP 0 EXIT THEN
    _PSRN-STORED ?DUP 0= IF 0 EXIT THEN
    PSST-S.FLAGS @ PSST-SF-DISABLED AND 0= ;

\ Adds to the notice the label of watch W's binding, or of its script.
: _PSRN-WBINDING+  ( w runner -- )
    OVER _PSRW.ROW @ OVER _PSRN-PTRIGGER PPOL-TRIGGER.BINDING OVER _PSRN-PSTR
    2 PICK _PSRN-BINDING$ 2 PICK _PSRN-NOTE+ 2DROP ;
: _PSRN-WLABEL+  ( w runner -- )
    2DUP _PSRN-WSCRIPT _PSRS.INDEX @ OVER _PSRN-LABEL$ 2 PICK _PSRN-NOTE+ 2DROP ;

\ Says that watch W cannot be sent, once, until it is sent again.  For a
\ binding that cannot be used: "Binding <label> cannot be used, so script
\ <label> does not run."  For any other reason, such as an answer
\ outside the change-feed contract: "Script <label> stopped following
\ <label>; see its scripts screen", where its trigger's row says why.
: _PSRN-BLOCKED-SAY  ( w runner -- )
    OVER _PSRW.FLAGS @ _PSRW-F-NOTICED AND IF 2DROP EXIT THEN
    OVER _PSRW.FLAGS DUP @ _PSRW-F-NOTICED OR SWAP !
    DUP _PSRN-NOTE0
    OVER _PSRW.WHY @ SACT-R-BINDING = IF
        S" Binding " 2 PICK _PSRN-NOTE+ 2DUP _PSRN-WBINDING+
        S"  cannot be used, so script " 2 PICK _PSRN-NOTE+ 2DUP _PSRN-WLABEL+
        S"  does not run." 2 PICK _PSRN-NOTE+
    ELSE
        S" Script " 2 PICK _PSRN-NOTE+ 2DUP _PSRN-WLABEL+
        S"  stopped following " 2 PICK _PSRN-NOTE+ 2DUP _PSRN-WBINDING+
        S" ; see its scripts screen" 2 PICK _PSRN-NOTE+
    THEN
    NIP _PSRN-WARNING SWAP _PSRN-SAY ;

\ Frees what watch W holds: its call and its run record, whose child
\ Context goes back to the broker.  Its call is not with an owner.
: _PSRN-WATCH-FREE  ( w -- )
    DUP _PSRW.RUN @ ?DUP IF
        OVER _PSRW.CALL DCALL-FREE MRUN-FREE 0 OVER _PSRW.RUN !
    THEN
    PSRN-W-CLOSED SWAP _PSRW.STATE ! ;

\ Blocks watch W for WHY: what it holds goes, and the person is told.
: _PSRN-WATCH-BLOCK  ( why w runner -- )
    >R TUCK _PSRW.WHY ! DUP _PSRN-WATCH-FREE PSRN-W-BLOCKED OVER _PSRW.STATE !
    R@ _PSRN-BLOCKED-SAY R> _PSRN-CHANGED ;

\ The live instance and the capability of facet entry ENTRY, or 0 0.
: _PSRN-TARGET  ( entry runner -- instance cap | 0 0 )
    >R DUP CFENTRY.TARGET-ID @ OVER CFENTRY.TARGET-GEN @ R> _PSRN.REGISTRY @
    CREG-INST-FIND ?DUP 0= IF DROP 0 0 EXIT THEN        ( entry instance )
    SWAP DUP CFENTRY.OP SWAP CFENTRY.OP-U @ 2 PICK CINST-DESC COMP-CAP-FIND
    ?DUP 0= IF DROP 0 0 THEN ;

CREATE _PSRN-WARGS CV-SIZE ALLOT  _PSRN-WARGS CV-INIT
VARIABLE _PSWA-W
VARIABLE _PSWA-R
VARIABLE _PSWA-P

\ Watch W's feed arguments, in _PSRN-WARGS: { after, limit, wait }.  A
\ PROBE? asks where the feed ends: after null, limit 0, no wait.  Any
\ other request follows from the trigger's cursor, for as many changes
\ as its script's backlog has room for, and waits for the next.  False
\ when memory refused them, or the cursor could not be read.
: _PSRN-WATCH-ARGS  ( probe? w runner -- ok? )
    _PSWA-R ! _PSWA-W ! _PSWA-P !
    _PSRN-WARGS CV-FREE
    3 _PSRN-WARGS CV-MAP! IF 0 EXIT THEN
    CFEED-AFTER$ 0 _PSRN-WARGS CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSWA-P @ IF
        DROP
    ELSE
        _PSWA-W @ _PSWA-R @ _PSRN-WTRIGGER ?DUP 0= IF DROP 0 EXIT THEN
        PSST-T.CURSOR BSLOT$ ROT IVJSON-TYPED-DECODE IF 0 EXIT THEN
    THEN
    CFEED-LIMIT$ 1 _PSRN-WARGS CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSWA-P @ IF
        0
    ELSE
        _PSWA-W @ _PSWA-R @ _PSRN-WSCRIPT DUP _PSWA-R @ _PSRN-BACKLOG
        SWAP _PSWA-R @ _PSRN-WAITING - 1 MAX
    THEN
    SWAP CV-INT!
    CFEED-WAIT$ 2 _PSRN-WARGS CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSWA-P @ 0= SWAP CV-BOOL!
    -1 ;

CREATE _PSRN-INV 32 ALLOT

\ The invocation id of watch W's next request, into _PSRN-INV: SHA3-256 of
\ a tag, its key and the count of its requests.
: _PSRN-WATCH-INV  ( w -- )
    SHA3-256-BEGIN _PSRN-TAG-WATCH$ SHA3-256-ADD
    DUP _PSRW.KEY 32 SHA3-256-ADD
    1 OVER _PSRW.SENT +! _PSRW.SENT @ _PSRN-ADD#
    _PSRN-INV SHA3-256-END ;

\ Sends watch W's feed request: a probe for PROBE? true, else the wait.
: _PSRN-WATCH-SEND  ( probe? w runner -- )
    >R
    2DUP R@ _PSRN-WATCH-ARGS 0= IF NIP PSRN-R-FEED SWAP R> _PSRN-WATCH-BLOCK EXIT THEN
    SWAP IF _PSRW-F-PROBE ELSE 0 THEN OVER _PSRW.FLAGS @ _PSRW-F-PROBE INVERT AND OR
        OVER _PSRW.FLAGS !
    DUP _PSRW.RUN @ MRUN.FACET 0 SWAP CFACET-NTH ?DUP 0= IF
        SACT-R-BINDING SWAP R> _PSRN-WATCH-BLOCK EXIT
    THEN
    R@ _PSRN-TARGET                                    ( w instance cap | w 0 0 )
    OVER 0= IF 2DROP SACT-R-BINDING SWAP R> _PSRN-WATCH-BLOCK EXIT THEN
    2 PICK _PSRN-WATCH-INV
    _PSRN-WARGS 0 _PSRN-INV 5 PICK _PSRW.CALL DCALL-CALL     ( w status )
    ?DUP IF DROP SACT-R-BINDING SWAP R> _PSRN-WATCH-BLOCK EXIT THEN
    PSRN-W-HELD OVER _PSRW.STATE ! 0 OVER _PSRW.WHY !
    _PSRW.FLAGS DUP @ _PSRW-F-NOTICED INVERT AND SWAP !
    R> _PSRN-CHANGED ;

VARIABLE _PSWO-W
VARIABLE _PSWO-R
VARIABLE _PSWO-S

\ Opens watch W, when its script may be followed and its backlog has
\ room: the broker compiles the trigger's watch authority while the
\ script's permission stands, which the watch's run record copies, and
\ the watch sends its feed's request under it.  A trigger without its
\ first place asks first where the feed ends.
: _PSRN-WATCH-OPEN  ( w runner -- )
    _PSWO-R ! _PSWO-W !
    _PSWO-W @ _PSWO-R @ _PSRN-WSCRIPT _PSWO-S !
    _PSWO-S @ _PSWO-R @ _PSRN-LIVE? 0= IF EXIT THEN
    _PSWO-W @ _PSWO-R @ _PSRN-WTRIGGER ?DUP 0= IF EXIT THEN
    PSST-T.FLAGS @ PSST-TF-HELD AND IF PSRN-W-FULL _PSWO-W @ _PSRW.STATE ! EXIT THEN
    _PSWO-S @ _PSWO-R @ _PSRN-WAITING _PSWO-S @ _PSWO-R @ _PSRN-BACKLOG < 0= IF
        PSRN-W-FULL _PSWO-W @ _PSRW.STATE ! EXIT
    THEN
    _PSWO-S @ 0 _PSWO-R @ _PSRN-REQUEST ?DUP 0= IF EXIT THEN
    _PSWO-W @ _PSRW.ROW @ _PSWO-R @ _PSRN.AUTH DUP SDSP-AUTHORITY-SIZE 0 FILL
    _PSWO-R @ _PSRN.CLIENT @ SDSP-WATCH                  ( standing status )
    OVER SDSP-A-APPROVED <> IF
        DROP 0 _PSWO-S @ _PSWO-R @ _PSRN-STOOD EXIT
    THEN
    NIP ?DUP IF
        SDSP-S-NOMEM = IF SACT-R-CAPACITY ELSE SACT-R-BINDING THEN
        _PSWO-W @ _PSWO-R @ _PSRN-WATCH-BLOCK EXIT
    THEN
    \ The broker lends the child Context, and keeps the Mandate and the
    \ facet in its scratch: the watch's run record copies them.
    _PSWO-R @ _PSRN.AUTH DUP SDSP-AUTH.HEAD @ OVER SDSP-AUTH.CHILD @
    2 PICK SDSP-AUTH.MANDATE @ 3 PICK SDSP-AUTH.FACET @ MRUN-NEW   ( auth run status )
    ?DUP IF
        >R DROP DUP SDSP-AUTH.CHILD @ OVER SDSP-AUTH.RELEASE-CX @
        ROT SDSP-AUTH.RELEASE-XT @ EXECUTE
        R> MRUN-S-NOMEM = IF SACT-R-CAPACITY ELSE SACT-R-INTERNAL THEN
        _PSWO-W @ _PSWO-R @ _PSRN-WATCH-BLOCK EXIT
    THEN
    OVER SDSP-AUTH.RELEASE-XT @ ROT SDSP-AUTH.RELEASE-CX @ 2 PICK MRUN-LENT!
    DUP _PSWO-W @ _PSRW.RUN !
    _PSWO-R @ _PSRN.BUS @ _PSWO-R @ _PSRN.AUTH SDSP-AUTH.CALLER @
        _PSWO-W @ _PSRW.CALL DCALL-INIT
    _PSWO-W @ _PSRW.CALL DCALL-MANDATE! IF
        SACT-R-INTERNAL _PSWO-W @ _PSWO-R @ _PSRN-WATCH-BLOCK EXIT
    THEN
    _PSWO-W @ _PSWO-R @ _PSRN-WTRIGGER PSST-T.FLAGS @ PSST-TF-PLACED AND 0=
    _PSWO-W @ _PSWO-R @ _PSRN-WATCH-SEND ;

\ Closes watch W: a request with its owner is cancelled, and the watch
\ lets its run go once the owner has answered.
: _PSRN-WATCH-CLOSE  ( w runner -- )
    OVER _PSRW.RUN @ 0= IF DROP PSRN-W-CLOSED SWAP _PSRW.STATE ! EXIT THEN
    OVER _PSRW.CALL DCALL.STATE @ DUP DCALL-S-QUEUED = SWAP DCALL-S-APPROVAL = OR IF
        OVER _PSRW.CALL DCALL-CANCEL DROP
        OVER _PSRW.CALL DCALL.STATE @ DCALL-S-COMPLETE <> IF
            PSRN-W-CLOSING ROT _PSRW.STATE ! _PSRN-CHANGED EXIT
        THEN
    THEN
    _PSRN-CHANGED _PSRN-WATCH-FREE ;

\ Closes every watch of script S.
: _PSRN-UNWATCH  ( s runner -- )
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH DUP _PSRW.SCRIPT @ 3 PICK _PSRS.INDEX @ = IF
            OVER _PSRN-WATCH-CLOSE
        ELSE
            DROP
        THEN
    LOOP
    2DROP ;

\ =====================================================================
\  A feed's answer
\ =====================================================================

CREATE _PSRN-TRIG CV-SIZE ALLOT  _PSRN-TRIG CV-INIT
CREATE _PSRN-ID 32 ALLOT
VARIABLE _PSFT-W
VARIABLE _PSFT-R
VARIABLE _PSFT-C

\ The value at key A U of map M, or 0.
: _PSRN-FIELD  ( a u m -- v | 0 )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
    CV-MAP-FIND ;

\ The identity of change C of watch _PSFT-W, into _PSRN-ID: SHA3-256 of a
\ tag, the trigger's key and the typed form of the change's cursor.
\ False when the change has no cursor that can be written.
: _PSRN-CHANGE-ID  ( c -- ok? )
    CFEED-AT$ ROT _PSRN-FIELD ?DUP 0= IF 0 EXIT THEN
    _PSFT-R @ _PSRN.TEXT _PSRN-ENCODE IF 2DROP 0 EXIT THEN
    SHA3-256-BEGIN _PSRN-TAG-CHANGE$ SHA3-256-ADD
    _PSFT-W @ _PSRW.KEY 32 SHA3-256-ADD _PSRN-ADD$
    _PSRN-ID SHA3-256-END -1 ;

\ What starts a run for change C of watch _PSFT-W, into _PSRN-TRIG:
\ { kind, binding, feed, change }, the change as the owner gave it.
\ False when memory refused it.
: _PSRN-TRIGGER-MAP  ( c -- ok? )
    _PSFT-C !
    _PSRN-TRIG CV-FREE 4 _PSRN-TRIG CV-MAP! IF 0 EXIT THEN
    S" kind" 0 _PSRN-TRIG CV-MAP-SLOT! IF DROP 0 EXIT THEN
    >R CFEED-KIND$ _PSFT-C @ _PSRN-FIELD _PSRN-TEXT@ R> _PSRN-STRING! 0= IF 0 EXIT THEN
    S" binding" 1 _PSRN-TRIG CV-MAP-SLOT! IF DROP 0 EXIT THEN
    >R _PSFT-W @ _PSRW.ROW @ _PSFT-R @ _PSRN-PTRIGGER PPOL-TRIGGER.BINDING
        _PSFT-R @ _PSRN-PSTR R> _PSRN-STRING! 0= IF 0 EXIT THEN
    S" feed" 2 _PSRN-TRIG CV-MAP-SLOT! IF DROP 0 EXIT THEN
    >R _PSFT-W @ _PSRW.ROW @ _PSFT-R @ _PSRN-PTRIGGER PPOL-TRIGGER.OPERATION @
        _PSFT-R @ _PSRN-POP PPOL-OP.ID _PSFT-R @ _PSRN-PSTR R> _PSRN-STRING! 0= IF
        0 EXIT
    THEN
    S" change" 3 _PSRN-TRIG CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSFT-C @ SWAP CV-COPY 0= ;

\ Records change C of watch _PSFT-W as a waiting run of its script, when
\ the trigger names its kind and no run of that change is recorded yet.
\ False when the store could not record it.
: _PSRN-OCCURRENCE  ( c -- ok? )
    DUP CFEED-KIND$ ROT _PSRN-FIELD _PSRN-TEXT@ DUP 0= IF 2DROP DROP -1 EXIT THEN
    _PSFT-W @ _PSRW.ROW @ _PSFT-R @ _PSRN-KIND? 0= IF DROP -1 EXIT THEN
    DUP _PSRN-CHANGE-ID 0= IF DROP -1 EXIT THEN
    _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSRS.RID _PSRN-ID _PSFT-R @ PSRN-STORE
        PSST-RUN-IDENTITY? IF DROP -1 EXIT THEN
    _PSRN-TRIGGER-MAP 0= IF 0 EXIT THEN
    _PSRN-TRIG _PSFT-R @ _PSRN.TEXT _PSRN-ENCODE IF 2DROP 0 EXIT THEN   ( a u )
    >R >R _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSRS.RID SDSP-K-ON-TIME
    _PSFT-W @ _PSRW.KEY _PSRN-ID R> R> _PSRN-NOW _PSFT-R @ PSRN-STORE PSST-RUN-NEW
    NIP 0= _PSRN-TRIG CV-FREE ;

\ Puts the typed form of value V into slot SLOT: false when it could not.
: _PSRN-SLOT!  ( v slot -- ok? )
    >R DUP 0= IF DROP R> DROP 0 EXIT THEN
    _PSFT-R @ _PSRN.TEXT _PSRN-ENCODE IF 2DROP R> DROP 0 EXIT THEN
    R> BSLOT! 0= ;

\ Says that more changes than its backlog wait for script S.
: _PSRN-HELD-SAY  ( s runner -- )
    DUP _PSRN-NOTE0 SWAP _PSRS.INDEX @ OVER _PSRN-LABEL$ 2 PICK _PSRN-NOTE+
    S" : more changes wait than its backlog; see its scripts screen" 2 PICK _PSRN-NOTE+
    _PSRN-WARNING SWAP _PSRN-SAY ;

\ Says that the owner of watch W's feed no longer kept changes it had not
\ given.
: _PSRN-GAP-SAY  ( w runner -- )
    DUP _PSRN-NOTE0 2DUP _PSRN-WSCRIPT _PSRS.INDEX @ OVER _PSRN-LABEL$ 2 PICK _PSRN-NOTE+
    S" : changes were missed; see its scripts screen" 2 PICK _PSRN-NOTE+
    NIP _PSRN-WARNING SWAP _PSRN-SAY ;

\ Takes the answer of watch W's feed, once it follows the change-feed
\ contract for the limit its request asked; an answer outside it blocks
\ the watch.  A probe's end becomes the trigger's first cursor; a wait's
\ changes become waiting runs, in order, and the cursor moves on once
\ they are recorded.  The watch then waits again, or, when its script's
\ backlog is full, closes until it has room; when more changes than the
\ backlog wait, the trigger holds for the person.
: _PSRN-FEED-TAKE  ( w runner -- )
    _PSFT-R ! _PSFT-W !
    _PSFT-W @ _PSRW.CALL DCALL.REQUEST @ CBR.RESULT _PSFT-C !
    _PSFT-W @ _PSFT-R @ _PSRN-WTRIGGER ?DUP 0= IF EXIT THEN   ( t )
    _PSFT-C @ _PSFT-W @ _PSRW.CALL DCALL.REQUEST @ CBR.ARGS CFEED-REQUEST DROP NIP
    CFEED-CHECK IF
        DROP PSRN-R-FEED _PSFT-W @ _PSFT-R @ _PSRN-WATCH-BLOCK EXIT
    THEN
    _PSFT-W @ _PSRW.FLAGS @ _PSRW-F-PROBE AND IF
        CFEED-END$ _PSFT-C @ _PSRN-FIELD OVER PSST-T.CURSOR _PSRN-SLOT!
        CFEED-END$ _PSFT-C @ _PSRN-FIELD 2 PICK PSST-T.END _PSRN-SLOT! AND 0= IF
            DROP PSRN-R-FEED _PSFT-W @ _PSFT-R @ _PSRN-WATCH-BLOCK EXIT
        THEN
        DUP PSST-T.FLAGS DUP @ PSST-TF-PLACED OR SWAP !
    ELSE
        CFEED-CHANGES$ _PSFT-C @ _PSRN-FIELD DUP CV-LEN@ 0 ?DO
            I OVER CV-LIST-NTH _PSRN-OCCURRENCE 0= IF
                2DROP PSRN-R-STORE _PSFT-W @ _PSFT-R @ _PSRN-WATCH-BLOCK
                UNLOOP EXIT
            THEN
        LOOP
        DROP
        _PSFT-W @ _PSRW.CALL DCALL.REQUEST @ CBR.RESULT _PSFT-C !
        CFEED-NEXT$ _PSFT-C @ _PSRN-FIELD OVER PSST-T.CURSOR _PSRN-SLOT!
        CFEED-END$ _PSFT-C @ _PSRN-FIELD 2 PICK PSST-T.END _PSRN-SLOT! AND 0= IF
            DROP PSRN-R-FEED _PSFT-W @ _PSFT-R @ _PSRN-WATCH-BLOCK EXIT
        THEN
        CFEED-GAP$ _PSFT-C @ _PSRN-FIELD CV-DATA@
        IF
            DUP PSST-T.FLAGS DUP @ PSST-TF-GAP OR SWAP !
            _PSFT-W @ _PSFT-R @ _PSRN-GAP-SAY
        THEN
        \ More changes than the backlog: the trigger holds for the person.
        _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSFT-R @ _PSRN-WAITING
        _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSFT-R @ _PSRN-BACKLOG < 0= IF
            DUP PSST-T.CURSOR BSLOT$ 2 PICK PSST-T.END BSLOT$ STR-STR= 0= IF
                DUP PSST-T.FLAGS DUP @ PSST-TF-HELD OR SWAP !
                _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSFT-R @ _PSRN-HELD-SAY
            THEN
        THEN
    THEN
    DROP
    _PSFT-R @ PSRN-STORE PSST-SAVE IF
        PSRN-R-STORE _PSFT-W @ _PSFT-R @ _PSRN-WATCH-BLOCK EXIT
    THEN
    _PSFT-R @ _PSRN-CHANGED
    _PSFT-W @ _PSRW.CALL DCALL-CLEAR DROP
    \ Waits again, or closes until the backlog has room.
    _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSFT-R @ _PSRN-WAITING
    _PSFT-W @ _PSFT-R @ _PSRN-WSCRIPT _PSFT-R @ _PSRN-BACKLOG < IF
        _PSFT-W @ _PSFT-R @ _PSRN-WTRIGGER PSST-T.FLAGS @ PSST-TF-HELD AND 0= IF
            0 _PSFT-W @ _PSFT-R @ _PSRN-WATCH-SEND EXIT
        THEN
    THEN
    _PSFT-W @ _PSRN-WATCH-FREE PSRN-W-FULL _PSFT-W @ _PSRW.STATE ! ;

\ Follows watch W's request: once its owner has answered, takes the
\ answer, or blocks the watch when the request did not succeed; a watch
\ closing lets its run go.
: _PSRN-WATCH-POLL  ( w runner -- )
    OVER _PSRW.STATE @ DUP PSRN-W-HELD <> SWAP PSRN-W-CLOSING <> AND IF 2DROP EXIT THEN
    OVER _PSRW.CALL DCALL.STATE @ DCALL-S-APPROVAL = IF
        OVER _PSRW.CALL DCALL-CANCEL DROP
    THEN
    OVER _PSRW.CALL DCALL.STATE @ DCALL-S-COMPLETE <> IF 2DROP EXIT THEN
    OVER _PSRW.STATE @ PSRN-W-CLOSING = IF _PSRN-CHANGED _PSRN-WATCH-FREE EXIT THEN
    OVER _PSRW.CALL DCALL.REQUEST @ CBR.STATUS @ CBUS-S-OK <> IF
        SACT-R-BINDING -ROT _PSRN-WATCH-BLOCK EXIT
    THEN
    _PSRN-FEED-TAKE ;

\ =====================================================================
\  The run in progress
\ =====================================================================
\  One run goes at a time.  Each tick the runner calls the run's step,
\  sends the call it asks for, or waits for that call's end; a run ends
\  when its script is done, a budget runs out, its step fails, or it is
\  stopped.  The runner keeps the run's state, the last call's result and
\  what started it, and its record in the store keeps the history.

\ The run in progress's record in the store, or 0.
: _PSRN-CURRENT  ( runner -- run | 0 )
    DUP _PSRN.R-SERIAL @ SWAP PSRN-STORE PSST-RUN-SERIAL ;
\ Its script's row and policy entry.
: _PSRN-RSCRIPT  ( runner -- s ) DUP _PSRN.R-SCRIPT @ SWAP _PSRN-SNTH ;
: _PSRN-RPOLICY  ( runner -- entry ) DUP _PSRN-RSCRIPT _PSRS.INDEX @ SWAP _PSRN-PSCRIPT ;

\ What the run's budgets have left.
: _PSRN-STEPS-LEFT  ( runner -- n )
    DUP _PSRN-RPOLICY PPOL-SCRIPT.STEPS @ SWAP _PSRN.R-STEPS @ - ;
: _PSRN-CALLS-LEFT  ( runner -- n )
    DUP _PSRN-RPOLICY PPOL-SCRIPT.CALLS @ SWAP _PSRN.R-CALLS @ - ;
: _PSRN-CHANGES-LEFT  ( runner -- n )
    DUP _PSRN-RPOLICY PPOL-SCRIPT.CHANGES @ SWAP _PSRN.R-CHANGES @ - ;
: _PSRN-DISCLOSE-LEFT  ( runner -- n ) _PSRN.R-MRUN @ MRUN-DISCLOSE-LEFT ;

\ A short name for request status STATUS, for the script to read.
: _PSRN-STATUS$  ( status -- a u )
    CASE
        CBUS-S-OK OF S" ok" ENDOF
        CBUS-S-INVALID OF S" invalid" ENDOF
        CBUS-S-NOT-FOUND OF S" not-found" ENDOF
        CBUS-S-STALE-INSTANCE OF S" stale-instance" ENDOF
        CBUS-S-STALE-REVISION OF S" stale-revision" ENDOF
        CBUS-S-DENIED OF S" denied" ENDOF
        CBUS-S-NEEDS-APPROVAL OF S" needs-approval" ENDOF
        CBUS-S-BUSY OF S" busy" ENDOF
        CBUS-S-TIMEOUT OF S" timeout" ENDOF
        CBUS-S-CANCELLED OF S" cancelled" ENDOF
        CBUS-S-FAILED OF S" failed" ENDOF
        CBUS-S-NO-HANDLER OF S" no-handler" ENDOF
        CBUS-S-NO-EFFECT OF S" no-effect" ENDOF
        CBUS-S-NOMEM OF S" nomem" ENDOF
        >R S" refused" R>
    ENDCASE ;

\ The result the script reads at its next step, into the run's result:
\ { ok: true, value } for a request that succeeded, or answered as an
\ exact replay with no effect; { ok: false, status, error } otherwise.
\ VALUE is the owner's result, or 0; ERROR the request's text.  False
\ when memory refused it.
VARIABLE _PSRS-RV
: _PSRN-RESULT!  ( status value error-a error-u runner -- ok? )
    _PSRN.R-RESULT _PSRS-RV !
    3 PICK CBUS-RESULT-BEARING? IF
        2DROP NIP
        _PSRS-RV @ CV-FREE 2 _PSRS-RV @ CV-MAP! IF DROP 0 EXIT THEN
        S" ok" 0 _PSRS-RV @ CV-MAP-SLOT! IF 2DROP 0 EXIT THEN -1 SWAP CV-BOOL!
        S" value" 1 _PSRS-RV @ CV-MAP-SLOT! IF 2DROP 0 EXIT THEN
        OVER IF CV-COPY 0= ELSE NIP CV-NULL! -1 THEN EXIT
    THEN
    ROT DROP
    _PSRS-RV @ CV-FREE 3 _PSRS-RV @ CV-MAP! IF 2DROP DROP 0 EXIT THEN
    S" ok" 0 _PSRS-RV @ CV-MAP-SLOT! IF 2DROP DROP DROP 0 EXIT THEN 0 SWAP CV-BOOL!
    S" error" 2 _PSRS-RV @ CV-MAP-SLOT! IF 2DROP DROP DROP 0 EXIT THEN _PSRN-STRING! 0= IF
        DROP 0 EXIT
    THEN
    S" status" 1 _PSRS-RV @ CV-MAP-SLOT! IF 2DROP 0 EXIT THEN
    >R _PSRN-STATUS$ R> _PSRN-STRING! ;

CREATE _PSRN-IN CV-SIZE ALLOT  _PSRN-IN CV-INIT
VARIABLE _PSIN-R

\ Puts the integer N at key A U, place I, of the map LEFT.
: _PSRN-LEFT!  ( n a u i left -- ok? )
    CV-MAP-SLOT! IF 2DROP 0 EXIT THEN CV-INT! -1 ;

\ The step's input, in _PSRN-IN: { trigger, state, result, left }, each a
\ copy the runner owns.  False when memory refused it.
: _PSRN-INPUT  ( runner -- ok? )
    _PSIN-R !
    _PSRN-IN CV-FREE 4 _PSRN-IN CV-MAP! IF 0 EXIT THEN
    S" trigger" 0 _PSRN-IN CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN.R-TRIGGER SWAP CV-COPY IF 0 EXIT THEN
    S" state" 1 _PSRN-IN CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN.R-STATE SWAP CV-COPY IF 0 EXIT THEN
    S" result" 2 _PSRN-IN CV-MAP-SLOT! IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN.R-RESULT SWAP CV-COPY IF 0 EXIT THEN
    S" left" 3 _PSRN-IN CV-MAP-SLOT! IF DROP 0 EXIT THEN
    4 OVER CV-MAP! IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN-STEPS-LEFT S" steps" 0 4 PICK _PSRN-LEFT! 0= IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN-CALLS-LEFT S" calls" 1 4 PICK _PSRN-LEFT! 0= IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN-CHANGES-LEFT S" changes" 2 4 PICK _PSRN-LEFT! 0= IF DROP 0 EXIT THEN
    _PSIN-R @ _PSRN-DISCLOSE-LEFT S" disclosure" 3 4 PICK _PSRN-LEFT! NIP ;

\ Calls step word XT with INPUT: its output and status, or 0 0 and what
\ it threw.  A run with no step word traps without a call, since a call
\ of address 0 would restart the machine.
: _PSRN-CALL-STEP  ( input xt -- output status throw )
    DUP 0= IF 2DROP 0 0 -1 EXIT THEN
    CATCH DUP IF >R DROP 0 0 R> THEN ;

CREATE _PSRN-MEASURE 0 , 0 ,

\ The bytes of value V's compact JSON, as a result is measured, or -1
\ when it has none; the measure's scratch is wiped and freed.
: _PSRN-BYTES  ( v -- u )
    _PSRN-MEASURE IVJSON-ENCODE-GROWN IF DROP -1 THEN
    _PSRN-MEASURE @ ?DUP IF DUP _PSRN-MEASURE CELL+ @ 0 FILL FREE THEN
    0 _PSRN-MEASURE ! 0 _PSRN-MEASURE CELL+ ! ;

\ Whether the key A U is one a step's answer may hold.
: _PSRN-KEY?  ( a u -- flag )
    2DUP S" state" STR-STR= >R 2DUP S" call" STR-STR= >R
    2DUP S" done" STR-STR= >R S" note" STR-STR= R> OR R> OR R> OR ;

\ Whether OUTPUT, a step's answer, keeps the contract: a map of state,
\ call, done and note alone; done a flag; note one line of text; call
\ none, or a map whose operation is a place and whose input, if any,
\ is a value; and no more of it than the run may disclose, measured as a
\ result is.
: _PSRN-OUTPUT-OK?  ( output runner -- ok? )
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER CV-TYPE@ CV-T-MAP <> IF 2DROP 0 EXIT THEN
    OVER CV-LEN@ 0 ?DO
        I 2 PICK CV-MAP-NTH CV-MAP-KEY _PSRN-TEXT@ _PSRN-KEY? 0= IF
            2DROP 0 UNLOOP EXIT
        THEN
    LOOP
    S" done" 3 PICK CV-MAP-FIND ?DUP IF
        CV-TYPE@ CV-T-BOOL <> IF 2DROP 0 EXIT THEN
    THEN
    S" note" 3 PICK CV-MAP-FIND ?DUP IF
        DUP CV-TYPE@ CV-T-STRING <> IF DROP 2DROP 0 EXIT THEN
        _PSRN-TEXT@ SACT-LINE-OK? 0= IF 2DROP 0 EXIT THEN
    THEN
    S" call" 3 PICK CV-MAP-FIND ?DUP IF
        DUP CV-TYPE@ CV-T-NULL <> IF
            DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
            S" operation" ROT CV-MAP-FIND ?DUP 0= IF 2DROP 0 EXIT THEN
            DUP CV-TYPE@ CV-T-INT <> IF DROP 2DROP 0 EXIT THEN
            CV-DATA@ 0< IF 2DROP 0 EXIT THEN
        ELSE
            DROP
        THEN
    THEN
    _PSRN-RPOLICY PPOL-SCRIPT.DISCLOSURE @ SWAP _PSRN-BYTES
    DUP 0< IF 2DROP 0 EXIT THEN < 0= ;

\ Remembers dispatch KEY for the broker to hear how its run ended, on the
\ next tick: a handler's word never calls back into the broker.
: _PSRN-HEAR!  ( key runner -- )
    DUP _PSRN.HEAR 32 RTAB-RESERVE IF 2DROP EXIT THEN
    _PSRN.HEAR DUP RTAB-COUNT@ SWAP 32 RTAB-INSERT 32 MOVE ;

\ The last call in RUN's log takes STATUS and FLAGS beside its own.
: _PSRN-LOG-LAST!  ( status flags run -- )
    DUP PSST-LOG-N ?DUP 0= IF DROP 2DROP EXIT THEN
    1- PSST-LOG-SIZE * SWAP PSST-R.LOG @ +           ( status flags entry )
    TUCK 16 + DUP @ ROT OR SWAP ! 8 + ! ;

\ Says how the run ended, when that is news: a run that changed something
\ completed with its note, "<label>: <note>"; one that did not complete
\ with why, "<label> stopped: <outcome>: <reason>", as a warning.
: _PSRN-END-SAY  ( outcome reason runner -- )
    >R
    OVER SACT-O-COMPLETED = IF
        2DROP R@ _PSRN.R-CHANGES @ 0= IF R> DROP EXIT THEN
        R@ _PSRN-NOTE0 R@ _PSRN-RSCRIPT _PSRS.INDEX @ R@ _PSRN-LABEL$ R@ _PSRN-NOTE+
        R@ _PSRN.R-NOTE _PSRN-TEXT@ DUP IF S" : " R@ _PSRN-NOTE+ R@ _PSRN-NOTE+ ELSE 2DROP THEN
        _PSRN-NEUTRAL R> _PSRN-SAY EXIT
    THEN
    R@ _PSRN-NOTE0 R@ _PSRN-RSCRIPT _PSRS.INDEX @ R@ _PSRN-LABEL$ R@ _PSRN-NOTE+
    S"  stopped: " R@ _PSRN-NOTE+
    SWAP SACT-OUTCOME$ R@ _PSRN-NOTE+
    SACT-REASON$ DUP IF S" : " R@ _PSRN-NOTE+ R@ _PSRN-NOTE+ ELSE 2DROP THEN
    _PSRN-WARNING R> _PSRN-SAY ;

\ Ends the run in progress, OUTCOME for REASON: its record takes the end,
\ its counts and its last note, the person hears of it when that is
\ news, and its run record goes, with the child Context the broker
\ lent, once a call it gave up has had its end.  The broker hears of it
\ on the next tick, and the script's oldest ended runs past the store's
\ retain count go.
: _PSRN-END  ( outcome reason runner -- )
    >R
    R@ _PSRN-CURRENT ?DUP IF
        PSST-ENDED OVER PSST-R.PHASE !
        2 PICK OVER PSST-R.OUTCOME ! OVER OVER PSST-R.REASON !
        _PSRN-NOW 0 MAX OVER PSST-R.ENDED !
        R@ _PSRN.R-STEPS @ OVER PSST-R.STEPS !
        R@ _PSRN.R-CHANGES @ OVER PSST-R.CHANGES !
        DUP PSST-R.FLAGS DUP @ PSST-RF-CHANGING INVERT AND SWAP !
        R@ _PSRN.R-NOTE _PSRN-TEXT@ 2 PICK PSST-R.NOTE BSLOT! DROP
        R@ PSRN-STORE PSST-RUN-PUT DROP
    THEN
    2DUP R@ _PSRN-END-SAY 2DROP
    R@ _PSRN.R-KEY R@ _PSRN-HEAR!
    \ A call still with its owner keeps the run record until its end.
    R@ _PSRN.R-CALL DCALL.STATE @ DUP DCALL-S-QUEUED = SWAP DCALL-S-APPROVAL = OR IF
        R@ _PSRN.R-CALL DCALL-CANCEL DROP
    THEN
    R@ _PSRN.R-CALL DCALL.STATE @ DUP DCALL-S-QUEUED = SWAP DCALL-S-APPROVAL = OR IF
        _PSRN-P-ENDING R@ _PSRN.R-PHASE !
    ELSE
        R@ _PSRN.R-CALL DCALL-FREE _PSRN-P-IDLE R@ _PSRN.R-PHASE !
    THEN
    R@ _PSRN.R-MRUN @ ?DUP IF MRUN-FREE THEN 0 R@ _PSRN.R-MRUN !
    R@ _PSRN.R-TRIGGER CV-FREE R@ _PSRN.R-STATE CV-FREE
    R@ _PSRN.R-RESULT CV-FREE R@ _PSRN.R-NOTE CV-FREE
    R@ _PSRN-RSCRIPT _PSRS.RID R@ PSRN-STORE PSST-PRUNE DROP
    R> _PSRN-CHANGED ;

\ A run ending: frees its call once the owner has answered it.
: _PSRN-ENDING  ( runner -- )
    DUP _PSRN.R-CALL DCALL.STATE @ DUP DCALL-S-QUEUED = SWAP DCALL-S-APPROVAL = OR IF
        DROP EXIT
    THEN
    DUP _PSRN.R-CALL DCALL-FREE _PSRN-P-IDLE SWAP _PSRN.R-PHASE ! ;

CREATE _PSRN-EMPTY CV-SIZE ALLOT  _PSRN-EMPTY CV-INIT
0 _PSRN-EMPTY CV-MAP! DROP

VARIABLE _PSEN-R

\ The entry of the run's facet for operation OP of the policy: the one
\ that names its operation on an instance of its component, or 0 when
\ the run's authority left the row out.
: _PSRN-ENTRY  ( op runner -- entry | 0 )
    DUP _PSEN-R ! _PSRN-POP
    _PSEN-R @ _PSRN.R-MRUN @ MRUN.FACET DUP CFACET.COUNT @ 0 ?DO   ( row facet )
        I OVER CFACET-NTH                              ( row facet e )
        DUP CFENTRY.OP OVER CFENTRY.OP-U @ 4 PICK PPOL-OP.ID _PSEN-R @ _PSRN-PSTR
        STR-STR= IF
            DUP CFENTRY.TARGET-ID @ OVER CFENTRY.TARGET-GEN @ _PSEN-R @ _PSRN.REGISTRY @
            CREG-INST-FIND ?DUP IF
                CINST-DESC DUP COMP.ID-A @ SWAP COMP.ID-U @
                4 PICK PPOL-OP.COMPONENT _PSEN-R @ _PSRN-PSTR STR-STR= IF
                    NIP NIP UNLOOP EXIT
                THEN
            THEN
        THEN
        DROP
    LOOP
    2DROP 0 ;

\ The call's invocation id, into _PSRN-INV: SHA3-256 of a tag, the
\ script's RID, the change the run serves and the call's place among
\ those the run asked for, so running the same change again repeats it.
: _PSRN-CALL-INV  ( place runner -- )
    SHA3-256-BEGIN _PSRN-TAG-CALL$ SHA3-256-ADD
    DUP _PSRN-RSCRIPT _PSRS.RID 32 SHA3-256-ADD
    _PSRN.R-IDENTITY 32 SHA3-256-ADD _PSRN-ADD#
    _PSRN-INV SHA3-256-END ;

\ The flags of a call in the log.
: _PSRN-LOG-FLAGS  ( runner -- flags ) _PSRN.R-CHANGE? @ IF PSST-LF-CHANGE ELSE 0 THEN ;

\ A call refused before it reached its owner, STATUS with ERROR: the log
\ takes it, and the script reads it at its next step.
: _PSRN-REFUSED  ( status error-a error-u runner -- )
    >R
    R@ _PSRN-CURRENT ?DUP IF
        DUP PSST-R.FLAGS @ PSST-RF-CHANGING AND IF
            \ The change entered the log when it was to be sent.
            3 PICK 0 ROT _PSRN-LOG-LAST!
            R@ _PSRN-CURRENT PSST-R.FLAGS DUP @ PSST-RF-CHANGING INVERT AND SWAP !
            R@ _PSRN-CURRENT R@ PSRN-STORE PSST-RUN-PUT DROP
        ELSE
            R@ _PSRN.R-OP @ 4 PICK R@ _PSRN-LOG-FLAGS 3 ROLL PSST-LOG+ DROP
        THEN
    THEN
    0 -ROT R> _PSRN-RESULT! DROP ;

VARIABLE _PSCS-R
VARIABLE _PSCS-C
VARIABLE _PSCS-OP
VARIABLE _PSCS-E
VARIABLE _PSCS-I
VARIABLE _PSCS-CAP
VARIABLE _PSCS-IN

\ Ends the run as having run out of REASON, a budget.
: _PSRN-OUT  ( reason runner -- ) SACT-O-EXPIRED -ROT _PSRN-END ;

VARIABLE _PSFL-S
VARIABLE _PSFL-E
VARIABLE _PSFL-F

\ The first key of the map INPUT that the scope of facet entry ENTRY in
\ FACET fills, under SCHEMA, the operation's input schema; 0 0 for none.
: _PSRN-FILLED  ( input schema entry facet -- key-a key-u | 0 0 )
    _PSFL-F ! _PSFL-E ! _PSFL-S !
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 0 0 EXIT THEN
    DUP CV-LEN@ 0 ?DO
        I OVER CV-MAP-NTH CV-MAP-KEY DUP CV-DATA@ SWAP CV-LEN@     ( input a u )
        2DUP _PSFL-S @ _PSFL-E @ _PSFL-F @ CFENTRY-SCOPE-FILLS? IF
            ROT DROP UNLOOP EXIT
        THEN
        2DROP
    LOOP
    DROP 0 0 ;

\ Sends the call CALL, a step's answer's, asks for: the operation at its
\ place among those the script holds, with its input, through the shared
\ call path under the run's authority.  The run ends when the script
\ names an operation it does not hold or an input its schema refuses,
\ and runs out when no step would be left to read the result, or its
\ calls, changes, time or disclosure are spent.  A row the run's
\ authority left out, an owner not running, or an input that names an
\ operand the row's scope fills, such as a create naming a collection of
\ its own choosing, is refused, and the script reads that at its next
\ step.
: _PSRN-CALL-START  ( call runner -- )
    _PSCS-R ! _PSCS-C !
    S" operation" _PSCS-C @ CV-MAP-FIND CV-DATA@ DUP _PSCS-R @ _PSRN.R-OP !
    _PSCS-R @ _PSRN-RSCRIPT _PSRS.INDEX @ _PSCS-R @ _PSRN-HELD
    DUP 0< IF DROP SACT-O-FAILED SACT-R-STEP-INVALID _PSCS-R @ _PSRN-END EXIT THEN
    _PSCS-OP !
    _PSCS-OP @ _PSCS-R @ _PSRN-POP PPOL-OP.EFFECTS @ PPOL-EFFECTS-CHANGE AND 0<>
        _PSCS-R @ _PSRN.R-CHANGE? !
    _PSCS-R @ _PSRN-STEPS-LEFT 1 < IF SACT-R-STEPS _PSCS-R @ _PSRN-OUT EXIT THEN
    _PSCS-R @ _PSRN-CALLS-LEFT 1 < IF SACT-R-CALLS _PSCS-R @ _PSRN-OUT EXIT THEN
    _PSCS-R @ _PSRN.R-CHANGE? @ IF
        _PSCS-R @ _PSRN-CHANGES-LEFT 1 < IF SACT-R-CHANGES _PSCS-R @ _PSRN-OUT EXIT THEN
    THEN
    _PSCS-R @ _PSRN.R-MRUN @ MRUN-ACTIVE? 0= IF SACT-R-TIME _PSCS-R @ _PSRN-OUT EXIT THEN
    _PSCS-R @ _PSRN-DISCLOSE-LEFT DCALL-FALLBACK-BYTES < IF
        SACT-R-DISCLOSURE _PSCS-R @ _PSRN-OUT EXIT
    THEN
    _PSCS-OP @ _PSCS-R @ _PSRN-ENTRY ?DUP 0= IF
        CBUS-S-DENIED S" The run's authority does not hold this operation"
        _PSCS-R @ _PSRN-REFUSED EXIT
    THEN
    DUP _PSCS-E ! _PSCS-R @ _PSRN-TARGET OVER 0= IF
        2DROP CBUS-S-NO-HANDLER S" The operation's owner is not running"
        _PSCS-R @ _PSRN-REFUSED EXIT
    THEN
    _PSCS-CAP ! _PSCS-I !
    S" input" _PSCS-C @ CV-MAP-FIND ?DUP 0= IF _PSRN-EMPTY THEN _PSCS-IN !
    \ An operand the scope fills is the runner's to name, never the
    \ script's: a call that names one goes beyond what its scope lets it
    \ choose, and the scope refuses it.
    _PSCS-CAP @ CAP.IN-SCHEMA @ ?DUP IF
        _PSCS-IN @ SWAP _PSCS-E @ _PSCS-R @ _PSRN.R-MRUN @ MRUN.FACET _PSRN-FILLED
        ?DUP IF
            _PSCS-R @ _PSRN-TEXT0
            S" The run's scope fills " _PSCS-R @ _PSRN-TEXT+ _PSCS-R @ _PSRN-TEXT+
            S" ; a script leaves it out" _PSCS-R @ _PSRN-TEXT+
            CBUS-S-DENIED _PSCS-R @ _PSRN-TEXT$ _PSCS-R @ _PSRN-REFUSED EXIT
        THEN
        DROP
    THEN
    \ The input is read against the schema the scope leaves to the script.
    _PSCS-CAP @ CAP.IN-SCHEMA @ ?DUP IF
        DUP _PSCS-E @ _PSCS-R @ _PSRN.R-MRUN @ MRUN.FACET CFENTRY-SCOPE-SCHEMA
        ?DUP IF NIP DUP ELSE 0 THEN                      ( schema copy|0 )
        _PSCS-IN @ ROT CS-VALIDATE-DEEP SWAP ?DUP IF FREE THEN
        IF SACT-O-FAILED SACT-R-STEP-INVALID _PSCS-R @ _PSRN-END EXIT THEN
    THEN
    \ A change enters the log, marked as sent, before it is sent.
    _PSCS-R @ _PSRN-CURRENT PSST-LOG-N _PSCS-R @ _PSRN-CALL-INV
    _PSCS-R @ _PSRN.R-CHANGE? @ IF
        _PSCS-R @ _PSRN.R-OP @ -1 PSST-LF-CHANGE _PSCS-R @ _PSRN-CURRENT PSST-LOG+
        _PSCS-R @ _PSRN-CURRENT PSST-R.FLAGS DUP @ PSST-RF-CHANGING OR SWAP !
        _PSCS-R @ _PSRN-CURRENT _PSCS-R @ PSRN-STORE PSST-RUN-PUT OR IF
            SACT-O-FAILED SACT-R-INTERNAL _PSCS-R @ _PSRN-END EXIT
        THEN
    THEN
    _PSCS-I @ _PSCS-CAP @ _PSCS-IN @ _PSCS-R @ _PSRN.R-SERIAL @ _PSRN-INV
        _PSCS-R @ _PSRN.R-CALL DCALL-CALL ?DUP IF
        0 0 _PSCS-R @ _PSRN-REFUSED EXIT
    THEN
    1 _PSCS-R @ _PSRN.R-CALLS +!
    _PSRN-P-CALL _PSCS-R @ _PSRN.R-PHASE ! ;

\ Follows the call in flight: once its owner has answered, the log takes
\ its status and the script reads its result at its next step.  A change
\ whose Practice turn is indeterminate ends the run as indeterminate.  A
\ call still out when the run's time is spent is cancelled.
VARIABLE _PSCP-R
VARIABLE _PSCP-Q
VARIABLE _PSCP-ST
VARIABLE _PSCP-FL
: _PSRN-CALL-POLL  ( runner -- )
    _PSCP-R !
    _PSCP-R @ _PSRN.R-CALL DCALL.STATE @ DCALL-S-APPROVAL = IF
        \ Nothing a script asks for waits for a review.
        _PSCP-R @ _PSRN.R-CALL DCALL-CANCEL DROP
    THEN
    _PSCP-R @ _PSRN.R-CALL DCALL.STATE @ DCALL-S-COMPLETE <> IF
        _PSCP-R @ _PSRN.R-MRUN @ MRUN-ACTIVE? 0= IF
            _PSCP-R @ _PSRN.R-CALL DCALL-CANCEL DROP
        THEN
        EXIT
    THEN
    _PSCP-R @ _PSRN.R-CALL DCALL.REQUEST @ _PSCP-Q !
    _PSCP-Q @ CBR.STATUS @ _PSCP-ST !
    _PSCP-R @ _PSRN.R-CALL DCALL.AUDIT-FLAGS @ DCALL-AF-SUPPRESSED AND IF
        PSST-LF-SUPPRESSED
    ELSE
        0
    THEN _PSCP-R @ _PSRN-LOG-FLAGS OR _PSCP-FL !
    _PSCP-R @ _PSRN-CURRENT ?DUP IF
        _PSCP-R @ _PSRN.R-CHANGE? @ IF
            _PSCP-ST @ _PSCP-FL @ ROT _PSRN-LOG-LAST!
            _PSCP-R @ _PSRN-CURRENT PSST-R.FLAGS DUP @ PSST-RF-CHANGING INVERT AND SWAP !
            _PSCP-ST @ CBUS-S-OK = IF 1 _PSCP-R @ _PSRN.R-CHANGES +! THEN
            _PSCP-R @ _PSRN.R-CHANGES @ _PSCP-R @ _PSRN-CURRENT PSST-R.CHANGES !
        ELSE
            >R _PSCP-R @ _PSRN.R-OP @ _PSCP-ST @ _PSCP-FL @ R> PSST-LOG+ DROP
        THEN
    THEN
    \ A change whose Practice turn could not say whether it committed.
    _PSCP-R @ _PSRN.R-CHANGE? @
    _PSCP-Q @ CBR.TURN @ DUP IF PTURN.STATE @ PTURN-S-INDETERMINATE = THEN AND
    _PSCP-ST @ _PSCP-Q @ CBR.RESULT _PSCP-Q @ CBR.ERROR-A @ _PSCP-Q @ CBR.ERROR-U @
        _PSCP-R @ _PSRN-RESULT! DROP
    _PSCP-R @ _PSRN.R-CALL DCALL-CLEAR DROP
    _PSCP-R @ _PSRN.R-CHANGE? @ IF
        _PSCP-R @ _PSRN-CURRENT ?DUP IF _PSCP-R @ PSRN-STORE PSST-RUN-PUT DROP THEN
    THEN
    IF SACT-O-INDETERMINATE SACT-R-INTERRUPTED _PSCP-R @ _PSRN-END EXIT THEN
    _PSRN-P-STEP _PSCP-R @ _PSRN.R-PHASE ! ;

VARIABLE _PSSP-R
VARIABLE _PSSP-O

\ The run's next step: unless the run must stop or its time or steps are
\ spent, the runner calls the script's step with its input and takes the
\ answer: the state it keeps, its note, and the call it asks for, which
\ goes out now, or the end it says.  A step that throws or answers a
\ status other than 0 trapped; an answer outside the contract, or one
\ that both calls and says it is done, is invalid.  A step that neither
\ calls nor is done is called again, its result none.  The answer may
\ name parts of the input, which the runner keeps until it has read the
\ answer (_PSRN-STEP).
: _PSRN-STEP-BODY  ( runner -- )
    _PSSP-R !
    _PSSP-R @ _PSRN.R-STOP @ ?DUP IF SACT-O-CANCELLED SWAP _PSSP-R @ _PSRN-END EXIT THEN
    _PSSP-R @ _PSRN.R-MRUN @ MRUN-ACTIVE? 0= IF SACT-R-TIME _PSSP-R @ _PSRN-OUT EXIT THEN
    _PSSP-R @ _PSRN-STEPS-LEFT 1 < IF SACT-R-STEPS _PSSP-R @ _PSRN-OUT EXIT THEN
    _PSSP-R @ _PSRN-INPUT 0= IF
        SACT-O-BLOCKED SACT-R-CAPACITY _PSSP-R @ _PSRN-END EXIT
    THEN
    1 _PSSP-R @ _PSRN.R-STEPS +!
    _PSRN-IN _PSSP-R @ _PSRN.R-STEP @ _PSRN-CALL-STEP      ( output status throw )
    OR IF DROP SACT-O-FAILED SACT-R-TRAPPED _PSSP-R @ _PSRN-END EXIT THEN
    DUP _PSSP-O !
    _PSSP-R @ _PSRN-OUTPUT-OK? 0= IF
        SACT-O-FAILED SACT-R-STEP-INVALID _PSSP-R @ _PSRN-END EXIT
    THEN
    \ What the run keeps of the answer: the state, and the last note.
    S" state" _PSSP-O @ CV-MAP-FIND ?DUP IF
        _PSSP-R @ _PSRN.R-STATE CV-COPY IF
            SACT-O-BLOCKED SACT-R-CAPACITY _PSSP-R @ _PSRN-END EXIT
        THEN
    ELSE
        _PSSP-R @ _PSRN.R-STATE CV-NULL!
    THEN
    S" note" _PSSP-O @ CV-MAP-FIND ?DUP IF
        _PSSP-R @ _PSRN.R-NOTE CV-COPY IF
            SACT-O-BLOCKED SACT-R-CAPACITY _PSSP-R @ _PSRN-END EXIT
        THEN
    THEN
    S" done" _PSSP-O @ CV-MAP-FIND ?DUP IF CV-DATA@ 0<> ELSE 0 THEN
    S" call" _PSSP-O @ CV-MAP-FIND ?DUP IF
        DUP CV-TYPE@ CV-T-NULL = IF DROP 0 THEN
    ELSE
        0
    THEN                                              ( done? call|0 )
    ?DUP IF
        SWAP IF DROP SACT-O-FAILED SACT-R-STEP-INVALID _PSSP-R @ _PSRN-END EXIT THEN
        _PSSP-R @ _PSRN-CALL-START EXIT
    THEN
    IF SACT-O-COMPLETED SACT-R-NONE _PSSP-R @ _PSRN-END EXIT THEN
    _PSSP-R @ _PSRN.R-RESULT CV-NULL! ;

: _PSRN-STEP  ( runner -- ) _PSRN-STEP-BODY _PSRN-IN CV-FREE ;

\ Moves the run in progress on, by its phase.
: _PSRN-RUN-TICK  ( runner -- )
    DUP _PSRN.R-PHASE @ CASE
        _PSRN-P-STEP OF _PSRN-STEP ENDOF
        _PSRN-P-CALL OF _PSRN-CALL-POLL ENDOF
        _PSRN-P-ENDING OF _PSRN-ENDING ENDOF
        NIP
    ENDCASE ;

\ =====================================================================
\  The handler of practice.script.run
\ =====================================================================
\  Desk's broker hands the runner each run it may start, with the
\  authority it compiled from the script's rows, through the handler the
\  runner's resident registers.  The runner wraps the authority in a run
\  record of its own, which copies the Mandate and the facet and holds
\  the child Context until the run ends.

\ Names RUN, a recorded run, in RESPONSE: its key as the run's RID, its
\ permission at its revision, and the Practice.
: _PSRN-NAME!  ( run response runner -- )
    >R
    OVER PSST-R.KEY OVER SDSP-P.RUN RID-COPY
    OVER PSST-R.PERMISSION OVER SDSP-P.PERMISSION RID-COPY
    SWAP PSST-R.PREVISION @ OVER SDSP-P.PERMISSION-REVISION !
    R> _PSRN.ACTIVATION @ RACT.HEAD @ PHEAD.ID SWAP SDSP-P.PRACTICE RID-COPY ;

\ Answers how RUN stands, into RESPONSE: running, waiting, or ended with
\ its outcome and reason, and no summary.
: _PSRN-ANSWER  ( run response runner -- status )
    >R 2DUP R> _PSRN-NAME!
    0 OVER SDSP-P.SUMMARY-U !
    OVER PSST-R.PHASE @ PSST-ENDED = IF
        OVER PSST-R.OUTCOME @ OVER SDSP-P.OUTCOME !
        SWAP PSST-R.REASON @ SWAP SDSP-P.REASON ! SDSP-S-ENDED EXIT
    THEN
    DROP PSST-R.PHASE @ PSST-STARTED = IF SDSP-S-RUNNING ELSE SDSP-S-WAITING THEN ;

\ Ends RUN, which never started, OUTCOME for REASON, in its record.
: _PSRN-UNSTARTED  ( run outcome reason runner -- )
    >R
    2 PICK PSST-R.REASON ! OVER PSST-R.OUTCOME !
    PSST-ENDED OVER PSST-R.PHASE !
    _PSRN-NOW 0 MAX OVER PSST-R.ENDED !
    R@ PSRN-STORE PSST-RUN-PUT DROP R> _PSRN-CHANGED ;

VARIABLE _PSHS-R
VARIABLE _PSHS-Q
VARIABLE _PSHS-A
VARIABLE _PSHS-RUN

\ START ( request authority source response runner -- status ): starts
\ the run REQUEST hands over, under AUTHORITY.  Its run must be one the
\ runner recorded, waiting; a run it knows otherwise is answered as it
\ stands.  It starts only while no other run goes, and its script has a
\ step word; otherwise it waits, or ends.  A run that did not start
\ leaves the child Context to the broker.
: _PSRN-START  ( request authority source response runner -- status )
    _PSHS-R ! NIP SWAP _PSHS-A ! SWAP _PSHS-Q !            ( response )
    _PSHS-Q @ -1 SDSP-REQUEST-OK? IF DROP SDSP-S-INVALID EXIT THEN
    _PSHS-Q @ SDSP-R.ACTION @ SACT-SCRIPT-RUN <> IF DROP SDSP-S-INVALID EXIT THEN
    _PSHS-Q @ SDSP-R.KEY _PSHS-R @ PSRN-STORE PSST-RUN-FIND ?DUP 0= IF
        DROP SDSP-S-INVALID EXIT
    THEN
    DUP _PSHS-RUN !
    PSST-R.PHASE @ PSST-WAITING <> IF _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT THEN
    _PSHS-R @ _PSRN.R-PHASE @ _PSRN-P-IDLE <> IF DROP SDSP-S-WAITING EXIT THEN
    \ Its script, as the runner follows it.
    _PSHS-RUN @ PSST-R.SCRIPT _PSHS-R @ _PSRN-SBY-RID ?DUP 0= IF
        _PSHS-RUN @ SACT-O-BLOCKED SACT-R-CHANGED _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    DUP _PSRS.STEP @ 0= IF
        DROP _PSHS-RUN @ SACT-O-BLOCKED SACT-R-RUNNER _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    DUP _PSRS.STEP @ _PSHS-R @ _PSRN.R-STEP !
    _PSHS-R @ _PSRN.SCRIPTS @ - _PSRS-SIZE / _PSHS-R @ _PSRN.R-SCRIPT !   ( response )
    \ What started the run: the trigger its record keeps.
    _PSHS-R @ _PSRN.R-TRIGGER CV-FREE
    _PSHS-RUN @ PSST-R.CHANGE BSLOT$ _PSHS-R @ _PSRN.R-TRIGGER IVJSON-TYPED-DECODE IF
        _PSHS-RUN @ SACT-O-FAILED SACT-R-INTERNAL _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    \ The run record copies the Mandate and the facet, the broker's
    \ scratch, and borrows the child Context.
    _PSHS-A @ DUP SDSP-AUTH.HEAD @ OVER SDSP-AUTH.CHILD @
    2 PICK SDSP-AUTH.MANDATE @ 3 PICK SDSP-AUTH.FACET @ MRUN-NEW   ( response auth run status )
    ?DUP IF
        NIP NIP _PSHS-R @ _PSRN.R-TRIGGER CV-FREE
        MRUN-S-NOMEM = IF SACT-O-BLOCKED SACT-R-CAPACITY ELSE SACT-O-FAILED SACT-R-INTERNAL THEN
        _PSHS-RUN @ -ROT _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    NIP DUP _PSHS-R @ _PSRN.R-MRUN !
    _PSHS-R @ _PSRN.BUS @ _PSHS-A @ SDSP-AUTH.CALLER @ _PSHS-R @ _PSRN.R-CALL DCALL-INIT
    _PSHS-R @ _PSRN.R-CALL DCALL-MANDATE! IF
        \ Not started: the record goes, and the Context stays the broker's.
        0 _PSHS-R @ _PSRN.R-MRUN @ MRUN.CONTEXT ! _PSHS-R @ _PSRN.R-MRUN @ MRUN-FREE
        0 _PSHS-R @ _PSRN.R-MRUN ! _PSHS-R @ _PSRN.R-CALL DCALL-FREE
        _PSHS-R @ _PSRN.R-TRIGGER CV-FREE
        _PSHS-RUN @ SACT-O-FAILED SACT-R-INTERNAL _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    \ The run starts: its record says so before its first step.
    PSST-STARTED _PSHS-RUN @ PSST-R.PHASE !
    _PSHS-Q @ SDSP-R.PERMISSION _PSHS-RUN @ PSST-R.PERMISSION RID-COPY
    _PSHS-Q @ SDSP-R.PERMISSION-REVISION @ _PSHS-RUN @ PSST-R.PREVISION !
    _PSRN-NOW 0 MAX _PSHS-RUN @ PSST-R.STARTED !
    _PSHS-RUN @ _PSHS-R @ PSRN-STORE PSST-RUN-PUT IF
        PSST-WAITING _PSHS-RUN @ PSST-R.PHASE !
        _PSHS-RUN @ PSST-R.PERMISSION RID-CLEAR 0 _PSHS-RUN @ PSST-R.PREVISION !
        0 _PSHS-RUN @ PSST-R.STARTED !
        _PSHS-R @ _PSRN.R-CALL DCALL-FREE
        0 _PSHS-R @ _PSRN.R-MRUN @ MRUN.CONTEXT ! _PSHS-R @ _PSRN.R-MRUN @ MRUN-FREE
        0 _PSHS-R @ _PSRN.R-MRUN ! _PSHS-R @ _PSRN.R-TRIGGER CV-FREE
        _PSHS-RUN @ SACT-O-FAILED SACT-R-INTERNAL _PSHS-R @ _PSRN-UNSTARTED
        _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-ANSWER EXIT
    THEN
    _PSHS-A @ SDSP-AUTH.RELEASE-XT @ _PSHS-A @ SDSP-AUTH.RELEASE-CX @
        _PSHS-R @ _PSRN.R-MRUN @ MRUN-LENT!
    _PSHS-RUN @ PSST-R.SERIAL @ _PSHS-R @ _PSRN.R-SERIAL !
    _PSHS-RUN @ PSST-R.KEY _PSHS-R @ _PSRN.R-KEY RID-COPY
    _PSHS-RUN @ PSST-R.IDENTITY _PSHS-R @ _PSRN.R-IDENTITY RID-COPY
    0 _PSHS-R @ _PSRN.R-STEPS ! 0 _PSHS-R @ _PSRN.R-CALLS !
    0 _PSHS-R @ _PSRN.R-CHANGES ! 0 _PSHS-R @ _PSRN.R-STOP !
    _PSHS-R @ _PSRN.R-STATE CV-FREE _PSHS-R @ _PSRN.R-RESULT CV-FREE
    _PSHS-R @ _PSRN.R-NOTE CV-FREE
    _PSRN-P-STEP _PSHS-R @ _PSRN.R-PHASE !
    _PSHS-R @ _PSRN-CHANGED
    _PSHS-RUN @ SWAP _PSHS-R @ _PSRN-NAME! SDSP-S-STARTED ;

\ STATUS ( key response runner -- status ): how the run with dispatch KEY
\ stands, as its record says; UNKNOWN for a key the runner never
\ recorded.
: _PSRN-STATUS  ( key response runner -- status )
    ROT OVER PSRN-STORE PSST-RUN-FIND ?DUP 0= IF 2DROP SDSP-S-UNKNOWN EXIT THEN
    -ROT _PSRN-ANSWER ;

\ CANCEL ( key reason runner -- status ): stops the run with dispatch KEY
\ for REASON.  The run in progress ends cancelled, or indeterminate when
\ a change it sent is still out, or when Desk's shutdown cuts it off
\ after it made or sent a change, as a run found unfinished when the
\ runner opens is; a run that waits ends cancelled before it starts.  A
\ reason that cannot explain a cancelled run counts as the person's.
: _PSRN-CANCEL  ( key reason runner -- status )
    >R
    DUP SACT-R-REVOKED = OVER SACT-R-USER = OR OVER SACT-R-SHUTDOWN = OR 0= IF
        DROP SACT-R-USER
    THEN
    OVER R@ PSRN-STORE PSST-RUN-FIND ?DUP 0= IF 2DROP R> DROP SDSP-S-UNKNOWN EXIT THEN
    DUP PSST-R.PHASE @ PSST-ENDED = IF 2DROP DROP R> DROP SDSP-S-OK EXIT THEN
    DUP PSST-R.PHASE @ PSST-WAITING = IF
        SWAP SACT-O-CANCELLED SWAP R> _PSRN-UNSTARTED DROP SDSP-S-OK EXIT
    THEN
    \ The run in progress.
    DUP PSST-R.FLAGS @ PSST-RF-CHANGING AND
    R@ _PSRN.R-CALL DCALL.STATE @ DCALL-S-QUEUED = AND
    SWAP _PSRN-CHANGED? 2 PICK SACT-R-SHUTDOWN = AND OR IF
        DROP SACT-O-INDETERMINATE SACT-R-INTERRUPTED
    ELSE
        SACT-O-CANCELLED SWAP
    THEN
    R> _PSRN-END DROP SDSP-S-OK ;

\ IDLE? ( runner -- flag ): whether a run could start now.
: _PSRN-IDLE?  ( runner -- flag ) _PSRN.R-PHASE @ _PSRN-P-IDLE = ;

\ VET ( request runner -- reason|0 ): why the runner could not run the
\ script an approval's REQUEST names: its step word is not there.
: _PSRN-VET  ( request runner -- reason | 0 )
    OVER 0 SDSP-REQUEST-OK? IF 2DROP SACT-R-INVALID EXIT THEN
    SWAP SDSP-R.SCHEDULE SWAP _PSRN-SBY-RID ?DUP 0= IF SACT-R-CHANGED EXIT THEN
    _PSRS.STEP @ IF 0 ELSE SACT-R-RUNNER THEN ;

\ MODELS: a script names no model.
: _PSRN-MODELS  ( buffer capacity runner -- bytes status ) DROP 2DROP 0 SDSP-S-UNAVAILABLE ;

\ =====================================================================
\  The source of scheduled work
\ =====================================================================

\ Tells the broker, through status, how each run it handed over ended,
\ so it forgets them: the keys a handler's word remembered.
: _PSRN-TELL  ( runner -- )
    DUP _PSRN.HEAR RTAB-COUNT@ 0= IF DROP EXIT THEN
    DUP _PSRN.CLIENT @ 0= IF _PSRN.HEAR 32 RTAB-FREE EXIT THEN
    BEGIN DUP _PSRN.HEAR RTAB-COUNT@ WHILE
        0 OVER _PSRN.HEAR 32 RTAB-NTH OVER _PSRN-RESPONSE0 2 PICK _PSRN.CLIENT @
            SDSP-STATUS DROP
        0 OVER _PSRN.HEAR 32 RTAB-DELETE
    REPEAT
    DROP ;

\ The oldest waiting run whose script may run now, or 0.
: _PSRN-NEXT  ( runner -- run | 0 )
    DUP PSRN-STORE PSST-RUN-COUNT@ 0 ?DO
        I OVER PSRN-STORE PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-WAITING = IF
            DUP PSST-R.SCRIPT 2 PICK _PSRN-SBY-RID ?DUP IF
                2 PICK _PSRN-LIVE? IF NIP UNLOOP EXIT THEN
            THEN
        THEN
        DROP
    LOOP
    DROP 0 ;

\ Hands the broker the oldest waiting run, when no run goes: the broker
\ checks its permission, compiles its authority and offers it to the
\ runner's handler.  A run the broker refuses ends with its answer.
: _PSRN-SUBMIT  ( runner -- )
    DUP _PSRN.R-PHASE @ _PSRN-P-IDLE <> IF DROP EXIT THEN
    DUP _PSRN.CLIENT @ 0= IF DROP EXIT THEN
    DUP _PSRN-NEXT ?DUP 0= IF DROP EXIT THEN             ( runner run )
    DUP PSST-R.SCRIPT 2 PICK _PSRN-SBY-RID OVER 3 PICK _PSRN-REQUEST
    ?DUP 0= IF 2DROP EXIT THEN                          ( runner run request )
    2 PICK _PSRN-RESPONSE0 3 PICK _PSRN.CLIENT @ SDSP-SUBMIT  ( runner run status )
    \ A run the broker ended before the runner's handler started it.
    OVER PSST-R.PHASE @ PSST-WAITING = IF
        DUP SDSP-S-ENDED = IF
            DROP OVER _PSRN.RESPONSE DUP SDSP-P.OUTCOME @ SWAP SDSP-P.REASON @
            3 PICK _PSRN-UNSTARTED DROP EXIT
        THEN
        DUP SDSP-S-INVALID = IF
            DROP SACT-O-BLOCKED SACT-R-INVALID 3 PICK _PSRN-UNSTARTED DROP EXIT
        THEN
    THEN
    2DROP DROP ;

\ Takes the broker's answer when the permissions changed: each script is
\ asked how it stands again; one no longer approved closes its watches,
\ and is asked about again only when what the person approved changed.
: _PSRN-GRANTS-CHECK  ( runner -- )
    DUP _PSRN.CLIENT @ ?DUP 0= IF DROP EXIT THEN
    SDSP-GRANTS 1+ OVER _PSRN.GRANTS @ = IF DROP EXIT THEN
    DUP _PSRN.CLIENT @ SDSP-GRANTS 1+ OVER _PSRN.GRANTS !
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH DUP _PSRS.APPROVAL @ DUP PSRN-A-APPROVED = SWAP PSRN-A-NEEDED = OR IF
            DUP 2 PICK _PSRN-STANDING 0 2 PICK 4 PICK _PSRN-STOOD
            DUP 2 PICK _PSRN-LIVE? 0= IF OVER _PSRN-UNWATCH ELSE DROP THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP ;

\ The first look, as the runner opens: each script is asked how it
\ stands, and one with no standing permission is asked about; the person
\ hears how many wait for an approval.
: _PSRN-FIRST-LOOK  ( runner -- )
    DUP _PSRN.FLAGS @ _PSRN-F-OPENED AND IF DROP EXIT THEN
    DUP _PSRN.FLAGS DUP @ _PSRN-F-OPENED OR SWAP !
    DUP _PSRN.CLIENT @ ?DUP IF SDSP-GRANTS 1+ OVER _PSRN.GRANTS ! THEN
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH DUP _PSRS.APPROVAL @ PSRN-A-UNKNOWN = IF
            DUP 2 PICK _PSRN-STANDING -1 2 PICK 4 PICK _PSRN-STOOD
        THEN
        DROP
    LOOP
    \ "2 scripts wait for your approval"
    0 OVER _PSRN-SCOUNT 0 ?DO
        I 2 PICK _PSRN-SNTH _PSRS.APPROVAL @ PSRN-A-ASKING = IF 1+ THEN
    LOOP
    ?DUP IF
        OVER _PSRN-NOTE0 DUP NUM>STR 3 PICK _PSRN-NOTE+
        1 = IF S"  script waits" ELSE S"  scripts wait" THEN 2 PICK _PSRN-NOTE+
        S"  for your approval" 2 PICK _PSRN-NOTE+
        _PSRN-NEUTRAL OVER _PSRN-SAY
    THEN
    DROP ;

\ Follows the approvals asked for: each answer is taken as it comes.
: _PSRN-ASKS  ( runner -- )
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH DUP _PSRS.APPROVAL @ PSRN-A-ASKING = IF
            OVER _PSRN-ASKED
        ELSE
            DROP
        THEN
    LOOP
    DROP ;

\ Moves the watches on: each one held is followed; one closed opens when
\ its script may be followed; one blocked is tried again once the
\ components running changed, never on a timer; one full opens again
\ when its script's backlog has room.
: _PSRN-WATCHES  ( runner -- )
    \ The components running changed: blocked watches may be sent again.
    DUP _PSRN.REGISTRY @ ?DUP IF
        CREG.INST-N @ 1+ OVER _PSRN.INSTANCES @ <> IF
            DUP _PSRN.REGISTRY @ CREG.INST-N @ 1+ OVER _PSRN.INSTANCES !
            DUP _PSRN-WCOUNT 0 ?DO
                I OVER _PSRN-WNTH DUP _PSRW.STATE @ PSRN-W-BLOCKED = IF
                    PSRN-W-CLOSED SWAP _PSRW.STATE !
                ELSE
                    DROP
                THEN
            LOOP
        THEN
    THEN
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH                               ( runner w )
        DUP _PSRW.STATE @ CASE
            PSRN-W-HELD OF OVER _PSRN-WATCH-POLL ENDOF
            PSRN-W-CLOSING OF OVER _PSRN-WATCH-POLL ENDOF
            PSRN-W-CLOSED OF OVER _PSRN-WATCH-OPEN ENDOF
            PSRN-W-FULL OF
                DUP 2 PICK _PSRN-WSCRIPT DUP 3 PICK _PSRN-WAITING
                SWAP 3 PICK _PSRN-BACKLOG < IF
                    PSRN-W-CLOSED OVER _PSRW.STATE ! OVER _PSRN-WATCH-OPEN
                ELSE
                    DROP
                THEN
            ENDOF
            >R DROP R>
        ENDCASE
    LOOP
    DROP ;

\ =====================================================================
\  Lifecycle
\ =====================================================================

\ A service Desk lends the runner's instance, or 0.
: _PSRN-SERVICE  ( id-a id-u runner -- service | 0 )
    _PSRN.ACTIVATION @ RACT.INSTANCE @ CINST-SERVICE ;

\ The handler of practice.script.run: the runner is its context, and its
\ own words, each with the stack the broker gives a handler's word, are
\ its words.
: _PSRN-HANDLER-INIT  ( runner -- )
    DUP DUP _PSRN.HANDLER SDSP-HANDLER-INIT
    ['] _PSRN-START OVER _PSRN.HANDLER SDSP-H.START-XT !
    ['] _PSRN-STATUS OVER _PSRN.HANDLER SDSP-H.STATUS-XT !
    ['] _PSRN-CANCEL OVER _PSRN.HANDLER SDSP-H.CANCEL-XT !
    ['] _PSRN-MODELS OVER _PSRN.HANDLER SDSP-H.MODELS-XT !
    ['] _PSRN-IDLE? OVER _PSRN.HANDLER SDSP-H.IDLE-XT !
    ['] _PSRN-VET SWAP _PSRN.HANDLER SDSP-H.VET-XT ! ;

\ The label word the runner gives the broker's client: a script's label
\ by its RID, so Desk names a script's permission; 0 0 for a RID that is
\ none of its scripts'.
: _PSRN-LABEL  ( rid runner -- a u )
    TUCK _PSRN-SBY-RID ?DUP 0= IF DROP 0 0 EXIT THEN
    _PSRS.INDEX @ SWAP _PSRN-LABEL$ ;

\ Closes RUNNER: a run still going ends, cancelled as Desk shuts down,
\ or indeterminate when it made or sent a change;
\ each watch lets its request and its run go; the handler and the label
\ word are withdrawn; and what the runner holds is freed, its store
\ closed.  A call an owner still holds, as a feed holds a wait, is given
\ up (DCALL-ABANDON), so nothing the runner frees stays named by the bus.
: PSRN-CLOSE  ( runner -- )
    DUP PSRN-VALID? 0= IF DROP EXIT THEN
    DUP _PSRN.R-PHASE @ DUP _PSRN-P-STEP = SWAP _PSRN-P-CALL = OR IF
        DUP _PSRN-CURRENT ?DUP IF
            _PSRN-CHANGED? IF
                SACT-O-INDETERMINATE SACT-R-INTERRUPTED
            ELSE
                SACT-O-CANCELLED SACT-R-SHUTDOWN
            THEN
            2 PICK _PSRN-END
        THEN
    THEN
    \ A call still out, the run's or a watch's, is given up: its owner may
    \ hold it past the runner, as a feed holds a wait, and it frees itself
    \ once its owner completes it.
    DUP _PSRN.R-PHASE @ _PSRN-P-ENDING = IF
        DUP _PSRN.R-CALL DCALL-ABANDON _PSRN-P-IDLE OVER _PSRN.R-PHASE !
    THEN
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH DUP _PSRW.RUN @ IF
            DUP _PSRW.CALL DCALL-ABANDON _PSRN-WATCH-FREE
        ELSE
            DROP
        THEN
    LOOP
    DUP _PSRN.HANDLED @ IF
        SACT-SCRIPT-RUN 0 2 PICK _PSRN.ACTIVATION @ RES-HANDLER! DROP
    THEN
    DUP _PSRN.CLIENT @ ?DUP IF 0 2 PICK ROT SDSP-LABEL! DROP THEN
    DUP _PSRN-SCRIPTS-FREE
    DUP _PSRN.HEAR 32 RTAB-FREE
    DUP _PSRN.TEXT _PSRB-FREE DUP _PSRN.NOTE _PSRB-FREE
    DUP _PSRN.REQ @ ?DUP IF FREE THEN
    DUP _PSRN.R-TRIGGER CV-FREE DUP _PSRN.R-STATE CV-FREE
    DUP _PSRN.R-RESULT CV-FREE DUP _PSRN.R-NOTE CV-FREE
    \ The module's scratch values hold what the last watch sent and the
    \ last step and change read.
    _PSRN-WARGS CV-FREE _PSRN-TRIG CV-FREE _PSRN-IN CV-FREE
    DUP PSRN-STORE PSST-VALID? IF DUP PSRN-STORE PSST-FINI DROP THEN
    PSRN-SIZE 0 FILL ;

\ Moves the runner on: tells the broker of runs that ended, looks at the
\ scripts once, takes a change of the permissions and the answers to
\ approvals, follows the watches and the run in progress, and hands the
\ broker the next waiting run when none goes.  True when what the runner
\ shows changed.
: PSRN-TICK  ( runner -- changed? )
    DUP PSRN-VALID? 0= IF DROP 0 EXIT THEN
    DUP _PSRN.POLICY @ 0= IF DROP 0 EXIT THEN
    DUP _PSRN.REVISION @ >R
    DUP _PSRN-TELL
    DUP _PSRN-FIRST-LOOK
    DUP _PSRN-GRANTS-CHECK
    DUP _PSRN-ASKS
    DUP _PSRN-WATCHES
    DUP _PSRN-RUN-TICK
    DUP _PSRN-SUBMIT
    _PSRN.REVISION @ R> <> ;

\ Opens RUNNER, PSRN-SIZE cell-aligned bytes, with ACTIVATION, the host's
\ record: it takes the services Desk lends it, opens its store in the
\ runner's home and brings it to the policy, registers its handler and
\ gives the client its label word.  The first tick looks at the scripts.
\ A runner without a policy, a store or a broker opens all the same, and
\ says why its scripts cannot run.  0, or what memory refused.
: PSRN-OPEN  ( activation runner -- status )
    DUP PSRN-SIZE 0 FILL
    TUCK _PSRN.ACTIVATION !
    _PSRN-MAGIC OVER _PSRN.MAGIC ! DUP DUP _PSRN.SELF !
    PSCRIPT-VIEW$ 2 PICK _PSRN-SERVICE OVER _PSRN.POLICY !
    S" org.akashic.interop.scheduled-dispatch" 2 PICK _PSRN-SERVICE OVER _PSRN.CLIENT !
    S" org.akashic.runtime.registry" 2 PICK _PSRN-SERVICE OVER _PSRN.REGISTRY !
    S" org.akashic.interop.request-bus" 2 PICK _PSRN-SERVICE OVER _PSRN.BUS !
    S" org.akashic.practice.bindings" 2 PICK _PSRN-SERVICE OVER _PSRN.BINDINGS !
    DUP _PSRN.POLICY @ 0= IF DROP 0 EXIT THEN
    DUP _PSRN-SCRIPTS-MAKE 0= IF -1 SWAP PSRN-CLOSE EXIT THEN
    \ The store, in the runner's home.
    0 OVER _PSRN.ACTIVATION @ RACT.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ?DUP IF
        2 PICK PSRN-STORE PSST-INIT 0= IF
            OVER PSRN-STORE PSST-OPEN 0= IF
                DROP DUP _PSRN-RECONCILE
            THEN
        THEN
    THEN
    \ Without a usable store no script can run, and each says why.
    0= OVER PSRN-STORE PSST-STATE@ PSST-READY <> OR IF
        DUP _PSRN-SCOUNT 0 ?DO
            I OVER _PSRN-SNTH PSRN-A-UNAVAILABLE OVER _PSRS.APPROVAL !
            PSRN-R-STORE SWAP _PSRS.WHY !
        LOOP
    THEN
    DUP _PSRN-HANDLER-INIT
    SACT-SCRIPT-RUN OVER _PSRN.HANDLER 2 PICK _PSRN.ACTIVATION @ RES-HANDLER!
        SDSP-S-OK = OVER _PSRN.HANDLED !
    DUP _PSRN.CLIENT @ ?DUP IF ['] _PSRN-LABEL 2 PICK ROT SDSP-LABEL! DROP THEN
    DROP 0 ;

\ =====================================================================
\  What the person does
\ =====================================================================
\  Desk's scripts screen acts on a script through these words, by its
\  place in the policy's Scripts table, or on a run by its serial.  Each
\  answers 0, or a status that says why not: PSRN-S-STATE when the script
\  or run is not in a state that allows it, PSRN-S-STORE when the store
\  refused the change.

0 CONSTANT PSRN-S-OK
1 CONSTANT PSRN-S-INVALID
2 CONSTANT PSRN-S-STATE
3 CONSTANT PSRN-S-STORE

: PSRN-SCRIPT-COUNT  ( runner -- n ) _PSRN-SCOUNT ;
\ Script I's approval and why, as the runner sees them.
: PSRN-APPROVAL  ( i runner -- approval why )
    _PSRN-SNTH DUP _PSRS.APPROVAL @ SWAP _PSRS.WHY @ ;

\ The script at place I, or 0.
: _PSRN-AT  ( i runner -- s | 0 )
    2DUP _PSRN-SCOUNT 0 SWAP WITHIN 0= IF 2DROP 0 EXIT THEN _PSRN-SNTH ;

\ Asks the person again to approve script I, which waits for an approval.
: PSRN-APPROVE  ( i runner -- status )
    TUCK _PSRN-AT ?DUP 0= IF DROP PSRN-S-INVALID EXIT THEN
    DUP _PSRS.APPROVAL @ PSRN-A-NEEDED <> IF 2DROP PSRN-S-STATE EXIT THEN
    SWAP _PSRN-ASK PSRN-S-OK ;

\ Disables script I, or enables it for ON? true: a script disabled keeps
\ its cursors and its waiting runs, and its watches close.
: PSRN-ENABLE  ( on? i runner -- status )
    TUCK _PSRN-AT ?DUP 0= IF 2DROP PSRN-S-INVALID EXIT THEN   ( on? runner s )
    2DUP SWAP _PSRN-STORED ?DUP 0= IF 2DROP DROP PSRN-S-STORE EXIT THEN
    3 PICK IF
        PSST-S.FLAGS DUP @ PSST-SF-DISABLED INVERT AND SWAP !
    ELSE
        PSST-S.FLAGS DUP @ PSST-SF-DISABLED OR SWAP !
    THEN
    OVER PSRN-STORE PSST-SAVE IF 2DROP DROP PSRN-S-STORE EXIT THEN
    ROT 0= IF OVER _PSRN-UNWATCH ELSE DROP THEN
    _PSRN-CHANGED PSRN-S-OK ;

\ Records a run of script I by hand, when its policy lets the person run
\ it: what starts it is { kind: "run-now" }, and the change it serves is
\ its own, named by its serial.
CREATE _PSRN-BY-HAND CV-SIZE ALLOT  _PSRN-BY-HAND CV-INIT
: PSRN-RUN-NOW  ( i runner -- status )
    TUCK _PSRN-AT ?DUP 0= IF DROP PSRN-S-INVALID EXIT THEN   ( runner s )
    DUP _PSRS.INDEX @ 2 PICK _PSRN-PSCRIPT PPOL-SCRIPT.FLAGS @
    PPOL-SCRIPT-F-RUN-NOW AND 0= IF 2DROP PSRN-S-STATE EXIT THEN
    OVER PSRN-STORE PSST-STATE@ PSST-READY <> IF 2DROP PSRN-S-STORE EXIT THEN
    _PSRN-BY-HAND CV-FREE 1 _PSRN-BY-HAND CV-MAP! IF 2DROP PSRN-S-STORE EXIT THEN
    S" kind" 0 _PSRN-BY-HAND CV-MAP-SLOT! IF DROP 2DROP PSRN-S-STORE EXIT THEN
    >R S" run-now" R> _PSRN-STRING! 0= IF 2DROP PSRN-S-STORE EXIT THEN
    SHA3-256-BEGIN _PSRN-TAG-BY-HAND$ SHA3-256-ADD DUP _PSRS.RID 32 SHA3-256-ADD
    OVER PSRN-STORE PSST-SERIAL@ _PSRN-ADD# _PSRN-ID SHA3-256-END
    SWAP >R _PSRS.RID SDSP-K-MANUAL 0 _PSRN-ID
    _PSRN-BY-HAND R@ _PSRN.TEXT _PSRN-ENCODE IF 2DROP 2DROP 2DROP R> DROP PSRN-S-STORE EXIT THEN
    _PSRN-NOW R@ PSRN-STORE PSST-RUN-NEW NIP
    _PSRN-BY-HAND CV-FREE R> _PSRN-CHANGED
    IF PSRN-S-STORE ELSE PSRN-S-OK THEN ;

\ Records a run of an earlier run's change again, by hand: the run SERIAL
\ names, which ended.  The new run serves the same change, so each call
\ repeats its invocation id, and an owner answers a create it made as a
\ replay with no effect.  An indeterminate run run again is settled.
CREATE _PSRN-TKEY 32 ALLOT
: PSRN-RUN-AGAIN  ( serial runner -- status )
    TUCK PSRN-STORE PSST-RUN-SERIAL ?DUP 0= IF DROP PSRN-S-INVALID EXIT THEN
    DUP PSST-R.PHASE @ PSST-ENDED <> IF 2DROP PSRN-S-STATE EXIT THEN
    DUP PSST-R.SCRIPT 2 PICK _PSRN-SBY-RID 0= IF 2DROP PSRN-S-STATE EXIT THEN
    DUP PSST-R.OUTCOME @ SACT-O-INDETERMINATE = IF
        DUP PSST-R.FLAGS DUP @ PSST-RF-SETTLED OR SWAP !
        DUP 2 PICK PSRN-STORE PSST-RUN-PUT IF 2DROP PSRN-S-STORE EXIT THEN
    THEN
    \ Copies of what the record's row holds, which a new record may move;
    \ the change's bytes are a block of their own.
    DUP PSST-R.IDENTITY _PSRN-ID RID-COPY
    DUP PSST-R.SCRIPT _PSRN-INV RID-COPY
    DUP PSST-R.TRIGGER _PSRN-TKEY RID-COPY
    PSST-R.CHANGE BSLOT$                               ( runner a u )
    >R >R _PSRN-INV SDSP-K-MANUAL _PSRN-TKEY _PSRN-ID R> R> _PSRN-NOW 7 PICK PSRN-STORE
    PSST-RUN-NEW NIP
    SWAP _PSRN-CHANGED IF PSRN-S-STORE ELSE PSRN-S-OK THEN ;

\ Stops the run in progress, as the person asked.
: PSRN-STOP  ( runner -- status )
    DUP _PSRN.R-PHASE @ DUP _PSRN-P-STEP <> SWAP _PSRN-P-CALL <> AND IF
        DROP PSRN-S-STATE EXIT
    THEN
    DUP _PSRN.R-KEY SACT-R-USER ROT _PSRN-CANCEL DROP PSRN-S-OK ;

\ Skips script I to now: its waiting runs end, cancelled by the person,
\ and each of its triggers moves to where its feed last said it ends,
\ the gap and the backlog it held forgotten.
: PSRN-SKIP  ( i runner -- status )
    TUCK _PSRN-AT ?DUP 0= IF DROP PSRN-S-INVALID EXIT THEN   ( runner s )
    OVER PSRN-STORE PSST-STATE@ PSST-READY <> IF 2DROP PSRN-S-STORE EXIT THEN
    OVER PSRN-STORE PSST-RUN-COUNT@ 0 ?DO
        I 2 PICK PSRN-STORE PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-WAITING =
        OVER PSST-R.SCRIPT 3 PICK _PSRS.RID RID= AND IF
            SACT-O-CANCELLED SACT-R-USER 4 PICK _PSRN-UNSTARTED
        ELSE
            DROP
        THEN
    LOOP
    OVER _PSRN-WCOUNT 0 ?DO
        I 2 PICK _PSRN-WNTH DUP _PSRW.SCRIPT @ 2 PICK _PSRS.INDEX @ = IF
            2 PICK _PSRN-WTRIGGER ?DUP IF
                DUP PSST-T.END BSLOT$ ?DUP IF
                    2 PICK PSST-T.CURSOR BSLOT! DROP
                ELSE
                    DROP
                THEN
                PSST-T.FLAGS DUP @ PSST-TF-GAP PSST-TF-HELD OR INVERT AND SWAP !
            THEN
        ELSE
            DROP
        THEN
    LOOP
    OVER PSRN-STORE PSST-SAVE IF 2DROP PSRN-S-STORE EXIT THEN
    \ Its watches start again from there.
    OVER _PSRN-UNWATCH _PSRN-CHANGED PSRN-S-OK ;
