\ =====================================================================
\  daybook/resident.f - Daybook's resident: its document and reminders
\ =====================================================================
\  While Desk runs, Daybook's resident keeps the Daybook document under
\  its owner and runs Daybook's reminders and scheduled runs, whether or
\  not Daybook's lens is open.  Desk opens it when the Practice's manifest
\  names Daybook (runtime/resident.f), after its own services and before
\  any lens.  It needs a Practice: the document is named from the
\  Practice's identity, so in recovery it does not open, and neither does
\  Daybook's lens.
\
\  OPEN names the document by SHA3-256 of the Practice's identity and
\  org.akashic.resource.daybook, activates its owner over the Context and
\  the resource and component registries Desk lends, with its file in
\  Daybook's home, and holds that file in Desk's table of held files, so
\  an applet that opens it by path reaches the document through its
\  owner.  It opens the reminders in the same home and, when the
\  Practice names Daybook as a source of scheduled work, takes the
\  broker's client and gives it Daybook's label for a schedule.  A store
\  it cannot use still opens a service that says why.
\
\  TICK runs the reminders and shows a fired reminder's notice, which
\  stays until the next one, and answers that the host repaints.  CLOSE
\  gives the client back, closes the reminders, deactivates the owner and
\  releases the file.
\
\  It exports org.akashic.resource.daybook, the document, to every
\  caller, and org.akashic.daybook.automations, the reminders and
\  scheduled runs, to Daybook's own lens.
\ =====================================================================

PROVIDED akashic-daybook-resident

REQUIRE ../../../runtime/resident.f
REQUIRE ../../../runtime/practice-head.f
REQUIRE ../../../interop/service-endpoint.f
REQUIRE ../../../interop/scheduled-dispatch.f
REQUIRE ../../../utils/fs/held-files.f
REQUIRE ../../../math/sha3.f
REQUIRE shared-document.f
REQUIRE automation-service.f

\ The resident's state.
 0 CONSTANT _DBR-ACTIVATION
 8 CONSTANT _DBR-OWNER          \ the document's owner instance, or 0
16 CONSTANT _DBR-STATUS         \ how activating it went (SDOC-S-*)
24 CONSTANT _DBR-HELD           \ Desk's held-file table, or 0
32 CONSTANT _DBR-RREG
40 CONSTANT _DBR-CREG
48 CONSTANT _DBR-CLIENT         \ the broker's client, or 0
56 CONSTANT _DBR-RID
_DBR-RID RID-SIZE + CONSTANT _DBR-REMINDERS
_DBR-REMINDERS DBSVC-SIZE + CONSTANT _DBR-SIZE

: _DBR.ACTIVATION  ( state -- a ) _DBR-ACTIVATION + ;
: _DBR.OWNER       ( state -- a ) _DBR-OWNER + ;
: _DBR.STATUS      ( state -- a ) _DBR-STATUS + ;
: _DBR.HELD        ( state -- a ) _DBR-HELD + ;
: _DBR.RREG        ( state -- a ) _DBR-RREG + ;
: _DBR.CREG        ( state -- a ) _DBR-CREG + ;
: _DBR.CLIENT      ( state -- a ) _DBR-CLIENT + ;
: _DBR.RID         ( state -- rid ) _DBR-RID + ;
: _DBR.REMINDERS   ( state -- service ) _DBR-REMINDERS + ;

\ The services that lend Daybook's document, and its reminders and
\ scheduled runs.
: _DBR-DOCUMENT$  ( -- a u ) S" org.akashic.resource.daybook" ;
: _DBR-AUTOMATIONS$  ( -- a u ) S" org.akashic.daybook.automations" ;

\ A fired reminder's notice stays this long, until the next one.
8000 CONSTANT _DBR-NOTICE-MS

\ A service Desk lends the resident's instance, or 0.
: _DBR-SERVICE  ( id-a id-u state -- service | 0 )
    _DBR.ACTIVATION @ RACT.INSTANCE @ CINST-SERVICE ;

\ Daybook's home, which keeps its document and its reminders.
: _DBR-HOME  ( state -- place | 0 )
    _DBR.ACTIVATION @ RACT.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ;

: _DBR-RID!  ( state -- )
    >R SHA3-256-BEGIN
    R@ _DBR.ACTIVATION @ RACT.HEAD @ PHEAD.ID RID-SIZE SHA3-256-ADD
    _DBR-DOCUMENT$ SHA3-256-ADD
    R> _DBR.RID SHA3-256-END ;

\ Activates the document's owner and holds its file.
: _DBR-DOCUMENT-OPEN  ( state -- )
    >R
    S" org.akashic.fs.held" R@ _DBR-SERVICE R@ _DBR.HELD !
    S" org.akashic.runtime.resource-registry" R@ _DBR-SERVICE R@ _DBR.RREG !
    S" org.akashic.runtime.registry" R@ _DBR-SERVICE R@ _DBR.CREG !
    R@ _DBR.RREG @ 0= R@ _DBR.CREG @ 0= OR R@ _DBR.HELD @ 0= OR IF
        R> DROP EXIT
    THEN
    \ A hold an earlier Desk left behind goes first: the table is Desk's.
    _DBR-DOCUMENT$ R@ _DBR.HELD @ HELD-RELEASE
    R@ _DBR-RID!
    R@ _DBR-HOME R@ _DBR.RID R@ _DBR.ACTIVATION @ RACT.CONTEXT @
        R@ _DBR.RREG @ R@ _DBR.CREG @ SDOC-ACTIVATE
    DUP R@ _DBR.STATUS ! IF DROP R> DROP EXIT THEN
    R@ _DBR.OWNER !
    \ Without the record an applet could write the file directly, so the
    \ document is not lent until the file is held.
    SDOC-PATH$ R@ _DBR-HOME _DBR-DOCUMENT$ R@ _DBR.HELD @ HELD-HOLD
    ?DUP IF R@ _DBR.STATUS ! THEN
    R> DROP ;

\ Gives the broker's client Daybook's label for a schedule.
: _DBR-LABEL  ( rid state -- a u ) _DBR.REMINDERS DBSVC-LABEL ;

: _DBR-OPEN  ( activation state -- status )
    TUCK _DBR.ACTIVATION !
    SDOC-S-INVALID OVER _DBR.STATUS !
    DUP _DBR-DOCUMENT-OPEN
    DUP _DBR-HOME OVER _DBR.REMINDERS DBSVC-OPEN DROP
    S" org.akashic.interop.scheduled-dispatch" 2 PICK _DBR-SERVICE
    ?DUP IF
        2DUP SWAP _DBR.CLIENT !
        OVER _DBR.REMINDERS DBSVC-CLIENT!
        ['] _DBR-LABEL OVER DUP _DBR.CLIENT @ SDSP-LABEL!
    THEN
    DROP 0 ;

\ True when a reminder fired, so an open lens shows it.
: _DBR-TICK  ( state -- changed? )
    DUP _DBR.REMINDERS DUP DBSVC-VALID? 0= IF 2DROP 0 EXIT THEN
    DBSVC-TICK 0= IF DROP 0 EXIT THEN
    >R
    R@ _DBR.REMINDERS DBSVC-NOTICE _DBR-NOTICE-MS
    R@ _DBR.REMINDERS DBSVC-NOTICE-SEVERITY
    R> _DBR.ACTIVATION @ RES-NOTICE -1 ;

\ Finishes deactivating the owner while Desk still holds the Context and
\ the registries it borrows; a failed final release keeps the owner and
\ is retried.
: _DBR-DOCUMENT-CLOSE  ( state -- )
    >R
    R@ _DBR.HELD @ ?DUP IF _DBR-DOCUMENT$ ROT HELD-RELEASE THEN
    R@ _DBR.OWNER @ ?DUP IF
        BEGIN
            DUP SDOC-DEACTIVATE
            DUP SDOC-S-RESOURCE =
        WHILE
            DROP YIELD?
        REPEAT
        NIP SDOC-S-OK <> ABORT" daybook: shared document teardown failed"
    THEN
    0 R@ _DBR.OWNER !
    \ A failed publication leaves no owner, but its rollback can still hold
    \ a pool that borrows this Context and both registries.
    R@ _DBR.RREG @ 0<> R@ _DBR.CREG @ 0<> AND IF
        BEGIN
            R@ _DBR.ACTIVATION @ RACT.CONTEXT @
                R@ _DBR.RREG @ R@ _DBR.CREG @ SDOC-ACTIVATION-CLEANUP
            DUP SDOC-S-RESOURCE =
        WHILE
            DROP YIELD?
        REPEAT
        SDOC-S-OK <> ABORT" daybook: shared document cleanup failed"
    THEN
    R> DROP ;

: _DBR-CLOSE  ( state -- )
    DUP _DBR.CLIENT @ ?DUP IF 0 0 ROT SDSP-LABEL! THEN
    0 OVER _DBR.REMINDERS DBSVC-CLIENT!
    0 OVER _DBR.CLIENT !
    DUP _DBR.REMINDERS DBSVC-CLOSE
    _DBR-DOCUMENT-CLOSE ;

\ The document, while its owner is live and its file held.
: _DBR-DOCUMENT@  ( caller state -- offer | 0 )
    NIP DUP _DBR.STATUS @ 0= SWAP _DBR.OWNER @ 0<> AND IF
        SDOC-SERVICE
    ELSE
        0
    THEN ;

\ The reminders and scheduled runs.
: _DBR-AUTOMATIONS@  ( caller state -- service | 0 )
    NIP _DBR.REMINDERS DUP DBSVC-VALID? 0= IF DROP 0 THEN ;

CREATE _DBR-EXPORTS 2 RES-EXPORT-SIZE * ALLOT
_DBR-DOCUMENT$ ' _DBR-DOCUMENT@ RES-X-F-SHARED 0 _DBR-EXPORTS RES-EXPORT!
_DBR-AUTOMATIONS$ ' _DBR-AUTOMATIONS@ 0 1 _DBR-EXPORTS RES-EXPORT!

CREATE DAYBOOK-RESIDENT RES-SIZE ALLOT
_DBR-SIZE ' _DBR-OPEN ' _DBR-TICK ' _DBR-CLOSE DAYBOOK-RESIDENT RES-INIT
RES-F-PRACTICE DAYBOOK-RESIDENT RES.FLAGS !
_DBR-EXPORTS DAYBOOK-RESIDENT RES.EXPORTS-A !
2 DAYBOOK-RESIDENT RES.EXPORTS-N !
