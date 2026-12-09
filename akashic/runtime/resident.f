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
\    TICK-XT      ( state -- )
\    CLOSE-XT     ( state -- ), only after an OPEN that answered 0
\    FLAGS        RES-F-PRACTICE: it needs a Practice, so it does not
\                 open in recovery and its lens does not launch there
\    EXPORTS-A/N  its exports, RES-EXPORT-SIZE bytes each: a service id
\                 and a getter ( caller state -- service | 0 ), with
\                 RES-X-F-SHARED when any caller may borrow it; without
\                 it only an instance of the component's own trusted
\                 descriptor may, as with the host's own services
\
\  The activation record is the host's, valid from OPEN until CLOSE
\  returns:
\    HEAD      the Practice head, 0 in recovery
\    CONTEXT   the root Context
\    PLACES    the place set the component works in
\    STORE     the place set that keeps the component's records
\    INSTANCE  an instance of the component, through whose endpoint the
\              resident looks services up as any child does; the host
\              does not register it, so requests never route to it
\    ROLES     the shell roles the Practice's manifest gives it
\    HOST      the context the host's words take
\    NOTICE-XT the host's notice word ( a u ms severity host -- )
\
\  The shell roles (RES-ROLE-*) are the manifest's: a resident may show a
\  notice, publish a status field, take the host's quick prompt and ask
\  the host to focus its lens, each only when the manifest gives it that
\  role.  RES-NOTICE does nothing for a resident without the role.
\ =====================================================================

PROVIDED akashic-runtime-resident

0x31305345524B41 CONSTANT RES-MAGIC      \ "AKRES01"

\ The resident needs a Practice.
1 CONSTANT RES-F-PRACTICE
RES-F-PRACTICE CONSTANT _RES-F-KNOWN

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
24 CONSTANT _RES-TICK-XT  ( holds: xt( state -- ) )
32 CONSTANT _RES-CLOSE-XT  ( holds: xt( state -- ) )
40 CONSTANT _RES-FLAGS
48 CONSTANT _RES-EXPORTS-A
56 CONSTANT _RES-EXPORTS-N
64 CONSTANT RES-SIZE

: RES.MAGIC       ( resident -- a ) _RES-MAGIC + ;
: RES.STATE-SIZE  ( resident -- a ) _RES-STATE-SIZE + ;
: RES.OPEN-XT     ( resident -- a ) _RES-OPEN-XT + ;
: RES.TICK-XT     ( resident -- a ) _RES-TICK-XT + ;
: RES.CLOSE-XT    ( resident -- a ) _RES-CLOSE-XT + ;
: RES.FLAGS       ( resident -- a ) _RES-FLAGS + ;
: RES.EXPORTS-A   ( resident -- a ) _RES-EXPORTS-A + ;
: RES.EXPORTS-N   ( resident -- a ) _RES-EXPORTS-N + ;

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
56 CONSTANT _RACT-NOTICE-XT  ( holds: xt( a u ms severity host -- ) )
64 CONSTANT RACT-SIZE

: RACT.HEAD       ( activation -- a ) _RACT-HEAD + ;
: RACT.CONTEXT    ( activation -- a ) _RACT-CONTEXT + ;
: RACT.PLACES     ( activation -- a ) _RACT-PLACES + ;
: RACT.STORE      ( activation -- a ) _RACT-STORE + ;
: RACT.INSTANCE   ( activation -- a ) _RACT-INSTANCE + ;
: RACT.ROLES      ( activation -- a ) _RACT-ROLES + ;
: RACT.HOST       ( activation -- a ) _RACT-HOST + ;
: RACT.NOTICE-XT  ( activation -- a ) _RACT-NOTICE-XT + ;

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

\ Show a notice of A U for MS milliseconds at SEVERITY, when the
\ Practice gives the resident that role; otherwise nothing.
: RES-NOTICE  ( a u ms severity activation -- )
    DUP RACT.ROLES @ RES-ROLE-NOTICE AND 0=
    OVER _RACT-NOTICE-XT + @ 0= OR IF
        DROP 2DROP 2DROP EXIT
    THEN
    DUP RACT.HOST @ SWAP _RACT-NOTICE-XT + @ EXECUTE ;

\ The host's calls into a resident: open it with ACTIVATION over STATE,
\ tick it, close it, and get export EXPORT's service for CALLER.
: RES-OPEN  ( activation state resident -- status )
    _RES-OPEN-XT + @ EXECUTE ;
: RES-TICK  ( state resident -- ) _RES-TICK-XT + @ EXECUTE ;
: RES-CLOSE  ( state resident -- ) _RES-CLOSE-XT + @ EXECUTE ;
: RES-EXPORT-GET  ( caller state export -- service | 0 )
    _RESX-GET-XT + @ EXECUTE ;
