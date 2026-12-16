\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  agent/resident.f - The Agent's resident: its runtime and its runs
\ =====================================================================
\  While Desk runs, the Agent's resident keeps the Agent's runtime, with
\  its provider, its conversation store and its tool gateway, and the
\  dispatcher that runs the Agent's scheduled work, whether or not the
\  Agent's lens is open.  Desk opens it when the Practice's manifest
\  names the Agent (runtime/resident.f), after its own services and
\  before any lens.  It needs a Practice, so in recovery it does not
\  open, and neither does the Agent's lens.
\
\  OPEN takes the provider source handed to the package (AGENT-SOURCE!),
\  or makes the offline one, and makes the provider and the runtime,
\  whose conversations it keeps in the Agent's home.  When Desk lends it
\  the authority service the Practice gives its agent principal
\  (org.akashic.interop.run-authority), it makes the tool gateway over
\  the registry and the request bus it borrows like any child, with the
\  caller that service hands out, and takes the runtime's Mandate
\  factory and access presets from that service, starting with the
\  preset chosen before (AGENT-ACCESS-PRESET!).  Without the service the
\  Agent chats, and its provider is offered no tools.  OPEN then opens
\  the dispatcher, with its run store in the Agent's home, and registers
\  it as the handler of Agent runs, which Desk allows when the Practice's
\  policy names the Agent for them.  What memory refuses, OPEN gives back
\  and answers.
\
\  TICK tells the gateway which instance focus is on, pumps the runtime
\  and then the dispatcher, which takes the end of the run the runtime
\  advanced, and answers that the host repaints when the runtime moved.
\  CLOSE withdraws the handler, closes the dispatcher, keeps the
\  runtime's preset for its next opening, and frees the runtime, the
\  gateway, the provider and the source.
\
\  It exports the runtime, the tool gateway, the provider source, the
\  access profile and the dispatcher to the Agent's own lens.  With the
\  roles the manifest gives it, it publishes the Agent's status field,
\  takes Desk's quick prompt, says why the prompt cannot ask yet, and
\  asks Desk to focus the Agent's lens.
\
\  Public API:
\    AGENT-RESIDENT        ( -- resident )
\    AGENT-SOURCE!         ( source -- )
\    AGENT-SOURCE-TAKE     ( -- source status )
\    AGENT-ACCESS-PRESET!  ( preset -- status )
\ =====================================================================

PROVIDED akashic-agent-resident

REQUIRE ../../../runtime/resident.f
REQUIRE ../../../interop/service-endpoint.f
REQUIRE ../../../interop/run-authority.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../interop/scheduled-dispatch.f
REQUIRE ../../app-shell.f
REQUIRE ../../status-field-model.f
REQUIRE service.f

\ ---------------------------------------------------------------------
\  What the package is handed before it runs
\ ---------------------------------------------------------------------

VARIABLE _AGRS-PENDING-SOURCE
0 _AGRS-PENDING-SOURCE !
VARIABLE _AGRS-PENDING-PRESET
AAP-PRESET-CHAT-ONLY _AGRS-PENDING-PRESET !
VARIABLE _AGRS-NEW-SOURCE

\ Hands the package the provider source the Agent's runtime starts with,
\ whether the resident makes it or the lens alone; a source handed over
\ earlier and not taken is freed.
: AGENT-SOURCE!  ( source -- )
    _AGRS-NEW-SOURCE !
    _AGRS-NEW-SOURCE @ _AGRS-PENDING-SOURCE @ = IF EXIT THEN
    _AGRS-PENDING-SOURCE @ ?DUP IF APSOURCE-FREE THEN
    _AGRS-NEW-SOURCE @ _AGRS-PENDING-SOURCE ! ;

\ Takes the source handed over, or makes the offline one.
: AGENT-SOURCE-TAKE  ( -- source status )
    _AGRS-PENDING-SOURCE @ ?DUP IF 0 _AGRS-PENDING-SOURCE ! 0 EXIT THEN
    OFFLINE-SOURCE-NEW ;

\ Selects the access preset the resident's runtime starts with when it
\ next opens; a runtime keeps the preset it ends with for the next one.
: AGENT-ACCESS-PRESET!  ( preset -- status )
    DUP 1 < IF DROP AAP-S-INVALID EXIT THEN
    _AGRS-PENDING-PRESET ! AAP-S-OK ;

\ ---------------------------------------------------------------------
\  The resident's state
\ ---------------------------------------------------------------------

 0 CONSTANT _AGRS-ACTIVATION
 8 CONSTANT _AGRS-SOURCE
16 CONSTANT _AGRS-PROVIDER
24 CONSTANT _AGRS-RUNTIME
32 CONSTANT _AGRS-GATEWAY        \ the tool gateway, or 0
40 CONSTANT _AGRS-AUTHORITY      \ the authority service Desk lends, or 0
48 CONSTANT _AGRS-HANDLED        \ whether the broker took the handler
56 CONSTANT _AGRS-HANDLER
_AGRS-HANDLER SDSP-HANDLER-SIZE + CONSTANT _AGRS-DISPATCH
_AGRS-DISPATCH ADISP-SIZE + CONSTANT _AGRS-SIZE

: _AGRS.ACTIVATION  ( state -- a ) _AGRS-ACTIVATION + ;
: _AGRS.SOURCE      ( state -- a ) _AGRS-SOURCE + ;
: _AGRS.PROVIDER    ( state -- a ) _AGRS-PROVIDER + ;
: _AGRS.RUNTIME     ( state -- a ) _AGRS-RUNTIME + ;
: _AGRS.GATEWAY     ( state -- a ) _AGRS-GATEWAY + ;
: _AGRS.AUTHORITY   ( state -- a ) _AGRS-AUTHORITY + ;
: _AGRS.HANDLED     ( state -- a ) _AGRS-HANDLED + ;
: _AGRS.HANDLER     ( state -- handler ) _AGRS-HANDLER + ;
: _AGRS.DISPATCH    ( state -- dispatch ) _AGRS-DISPATCH + ;

\ A service Desk lends the resident's instance, or 0.
: _AGRS-SERVICE  ( id-a id-u state -- service | 0 )
    _AGRS.ACTIVATION @ RACT.INSTANCE @ CINST-SERVICE ;

\ The Agent's home, which keeps its conversations and its runs.
: _AGRS-HOME  ( state -- place | 0 )
    _AGRS.ACTIVATION @ RACT.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ;

\ ---------------------------------------------------------------------
\  Opening and closing
\ ---------------------------------------------------------------------

\ The conversation store in the Agent's home; one the home cannot hold
\ says why through the runtime.
: _AGRS-BIND-STORE  ( state -- )
    DUP _AGRS-HOME ?DUP 0= IF DROP EXIT THEN
    AVFSSTORE-NEW ?DUP IF NIP SWAP _AGRS.RUNTIME @ ARUNTIME.STORE-STATUS ! EXIT THEN
    SWAP _AGRS.RUNTIME @ ARUNTIME-CONVERSATION-STORE! DROP ;

\ The tool gateway, the Mandate factory and the access presets, from the
\ authority service Desk lends the Practice's agent principal.  0, or
\ what memory or the runtime refused.
: _AGRS-GATEWAY-OPEN  ( state -- status )
    >R
    S" org.akashic.interop.run-authority" R@ _AGRS-SERVICE
    DUP R@ _AGRS.AUTHORITY ! 0= IF R> DROP 0 EXIT THEN
    S" org.akashic.runtime.registry" R@ _AGRS-SERVICE
    S" org.akashic.interop.request-bus" R@ _AGRS-SERVICE
    R@ _AGRS.AUTHORITY @ AUTHSVC-CALLER ATOOLG-NEW ?DUP IF NIP R> DROP EXIT THEN
    DUP R@ _AGRS.GATEWAY ! R@ _AGRS.RUNTIME @ ARUNTIME-TOOL-GATEWAY!
    ['] MRUN-FROM-AUTHORITY R@ _AGRS.AUTHORITY @ R@ _AGRS.RUNTIME @
        ARUNTIME-MANDATE-FACTORY!
    ['] AUTHSVC-PRESET ['] AUTHSVC-PROFILE? R@ _AGRS.AUTHORITY @ R@ _AGRS.RUNTIME @
        ARUNTIME-ACCESS-POLICY! ?DUP IF R> DROP EXIT THEN
    \ A preset the policy lacks leaves none until a person picks one.
    _AGRS-PENDING-PRESET @ R> _AGRS.RUNTIME @ ARUNTIME-ACCESS-PRESET! DROP
    0 ;

\ The dispatcher over the runtime, with its runs in the Agent's home,
\ registered as the handler of Agent runs; a store it cannot use still
\ opens and says why.
: _AGRS-DISPATCH-OPEN  ( state -- )
    DUP _AGRS.RUNTIME @ OVER _AGRS-HOME 2 PICK _AGRS.DISPATCH ADISP-INIT DROP
    DUP _AGRS.DISPATCH OVER _AGRS.HANDLER ADISP-HANDLER-INIT
    SACT-AGENT-RUN OVER _AGRS.HANDLER 2 PICK _AGRS.ACTIVATION @ RES-HANDLER!
    SDSP-S-OK = SWAP _AGRS.HANDLED ! ;

\ Closes what the resident opened, as far as it got: the handler first,
\ then the dispatcher, while the runtime is still there.
: _AGRS-CLOSE  ( state -- )
    DUP _AGRS.HANDLED @ IF
        SACT-AGENT-RUN 0 2 PICK _AGRS.ACTIVATION @ RES-HANDLER! DROP
        0 OVER _AGRS.HANDLED !
    THEN
    DUP _AGRS.DISPATCH ADISP-FINI
    DUP _AGRS.RUNTIME @ ?DUP IF
        DUP ARUNTIME-ACCESS-PROFILE ?DUP IF AAP.PRESET @ _AGRS-PENDING-PRESET ! THEN
        ARUNTIME-FREE
    THEN
    DUP _AGRS.GATEWAY @ ?DUP IF ATOOLG-FREE THEN
    DUP _AGRS.PROVIDER @ ?DUP IF APROV-FREE THEN
    DUP _AGRS.SOURCE @ ?DUP IF APSOURCE-FREE THEN
    0 OVER _AGRS.RUNTIME ! 0 OVER _AGRS.GATEWAY ! 0 OVER _AGRS.PROVIDER !
    0 OVER _AGRS.SOURCE ! 0 SWAP _AGRS.AUTHORITY ! ;

: _AGRS-OPEN  ( activation state -- status )
    TUCK _AGRS.ACTIVATION !
    AGENT-SOURCE-TAKE ?DUP IF NIP NIP EXIT THEN
    OVER _AGRS.SOURCE !
    DUP _AGRS.SOURCE @ APSOURCE-PROVIDER-NEW ?DUP IF NIP SWAP _AGRS-CLOSE EXIT THEN
    OVER _AGRS.PROVIDER !
    DUP _AGRS.PROVIDER @ ARUNTIME-NEW ?DUP IF NIP SWAP _AGRS-CLOSE EXIT THEN
    OVER _AGRS.RUNTIME !
    DUP _AGRS-BIND-STORE
    DUP _AGRS-GATEWAY-OPEN ?DUP IF SWAP _AGRS-CLOSE EXIT THEN
    _AGRS-DISPATCH-OPEN 0 ;

: _AGRS-TICK  ( state -- changed? )
    DUP _AGRS.GATEWAY @ ?DUP IF
        OVER _AGRS.AUTHORITY @ AUTHSVC-FOCUSED SWAP ATOOLG-FOCUSED! DROP
    THEN
    8 OVER _AGRS.RUNTIME @ ARUNTIME-PUMP 0<>
    SWAP _AGRS.DISPATCH ADISP-PUMP ;

\ ---------------------------------------------------------------------
\  The shell roles
\ ---------------------------------------------------------------------

\ The Agent's status field: "Agent" and how its runtime stands.
: _AGRS-STATUS  ( state -- la lu va vu severity flags )
    _AGRS.RUNTIME @ >R S" Agent"
    R@ ARUNTIME.STORE-STATUS @ ACSTORE-S-OK <> IF
        R> DROP S" history error" ASHELL-SEVERITY-ERROR USF-F-VISIBLE EXIT
    THEN
    R@ ARUNTIME-AUTH ?DUP IF
        DUP AAUTH-READY? 0= IF
            AAUTH.METHODS @ AAUTH-M-DEVICE AND IF
                S" sign in"
            ELSE
                S" credential"
            THEN
            R> DROP ASHELL-SEVERITY-WARNING USF-F-VISIBLE EXIT
        THEN DROP
    THEN
    R> ARUNTIME.STATUS @ CASE
        ARUN-S-IDLE OF S" ready" ASHELL-SEVERITY-NEUTRAL USF-F-VISIBLE ENDOF
        ARUN-S-RUNNING OF S" working" ASHELL-SEVERITY-INFO USF-F-VISIBLE ENDOF
        ARUN-S-APPROVAL OF
            S" review" ASHELL-SEVERITY-WARNING USF-F-VISIBLE USF-F-EMPHASIZED OR
        ENDOF
        ARUN-S-OFFLINE OF S" offline" ASHELL-SEVERITY-WARNING USF-F-VISIBLE ENDOF
        ARUN-S-ERROR OF S" error" ASHELL-SEVERITY-ERROR USF-F-VISIBLE ENDOF
        ARUN-S-CANCELLED OF S" cancelled" ASHELL-SEVERITY-NEUTRAL USF-F-VISIBLE ENDOF
        ARUN-S-EXPIRED OF S" expired" ASHELL-SEVERITY-WARNING USF-F-VISIBLE ENDOF
        >R S" unknown" ASHELL-SEVERITY-WARNING USF-F-VISIBLE R>
    ENDCASE ;

\ Tells the person why the prompt cannot ask yet, with the Agent's lens
\ in front.
: _AGRS-NOT-YET  ( a u state -- )
    DUP _AGRS.ACTIVATION @ RES-FOCUS
    >R 1600 ASHELL-SEVERITY-WARNING R> _AGRS.ACTIVATION @ RES-NOTICE ;

\ Whether the prompt may ask now: the provider is signed in when it
\ needs to be, and its models are ready.
: _AGRS-READY  ( state -- ready? )
    DUP _AGRS.RUNTIME @ ARUNTIME-AUTH ?DUP IF
        AAUTH-READY? 0= IF
            S" Agent sign-in required" ROT _AGRS-NOT-YET 0 EXIT
        THEN
    THEN
    DUP _AGRS.RUNTIME @ ARUNTIME-RUN-SETTINGS ?DUP IF
        ARSET.STATE @ ARSET-STATE-READY <> IF
            S" Agent models are not ready" ROT _AGRS-NOT-YET 0 EXIT
        THEN
    THEN
    DROP -1 ;

\ Sends the prompt's text, which the runtime copies, and says how that
\ went; an empty request sends nothing and says nothing.
: _AGRS-PROMPT  ( a u state -- )
    >R R@ _AGRS.RUNTIME @ ARUNTIME-SEND
    DUP 1 = IF DROP R> DROP EXIT THEN
    DUP 0= IF
        DROP S" Agent request started" 1000 ASHELL-SEVERITY-NEUTRAL
    ELSE 3 = IF
        S" Memory ran out for the Agent's conversation; clear it before sending"
        2600 ASHELL-SEVERITY-WARNING
    ELSE
        S" Agent is busy" 1600 ASHELL-SEVERITY-WARNING
    THEN THEN
    R> _AGRS.ACTIVATION @ RES-NOTICE ;

\ ---------------------------------------------------------------------
\  Exports and the record
\ ---------------------------------------------------------------------

: _AGRS-RUNTIME@   ( caller state -- runtime ) NIP _AGRS.RUNTIME @ ;
: _AGRS-GATEWAY@   ( caller state -- gateway | 0 ) NIP _AGRS.GATEWAY @ ;
: _AGRS-SOURCE@    ( caller state -- source ) NIP _AGRS.SOURCE @ ;
: _AGRS-PROFILE@   ( caller state -- profile | 0 )
    NIP _AGRS.RUNTIME @ ARUNTIME-ACCESS-PROFILE ;
: _AGRS-DISPATCH@  ( caller state -- dispatch | 0 )
    NIP _AGRS.DISPATCH DUP ADISP-VALID? 0= IF DROP 0 THEN ;

\ The services it lends the Agent's lens; the registry borrows the ids.
: _AGRS-RUNTIME$   ( -- a u ) S" org.akashic.agent.runtime" ;
: _AGRS-GATEWAY$   ( -- a u ) S" org.akashic.agent.tool-gateway" ;
: _AGRS-SOURCE$    ( -- a u ) S" org.akashic.agent.provider-source" ;
: _AGRS-PROFILE$   ( -- a u ) S" org.akashic.agent.access-profile" ;
: _AGRS-DISPATCH$  ( -- a u ) S" org.akashic.agent.dispatch" ;

CREATE _AGRS-EXPORTS 5 RES-EXPORT-SIZE * ALLOT
_AGRS-RUNTIME$ ' _AGRS-RUNTIME@ 0 0 _AGRS-EXPORTS RES-EXPORT!
_AGRS-GATEWAY$ ' _AGRS-GATEWAY@ 0 1 _AGRS-EXPORTS RES-EXPORT!
_AGRS-SOURCE$ ' _AGRS-SOURCE@ 0 2 _AGRS-EXPORTS RES-EXPORT!
_AGRS-PROFILE$ ' _AGRS-PROFILE@ 0 3 _AGRS-EXPORTS RES-EXPORT!
_AGRS-DISPATCH$ ' _AGRS-DISPATCH@ 0 4 _AGRS-EXPORTS RES-EXPORT!

CREATE AGENT-RESIDENT RES-SIZE ALLOT
_AGRS-SIZE ' _AGRS-OPEN ' _AGRS-TICK ' _AGRS-CLOSE AGENT-RESIDENT RES-INIT
RES-F-PRACTICE AGENT-RESIDENT RES.FLAGS !
_AGRS-EXPORTS AGENT-RESIDENT RES.EXPORTS-A !
5 AGENT-RESIDENT RES.EXPORTS-N !
' _AGRS-STATUS AGENT-RESIDENT RES.STATUS-XT !
' _AGRS-READY AGENT-RESIDENT RES.READY-XT !
' _AGRS-PROMPT AGENT-RESIDENT RES.PROMPT-XT !
