\ =====================================================================
\  provider-choice.f - A provider that runs the one the user picks
\ =====================================================================
\  A choice is a provider source made of other sources, each with a label
\  the Agent's settings show, such as "Anthropic" or "OpenAI".  Its
\  provider runs whichever of their providers is chosen: every call of
\  the provider port goes to the chosen provider, and the choice's own
\  port record carries the chosen one's id, features, flags, account and
\  run settings, and its state after each call.  So a run's items carry
\  the id of the provider that ran it, and each provider keeps its own
\  key, catalog and selection while another is chosen.
\
\  APCH-SELECT changes the choice only while no run is active, which the
\  runtime checks (ARUNTIME-PROVIDER!): it disconnects the provider that
\  was chosen, and the runtime connects the new one as it would at start.
\  The tool gateway is bound to every provider, so a change needs no new
\  binding.  The choice owns its sources and their providers, and frees
\  them with itself.
\ =====================================================================

PROVIDED akashic-agent-choice

REQUIRE provider-source.f

0 CONSTANT APCH-S-OK
1 CONSTANT APCH-S-INVALID
2 CONSTANT APCH-S-NOMEM
3 CONSTANT APCH-S-BUSY

\ An entry: its label, copied, its source and, once made, its provider.
 0 CONSTANT _APCHE-LABEL-A
 8 CONSTANT _APCHE-LABEL-U
16 CONSTANT _APCHE-SOURCE
24 CONSTANT _APCHE-PROVIDER
32 CONSTANT APCH-ENTRY-SIZE

 0 CONSTANT _APCH-SOURCE
_APCH-SOURCE AGENT-PROVIDER-SOURCE-SIZE + CONSTANT _APCH-ENTRIES-A
_APCH-ENTRIES-A 8 + CONSTANT _APCH-ENTRIES-N
_APCH-ENTRIES-N 8 + CONSTANT _APCH-ENTRIES-CAP
_APCH-ENTRIES-CAP 8 + CONSTANT _APCH-PROVIDER    \ the choice's provider
_APCH-PROVIDER 8 + CONSTANT _APCH-SELECTED
_APCH-SELECTED 8 + CONSTANT _APCH-QUEUE          \ what it is connected to
_APCH-QUEUE 8 + CONSTANT _APCH-GATEWAY
_APCH-GATEWAY 8 + CONSTANT _APCH-REVISION
_APCH-REVISION 8 + CONSTANT APCH-SIZE

: APCH.ENTRIES-A   ( choice -- a ) _APCH-ENTRIES-A + ;
: APCH.ENTRIES-N   ( choice -- a ) _APCH-ENTRIES-N + ;
: APCH.ENTRIES-CAP ( choice -- a ) _APCH-ENTRIES-CAP + ;
: APCH.PROVIDER    ( choice -- a ) _APCH-PROVIDER + ;
: APCH.SELECTED    ( choice -- a ) _APCH-SELECTED + ;
: APCH.QUEUE       ( choice -- a ) _APCH-QUEUE + ;
: APCH.GATEWAY     ( choice -- a ) _APCH-GATEWAY + ;
\ Grows with each change of choice, so views that show it can follow.
: APCH.REVISION    ( choice -- a ) _APCH-REVISION + ;

: APCH-N  ( choice -- count ) APCH.ENTRIES-N @ ;

: _APCH-ENTRY  ( index choice -- entry )
    APCH.ENTRIES-A @ SWAP APCH-ENTRY-SIZE * + ;

\ The label of the INDEX-th provider, 0 0 past the last.
: APCH-LABEL  ( index choice -- addr len )
    2DUP APCH-N 0 SWAP WITHIN 0= IF 2DROP 0 0 EXIT THEN
    _APCH-ENTRY DUP _APCHE-LABEL-A + @ SWAP _APCHE-LABEL-U + @ ;

: APCH-SELECTED  ( choice -- index ) APCH.SELECTED @ ;

\ The provider that runs now: the chosen entry's, once made.
: APCH-CHOSEN  ( choice -- provider | 0 )
    DUP APCH-N 0= IF DROP 0 EXIT THEN
    DUP APCH-SELECTED SWAP _APCH-ENTRY _APCHE-PROVIDER + @ ;

\ ---------------------------------------------------------------------
\  Construction
\ ---------------------------------------------------------------------

VARIABLE _APCHA-C
VARIABLE _APCHA-SOURCE
VARIABLE _APCHA-LA
VARIABLE _APCHA-LU
VARIABLE _APCHA-COPY
VARIABLE _APCHA-NEW

\ Room for one more entry: the table grows to twice its size.
: _APCH-ROOM  ( choice -- status )
    DUP APCH-N OVER APCH.ENTRIES-CAP @ < IF DROP APCH-S-OK EXIT THEN
    >R R@ APCH.ENTRIES-CAP @ 2* 2 MAX DUP APCH-ENTRY-SIZE * ALLOCATE IF
        2DROP R> DROP APCH-S-NOMEM EXIT
    THEN
    _APCHA-NEW !
    _APCHA-NEW @ OVER APCH-ENTRY-SIZE * 0 FILL
    R@ APCH.ENTRIES-A @ ?DUP IF
        DUP _APCHA-NEW @ R@ APCH-N APCH-ENTRY-SIZE * CMOVE FREE
    THEN
    _APCHA-NEW @ R@ APCH.ENTRIES-A ! R> APCH.ENTRIES-CAP ! APCH-S-OK ;

\ Adds SOURCE to the choice under LABEL.  The choice owns the source from
\ then on, and frees it with itself.  Sources are added before the
\ choice's provider is made.
: APCH-ADD  ( label-a label-u source choice -- status )
    _APCHA-C ! _APCHA-SOURCE ! _APCHA-LU ! _APCHA-LA !
    _APCHA-C @ 0= _APCHA-SOURCE @ 0= OR _APCHA-LU @ 0= OR IF APCH-S-INVALID EXIT THEN
    _APCHA-C @ APCH.PROVIDER @ IF APCH-S-BUSY EXIT THEN
    _APCHA-C @ _APCH-ROOM ?DUP IF EXIT THEN
    _APCHA-LU @ ALLOCATE IF DROP APCH-S-NOMEM EXIT THEN _APCHA-COPY !
    _APCHA-LA @ _APCHA-COPY @ _APCHA-LU @ CMOVE
    _APCHA-C @ APCH-N _APCHA-C @ _APCH-ENTRY
    _APCHA-COPY @ OVER _APCHE-LABEL-A + !
    _APCHA-LU @ OVER _APCHE-LABEL-U + !
    _APCHA-SOURCE @ OVER _APCHE-SOURCE + !
    0 SWAP _APCHE-PROVIDER + !
    1 _APCHA-C @ APCH.ENTRIES-N +!
    APCH-S-OK ;

\ ---------------------------------------------------------------------
\  The provider
\ ---------------------------------------------------------------------

\ The choice's port record takes on the chosen provider's identity and
\ ports, and its state.
: _APCH-SYNC  ( choice -- )
    DUP APCH-CHOSEN ?DUP 0= IF DROP EXIT THEN
    SWAP APCH.PROVIDER @ >R
    DUP APROV.ID-A @ R@ APROV.ID-A !
    DUP APROV.ID-U @ R@ APROV.ID-U !
    DUP APROV.FEATURES @ R@ APROV.FEATURES !
    DUP APROV.FLAGS @ R@ APROV.FLAGS !
    DUP APROV.AUTH @ R@ APROV.AUTH !
    DUP APROV.RUN-SETTINGS @ R@ APROV.RUN-SETTINGS !
    APROV.STATE @ R> APROV.STATE ! ;

: _APCH-CONNECT  ( queue choice -- ior )
    2DUP APCH.QUEUE !
    DUP >R APCH-CHOSEN APROV-CONNECT R> _APCH-SYNC ;

: _APCH-DISCONNECT  ( queue choice -- )
    0 OVER APCH.QUEUE !
    DUP >R APCH-CHOSEN APROV-DISCONNECT R> _APCH-SYNC ;

: _APCH-START  ( turn queue choice -- ior )
    DUP >R APCH-CHOSEN APROV-START R> _APCH-SYNC ;

: _APCH-CANCEL  ( run-id queue choice -- ior )
    DUP >R APCH-CHOSEN APROV-CANCEL R> _APCH-SYNC ;

: _APCH-POLL  ( queue choice -- ior )
    DUP >R APCH-CHOSEN APROV-POLL R> _APCH-SYNC ;

: _APCH-RESOLVE  ( approved run-id queue choice -- ior )
    DUP >R APCH-CHOSEN APROV-RESOLVE R> _APCH-SYNC ;

: _APCH-TOOL-RESULT  ( run-id name-a name-u value status queue choice -- ior )
    DUP >R APCH-CHOSEN APROV-TOOL-RESULT R> _APCH-SYNC ;

: _APCH-INPUT  ( prompt-a prompt-u reference-a reference-u choice -- used capacity )
    APCH-CHOSEN APROV-INPUT ;

VARIABLE _APCHB-C
VARIABLE _APCHB-G
VARIABLE _APCHB-STATUS

\ Binds GATEWAY to every provider of the choice: any can be chosen.
: _APCH-BIND-TOOLS  ( gateway choice -- ior )
    _APCHB-C ! _APCHB-G ! 0 _APCHB-STATUS !
    _APCHB-C @ APCH-N 0 ?DO
        _APCHB-G @ I _APCHB-C @ _APCH-ENTRY _APCHE-PROVIDER + @
        APROV-BIND-TOOLS ?DUP IF _APCHB-STATUS @ 0= IF _APCHB-STATUS ! ELSE DROP THEN THEN
    LOOP
    _APCHB-STATUS @ IF _APCHB-STATUS @ EXIT THEN
    _APCHB-G @ _APCHB-C @ APCH.GATEWAY ! 0 ;

VARIABLE _APCHF-C

\ Frees the choice's provider and every provider it runs.
: _APCH-PROVIDER-FREE  ( provider -- )
    DUP APROV.CONTEXT @ _APCHF-C !
    _APCHF-C @ APCH-N 0 ?DO
        I _APCHF-C @ _APCH-ENTRY _APCHE-PROVIDER +
        DUP @ APROV-FREE 0 SWAP !
    LOOP
    0 _APCHF-C @ APCH.PROVIDER !
    DUP AGENT-PROVIDER-SIZE 0 FILL FREE ;

VARIABLE _APCHN-C
VARIABLE _APCHN-P

\ Makes every source's provider, then the choice's own, which runs the
\ first until another is chosen.
: _APCH-PROVIDER-NEW  ( choice -- provider status )
    DUP _APCHN-C !
    APCH-N 0= IF 0 APSOURCE-S-INVALID EXIT THEN
    _APCHN-C @ APCH.PROVIDER @ IF 0 APSOURCE-S-INVALID EXIT THEN
    AGENT-PROVIDER-SIZE ALLOCATE IF DROP 0 APSOURCE-S-NOMEM EXIT THEN
    DUP _APCHN-P ! APROV-INIT
    _APCHN-P @ _APCHN-C @ APCH.PROVIDER !
    _APCHN-C @ _APCHN-P @ APROV.CONTEXT !
    _APCHN-C @ APCH-N 0 ?DO
        I _APCHN-C @ _APCH-ENTRY DUP _APCHE-SOURCE + @ APSOURCE-PROVIDER-NEW
        ?DUP IF
            >R DROP DROP _APCHN-P @ _APCH-PROVIDER-FREE 0 R> UNLOOP EXIT
        THEN
        SWAP _APCHE-PROVIDER + !
    LOOP
    0 _APCHN-C @ APCH.SELECTED !
    _APCHN-C @ _APCHN-P @ APROV.CHOICE !
    ['] _APCH-CONNECT _APCHN-P @ APROV.CONNECT-XT !
    ['] _APCH-DISCONNECT _APCHN-P @ APROV.DISCONNECT-XT !
    ['] _APCH-START _APCHN-P @ APROV.START-XT !
    ['] _APCH-CANCEL _APCHN-P @ APROV.CANCEL-XT !
    ['] _APCH-POLL _APCHN-P @ APROV.POLL-XT !
    ['] _APCH-RESOLVE _APCHN-P @ APROV.RESOLVE-XT !
    ['] _APCH-TOOL-RESULT _APCHN-P @ APROV.TOOL-RESULT-XT !
    ['] _APCH-BIND-TOOLS _APCHN-P @ APROV.BIND-TOOLS-XT !
    ['] _APCH-INPUT _APCHN-P @ APROV.INPUT-XT !
    ['] _APCH-PROVIDER-FREE _APCHN-P @ APROV.FREE-XT !
    _APCHN-C @ _APCH-SYNC
    _APCHN-P @ APSOURCE-S-OK ;

\ Chooses the INDEX-th provider.  The runtime calls this only while no run
\ is active; the provider chosen before is disconnected, and the new one
\ awaits the runtime's connection.
: APCH-SELECT  ( index choice -- status )
    2DUP APCH-N 0 SWAP WITHIN 0= IF 2DROP APCH-S-INVALID EXIT THEN
    DUP APCH.PROVIDER @ 0= IF 2DROP APCH-S-INVALID EXIT THEN
    2DUP APCH-SELECTED = IF 2DROP APCH-S-OK EXIT THEN
    DUP APCH.QUEUE @ ?DUP IF OVER APCH-CHOSEN APROV-DISCONNECT THEN
    0 OVER APCH.QUEUE !
    TUCK APCH.SELECTED !
    1 OVER APCH.REVISION +!
    _APCH-SYNC APCH-S-OK ;

\ ---------------------------------------------------------------------
\  The source
\ ---------------------------------------------------------------------

VARIABLE _APCHS-C

: APCH-SOURCE-FREE  ( choice -- )
    DUP 0= IF DROP EXIT THEN
    DUP _APCHS-C !
    APCH.PROVIDER @ ?DUP IF APROV-FREE THEN
    _APCHS-C @ APCH-N 0 ?DO
        I _APCHS-C @ _APCH-ENTRY
        DUP _APCHE-SOURCE + @ APSOURCE-FREE
        _APCHE-LABEL-A + @ ?DUP IF FREE THEN
    LOOP
    _APCHS-C @ APCH.ENTRIES-A @ ?DUP IF FREE THEN
    _APCHS-C @ APCH-SIZE 0 FILL
    _APCHS-C @ FREE ;

\ An empty choice, a provider source; APCH-ADD gives it its sources.
: APCH-SOURCE-NEW  ( -- choice status )
    APCH-SIZE ALLOCATE IF DROP 0 APSOURCE-S-NOMEM EXIT THEN
    DUP APCH-SIZE 0 FILL
    DUP APSOURCE-INIT
    DUP DUP APSOURCE.CONTEXT !
    S" org.akashic.agent.source.choice" 2 PICK APSOURCE.ID-U ! OVER APSOURCE.ID-A !
    ['] _APCH-PROVIDER-NEW OVER APSOURCE.NEW-XT !
    ['] APCH-SOURCE-FREE OVER APSOURCE.FREE-XT !
    APSOURCE-S-OK ;
