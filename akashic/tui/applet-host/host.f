\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  host.f - Caller-owned multi-applet host mechanics
\ =====================================================================
\
\  Owns live child slots, descriptor instances, UIDL contexts, transactional
\  launch/rollback, fail-closed close negotiation, ordered retirement,
\  focus/minimize/restore, and child event/tick/paint dispatch.
\
\  An overlay slot is a child the caller places above the others, such as a
\  modal picker.  It paints after every other slot, even in full-frame
\  presentation, as foreground (DRW-OVERLAY) paint, so a document beneath it
\  falls back wherever it covers it; it repaints completely whenever a slot
\  below it painted; it wins the pointer hit test where it overlaps them;
\  and it never takes focus, so its owner sends it keys with
\  AHOST-DISPATCH-KEY-ID.  Its ID comes from a separate negative range, from
\  -2 down, so opening one never shifts the numbers of ordinary children.
\
\  A child launched minimized starts as a minimized slot, as the user
\  would leave one: it runs and is ticked, but has no tile and takes no
\  focus, and the user restores it from the taskbar.  It is not the slot
\  the host restores next, which stays the one the user last minimized.
\
\  It owns no product catalog, chrome, tiling policy, service namespace, or
\  concrete applet.  The caller injects its registry, endpoint, relayout,
\  owner-resource release, and closed-slot projection through AHOST state.
\ =====================================================================

PROVIDED akashic-tui-applet-host

REQUIRE ../app-desc.f
REQUIRE ../app-shell.f
REQUIRE ../uidl-tui.f
REQUIRE ../region.f
REQUIRE ../shell-model.f
REQUIRE ../../runtime/registry.f

CREATE _AHOST-OWNED-START
VARIABLE _AHOST-OWNED-LIMIT
0 _AHOST-OWNED-LIMIT !
: AHOST-STORAGE-DISJOINT? ( a u -- flag )
    DUP 0< IF 2DROP FALSE EXIT THEN
    DUP 0= IF 2DROP TRUE EXIT THEN
    OVER 0= IF 2DROP FALSE EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP FALSE EXIT THEN
    _AHOST-OWNED-START _AHOST-OWNED-LIMIT @ _AHOST-OWNED-START -
        MSPAN-OVERLAP? 0= ;

\ =====================================================================
\  Child slot
\ =====================================================================

 0 CONSTANT _AHS-O-DESC
 8 CONSTANT _AHS-O-INST
16 CONSTANT _AHS-O-RGN
24 CONSTANT _AHS-O-STATE
32 CONSTANT _AHS-O-UCTX
40 CONSTANT _AHS-O-HAS-UIDL
48 CONSTANT _AHS-O-NEXT
56 CONSTANT _AHS-O-ID
64 CONSTANT _AHS-O-UIDL-BUF
72 CONSTANT _AHS-O-DIRTY
80 CONSTANT _AHS-O-SEEN-REV
88 CONSTANT _AHS-O-CLOSE-PHASE
96 CONSTANT _AHS-O-INIT-STARTED
104 CONSTANT _AHS-O-OVERLAY
112 CONSTANT _AHS-O-DEFERRED    \ reason of a close deferred to a question, or 0
120 CONSTANT AHS-SIZE

0 CONSTANT AHS-S-EMPTY
1 CONSTANT AHS-S-RUNNING
2 CONSTANT AHS-S-MINIMIZED
3 CONSTANT AHS-S-FOCUSED

0 CONSTANT AHS-CLOSE-S-LIVE
1 CONSTANT AHS-CLOSE-S-QUIESCING
2 CONSTANT AHS-CLOSE-S-QUIESCED
3 CONSTANT AHS-CLOSE-S-SHUTDOWN-CLAIMED
4 CONSTANT AHS-CLOSE-S-DETACHED

: AHS.DESC      ( slot -- a ) _AHS-O-DESC + ;
: AHS.INST      ( slot -- a ) _AHS-O-INST + ;
: AHS.RGN       ( slot -- a ) _AHS-O-RGN + ;
: AHS.STATE     ( slot -- a ) _AHS-O-STATE + ;
: AHS.UCTX      ( slot -- a ) _AHS-O-UCTX + ;
: AHS.HAS-UIDL  ( slot -- a ) _AHS-O-HAS-UIDL + ;
: AHS.NEXT      ( slot -- a ) _AHS-O-NEXT + ;
: AHS.ID        ( slot -- a ) _AHS-O-ID + ;
: AHS.UIDL-BUF  ( slot -- a ) _AHS-O-UIDL-BUF + ;
: AHS.DIRTY     ( slot -- a ) _AHS-O-DIRTY + ;
: AHS.SEEN-REV  ( slot -- a ) _AHS-O-SEEN-REV + ;
: AHS.CLOSE-PHASE ( slot -- a ) _AHS-O-CLOSE-PHASE + ;
: AHS.INIT-STARTED ( slot -- a ) _AHS-O-INIT-STARTED + ;
: AHS.OVERLAY   ( slot -- a ) _AHS-O-OVERLAY + ;
: AHS.DEFERRED  ( slot -- a ) _AHS-O-DEFERRED + ;

: AHS-OVERLAY?  ( slot -- flag )  AHS.OVERLAY @ 0<> ;

: AHS-CLOSE-PHASE-VALID?  ( phase -- flag )
    5 U< ;

: AHS-CALLABLE?  ( slot -- flag )
    AHS.CLOSE-PHASE @ AHS-CLOSE-S-LIVE = ;

: AHS-VISIBLE?  ( slot -- flag )
    AHS.STATE @ DUP AHS-S-RUNNING = SWAP AHS-S-FOCUSED = OR ;

: AHS-ALIVE?  ( slot -- flag )
    AHS.STATE @ AHS-S-EMPTY <> ;

: AHS-ACTIVATE  ( slot -- )
    DUP AHS.DESC @ APP.ACTIVATE-XT @ ?DUP IF
        SWAP AHS.INST @ SWAP EXECUTE
    ELSE
        DROP
    THEN ;

: AHS-CTX-SAVE  ( slot -- )
    AHS.UCTX @ ASHELL-CTX-SAVE ;

: AHS-CTX-RESTORE  ( slot -- )
    AHS.UCTX @ ASHELL-CTX-SWITCH ;

: AHS-CTX-SWITCH  ( slot -- )
    DUP AHS-CTX-RESTORE
    AHS-ACTIVATE ;

\ =====================================================================
\  Caller-owned host state and injection
\ =====================================================================

 0 CONSTANT _AH-O-HEAD
 8 CONSTANT _AH-O-FOCUS
16 CONSTANT _AH-O-NEXT-ID
24 CONSTANT _AH-O-LAST-MIN
32 CONSTANT _AH-O-REGISTRY
40 CONSTANT _AH-O-ENDPOINT
48 CONSTANT _AH-O-CONTEXT
56 CONSTANT _AH-O-RELAYOUT-XT       \ ( context -- )
64 CONSTANT _AH-O-RELEASE-XT       \ ( instance context -- ior )
72 CONSTANT _AH-O-CLOSED-XT        \ ( slot-id context -- )
80 CONSTANT _AH-O-UIDL-READY-XT    \ ( host slot context -- ior )
88 CONSTANT _AH-O-UIDL-READY-CONTEXT
96 CONSTANT _AH-O-CAPTURE          \ slot that received the held press, or 0
104 CONSTANT _AH-O-CAPTURE-ROW     \ where that press landed
112 CONSTANT _AH-O-CAPTURE-COL
120 CONSTANT _AH-O-NEXT-OVERLAY-ID  \ the next overlay's ID, from -2 down
128 CONSTANT _AH-O-SHELL-MODEL    \ completed caller-owned immutable shell bank
136 CONSTANT _AH-O-SHUTDOWN       \ the host's shutdown waits on children's questions
144 CONSTANT AHOST-SIZE

: AHOST.HEAD        ( host -- a ) _AH-O-HEAD + ;
: AHOST.FOCUS       ( host -- a ) _AH-O-FOCUS + ;
: AHOST.NEXT-ID     ( host -- a ) _AH-O-NEXT-ID + ;
: AHOST.LAST-MIN    ( host -- a ) _AH-O-LAST-MIN + ;
: AHOST.REGISTRY    ( host -- a ) _AH-O-REGISTRY + ;
: AHOST.ENDPOINT    ( host -- a ) _AH-O-ENDPOINT + ;
: AHOST.CONTEXT     ( host -- a ) _AH-O-CONTEXT + ;
: AHOST.RELAYOUT-XT ( host -- a ) _AH-O-RELAYOUT-XT + ;
: AHOST.RELEASE-XT  ( host -- a ) _AH-O-RELEASE-XT + ;
: AHOST.CLOSED-XT   ( host -- a ) _AH-O-CLOSED-XT + ;
: AHOST.UIDL-READY-XT ( host -- a ) _AH-O-UIDL-READY-XT + ;
: AHOST.UIDL-READY-CONTEXT ( host -- a ) _AH-O-UIDL-READY-CONTEXT + ;
: AHOST.CAPTURE     ( host -- a ) _AH-O-CAPTURE + ;
: AHOST.CAPTURE-ROW ( host -- a ) _AH-O-CAPTURE-ROW + ;
: AHOST.CAPTURE-COL ( host -- a ) _AH-O-CAPTURE-COL + ;
: AHOST.NEXT-OVERLAY-ID ( host -- a ) _AH-O-NEXT-OVERLAY-ID + ;
: AHOST.SHELL-MODEL  ( host -- a ) _AH-O-SHELL-MODEL + ;
: AHOST.SHUTDOWN     ( host -- a ) _AH-O-SHUTDOWN + ;

\ AHOST-SHUTDOWN-PENDING? ( host -- flag )
\   Whether a close of every child for the host's own shutdown waits on
\   questions its children asked before they close.
: AHOST-SHUTDOWN-PENDING?  ( host -- flag )  AHOST.SHUTDOWN @ 0<> ;

: AHOST-SHELL-MODEL! ( model|0 host -- ) AHOST.SHELL-MODEL ! ;
: AHOST-SHELL-MODEL@ ( host -- model|0 ) AHOST.SHELL-MODEL @ ;

\ Host-owned observation is independent of whichever child UCTX painted
\ last. The callback borrows (model host context) only for this synchronous
\ call and must copy anything retained. The surrounding shell publishes
\ SCR-DRAW-COMPLETE after its top-level paint returns; an observer stages
\ here and binds the final screen generation there. Passing model 0 detaches.
VARIABLE _AH-SHELL-OBSERVER
VARIABLE _AH-SHELL-OBSERVER-CTX
VARIABLE _AH-SHELL-OBSERVER-IOR
0 _AH-SHELL-OBSERVER ! 0 _AH-SHELL-OBSERVER-CTX !
0 _AH-SHELL-OBSERVER-IOR !
: AHOST-SHELL-OBSERVE! ( xt context -- )
    _AH-SHELL-OBSERVER-CTX ! _AH-SHELL-OBSERVER ! ;
: AHOST-SHELL-OBSERVER@ ( -- xt context )
    _AH-SHELL-OBSERVER @ _AH-SHELL-OBSERVER-CTX @ ;
VARIABLE _AHSC-HOST
: _AHSC-CALL ( -- )
    _AHSC-HOST @ AHOST-SHELL-MODEL@ _AHSC-HOST @
    _AH-SHELL-OBSERVER-CTX @ _AH-SHELL-OBSERVER @ EXECUTE ;
\ An observer that throws is detached and its error kept for
\ AHOST-SHELL-OBSERVER-IOR@, as for the app shell's draw observer.
: AHOST-SHELL-DRAW-COMPLETE ( host -- ior )
    _AHSC-HOST !
    _AH-SHELL-OBSERVER @ 0= IF 0 EXIT THEN
    ['] _AHSC-CALL CATCH DUP IF
        0 0 AHOST-SHELL-OBSERVE!
        DUP _AH-SHELL-OBSERVER-IOR !
    THEN ;
: AHOST-SHELL-OBSERVER-IOR@ ( -- ior ) _AH-SHELL-OBSERVER-IOR @ ;

\ Match the actual paint presentation, not merely live slot state. Overlays
\ remain visible above the one full-frame focused ordinary child.
: AHOST-PRESENTED? ( slot fullframe host -- flag )
    >R SWAP DUP AHS-CALLABLE? OVER AHS-VISIBLE? AND
    OVER AHS.RGN @ 0<> AND 0= IF 2DROP R> DROP FALSE EXIT THEN
    DUP AHS-OVERLAY? IF 2DROP R> DROP TRUE EXIT THEN
    SWAP IF R> AHOST.FOCUS @ = ELSE DROP R> DROP TRUE THEN ;


: AHOST-INIT  ( host -- )
    DUP AHOST-SIZE 0 FILL
    1 OVER AHOST.NEXT-ID !
    -2 SWAP AHOST.NEXT-OVERLAY-ID ! ;

: AHOST-REGISTRY!  ( registry host -- ) AHOST.REGISTRY ! ;
: AHOST-ENDPOINT!  ( endpoint host -- ) AHOST.ENDPOINT ! ;
: AHOST-CONTEXT!   ( context host -- ) AHOST.CONTEXT ! ;
: AHOST-RELAYOUT!  ( xt host -- ) AHOST.RELAYOUT-XT ! ;
: AHOST-RELEASE!   ( xt host -- ) AHOST.RELEASE-XT ! ;
: AHOST-CLOSED!    ( xt host -- ) AHOST.CLOSED-XT ! ;

: AHOST-UIDL-READY!  ( xt context host -- )
    DUP >R AHOST.UIDL-READY-CONTEXT !
    R> AHOST.UIDL-READY-XT ! ;

VARIABLE _AHUR-HOST
VARIABLE _AHUR-SLOT
VARIABLE _AHUR-RESULT

: _AHUR-BODY  ( -- )
    _AHUR-HOST @ AHOST.UIDL-READY-XT @ ?DUP 0= IF EXIT THEN
    >R
    _AHUR-HOST @ _AHUR-SLOT @
    _AHUR-HOST @ AHOST.UIDL-READY-CONTEXT @
    R> EXECUTE _AHUR-RESULT ! ;

: _AHOST-UIDL-READY  ( host slot -- ior )
    _AHUR-SLOT ! _AHUR-HOST ! 0 _AHUR-RESULT !
    ['] _AHUR-BODY CATCH ?DUP IF _AHUR-RESULT ! THEN
    0 _AHUR-HOST ! 0 _AHUR-SLOT !
    _AHUR-RESULT @ 0 _AHUR-RESULT ! ;

: _AHOST-RELAYOUT  ( host -- )
    DUP AHOST.RELAYOUT-XT @ ?DUP IF
        SWAP AHOST.CONTEXT @ SWAP EXECUTE
    ELSE
        DROP
    THEN ;

: _AHOST-RELEASE  ( instance host -- ior )
    DUP AHOST.RELEASE-XT @ ?DUP IF
        >R AHOST.CONTEXT @ R> EXECUTE
    ELSE
        2DROP 0
    THEN ;

: _AHOST-CLOSED  ( slot-id host -- )
    DUP AHOST.CLOSED-XT @ ?DUP IF
        >R AHOST.CONTEXT @ R> EXECUTE
    ELSE
        2DROP
    THEN ;

\ =====================================================================
\  List and focus helpers
\ =====================================================================

: AHOST-SLOT-COUNT  ( host -- n )
    0 SWAP AHOST.HEAD @
    BEGIN ?DUP WHILE SWAP 1+ SWAP AHS.NEXT @ REPEAT ;

: AHOST-VCOUNT  ( host -- n )
    0 SWAP AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-CALLABLE? OVER AHS-VISIBLE? AND IF SWAP 1+ SWAP THEN
        AHS.NEXT @
    REPEAT ;

VARIABLE _AHF-ID
VARIABLE _AHF-HOST

: AHOST-FIND-ID  ( id host -- slot | 0 )
    _AHF-HOST ! _AHF-ID !
    _AHF-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS.ID @ _AHF-ID @ = IF EXIT THEN
        AHS.NEXT @
    REPEAT
    0 ;

\ AHOST-FIND-INSTANCE ( instance host -- slot | 0 )
\   The live slot holding the instance.
VARIABLE _AHFI-INST
: AHOST-FIND-INSTANCE  ( instance host -- slot | 0 )
    SWAP _AHFI-INST ! AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-ALIVE? OVER AHS.INST @ _AHFI-INST @ = AND IF EXIT THEN
        AHS.NEXT @
    REPEAT
    0 ;

\ AHOST-CALL-SCOPED ( xt instance host -- )
\   Run xt as the host runs the instance's own callbacks: activated, in its
\   slot's UIDL context, where its elements are, with a repaint its UIDL
\   asks for marking the slot dirty.  A child context live before is live
\   again after, even when xt throws; with none live before, the slot's
\   context stays current, as after a paint.  xt runs as it is for an
\   instance no live slot with UIDL holds, such as the host's own.  A
\   request bus takes this as its scope (CBUS-SCOPE!), so a capability
\   handler may use its own UIDL elements whichever context was live.
: _AHCS-RUN  ( xt slot -- ) AHS-CTX-SWITCH EXECUTE ;
: AHOST-CALL-SCOPED  ( xt instance host -- )
    AHOST-FIND-INSTANCE DUP 0= IF DROP EXECUTE EXIT THEN
    DUP AHS.HAS-UIDL @ 0= IF DROP EXECUTE EXIT THEN
    ASHELL-ACTIVE-CTX >R _UTUI-NEEDS-PAINT @ >R
    0 _UTUI-NEEDS-PAINT !
    DUP >R ['] _AHCS-RUN CATCH DUP IF NIP NIP THEN R>
    _UTUI-NEEDS-PAINT @ IF -1 SWAP AHS.DIRTY ! ASHELL-DIRTY! ELSE DROP THEN
    R> _UTUI-NEEDS-PAINT @ OR _UTUI-NEEDS-PAINT !
    R> ?DUP IF ASHELL-CTX-SWITCH THEN
    THROW ;

VARIABLE _AHU-SLOT
VARIABLE _AHU-HOST
VARIABLE _AHU-PREV

: _AHOST-UNLINK  ( slot host -- )
    _AHU-HOST ! _AHU-SLOT !
    \ A slot leaving the host can no longer own a held pointer gesture.
    _AHU-HOST @ AHOST.CAPTURE @ _AHU-SLOT @ = IF
        0 _AHU-HOST @ AHOST.CAPTURE !
    THEN
    _AHU-HOST @ AHOST.HEAD @ _AHU-SLOT @ = IF
        _AHU-SLOT @ AHS.NEXT @ _AHU-HOST @ AHOST.HEAD ! EXIT
    THEN
    _AHU-HOST @ AHOST.HEAD @ _AHU-PREV !
    BEGIN _AHU-PREV @ WHILE
        _AHU-PREV @ AHS.NEXT @ _AHU-SLOT @ = IF
            _AHU-SLOT @ AHS.NEXT @ _AHU-PREV @ AHS.NEXT ! EXIT
        THEN
        _AHU-PREV @ AHS.NEXT @ _AHU-PREV !
    REPEAT ;

VARIABLE _AHA-SLOT
VARIABLE _AHA-HOST

: _AHOST-APPEND  ( slot host -- )
    _AHA-HOST ! _AHA-SLOT !
    0 _AHA-SLOT @ AHS.NEXT !
    _AHA-HOST @ AHOST.HEAD @ 0= IF
        _AHA-SLOT @ _AHA-HOST @ AHOST.HEAD ! EXIT
    THEN
    _AHA-HOST @ AHOST.HEAD @
    BEGIN DUP AHS.NEXT @ WHILE AHS.NEXT @ REPEAT
    _AHA-SLOT @ SWAP AHS.NEXT ! ;

: _AHOST-AUTOFOCUS  ( host -- )
    DUP AHOST.FOCUS @ IF DROP EXIT THEN
    DUP AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-CALLABLE? OVER AHS-VISIBLE? AND
        OVER AHS-OVERLAY? 0= AND IF
            DUP 2 PICK AHOST.FOCUS !
            AHS-S-FOCUSED SWAP AHS.STATE !
            DROP EXIT
        THEN
        AHS.NEXT @
    REPEAT
    DROP ;

: AHOST-FOCUSED-INSTANCE  ( host -- instance | 0 )
    AHOST.FOCUS @ ?DUP IF
        DUP AHS-CALLABLE? IF AHS.INST @ ELSE DROP 0 THEN
    ELSE
        0
    THEN ;

\ =====================================================================
\  Fail-closed close negotiation and ordered retirement
\ =====================================================================

VARIABLE _AHQ-SLOT
VARIABLE _AHQ-REASON
VARIABLE _AHQ-DECISION

: _AHQ-CALL  ( -- decision )
    _AHQ-SLOT @ AHS.DESC @ APP.REQUEST-CLOSE-XT @ ?DUP 0= IF
        APP-CLOSE-D-ALLOW EXIT
    THEN
    _AHQ-REASON @ _AHQ-SLOT @ AHS.INST @ ROT EXECUTE ;

: _AHQ-ENTER  ( -- ) _AHQ-SLOT @ AHS-CTX-SWITCH ;

: _AHQ-SAVE  ( -- )
    _AHQ-SLOT @ AHS.HAS-UIDL @ IF
        ASHELL-ACTIVE-CTX _AHQ-SLOT @ AHS.UCTX @ = IF
            _AHQ-SLOT @ AHS-CTX-SAVE
        THEN
    THEN ;

: _AHQ-EXIT  ( -- ) 0 ASHELL-CTX-SWITCH ;

\ A close a child defers is remembered with its reason while the question
\ it asked is open.  That question answers any later close too, so the
\ child is not asked again; a shutdown's reason outranks its own.
VARIABLE _AHQ-HELD
: _AHQ-HOLD?  ( -- held? )
    _AHQ-SLOT @ AHS.DEFERRED @ 0= IF 0 EXIT THEN
    _AHQ-SLOT @ AHS.HAS-UIDL @ 0= IF 0 EXIT THEN
    DLG-SHOWN 0= IF 0 EXIT THEN
    _AHQ-REASON @ APP-CLOSE-R-HOST-SHUTDOWN = IF
        APP-CLOSE-R-HOST-SHUTDOWN _AHQ-SLOT @ AHS.DEFERRED !
    THEN
    -1 ;

: _AHOST-REQUEST-CLOSE-SLOT  ( slot reason -- decision )
    _AHQ-REASON ! _AHQ-SLOT !
    APP-CLOSE-D-CANCEL _AHQ-DECISION !
    0 _AHQ-HELD !
    ['] _AHQ-ENTER CATCH 0= IF
        _AHQ-HOLD? IF
            -1 _AHQ-HELD ! APP-CLOSE-D-DEFER _AHQ-DECISION !
        ELSE
            ['] _AHQ-CALL CATCH ?DUP IF
                DROP
            ELSE
                DUP APP-CLOSE-DECISION-VALID? IF
                    _AHQ-DECISION !
                ELSE
                    DROP
                THEN
            THEN
        THEN
    THEN
    ['] _AHQ-SAVE CATCH IF APP-CLOSE-D-CANCEL _AHQ-DECISION ! THEN
    ['] _AHQ-EXIT CATCH IF
        \ Deactivation refused, so the live association remains authoritative
        \ and the close can be retried without orphaning its dynamic state.
        APP-CLOSE-D-CANCEL _AHQ-DECISION !
    THEN
    _AHQ-HELD @ 0= IF
        _AHQ-DECISION @ APP-CLOSE-D-DEFER = IF _AHQ-REASON @ ELSE 0 THEN
        _AHQ-SLOT @ AHS.DEFERRED !
    THEN
    \ A close callback may have opened a dialog to ask first, which shows at
    \ the slot's next paint.  Dirty every callback-touched slot before
    \ returning: even an ALLOW slot can survive when a later close-all
    \ participant cancels, or when forced retirement converts that decision
    \ to DEFER.  Immediate removal simply discards this harmless repaint
    \ request.
    -1 _AHQ-SLOT @ AHS.DIRTY !
    ASHELL-DIRTY!
    _AHQ-DECISION @ ;

VARIABLE _AHC-SLOT
VARIABLE _AHC-HOST
VARIABLE _AHC-IOR
VARIABLE _AHC-INST
VARIABLE _AHC-HOST-ONLY

-1410 CONSTANT AHOST-CLOSE-E-PHASE
-1411 CONSTANT AHOST-CLOSE-E-BARRIER

: _AHC-REMEMBER  ( ior -- )
    ?DUP IF _AHC-IOR @ 0= IF _AHC-IOR ! ELSE DROP THEN THEN ;

: _AHC-REMEMBER-BARRIER  ( ior -- )
    DUP 0> IF DROP AHOST-CLOSE-E-BARRIER THEN
    _AHC-REMEMBER ;

VARIABLE _AHQS-SLOT
VARIABLE _AHQS-IOR

: _AHQS-REMEMBER  ( ior -- )
    ?DUP IF _AHQS-IOR @ 0= IF _AHQS-IOR ! ELSE DROP THEN THEN ;

: _AHQS-SAVE  ( -- )
    _AHQS-SLOT @ AHS.HAS-UIDL @ IF
        ASHELL-ACTIVE-CTX _AHQS-SLOT @ AHS.UCTX @ = IF
            _AHQS-SLOT @ AHS-CTX-SAVE
        THEN
    THEN ;

: _AHQS-BODY  ( -- )
    _AHQS-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-PHASE-VALID? 0= IF AHOST-CLOSE-E-PHASE THROW THEN
    _AHQS-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-S-QUIESCED U< 0= IF EXIT THEN
    _AHQS-SLOT @ AHS.CLOSE-PHASE @ AHS-CLOSE-S-LIVE = IF
        AHS-CLOSE-S-QUIESCING _AHQS-SLOT @ AHS.CLOSE-PHASE !
    ELSE
        _AHQS-SLOT @ AHS.CLOSE-PHASE @
            AHS-CLOSE-S-QUIESCING <> IF AHOST-CLOSE-E-PHASE THROW THEN
    THEN
    _AHQS-SLOT @ AHS.HAS-UIDL @ IF
        _AHQS-SLOT @ AHS-CTX-RESTORE
        UTUI-QUIESCE ?DUP IF
            DROP AHOST-CLOSE-E-BARRIER THROW
        THEN
        _AHQS-SLOT @ AHS-CTX-SAVE
    THEN
    \ The descriptor barrier is independent of retained UIDL output.  Cross
    \ it only after every retained semantic source is detached, and never for
    \ a launch which did not reach the application-init boundary.
    _AHQS-SLOT @ AHS.INIT-STARTED @ IF
        _AHQS-SLOT @ AHS.DESC @ APP.QUIESCE-XT @ ?DUP IF
            _AHQS-SLOT @ AHS-ACTIVATE
            _AHQS-SLOT @ AHS.INST @ SWAP EXECUTE ?DUP IF THROW THEN
        THEN
    THEN ;

: _AHQS-PUBLISH  ( -- )
    _AHQS-IOR @ IF EXIT THEN
    _AHQS-SLOT @ AHS.CLOSE-PHASE @
    DUP AHS-CLOSE-PHASE-VALID? 0= IF
        DROP AHOST-CLOSE-E-PHASE _AHQS-IOR ! EXIT
    THEN
    DUP AHS-CLOSE-S-QUIESCING = IF
        DROP AHS-CLOSE-S-QUIESCED _AHQS-SLOT @ AHS.CLOSE-PHASE ! EXIT
    THEN
    AHS-CLOSE-S-QUIESCED U< IF
        AHOST-CLOSE-E-PHASE _AHQS-IOR !
    THEN ;

: _AHOST-QUIESCE-SLOT  ( slot -- ior )
    _AHQS-SLOT ! 0 _AHQS-IOR !
    ['] _AHQS-BODY CATCH _AHQS-REMEMBER
    ['] _AHQS-SAVE CATCH _AHQS-REMEMBER
    _AHQS-PUBLISH
    _AHQS-IOR @ 0 _AHQS-SLOT ! 0 _AHQS-IOR ! ;

VARIABLE _AHQA-HOST
VARIABLE _AHQA-ORIGINAL-CTX
VARIABLE _AHQA-IOR

: _AHQA-REMEMBER  ( ior -- )
    ?DUP IF _AHQA-IOR @ 0= IF _AHQA-IOR ! ELSE DROP THEN THEN ;

: _AHQA-BODY  ( -- )
    _AHQA-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP _AHOST-QUIESCE-SLOT ?DUP IF THROW THEN
        AHS.NEXT @
    REPEAT ;

: _AHQA-RESTORE  ( -- )
    _AHQA-ORIGINAL-CTX @ ASHELL-CTX-SWITCH ;

: AHOST-QUIESCE-ALL  ( host -- ior )
    _AHQA-HOST !
    ASHELL-ACTIVE-CTX _AHQA-ORIGINAL-CTX !
    0 _AHQA-IOR !
    ['] _AHQA-BODY CATCH _AHQA-REMEMBER
    ['] _AHQA-RESTORE CATCH _AHQA-REMEMBER
    _AHQA-IOR @
    0 _AHQA-HOST ! 0 _AHQA-ORIGINAL-CTX ! 0 _AHQA-IOR ! ;

: _AHC-SHUTDOWN  ( -- )
    _AHC-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-S-QUIESCED <> IF AHOST-CLOSE-E-PHASE THROW THEN
    _AHC-SLOT @ AHS.HAS-UIDL @ IF _AHC-SLOT @ AHS-CTX-RESTORE THEN
    AHS-CLOSE-S-SHUTDOWN-CLAIMED _AHC-SLOT @ AHS.CLOSE-PHASE !
    _AHC-HOST-ONLY @
    _AHC-SLOT @ AHS.INIT-STARTED @ 0= OR IF EXIT THEN
    _AHC-SLOT @ AHS-ACTIVATE
    _AHC-SLOT @ AHS.DESC @ APP.SHUTDOWN-XT @ ?DUP IF
        _AHC-SLOT @ AHS.INST @ SWAP EXECUTE
    THEN ;

: _AHC-RELEASE  ( -- )
    _AHC-INST @ ?DUP IF
        _AHC-HOST @ _AHOST-RELEASE ?DUP IF THROW THEN
    THEN ;

: _AHC-DETACH  ( -- )
    _AHC-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-S-SHUTDOWN-CLAIMED <> IF
        AHOST-CLOSE-E-PHASE THROW
    THEN
    _AHC-SLOT @ AHS.HAS-UIDL @ IF
        _AHC-SLOT @ AHS-CTX-RESTORE
        UTUI-DETACH
        _AHC-SLOT @ AHS-CTX-SAVE
    THEN
    AHS-CLOSE-S-DETACHED _AHC-SLOT @ AHS.CLOSE-PHASE !
    0 _AHC-SLOT @ AHS.HAS-UIDL ! ;

: _AHC-EXIT  ( -- ) 0 ASHELL-CTX-SWITCH ;

: _AHC-CLOSED  ( -- )
    _AHC-SLOT @ AHS.ID @ _AHC-HOST @ _AHOST-CLOSED ;

: _AHC-FREE-UIDL-BUF  ( -- )
    _AHC-SLOT @ AHS.UIDL-BUF DUP @ SWAP 0 SWAP !
    ASHELL-FREE-UIDL-BUF ;

: _AHC-FREE-UCTX  ( -- )
    _AHC-SLOT @ AHS.UCTX DUP @ SWAP 0 SWAP ! ?DUP IF UCTX-FREE THEN ;

: _AHC-FREE-REGION  ( -- )
    _AHC-SLOT @ AHS.RGN DUP @ SWAP 0 SWAP ! ?DUP IF RGN-FREE THEN ;

: _AHC-UNREGISTER  ( -- )
    _AHC-INST @ ?DUP IF
        _AHC-HOST @ AHOST.REGISTRY @ ?DUP IF CREG-INST- DROP ELSE DROP THEN
    THEN ;

: _AHC-FREE-INST  ( -- )
    0 _AHC-SLOT @ AHS.INST !
    _AHC-INST @ ?DUP IF CINST-FREE THEN ;

: _AHC-FREE-SLOT  ( -- ) _AHC-SLOT @ FREE ;

: _AHOST-CLOSE-SLOT-FORCE  ( slot host -- closed? ior )
    _AHC-HOST ! _AHC-SLOT !
    _AHC-SLOT @ AHS.INST @ _AHC-INST !
    0 _AHC-IOR !
    _AHC-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-PHASE-VALID? 0= IF
        AHOST-CLOSE-E-PHASE _AHC-REMEMBER
    THEN
    _AHC-SLOT @ AHS.CLOSE-PHASE @ AHS-CLOSE-S-QUIESCED U< IF
        _AHC-SLOT @ _AHOST-QUIESCE-SLOT _AHC-REMEMBER
    THEN
    _AHC-SLOT @ AHS.CLOSE-PHASE @ AHS-CLOSE-S-QUIESCED = IF
        ['] _AHC-SHUTDOWN CATCH _AHC-REMEMBER
    THEN
    _AHC-SLOT @ AHS.CLOSE-PHASE @
        AHS-CLOSE-S-SHUTDOWN-CLAIMED = IF
        ['] _AHC-DETACH CATCH _AHC-REMEMBER-BARRIER
    THEN
    ['] _AHC-EXIT CATCH DUP _AHC-REMEMBER IF
        0 _AHC-IOR @
        0 _AHC-SLOT ! 0 _AHC-HOST ! 0 _AHC-INST ! EXIT
    THEN
    _AHC-SLOT @ AHS.CLOSE-PHASE @ AHS-CLOSE-S-DETACHED <> IF
        _AHC-IOR @ 0= IF AHOST-CLOSE-E-PHASE _AHC-IOR ! THEN
        0 _AHC-IOR @
        0 _AHC-SLOT ! 0 _AHC-HOST ! 0 _AHC-INST ! EXIT
    THEN
    ['] _AHC-RELEASE CATCH _AHC-REMEMBER
    _AHC-SLOT @ _AHC-HOST @ AHOST.FOCUS @ = IF
        0 _AHC-HOST @ AHOST.FOCUS !
    THEN
    _AHC-SLOT @ _AHC-HOST @ AHOST.LAST-MIN @ = IF
        0 _AHC-HOST @ AHOST.LAST-MIN !
    THEN
    ['] _AHC-CLOSED CATCH _AHC-REMEMBER
    _AHC-SLOT @ _AHC-HOST @ _AHOST-UNLINK
    ['] _AHC-FREE-UIDL-BUF CATCH _AHC-REMEMBER
    ['] _AHC-FREE-UCTX CATCH _AHC-REMEMBER
    ['] _AHC-FREE-REGION CATCH _AHC-REMEMBER
    ['] _AHC-UNREGISTER CATCH _AHC-REMEMBER
    ['] _AHC-FREE-INST CATCH _AHC-REMEMBER
    ['] _AHC-FREE-SLOT CATCH _AHC-REMEMBER
    _AHC-HOST @ _AHOST-AUTOFOCUS
    -1 _AHC-IOR @
    0 _AHC-SLOT ! 0 _AHC-HOST ! 0 _AHC-INST ! ;

VARIABLE _AHI-HOST
VARIABLE _AHI-REASON
VARIABLE _AHI-IOR
VARIABLE _AHI-SLOT
VARIABLE _AHI-DECISION
VARIABLE _AHI-CLOSED

: _AHI-REMEMBER  ( ior -- )
    ?DUP IF _AHI-IOR @ 0= IF _AHI-IOR ! ELSE DROP THEN THEN ;

: _AHI-RELAYOUT  ( -- )
    _AHI-HOST @ _AHOST-RELAYOUT ;

: AHOST-REQUEST-CLOSE-ID  ( id reason host -- decision )
    _AHI-HOST ! _AHI-REASON !
    _AHI-HOST @ AHOST-FIND-ID DUP 0= IF DROP APP-CLOSE-D-ALLOW EXIT THEN
    DUP _AHI-SLOT !
    AHS-CALLABLE? IF
        _AHI-SLOT @ _AHI-REASON @ _AHOST-REQUEST-CLOSE-SLOT
    ELSE
        APP-CLOSE-D-ALLOW
    THEN
    _AHI-DECISION !
    _AHI-DECISION @ APP-CLOSE-D-ALLOW = IF
        0 _AHI-IOR !
        0 _AHC-HOST-ONLY !
        _AHI-SLOT @ _AHI-HOST @ _AHOST-CLOSE-SLOT-FORCE
        _AHI-IOR ! _AHI-CLOSED !
        _AHI-CLOSED @ IF
            ['] _AHI-RELAYOUT CATCH _AHI-REMEMBER
            _AHI-IOR @ ?DUP IF THROW THEN
        ELSE
            APP-CLOSE-D-DEFER _AHI-DECISION !
        THEN
    THEN
    _AHI-DECISION @ ;

\ The host's shutdown no longer waits on its children: a question one asked
\ about it now answers only that child's own close.
: _AHOST-ABANDON-SHUTDOWN  ( host -- )
    0 OVER AHOST.SHUTDOWN !
    AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS.DEFERRED @ APP-CLOSE-R-HOST-SHUTDOWN = IF
            APP-CLOSE-R-QUIT OVER AHS.DEFERRED !
        THEN
        AHS.NEXT @
    REPEAT ;

\ Whether a child still asks a question about the host's shutdown.
: _AHOST-SHUTDOWN-HELD?  ( host -- flag )
    AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS.DEFERRED @ APP-CLOSE-R-HOST-SHUTDOWN = IF DROP -1 EXIT THEN
        AHS.NEXT @
    REPEAT 0 ;

VARIABLE _AHALL-DECISION
VARIABLE _AHALL-HOST
VARIABLE _AHALL-REASON

: _AHALL-MERGE  ( decision -- )
    DUP APP-CLOSE-D-CANCEL = IF
        DROP APP-CLOSE-D-CANCEL _AHALL-DECISION ! EXIT
    THEN
    APP-CLOSE-D-DEFER = IF
        _AHALL-DECISION @ APP-CLOSE-D-CANCEL <> IF
            APP-CLOSE-D-DEFER _AHALL-DECISION !
        THEN
    THEN ;

: AHOST-REQUEST-CLOSE-ALL  ( reason host -- decision )
    _AHALL-HOST ! _AHALL-REASON !
    APP-CLOSE-D-ALLOW _AHALL-DECISION !
    _AHALL-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-CALLABLE? IF
            DUP _AHALL-REASON @ _AHOST-REQUEST-CLOSE-SLOT
        ELSE
            APP-CLOSE-D-ALLOW
        THEN
        _AHALL-MERGE
        AHS.NEXT @
    REPEAT
    ['] _AHQ-EXIT CATCH IF
        \ Preserve the still-live context for a later close retry.
        APP-CLOSE-D-CANCEL _AHALL-DECISION !
    THEN
    \ A shutdown its children's questions defer waits for their answers;
    \ any other outcome ends it.
    _AHALL-REASON @ APP-CLOSE-R-HOST-SHUTDOWN = IF
        _AHALL-DECISION @ APP-CLOSE-D-DEFER = IF
            -1 _AHALL-HOST @ AHOST.SHUTDOWN !
        ELSE
            _AHALL-HOST @ _AHOST-ABANDON-SHUTDOWN
        THEN
    THEN
    _AHALL-DECISION @ ;

VARIABLE _AHD-HOST
VARIABLE _AHD-IOR

: _AHD-REMEMBER  ( ior -- )
    ?DUP IF _AHD-IOR @ 0= IF _AHD-IOR ! ELSE DROP THEN THEN ;

: AHOST-DRAIN  ( host -- ior )
    _AHD-HOST ! 0 _AHD-IOR ! 0 _AHC-HOST-ONLY !
    BEGIN _AHD-HOST @ AHOST.HEAD @ ?DUP WHILE
        _AHD-HOST @ _AHOST-CLOSE-SLOT-FORCE
        _AHD-REMEMBER
        0= IF _AHD-IOR @ EXIT THEN
    REPEAT
    _AHD-IOR @ ;

\ =====================================================================
\  Transactional child launch
\ =====================================================================

-1400 CONSTANT AHOST-LAUNCH-E-DESC
-1401 CONSTANT AHOST-LAUNCH-E-INSTANCE
-1402 CONSTANT AHOST-LAUNCH-E-REGISTRY
-1403 CONSTANT AHOST-LAUNCH-E-SLOT
-1404 CONSTANT AHOST-LAUNCH-E-CONTEXT
-1405 CONSTANT AHOST-LAUNCH-E-UIDL
-1406 CONSTANT AHOST-LAUNCH-E-RELAYOUT
-1407 CONSTANT AHOST-LAUNCH-E-UIDL-READY

VARIABLE _AHL-DESC
VARIABLE _AHL-HOST
VARIABLE _AHL-INST
VARIABLE _AHL-SLOT
VARIABLE _AHL-REGISTERED
VARIABLE _AHL-INIT-STARTED
VARIABLE _AHL-ID
VARIABLE _AHL-IOR
VARIABLE _AHL-OVERLAY
VARIABLE _AHL-MINIMIZED

\ How a launch places its child.
0 CONSTANT _AHL-M-TILED
1 CONSTANT _AHL-M-OVERLAY
2 CONSTANT _AHL-M-MINIMIZED

: _AHL-BODY  ( -- )
    _AHL-DESC @ APP-DESC-VALID? 0= IF AHOST-LAUNCH-E-DESC THROW THEN
    _AHL-HOST @ AHOST.RELAYOUT-XT @ 0= IF
        AHOST-LAUNCH-E-RELAYOUT THROW
    THEN
    _AHL-DESC @ APP.COMP-DESC @ CINST-NEW
    DUP IF NIP THROW THEN DROP
    DUP 0= IF AHOST-LAUNCH-E-INSTANCE THROW THEN _AHL-INST !
    _AHL-HOST @ AHOST.ENDPOINT @ _AHL-INST @ CINST.ENDPOINT !
    _AHL-HOST @ AHOST.REGISTRY @ ?DUP 0= IF
        AHOST-LAUNCH-E-REGISTRY THROW
    THEN
    _AHL-INST @ SWAP CREG-INST+ ?DUP IF THROW THEN
    -1 _AHL-REGISTERED !
    AHS-SIZE ALLOCATE DUP IF NIP THROW THEN DROP
    DUP 0= IF AHOST-LAUNCH-E-SLOT THROW THEN
    DUP _AHL-SLOT ! AHS-SIZE 0 FILL
    _AHL-DESC @ _AHL-SLOT @ AHS.DESC !
    _AHL-INST @ _AHL-SLOT @ AHS.INST !
    AHS-S-RUNNING _AHL-SLOT @ AHS.STATE !
    _AHL-OVERLAY @ _AHL-SLOT @ AHS.OVERLAY !
    _AHL-OVERLAY @ IF
        _AHL-HOST @ AHOST.NEXT-OVERLAY-ID @ DUP _AHL-ID ! _AHL-SLOT @ AHS.ID !
        -1 _AHL-HOST @ AHOST.NEXT-OVERLAY-ID +!
    ELSE
        _AHL-HOST @ AHOST.NEXT-ID @ DUP _AHL-ID ! _AHL-SLOT @ AHS.ID !
        1 _AHL-HOST @ AHOST.NEXT-ID +!
    THEN
    _AHL-DESC @ APP.UIDL-A @ _AHL-DESC @ APP.UIDL-FILE-A @ OR IF
        UCTX-ALLOC DUP 0= IF DROP AHOST-LAUNCH-E-CONTEXT THROW THEN
        DUP _AHL-SLOT @ AHS.UCTX !
        UCTX-CLEAR
        -1 _AHL-SLOT @ AHS.HAS-UIDL !
    THEN
    _AHL-SLOT @ _AHL-HOST @ _AHOST-APPEND
    _AHL-HOST @ AHOST.FOCUS @ 0= _AHL-OVERLAY @ 0= AND
    _AHL-MINIMIZED @ 0= AND IF
        AHS-S-FOCUSED _AHL-SLOT @ AHS.STATE !
        _AHL-SLOT @ _AHL-HOST @ AHOST.FOCUS !
    THEN
    _AHL-HOST @ _AHOST-RELAYOUT
    _AHL-SLOT @ AHS.RGN @ 0= IF AHOST-LAUNCH-E-RELAYOUT THROW THEN
    _AHL-SLOT @ AHS.HAS-UIDL @ IF
        _AHL-SLOT @ AHS-CTX-SWITCH
        _AHL-DESC @ APP.UIDL-A @ IF
            _AHL-DESC @ APP.UIDL-A @ _AHL-DESC @ APP.UIDL-U @
            _AHL-SLOT @ AHS.RGN @ UTUI-LOAD
            0= IF AHOST-LAUNCH-E-UIDL THROW THEN
        ELSE
            _AHL-DESC @ APP.UIDL-FILE-A @ IF
                _AHL-DESC @ APP.UIDL-FILE-A @
                _AHL-DESC @ APP.UIDL-FILE-U @
                _AHL-INST @ CINST-ORIGIN _AHL-SLOT @ AHS.RGN @
                ASHELL-LOAD-UIDL DUP 0= IF
                    DROP AHOST-LAUNCH-E-UIDL THROW
                THEN
                _AHL-SLOT @ AHS.UIDL-BUF !
            THEN
        THEN
        _AHL-HOST @ _AHL-SLOT @ _AHOST-UIDL-READY ?DUP IF
            DUP 0> IF DROP AHOST-LAUNCH-E-UIDL-READY THEN
            THROW
        THEN
    THEN
    -1 _AHL-INIT-STARTED !
    -1 _AHL-SLOT @ AHS.INIT-STARTED !
    _AHL-DESC @ APP.INIT-XT @ ?DUP IF _AHL-INST @ SWAP EXECUTE THEN
    _AHL-SLOT @ AHS.HAS-UIDL @ IF _AHL-SLOT @ AHS-CTX-SAVE THEN
    \ It laid out as a running slot, to have a region to load its UIDL
    \ into; minimized, it now gives up its tile.
    _AHL-MINIMIZED @ IF
        AHS-S-MINIMIZED _AHL-SLOT @ AHS.STATE !
        _AHL-HOST @ _AHOST-RELAYOUT
    THEN ;

VARIABLE _AHR-IOR
VARIABLE _AHR-CLOSED

: _AHR-REMEMBER  ( ior -- )
    ?DUP IF _AHR-IOR @ 0= IF _AHR-IOR ! ELSE DROP THEN THEN ;

: _AHR-EXIT  ( -- ) 0 ASHELL-CTX-SWITCH ;

: _AHR-UNREGISTER  ( -- )
    _AHL-INST @ ?DUP IF
        _AHL-HOST @ AHOST.REGISTRY @ ?DUP IF CREG-INST- DROP ELSE DROP THEN
    THEN ;

: _AHR-FREE-INST  ( -- ) _AHL-INST @ ?DUP IF CINST-FREE THEN ;

: _AHR-RELAYOUT  ( -- )
    _AHL-HOST @ _AHOST-RELAYOUT ;

: _AHL-ROLLBACK  ( -- )
    0 _AHR-IOR ! 0 _AHR-CLOSED !
    _AHL-SLOT @ IF
        _AHL-INIT-STARTED @ 0= _AHC-HOST-ONLY !
        _AHL-SLOT @ _AHL-HOST @ _AHOST-CLOSE-SLOT-FORCE
        _AHR-REMEMBER _AHR-CLOSED !
        0 _AHC-HOST-ONLY !
    ELSE
        _AHL-REGISTERED @ IF ['] _AHR-UNREGISTER CATCH _AHR-REMEMBER THEN
        ['] _AHR-FREE-INST CATCH _AHR-REMEMBER
    THEN
    ['] _AHR-EXIT CATCH _AHR-REMEMBER
    _AHR-CLOSED @ IF
        ['] _AHR-RELAYOUT CATCH _AHR-REMEMBER
    THEN
    0 _AHL-INST ! 0 _AHL-SLOT ! 0 _AHL-REGISTERED !
    0 _AHL-INIT-STARTED !
    _AHR-IOR @ ?DUP IF THROW THEN ;

: _AHOST-TRY-LAUNCH  ( desc host mode -- id ior )
    DUP _AHL-M-OVERLAY = _AHL-OVERLAY !
    _AHL-M-MINIMIZED = _AHL-MINIMIZED !
    _AHL-HOST ! _AHL-DESC !
    0 _AHL-INST ! 0 _AHL-SLOT ! 0 _AHL-REGISTERED !
    0 _AHL-INIT-STARTED ! -1 _AHL-ID ! 0 _AHL-IOR !
    ['] _AHL-BODY CATCH ?DUP IF
        _AHL-IOR !
        ['] _AHL-ROLLBACK CATCH ?DUP IF
            _AHL-IOR @ 0= IF _AHL-IOR ! ELSE DROP THEN
        THEN
        -1 _AHL-IOR @ EXIT
    THEN
    _AHL-ID @ 0 ;

: AHOST-TRY-LAUNCH  ( desc host -- id ior )  _AHL-M-TILED _AHOST-TRY-LAUNCH ;

\ AHOST-TRY-LAUNCH-OVERLAY ( desc host -- id ior )
\   Launch a child as an overlay slot (see the module header).
: AHOST-TRY-LAUNCH-OVERLAY  ( desc host -- id ior )
    _AHL-M-OVERLAY _AHOST-TRY-LAUNCH ;

\ AHOST-TRY-LAUNCH-MINIMIZED ( desc host -- id ior )
\   Launch a child minimized (see the module header).
: AHOST-TRY-LAUNCH-MINIMIZED  ( desc host -- id ior )
    _AHL-M-MINIMIZED _AHOST-TRY-LAUNCH ;

\ =====================================================================
\  Focus, minimize, restore
\ =====================================================================

VARIABLE _AHFO-HOST
VARIABLE _AHFO-RELAYOUT

: AHOST-FOCUS-ID  ( id host -- )
    _AHFO-HOST ! 0 _AHFO-RELAYOUT !
    _AHFO-HOST @ AHOST-FIND-ID DUP 0= IF DROP EXIT THEN
    DUP AHS-CALLABLE? 0= IF DROP EXIT THEN
    DUP AHS-OVERLAY? IF DROP EXIT THEN
    DUP AHS.STATE @ AHS-S-MINIMIZED = IF
        -1 _AHFO-RELAYOUT !
        DUP _AHFO-HOST @ AHOST.LAST-MIN @ = IF
            0 _AHFO-HOST @ AHOST.LAST-MIN !
        THEN
        AHS-S-RUNNING OVER AHS.STATE !
    THEN
    _AHFO-HOST @ AHOST.FOCUS @ ?DUP IF
        DUP AHS-CALLABLE? IF
            DUP AHS.STATE @ AHS-S-FOCUSED = IF
                AHS-S-RUNNING SWAP AHS.STATE !
            ELSE
                DROP
            THEN
        ELSE
            DROP
        THEN
    THEN
    AHS-S-FOCUSED OVER AHS.STATE !
    _AHFO-HOST @ AHOST.FOCUS !
    _AHFO-RELAYOUT @ IF _AHFO-HOST @ _AHOST-RELAYOUT ELSE ASHELL-DIRTY! THEN ;

VARIABLE _AHM-HOST

: AHOST-MINIMIZE-ID  ( id host -- )
    _AHM-HOST !
    _AHM-HOST @ AHOST-FIND-ID DUP 0= IF DROP EXIT THEN
    DUP AHS-CALLABLE? 0= IF DROP EXIT THEN
    DUP AHS-OVERLAY? IF DROP EXIT THEN
    DUP AHS.STATE @ AHS-S-MINIMIZED = IF DROP EXIT THEN
    AHS-S-MINIMIZED OVER AHS.STATE !
    DUP _AHM-HOST @ AHOST.LAST-MIN !
    DUP _AHM-HOST @ AHOST.FOCUS @ = IF
        0 _AHM-HOST @ AHOST.FOCUS !
        _AHM-HOST @ _AHOST-AUTOFOCUS
    THEN
    DROP _AHM-HOST @ _AHOST-RELAYOUT ;

: AHOST-RESTORE  ( host -- )
    DUP AHOST.LAST-MIN @ DUP 0= IF 2DROP EXIT THEN
    DUP AHS-CALLABLE? 0= IF 2DROP EXIT THEN
    DUP AHS.STATE @ AHS-S-MINIMIZED <> IF 2DROP EXIT THEN
    AHS-S-RUNNING OVER AHS.STATE !
    0 2 PICK AHOST.LAST-MIN !
    OVER AHOST.FOCUS @ 0= IF
        AHS-S-FOCUSED OVER AHS.STATE !
        DUP 2 PICK AHOST.FOCUS !
    THEN
    DROP _AHOST-RELAYOUT ;

\ =====================================================================
\  Child event, tick, and paint dispatch
\ =====================================================================

VARIABLE _AHT-ROW
VARIABLE _AHT-COL
VARIABLE _AHT-HOST
VARIABLE _AHT-RR
VARIABLE _AHT-RC
VARIABLE _AHT-RH
VARIABLE _AHT-RW

: _AHT-SLOT-CONTAINS?  ( slot -- flag )
    DUP AHS-CALLABLE? 0= IF DROP 0 EXIT THEN
    DUP AHS-VISIBLE? 0= IF DROP 0 EXIT THEN
    AHS.RGN @ ?DUP 0= IF 0 EXIT THEN
    DUP RGN-ROW _AHT-RR ! DUP RGN-COL _AHT-RC !
    DUP RGN-H _AHT-RH ! RGN-W _AHT-RW !
    _AHT-RR @ _AHT-ROW @ <=
    _AHT-RC @ _AHT-COL @ <= AND
    _AHT-RR @ _AHT-RH @ + _AHT-ROW @ > AND
    _AHT-RC @ _AHT-RW @ + _AHT-COL @ > AND ;

VARIABLE _AHT-OVERLAY

: AHOST-TILE-AT  ( row col host -- slot | 0 )
    _AHT-HOST ! _AHT-COL ! _AHT-ROW !
    \ An overlay paints above every other slot, the later one on top, so it
    \ owns the pointer wherever it overlaps them.
    0 _AHT-OVERLAY !
    _AHT-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-OVERLAY? IF
            DUP _AHT-SLOT-CONTAINS? IF DUP _AHT-OVERLAY ! THEN
        THEN
        AHS.NEXT @
    REPEAT
    _AHT-OVERLAY @ ?DUP IF EXIT THEN
    \ A caller may deliberately overlap the focused slot with ordinary
    \ child regions for a full-frame presentation.  The focused child owns
    \ pointer routing in that overlap just as it owns key routing.
    _AHT-HOST @ AHOST.FOCUS @ ?DUP IF
        DUP _AHT-SLOT-CONTAINS? IF EXIT THEN DROP
    THEN
    _AHT-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP _AHT-SLOT-CONTAINS? IF EXIT THEN
        AHS.NEXT @
    REPEAT
    0 ;

VARIABLE _AHMO-EV
VARIABLE _AHMO-HOST
VARIABLE _AHMO-SLOT
VARIABLE _AHMO-FOCUS-CHANGED
VARIABLE _AHMO-BUTTON
VARIABLE _AHMO-HIT-ROW
VARIABLE _AHMO-HIT-COL

: _AHMO-PRESS?  ( button -- flag )
    DUP KEY-MOUSE-LEFT = OVER KEY-MOUSE-MIDDLE = OR
    SWAP KEY-MOUSE-RIGHT = OR ;

\ A press, a text position that places the caret or follows a link, or an
\ item event focuses its tile.
: _AHMO-FOCUSES?  ( button -- flag )
    DUP KEY-MOUSE-LEFT = OVER KEY-MOUSE-TEXT-PLACE = OR
    OVER KEY-MOUSE-TEXT-FOLLOW = OR
    SWAP KEY-MOUSE-ITEM = OR ;

\ Drags and releases belong to the tile that received the press, even when
\ the pointer has left it, and hit-test where that press landed.
: _AHMO-CAPTURED?  ( button -- flag )
    DUP KEY-MOUSE-DRAG = SWAP KEY-MOUSE-RELEASE = OR ;

\ Unlinking a slot clears its capture, so a held capture is always live.
: _AHMO-CAPTURED-SLOT  ( -- slot | 0 )
    _AHMO-HOST @ AHOST.CAPTURE @ DUP 0= IF EXIT THEN
    DUP AHS-CALLABLE? 0= IF DROP 0 EXIT THEN
    _AHMO-HOST @ AHOST.CAPTURE-ROW @ _AHMO-HIT-ROW !
    _AHMO-HOST @ AHOST.CAPTURE-COL @ _AHMO-HIT-COL ! ;

\ A quit a child asks for becomes a close request for its slot.  When the
\ quit answers a question the child asked about the host's shutdown, the
\ close is that shutdown's, and once no other child still asks, the host
\ asks to quit again so its shutdown goes on.
VARIABLE _AHCQ-HOST
VARIABLE _AHCQ-SHUTDOWN
: _AHOST-CHILD-QUIT  ( slot host -- )
    _AHCQ-HOST !
    DUP AHS.DEFERRED @ APP-CLOSE-R-HOST-SHUTDOWN = _AHCQ-SHUTDOWN !
    0 OVER AHS.DEFERRED !
    AHS.ID @ APP-CLOSE-R-QUIT _AHCQ-HOST @ AHOST-REQUEST-CLOSE-ID
    APP-CLOSE-D-ALLOW = _AHCQ-SHUTDOWN @ AND
    _AHCQ-HOST @ AHOST-SHUTDOWN-PENDING? AND
    _AHCQ-HOST @ _AHOST-SHUTDOWN-HELD? 0= AND IF ASHELL-QUIT THEN ;

\ A child's question about a close it deferred is answered when its dialog
\ closes.  A quit asked from the answer goes on with the close, as the AFTER
\ words take it; an answer without one declines the close, and a shutdown
\ of the host that waited on it is abandoned.  Call it with the child's
\ context current, after its dialog took an event.
: _AHOST-SETTLE  ( slot host -- )
    OVER AHS.DEFERRED @ 0= IF 2DROP EXIT THEN
    DLG-SHOWN IF 2DROP EXIT THEN
    ASHELL-QUIT-PENDING? IF 2DROP EXIT THEN
    OVER AHS.DEFERRED @ APP-CLOSE-R-HOST-SHUTDOWN = IF
        _AHOST-ABANDON-SHUTDOWN
    ELSE DROP THEN
    0 SWAP AHS.DEFERRED ! ;

\ After an application handled a pointer event: a quit it asked for
\ becomes a close request for its slot, and a handled event repaints it.
: _AHMO-AFTER  ( consumed? -- handled? )
    ASHELL-QUIT-PENDING? IF
        DROP ASHELL-CANCEL-QUIT
        _AHMO-SLOT @ _AHMO-HOST @ _AHOST-CHILD-QUIT
        -1 EXIT
    THEN
    DUP IF -1 _AHMO-SLOT @ AHS.DIRTY ! ASHELL-DIRTY! THEN ;

: AHOST-DISPATCH-MOUSE  ( event host -- handled? )
    _AHMO-HOST ! _AHMO-EV ! 0 _AHMO-FOCUS-CHANGED !
    _AHMO-EV @ ASHELL-MOUSE-BTN KEY-MOUSE-BUTTON _AHMO-BUTTON !
    _AHMO-EV @ ASHELL-MOUSE-ROW _AHMO-HIT-ROW !
    _AHMO-EV @ ASHELL-MOUSE-COL _AHMO-HIT-COL !
    _AHMO-BUTTON @ _AHMO-CAPTURED? IF
        _AHMO-CAPTURED-SLOT
        _AHMO-BUTTON @ KEY-MOUSE-RELEASE = IF
            0 _AHMO-HOST @ AHOST.CAPTURE !
        THEN
    ELSE
        _AHMO-HIT-ROW @ _AHMO-HIT-COL @ _AHMO-HOST @ AHOST-TILE-AT
    THEN
    DUP 0= IF DROP 0 EXIT THEN
    _AHMO-SLOT !
    _AHMO-BUTTON @ _AHMO-PRESS? IF
        _AHMO-SLOT @ _AHMO-HOST @ AHOST.CAPTURE !
        _AHMO-HIT-ROW @ _AHMO-HOST @ AHOST.CAPTURE-ROW !
        _AHMO-HIT-COL @ _AHMO-HOST @ AHOST.CAPTURE-COL !
    THEN
    _AHMO-BUTTON @ _AHMO-FOCUSES?
    _AHMO-SLOT @ AHS-OVERLAY? 0= AND IF
        _AHMO-SLOT @ _AHMO-HOST @ AHOST.FOCUS @ <> IF
            -1 _AHMO-FOCUS-CHANGED !
        THEN
        _AHMO-SLOT @ AHS.ID @ _AHMO-HOST @ AHOST-FOCUS-ID
    THEN
    _AHMO-SLOT @ AHS.HAS-UIDL @ IF
        _AHMO-SLOT @ AHS-CTX-SWITCH
        \ A dialog the application shows takes all its input.
        _AHMO-EV @ DLG-HOST-EVENT IF
            _AHMO-SLOT @ _AHMO-HOST @ _AHOST-SETTLE
            -1 _AHMO-AFTER EXIT
        THEN
    THEN
    \ An application paints overlays such as its prompt above its UIDL
    \ elements, so, as with keys, its own handler sees the event first.  It
    \ takes only events for those overlays and returns the rest for UIDL to
    \ hit-test and focus.
    _AHMO-SLOT @ AHS.DESC @ ?DUP IF
        APP.EVENT-XT @ ?DUP IF
            _AHMO-EV @ _AHMO-SLOT @ AHS.INST @ ROT EXECUTE
            _AHMO-AFTER IF -1 EXIT THEN
        THEN
    THEN
    _AHMO-SLOT @ AHS.HAS-UIDL @ IF
        _AHMO-HIT-ROW @ _AHMO-HIT-COL @
        _AHMO-EV @ ASHELL-MOUSE-ROW _AHMO-EV @ ASHELL-MOUSE-COL
        _AHMO-EV @ ASHELL-MOUSE-BTN UTUI-DISPATCH-POINTER IF
            -1 _AHMO-SLOT @ AHS.DIRTY ! -1 EXIT
        THEN
    THEN
    _AHMO-FOCUS-CHANGED @ ;

VARIABLE _AHE-EV
VARIABLE _AHE-HOST
VARIABLE _AHE-SLOT

\ After an application handled a key: a quit it asked for becomes a close
\ request for its slot, and a handled key repaints it.
: _AHE-AFTER  ( consumed? -- handled? )
    ASHELL-QUIT-PENDING? IF
        DROP ASHELL-CANCEL-QUIT
        _AHE-SLOT @ _AHE-HOST @ _AHOST-CHILD-QUIT
        -1 EXIT
    THEN
    DUP IF -1 _AHE-SLOT @ AHS.DIRTY ! ASHELL-DIRTY! THEN ;

: _AHOST-DISPATCH-KEY-SLOT  ( -- handled? )
    _AHE-SLOT @ AHS-CALLABLE? 0= IF 0 EXIT THEN
    _AHE-SLOT @ AHS.HAS-UIDL @ IF
        _AHE-SLOT @ AHS-CTX-SWITCH
        \ A dialog the application shows takes all its input.
        _AHE-EV @ DLG-HOST-EVENT IF
            _AHE-SLOT @ _AHE-HOST @ _AHOST-SETTLE
            -1 _AHE-AFTER EXIT
        THEN
    THEN
    _AHE-SLOT @ AHS.DESC @ ?DUP IF
        APP.EVENT-XT @ ?DUP IF
            _AHE-EV @ _AHE-SLOT @ AHS.INST @ ROT EXECUTE
            _AHE-AFTER IF -1 EXIT THEN
        THEN
    THEN
    _AHE-SLOT @ AHS.HAS-UIDL @ IF
        _AHE-EV @ UTUI-DISPATCH-KEY IF
            -1 _AHE-SLOT @ AHS.DIRTY ! ASHELL-DIRTY! -1 EXIT
        THEN
    THEN
    0 ;

: AHOST-DISPATCH-KEY  ( event host -- handled? )
    _AHE-HOST ! _AHE-EV !
    _AHE-HOST @ AHOST.FOCUS @ ?DUP 0= IF 0 EXIT THEN _AHE-SLOT !
    _AHOST-DISPATCH-KEY-SLOT ;

\ AHOST-DISPATCH-KEY-ID ( event id host -- handled? )
\   Send a key to one slot, such as an overlay, which never has focus.
: AHOST-DISPATCH-KEY-ID  ( event id host -- handled? )
    DUP _AHE-HOST ! AHOST-FIND-ID ?DUP 0= IF DROP 0 EXIT THEN
    _AHE-SLOT ! _AHE-EV !
    _AHOST-DISPATCH-KEY-SLOT ;

: AHOST-MARK-ALL  ( host -- )
    AHOST.HEAD @
    BEGIN ?DUP WHILE -1 OVER AHS.DIRTY ! AHS.NEXT @ REPEAT ;

VARIABLE _AHTI-HOST
VARIABLE _AHTI-PAINT

: AHOST-TICK  ( host -- )
    _AHTI-HOST ! _UTUI-NEEDS-PAINT @ _AHTI-PAINT !
    _AHTI-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-ALIVE? OVER AHS-CALLABLE? AND IF
            DUP >R
            R@ AHS.INST @ CINST.REVISION @ R@ AHS.SEEN-REV @ <> IF
                \ A shown child whose instance changed since its last
                \ paint, as a reply that came between passes touches it,
                \ asks for a paint as it turns dirty, once: a dirty child
                \ has asked already, and a minimized one is not drawn.
                R@ AHS.DIRTY @ 0= R@ AHS.RGN @ 0<> AND IF ASHELL-DIRTY! THEN
                -1 R@ AHS.DIRTY !
            THEN
            R@ AHS.DIRTY @
            R@ AHS.DESC @ APP.FLAGS @ APP-F-TICK-WHEN-CLEAN AND OR IF
                R@ AHS.HAS-UIDL @ IF R@ AHS-CTX-SWITCH THEN
                R@ AHS-ACTIVATE
                0 _UTUI-NEEDS-PAINT !
                R@ AHS.INST @ CINST.REVISION @              ( revision )
                R@ AHS.DESC @ APP.TICK-XT @ ?DUP IF
                    R@ AHS.INST @ SWAP EXECUTE
                THEN
                \ A child its own tick touched, or whose UIDL or widgets
                \ its tick changed, is drawn in this pass, whose paint
                \ follows the tick.
                R@ AHS.INST @ CINST.REVISION @ <> _UTUI-NEEDS-PAINT @ OR IF
                    -1 R@ AHS.DIRTY ! ASHELL-DIRTY!
                THEN
            THEN
            R> DROP
        THEN
        AHS.NEXT @
    REPEAT
    _AHTI-PAINT @ _UTUI-NEEDS-PAINT ! ;

\ AHOST-SERVICE ( host -- worked? )
\   Give each live applet's UIDL document its pending media work, one
\   bounded slice a pass, and run the service (APP.SERVICE-XT) of each
\   applet whose instance asks for it (CINST-F-SERVICE), as one stepping
\   a long copy does.  A slot whose document or revision changed is
\   marked for repaint.  True when any slice or service worked.  Returns
\   at once when no picture anywhere is decoding, no document view has
\   work and no instance asks for service.
VARIABLE _AHSV-HOST
VARIABLE _AHSV-WORKED
VARIABLE _AHSV-PAINT
VARIABLE _AHSV-MEDIA
VARIABLE _AHSV-REV

\ Whether a slot's applet asks for service and has one.
: _AHSV-WANTS?  ( slot -- flag )
    DUP AHS.INST @ CINST-SERVICE?
    SWAP AHS.DESC @ APP.SERVICE-XT @ 0<> AND ;

: _AHSV-ANY?  ( host -- flag )
    AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-ALIVE? OVER AHS-CALLABLE? AND IF
            DUP _AHSV-WANTS? IF DROP TRUE EXIT THEN
        THEN
        AHS.NEXT @
    REPEAT FALSE ;

\ Whether the pass has work for a live SLOT: media for its document, or
\ the service its applet asks for.
: _AHSV-DUE?  ( slot -- flag )
    DUP AHS.HAS-UIDL @ _AHSV-MEDIA @ AND SWAP _AHSV-WANTS? OR ;

: _AHSV-SLOT  ( slot -- slot )
    0 _UTUI-NEEDS-PAINT !
    DUP AHS.INST @ CINST.REVISION @ _AHSV-REV !
    DUP AHS.HAS-UIDL @ IF DUP AHS-CTX-SWITCH ELSE DUP AHS-ACTIVATE THEN
    DUP AHS.HAS-UIDL @ _AHSV-MEDIA @ AND IF
        UTUI-SERVICE IF -1 _AHSV-WORKED ! THEN
    THEN
    DUP _AHSV-WANTS? IF
        DUP AHS.INST @ OVER AHS.DESC @ APP.SERVICE-XT @ EXECUTE
        IF -1 _AHSV-WORKED ! THEN
    THEN
    _UTUI-NEEDS-PAINT @ OVER AHS.INST @ CINST.REVISION @ _AHSV-REV @ <> OR IF
        -1 OVER AHS.DIRTY !  -1 _AHSV-PAINT !
    THEN ;

: AHOST-SERVICE  ( host -- worked? )
    PICT-WORK? DOCV-WORK? OR DUP _AHSV-MEDIA !
    0= IF DUP _AHSV-ANY? 0= IF DROP 0 EXIT THEN THEN
    _AHSV-HOST !  0 _AHSV-WORKED !
    _UTUI-NEEDS-PAINT @ _AHSV-PAINT !
    _AHSV-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-ALIVE? OVER AHS-CALLABLE? AND IF
            DUP _AHSV-DUE? IF _AHSV-SLOT THEN
        THEN
        AHS.NEXT @
    REPEAT
    _AHSV-PAINT @ _UTUI-NEEDS-PAINT !
    _AHSV-WORKED @ ;

VARIABLE _AHP-HOST
VARIABLE _AHP-PAINT-ALL
VARIABLE _AHP-FULLFRAME

VARIABLE _AHP-BELOW
VARIABLE _AHP-OVERLAY

\ An overlay paints completely: a slot below it may have drawn over any of
\ it, not only its own dirty elements.
: _AHP-PAINT-SLOT  ( slot -- slot )
    DUP AHS.RGN @ IF
        DUP AHS.UCTX @ OVER AHS.RGN @
        2 PICK AHS.HAS-UIDL @ 3 PICK AHS.DESC @
        4 PICK AHS.INST @
        5 PICK AHS-OVERLAY? IF ASHELL-REPAINT-CHILD ELSE ASHELL-PAINT-CHILD THEN
        DUP AHS.INST @ CINST.REVISION @ OVER AHS.SEEN-REV !
        0 OVER AHS.DIRTY !
        -1 _AHP-BELOW !
    THEN ;

: _AHP-OVERLAY-BODY  ( -- )  _AHP-OVERLAY @ _AHP-PAINT-SLOT DROP ;

: AHOST-PAINT  ( paint-all fullframe host -- )
    _AHP-HOST ! _AHP-FULLFRAME ! _AHP-PAINT-ALL !
    0 _AHP-BELOW !
    _AHP-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-CALLABLE? OVER AHS-VISIBLE? AND
        OVER AHS-OVERLAY? 0= AND IF
            _AHP-FULLFRAME @ IF
                DUP _AHP-HOST @ AHOST.FOCUS @ <>
            ELSE
                0
            THEN
            0= IF
                DUP AHS.DIRTY @ _AHP-PAINT-ALL @ OR IF
                    _AHP-PAINT-SLOT
                THEN
            THEN
        THEN
        AHS.NEXT @
    REPEAT
    \ Overlays last, as foreground paint.  A slot painted below one may
    \ have drawn over it, so it paints again then too.
    _AHP-HOST @ AHOST.HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-CALLABLE? OVER AHS-VISIBLE? AND
        OVER AHS-OVERLAY? AND IF
            DUP AHS.DIRTY @ _AHP-PAINT-ALL @ OR _AHP-BELOW @ OR IF
                DUP _AHP-OVERLAY !
                ['] _AHP-OVERLAY-BODY DRW-OVERLAY
            THEN
        THEN
        AHS.NEXT @
    REPEAT ;

HERE _AHOST-OWNED-LIMIT !
