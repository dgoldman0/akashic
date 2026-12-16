\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  resident.f - The part of a component that runs while its host runs
\ =====================================================================
\  A component's package may hold a resident: code that runs while the
\  host, Desk, runs, whether or not the component's lens is open, such as
\  Daybook's reminders.  The component descriptor names its resident
\  record (COMP.RESIDENT, runtime/instance.f); the Practice's manifest
\  alone decides whether it runs (runtime/practice-manifest.f).  The host
\  gives it state of the size the record names, zeroed, opens it with an
\  activation record, ticks it on every pass of its loop and closes it;
\  while it is open the host lends the services it exports.
\
\  The resident record is static, compiled with its package:
\    STATE-SIZE   the bytes of state the host allocates for it
\    OPEN-XT      ( activation state -- status ), 0 when it opened
\    TICK-XT      ( state -- changed? ), true when what the host shows
\                 may have changed, so the host repaints
\    CLOSE-XT     ( state -- ), only after an OPEN that answered 0
\    FLAGS        RES-F-PRACTICE: it needs a Practice, so it does not
\                 open in recovery and its lens does not launch there;
\                 RES-F-ANSWERS: its instance answers its component's
\                 operations, so the host registers it while it is open
\                 and binds an operation there before any lens
\    EXPORTS-A/N  its exports, RES-EXPORT-SIZE bytes each: a service id
\                 and a getter ( caller state -- service | 0 ), with
\                 RES-X-F-SHARED when any caller may borrow it; without
\                 it only an instance of the component's own trusted
\                 descriptor may, as with the host's own services
\    STATUS-XT    ( state -- label-a label-u value-a value-u severity
\                 flags ), the status field the host shows for it, with
\                 a status field's severity and flags; 0 for none
\    READY-XT     ( state -- ready? ), whether the host's quick prompt
\                 may ask now; a resident that says no tells the person
\                 why itself; 0 when it always may
\    PROMPT-XT    ( a u state -- ), takes the prompt's text, which the
\                 host wipes once it returns; 0 when it takes none
\
\  The activation record is the host's, valid from OPEN until CLOSE
\  returns:
\    HEAD      the Practice head, 0 in recovery
\    CONTEXT   the root Context
\    PLACES    the place set the component works in
\    STORE     the place set that keeps the component's records
\    INSTANCE  an instance of the component, through whose endpoint the
\              resident looks services up as any child does; the host
\              registers it only for a resident that answers its
\              component's operations, and routes no intent to it
\    ROLES     the shell roles the Practice's manifest gives it
\    HOST      the host's own context, which its words read here
\    NOTICE-XT the host's notice word ( a u ms severity activation -- )
\    FOCUS-XT  the host's word that focuses the lens of the resident's
\              component, if one is open ( activation -- )
\    HANDLER-XT the host's word that registers the component's handler
\              of a scheduled action (interop/scheduled-dispatch.f) as
\              the Practice's policy allows, or withdraws it for a
\              handler of 0 ( action handler activation -- status )
\
\  The host's words take the activation record, so the host knows the
\  component of the resident that calls them.  The shell roles
\  (RES-ROLE-*) are the manifest's: a resident may show a notice,
\  publish a status field, take the host's quick prompt and ask the host
\  to focus its lens, each only when the manifest gives it that role.
\  RES-NOTICE and RES-FOCUS do nothing for a resident without the role,
\  and the host asks STATUS-XT only of the resident with the status role
\  and READY-XT and PROMPT-XT only of the one with the prompt role.
\ =====================================================================

PROVIDED akashic-runtime-resident

REQUIRE ../interop/scheduled-dispatch.f

0x31305345524B41 CONSTANT RES-MAGIC      \ "AKRES01"

\ The resident needs a Practice.
1 CONSTANT RES-F-PRACTICE
\ Its instance answers its component's operations.
2 CONSTANT RES-F-ANSWERS
RES-F-PRACTICE RES-F-ANSWERS OR CONSTANT _RES-F-KNOWN

\ An export any caller may borrow.
1 CONSTANT RES-X-F-SHARED

\ Shell roles, as the manifest gives them.
1 CONSTANT RES-ROLE-NOTICE
2 CONSTANT RES-ROLE-STATUS
4 CONSTANT RES-ROLE-PROMPT
8 CONSTANT RES-ROLE-FOCUS
15 CONSTANT RES-ROLES-KNOWN

\ Resident record.
 0 CONSTANT _RES-MAGIC
 8 CONSTANT _RES-STATE-SIZE
16 CONSTANT _RES-OPEN-XT  ( holds: xt( activation state -- status ) )
24 CONSTANT _RES-TICK-XT  ( holds: xt( state -- changed? ) )
32 CONSTANT _RES-CLOSE-XT  ( holds: xt( state -- ) )
40 CONSTANT _RES-FLAGS
48 CONSTANT _RES-EXPORTS-A
56 CONSTANT _RES-EXPORTS-N
64 CONSTANT _RES-STATUS-XT  ( holds: xt( state -- la lu va vu severity flags ) )
72 CONSTANT _RES-READY-XT  ( holds: xt( state -- ready? ) )
80 CONSTANT _RES-PROMPT-XT  ( holds: xt( a u state -- ) )
88 CONSTANT RES-SIZE

: RES.MAGIC       ( resident -- a ) _RES-MAGIC + ;
: RES.STATE-SIZE  ( resident -- a ) _RES-STATE-SIZE + ;
: RES.OPEN-XT     ( resident -- a ) _RES-OPEN-XT + ;
: RES.TICK-XT     ( resident -- a ) _RES-TICK-XT + ;
: RES.CLOSE-XT    ( resident -- a ) _RES-CLOSE-XT + ;
: RES.FLAGS       ( resident -- a ) _RES-FLAGS + ;
: RES.EXPORTS-A   ( resident -- a ) _RES-EXPORTS-A + ;
: RES.EXPORTS-N   ( resident -- a ) _RES-EXPORTS-N + ;
: RES.STATUS-XT   ( resident -- a ) _RES-STATUS-XT + ;
: RES.READY-XT    ( resident -- a ) _RES-READY-XT + ;
: RES.PROMPT-XT   ( resident -- a ) _RES-PROMPT-XT + ;

\ Export.
 0 CONSTANT _RESX-ID-A
 8 CONSTANT _RESX-ID-U
16 CONSTANT _RESX-GET-XT  ( holds: xt( caller state -- service ) )
24 CONSTANT _RESX-FLAGS
32 CONSTANT RES-EXPORT-SIZE

: RESX.ID-A    ( export -- a ) _RESX-ID-A + ;
: RESX.ID-U    ( export -- a ) _RESX-ID-U + ;
: RESX.GET-XT  ( export -- a ) _RESX-GET-XT + ;
: RESX.FLAGS   ( export -- a ) _RESX-FLAGS + ;

\ Activation record.
 0 CONSTANT _RACT-HEAD
 8 CONSTANT _RACT-CONTEXT
16 CONSTANT _RACT-PLACES
24 CONSTANT _RACT-STORE
32 CONSTANT _RACT-INSTANCE
40 CONSTANT _RACT-ROLES
48 CONSTANT _RACT-HOST
56 CONSTANT _RACT-NOTICE-XT  ( holds: xt( a u ms severity activation -- ) )
64 CONSTANT _RACT-FOCUS-XT  ( holds: xt( activation -- ) )
72 CONSTANT _RACT-HANDLER-XT  ( holds: xt( action handler activation -- status ) )
80 CONSTANT RACT-SIZE

: RACT.HEAD       ( activation -- a ) _RACT-HEAD + ;
: RACT.CONTEXT    ( activation -- a ) _RACT-CONTEXT + ;
: RACT.PLACES     ( activation -- a ) _RACT-PLACES + ;
: RACT.STORE      ( activation -- a ) _RACT-STORE + ;
: RACT.INSTANCE   ( activation -- a ) _RACT-INSTANCE + ;
: RACT.ROLES      ( activation -- a ) _RACT-ROLES + ;
: RACT.HOST       ( activation -- a ) _RACT-HOST + ;
: RACT.NOTICE-XT  ( activation -- a ) _RACT-NOTICE-XT + ;
: RACT.FOCUS-XT   ( activation -- a ) _RACT-FOCUS-XT + ;
: RACT.HANDLER-XT ( activation -- a ) _RACT-HANDLER-XT + ;

\ Fill a resident record with no exports and no flags.
: RES-INIT  ( state-size open-xt tick-xt close-xt resident -- )
    >R
    R@ RES-SIZE 0 FILL
    RES-MAGIC R@ RES.MAGIC !
    R@ RES.CLOSE-XT !
    R@ RES.TICK-XT !
    R@ RES.OPEN-XT !
    R> RES.STATE-SIZE ! ;

\ Fill export INDEX of a resident's table.
: RES-EXPORT!  ( id-a id-u getter-xt flags index exports -- )
    SWAP RES-EXPORT-SIZE * + >R
    R@ RESX.FLAGS !
    R@ RESX.GET-XT !
    R@ RESX.ID-U !
    R> RESX.ID-A ! ;

\ Export INDEX of RESIDENT's table.
: RES-EXPORT  ( index resident -- export )
    RES.EXPORTS-A @ SWAP RES-EXPORT-SIZE * + ;

: _RES-EXPORT-VALID?  ( export -- flag )
    DUP RESX.ID-A @ 0= IF DROP 0 EXIT THEN
    DUP RESX.ID-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP RESX.GET-XT @ 0= IF DROP 0 EXIT THEN
    RESX.FLAGS @ RES-X-F-SHARED INVERT AND 0= ;

\ Whether RESIDENT is a resident record a host may open: every word
\ named, known flags, and each export whole.
: RES-VALID?  ( resident -- flag )
    DUP 0= IF EXIT THEN
    DUP RES.MAGIC @ RES-MAGIC <> IF DROP 0 EXIT THEN
    DUP RES.STATE-SIZE @ 0< IF DROP 0 EXIT THEN
    DUP RES.OPEN-XT @ 0= IF DROP 0 EXIT THEN
    DUP RES.TICK-XT @ 0= IF DROP 0 EXIT THEN
    DUP RES.CLOSE-XT @ 0= IF DROP 0 EXIT THEN
    DUP RES.FLAGS @ _RES-F-KNOWN INVERT AND IF DROP 0 EXIT THEN
    DUP RES.EXPORTS-N @ DUP 0< IF 2DROP 0 EXIT THEN
    IF DUP RES.EXPORTS-A @ 0= IF DROP 0 EXIT THEN THEN
    DUP RES.EXPORTS-N @ 0 ?DO
        I OVER RES-EXPORT _RES-EXPORT-VALID? 0= IF
            DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

: RES-PRACTICE?  ( resident -- flag )
    RES.FLAGS @ RES-F-PRACTICE AND 0<> ;

: RES-ANSWERS?  ( resident -- flag )
    RES.FLAGS @ RES-F-ANSWERS AND 0<> ;

\ Whether ACTIVATION's roles include ROLE.
: RES-ROLE?  ( role activation -- flag ) RACT.ROLES @ AND 0<> ;

\ Show a notice of A U for MS milliseconds at SEVERITY, when the
\ Practice gives the resident that role; otherwise nothing.
: RES-NOTICE  ( a u ms severity activation -- )
    RES-ROLE-NOTICE OVER RES-ROLE? 0=
    OVER _RACT-NOTICE-XT + @ 0= OR IF
        DROP 2DROP 2DROP EXIT
    THEN
    DUP _RACT-NOTICE-XT + @ EXECUTE ;

\ Asks the host to focus the lens of the resident's component, when the
\ Practice gives the resident that role; otherwise nothing.
: RES-FOCUS  ( activation -- )
    RES-ROLE-FOCUS OVER RES-ROLE? 0=
    OVER _RACT-FOCUS-XT + @ 0= OR IF DROP EXIT THEN
    DUP _RACT-FOCUS-XT + @ EXECUTE ;

\ Registers HANDLER as the component's handler of scheduled ACTION, or
\ withdraws it for a HANDLER of 0.  The host answers as the Practice's
\ policy allows, an SDSP-S- status; UNAVAILABLE when it takes none.
: RES-HANDLER!  ( action handler activation -- status )
    DUP _RACT-HANDLER-XT + @ 0= IF DROP 2DROP SDSP-S-UNAVAILABLE EXIT THEN
    DUP _RACT-HANDLER-XT + @ EXECUTE ;

\ The host's calls into a resident: open it with ACTIVATION over STATE,
\ tick it, close it, and get export EXPORT's service for CALLER.
: RES-OPEN  ( activation state resident -- status )
    _RES-OPEN-XT + @ EXECUTE ;
: RES-TICK  ( state resident -- changed? ) _RES-TICK-XT + @ EXECUTE ;
: RES-CLOSE  ( state resident -- ) _RES-CLOSE-XT + @ EXECUTE ;
: RES-EXPORT-GET  ( caller state export -- service | 0 )
    _RESX-GET-XT + @ EXECUTE ;

\ The host's calls into the resident's shell roles.  Its status field,
\ with a value of 0 0 and no flags when it shows none.
: RES-STATUS  ( state resident -- la lu va vu severity flags )
    _RES-STATUS-XT + @ ?DUP IF EXECUTE EXIT THEN
    DROP 0 0 0 0 0 0 ;

\ Whether the quick prompt may ask now.
: RES-READY  ( state resident -- ready? )
    _RES-READY-XT + @ ?DUP IF EXECUTE EXIT THEN
    DROP -1 ;

\ Hands the prompt's text to the resident.
: RES-PROMPT  ( a u state resident -- )
    _RES-PROMPT-XT + @ ?DUP IF EXECUTE EXIT THEN
    DROP 2DROP ;
