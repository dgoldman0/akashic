\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  library.f - Library applet lifecycle and composition entry
\ =====================================================================
\  Public applet descriptor callbacks compose the controller and view.
\  Entry: LIBRARY-APPLET-ENTRY / LIBRARY-APPLET-RUN.
\ =====================================================================

PROVIDED akashic-tui-library

REQUIRE view.f
REQUIRE capabilities.f
REQUIRE projection-adapter.f
REQUIRE resident.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/qualified-locator.f
REQUIRE ../../widgets/dialog.f

\ =====================================================================
\  Scheduling an Agent run
\ =====================================================================
\  Ctrl+G sends the selected document's exact version, the one its
\  preview read, to Daybook, which begins a scheduled Agent run that
\  reads it: the intent agent-run.schedule through Desk, carrying that
\  version's locator.

CREATE _LSR-REF RREF-SIZE ALLOT
CREATE _LSR-LOCATOR QLOC-SIZE ALLOT
VARIABLE _LSR-REQ

\ The exact locator of the version the preview read.
: _LAPP-PREVIEW-LOCATOR  ( -- status )
    _LSR-REF RREF-INIT
    _LAPP-ENTRY LIBE.ID _LSR-REF RREF.ID RID-COPY
    LIBRARY-PROJECTION-OWNER$ _LSR-REF
    _LAPP-ENTRY LIBE.DOMAIN-REVISION @ _LAPP-ENTRY LIBE.CONTENT-DIGEST
    QLOC-DK-PROJECTION-CONTENT LIBRARY-PROJECTION-CONTRACT$
    _LSR-LOCATOR QLOC-EXACT! ;

: _LAPP-SCHEDULE-COMPLETE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF
        S" Daybook could not begin the Agent run" 2600 ASHELL-TOAST-ERROR
    THEN
    CBR-FREE ;

: _LAPP-DO-SCHEDULE-RUN  ( elem -- )
    DROP
    _LAPP-VIEW @ _LAPP-V-COLLECTIONS =
    _LAPP-VIEW @ _LAPP-V-HISTORY = OR IF
        S" Select a document for the Agent run to read" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _LAPP-PREVIEW-READY @ 0= IF _LAPP-SHOW-STATUS-TOAST EXIT THEN
    _LAPP-PREVIEW-LOCATOR IF
        S" This document cannot be named exactly" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    CBR-NEW IF DROP S" No memory to ask Daybook" 2200 ASHELL-TOAST-ERROR EXIT THEN
    _LSR-REQ !
    CPRINC-COMPONENT _LSR-REQ @ CBR.PRINCIPAL !
    _LSR-LOCATOR _LSR-REQ @ CBR.ARGS QLOC-VALUE! IF
        _LSR-REQ @ CBR-FREE S" No memory to ask Daybook" 2200 ASHELL-TOAST-ERROR EXIT
    THEN
    ['] _LAPP-SCHEDULE-COMPLETE _LSR-REQ @ CBR.COMPLETE-XT !
    S" agent-run.schedule" _LSR-REQ @ _LAPP-CURRENT-INSTANCE @ CINST-POST-INTENT
    CBUS-S-OK <> IF
        _LSR-REQ @ CBR-FREE S" Daybook cannot schedule runs here" 2200 ASHELL-TOAST-WARNING
    THEN ;

\ =====================================================================
\  Applet lifecycle and descriptor
\ =====================================================================

\ Takes the owner runtime the lens works through: the one Library's
\ resident lends its own lens, or one of the lens's own.  False when
\ memory refused it.
: _LAPP-OWNER-TAKE  ( -- ok? )
    LIBRARY-RUNTIME-SERVICE$ _LAPP-CURRENT-INSTANCE @ CINST-SERVICE ?DUP IF
        _LAPP-OWNER-RT ! -1 _LAPP-OWNER-LENT ! -1 EXIT
    THEN
    0 _LAPP-OWNER-LENT !
    LIBRARY-RUNTIME-SIZE XMEM-ALLOT? IF DROP 0 _LAPP-OWNER-RT ! 0 EXIT THEN
    DUP LIBRARY-RUNTIME-SIZE 0 FILL _LAPP-OWNER-RT ! -1 ;

\ Gives back the lens's own runtime, closed; a lent one stays the
\ resident's.
: _LAPP-OWNER-GIVE  ( -- )
    _LAPP-OWNER-LENT @ 0= IF
        _LAPP-OWNER@ ?DUP IF
            DUP LIBRARY-RUNTIME-CLOSE
            DUP LIBRARY-RUNTIME-SIZE 0 FILL LIBRARY-RUNTIME-SIZE XMEM-FREE-BLOCK
        THEN
    THEN
    0 _LAPP-OWNER-RT ! 0 _LAPP-OWNER-LENT ! ;

: _LAPP-BIND-ACTIONS  ( -- )
    S" reload" ['] _LAPP-DO-RELOAD UTUI-DO!
    S" search" ['] _LAPP-DO-SEARCH UTUI-DO!
    S" clear-search" ['] _LAPP-DO-CLEAR-SEARCH UTUI-DO!
    S" show-active" ['] _LAPP-DO-SHOW-ACTIVE UTUI-DO!
    S" show-archived" ['] _LAPP-DO-SHOW-ARCHIVED UTUI-DO!
    S" show-all" ['] _LAPP-DO-SHOW-ALL UTUI-DO!
    S" collections" ['] _LAPP-DO-COLLECTIONS UTUI-DO!
    S" history" ['] _LAPP-DO-HISTORY UTUI-DO!
    S" back" ['] _LAPP-DO-BACK UTUI-DO!
    S" new-managed" ['] _LAPP-DO-NEW-MANAGED UTUI-DO!
    S" rename-title" ['] _LAPP-DO-RENAME UTUI-DO!
    S" archive" ['] _LAPP-DO-ARCHIVE UTUI-DO!
    S" unarchive" ['] _LAPP-DO-UNARCHIVE UTUI-DO!
    S" schedule-agent-run" ['] _LAPP-DO-SCHEDULE-RUN UTUI-DO!
    S" next-page" ['] _LAPP-DO-NEXT-PAGE UTUI-DO!
    S" previous-page" ['] _LAPP-DO-PREVIOUS-PAGE UTUI-DO!
    S" retry-create" ['] _LAPP-DO-RETRY-CREATE UTUI-DO!
    S" quit" ['] _LAPP-DO-QUIT UTUI-DO!
    S" about" ['] _LAPP-DO-ABOUT UTUI-DO! ;

: LIBRARY-APPLET-INIT-CB  ( instance -- )
    _LAPP-ACTIVATE
    0 _LAPP-OWNS-LIVE ! 0 _LAPP-OWNER-INITIALIZED ! 0 _LAPP-READY !
    0 _LAPP-RUNTIME ! 0 _LAPP-OWNER-RT ! 0 _LAPP-OWNER-LENT !
    LIBRARY-SERVICE-S-ABSENT _LAPP-LAST-STATUS !
    _LAPP-V-ACTIVE _LAPP-VIEW ! _LAPP-V-ACTIVE _LAPP-RETURN-VIEW !
    0 _LAPP-E-HDR-HINT !
    0 _LAPP-LIST ! 0 _LAPP-LIST-RGN ! 0 _LAPP-PV-LIST ! 0 _LAPP-PV-RGN !
    0 _LAPP-PROMPT ! 0 _LAPP-PROMPT-RGN !
    _LAPP-PRM-NONE _LAPP-PROMPT-MODE !
    0 _LAPP-PENDING-CREATE ! 0 _LAPP-DISCARD-ARMED !
    0 _LAPP-FILTER-ACTIVE ! 0 _LAPP-TERM-U !
    _LAPP-ENTRY LIB-ENTRY-INIT
    _LAPP-NEXT-ENTRY LIB-ENTRY-INIT
    _LAPP-RESULT-ENTRY LIB-ENTRY-INIT
    _LAPP-CREATE-ENTRY LIB-ENTRY-INIT
    _LAPP-CREATE-CONTENT LIB-CONTENT-INIT
    _LAPP-COLLECTION LIBPA-COLLECTION-INIT
    _LAPP-RUNTIME-SIZE XMEM-ALLOT? IF
        DROP LIBRARY-SERVICE-S-CAPACITY _LAPP-LAST-STATUS !
    ELSE
        DUP _LAPP-RUNTIME !
        _LAPP-RUNTIME-SIZE 0 FILL
        _LAPP-CAPABILITY-WORK LIBRARY-CAPABILITY-WORK-INIT IF
            0
        ELSE
            _LAPP-OWNER-TAKE DUP 0= IF
                _LAPP-CAPABILITY-WORK LIBRARY-CAPABILITY-WORK-FINI DROP
            THEN
        THEN
        0= IF
            LIBRARY-SERVICE-S-CAPACITY _LAPP-LAST-STATUS !
            _LAPP-RUNTIME@ DUP _LAPP-RUNTIME-SIZE 0 FILL
            _LAPP-RUNTIME-SIZE XMEM-FREE-BLOCK
            0 _LAPP-RUNTIME !
        THEN
    THEN
    S" library-body" UTUI-BY-ID _LAPP-E-BODY !
    S" lib-hdr-hint" UTUI-BY-ID _LAPP-E-HDR-HINT !
    S" sbar" UTUI-BY-ID _LAPP-E-SBAR !
    S" sbar-view" UTUI-BY-ID _LAPP-E-SBAR-VIEW !
    S" sbar-page" UTUI-BY-ID _LAPP-E-SBAR-PAGE !
    S" sbar-state" UTUI-BY-ID _LAPP-E-SBAR-STATE !
    _LAPP-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _LAPP-PROMPT-RGN !
        0 0 PRM-NEW DUP _LAPP-PROMPT ! DUP PRM-GROWS!
        ['] _LAPP-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _LAPP-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _LAPP-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW _LAPP-PANEL-INIT
        _LAPP-PANEL _LAPP-E-BODY @ UTUI-WIDGET-SET
    THEN
    _LAPP-BIND-ACTIONS
    _LAPP-CLEAR-PAGES _LAPP-CLEAR-PREVIEW
    _LAPP-RUNTIME@ 0= IF
        \ The UI remains available to report allocation failure, but no owner
        \ operation runs without its activation-local working set.
    ELSE _LAPP-LIVE-INSTANCE @ IF
        LIBRARY-SERVICE-S-BUSY _LAPP-LAST-STATUS !
    ELSE
        _LAPP-CURRENT-INSTANCE @ _LAPP-LIVE-INSTANCE !
        -1 _LAPP-OWNS-LIVE !
        _LAPP-OWNER-OPEN DROP
        _LAPP-READY? IF _LAPP-RESET-PAGE DROP THEN
    THEN THEN
    _LAPP-FOCUS-BODY _LAPP-INVALIDATE ;

: LIBRARY-APPLET-EVENT-CB  ( event instance -- consumed? )
    _LAPP-ACTIVATE
    _LAPP-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    \ Pointer input is the prompt's or UIDL's; the panel gets it through UIDL.
    DUP @ KEY-T-MOUSE = IF DROP 0 EXIT THEN
    _UTUI-MENU-OPEN @ IF DROP 0 EXIT THEN
    _LAPP-PANEL WDG-HANDLE ;

\ A tick takes the Library's upkeep as the owner runtime paces it
\ (LIBRARY-RUNTIME-UPKEEP): a step at each tick while upkeep is under
\ way, as a compaction once the segment holds as many dead bytes as live
\ ones, and otherwise a look every few seconds.  A step that fails shows
\ its status; a Library busy with an operation leaves the step for a
\ later look.  A store the resident lends takes its upkeep from the
\ resident's ticks.  The change feeds' requests the lens holds are
\ looked at first (LIBRARY-FEEDS-TICK).
: LIBRARY-APPLET-TICK-CB  ( instance -- )
    _LAPP-ACTIVATE
    _LAPP-CAPABILITY-WORK ?DUP IF _LAPP-OWNER@ SWAP LIBRARY-FEEDS-TICK THEN
    _LAPP-READY? 0= IF EXIT THEN
    _LAPP-OWNS-LIVE @ 0= IF EXIT THEN
    _LAPP-OWNER-LENT @ IF EXIT THEN
    _LAPP-OWNER@ LIBRARY-RUNTIME-UPKEEP
    DUP LIBRARY-SERVICE-S-BUSY = IF DROP EXIT THEN
    ?DUP IF _LAPP-SET-STATUS DROP _LAPP-INVALIDATE THEN ;

: LIBRARY-APPLET-PAINT-CB  ( instance -- )
    _LAPP-ACTIVATE
    _LAPP-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _LAPP-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN _LAPP-PROMPT @ PRM-SET-BOUNDS
    THEN
    _LAPP-PROMPT @ WDG-DRAW ;

: _LAPP-DISCARD-CONFIRMED  ( confirmed? context -- )
    DROP IF _LAPP-CLEAR-PENDING -1 _LAPP-DISCARD-ARMED ! ASHELL-QUIT THEN ;

\ Closing would lose a pending create's retry key, so the close asks
\ first; discarding the create asks to close again, and that close goes
\ ahead.
: LIBRARY-APPLET-REQUEST-CLOSE-CB  ( reason instance -- decision )
    SWAP DROP _LAPP-ACTIVATE
    _LAPP-DISCARD-ARMED @ IF
        0 _LAPP-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    _LAPP-PROMPT @ ?DUP IF
        PRM-ACTIVE? IF
            S" Finish or cancel the current Library prompt" 2200
                ASHELL-TOAST-WARNING
            APP-CLOSE-D-CANCEL EXIT
        THEN
    THEN
    _LAPP-PENDING-CREATE @ IF
        S" Close Library and discard the pending create?" S" Discard"
            ['] _LAPP-DISCARD-CONFIRMED 0 DLG-CONFIRM
        IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN EXIT
    THEN
    APP-CLOSE-D-ALLOW ;

: LIBRARY-APPLET-SHUTDOWN-CB  ( instance -- )
    _LAPP-ACTIVATE
    \ The change feeds' requests the lens holds complete as cancelled.
    _LAPP-CAPABILITY-WORK ?DUP IF LIBRARY-FEEDS-CLOSE THEN
    _LAPP-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _LAPP-PROMPT @ ?DUP IF PRM-FREE THEN
    _LAPP-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _LAPP-LIST @ ?DUP IF LST-FREE THEN
    _LAPP-LIST-RGN @ ?DUP IF RGN-FREE THEN
    _LAPP-PV-LIST @ ?DUP IF LST-FREE THEN
    _LAPP-PV-RGN @ ?DUP IF RGN-FREE THEN
    _LAPP-PANEL-RGN @ ?DUP IF RGN-FREE THEN
    _LAPP-OWNER-CLOSE
    _LAPP-OWNER-GIVE
    _LAPP-PREVIEW-FREE
    _LAPP-RUNTIME@ ?DUP IF
        _LAPP-CAPABILITY-WORK LIBRARY-CAPABILITY-WORK-VALID? IF
            _LAPP-CAPABILITY-WORK LIBRARY-CAPABILITY-WORK-FINI DROP
        THEN
        DUP _LAPP-RUNTIME-SIZE 0 FILL
        _LAPP-RUNTIME-SIZE XMEM-FREE-BLOCK
        0 _LAPP-RUNTIME !
    THEN
    _LAPP-CLEAR-PENDING
    _LAPP-OWNS-LIVE @ IF
        _LAPP-LIVE-INSTANCE @ _LAPP-CURRENT-INSTANCE @ = IF
            0 _LAPP-LIVE-INSTANCE !
        THEN
    THEN
    _LAPP-CURRENT-STATE @ _LAPP-STATE-SIZE 0 FILL ;

CREATE _LIBRARY-APPLET-COMP-DESC-RAW COMP-DESC 7 + ALLOT

: LIBRARY-APPLET-COMP-DESC  ( -- desc )
    _LIBRARY-APPLET-COMP-DESC-RAW 7 + -8 AND ;

: _LIBRARY-APPLET-COMP-SETUP  ( -- )
    LIBRARY-APPLET-CAPABILITIES-SETUP
    LIBRARY-APPLET-COMP-DESC COMP-DESC-INIT
    \ Library keeps its repository in its home.
    PLACES-NEED-HOME LIBRARY-APPLET-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.library.applet"
    LIBRARY-APPLET-COMP-DESC COMP.ID-U !
    LIBRARY-APPLET-COMP-DESC COMP.ID-A !
    S" 0.1.0"
    LIBRARY-APPLET-COMP-DESC COMP.VERSION-U !
    LIBRARY-APPLET-COMP-DESC COMP.VERSION-A !
    _LAPP-STATE-SIZE LIBRARY-APPLET-COMP-DESC COMP.STATE-SIZE !
    LIBRARY-APPLET-CAPABILITIES
        LIBRARY-APPLET-COMP-DESC COMP.CAPS-A !
    LIBRARY-APPLET-CAPABILITY-COUNT
        LIBRARY-APPLET-COMP-DESC COMP.CAPS-N !
    \ resource.open on a collection of Library's (capabilities.f).
    LIBRARY-APPLET-INTENTS LIBRARY-APPLET-COMP-DESC COMP.INTENTS-A !
    LIBRARY-APPLET-INTENT-COUNT LIBRARY-APPLET-COMP-DESC COMP.INTENTS-N !
    \ The Practice's manifest decides whether the resident runs.
    LIBRARY-RESIDENT LIBRARY-APPLET-COMP-DESC COMP.RESIDENT ! ;

: LIBRARY-APPLET-ENTRY  ( desc -- )
    _LIBRARY-APPLET-COMP-SETUP
    DUP APP-DESC-INIT
    LIBRARY-APPLET-COMP-DESC OVER APP.COMP-DESC !
    ['] LIBRARY-APPLET-INIT-CB OVER APP.INIT-XT !
    ['] LIBRARY-APPLET-EVENT-CB OVER APP.EVENT-XT !
    ['] LIBRARY-APPLET-PAINT-CB OVER APP.PAINT-XT !
    ['] LIBRARY-APPLET-TICK-CB OVER APP.TICK-XT !
    \ The Library ticks while it has nothing to draw, so a compaction
    \ under way keeps taking steps.  A tick with nothing due draws
    \ nothing.
    APP-F-TICK-WHEN-CLEAN OVER APP.FLAGS !
    ['] LIBRARY-APPLET-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _LAPP-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] LIBRARY-APPLET-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/library/library.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Library" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE LIBRARY-APPLET-DESC APP-DESC ALLOT

: LIBRARY-APPLET-RUN  ( -- )
    LIBRARY-APPLET-DESC LIBRARY-APPLET-ENTRY
    LIBRARY-APPLET-DESC ASHELL-RUN ;
