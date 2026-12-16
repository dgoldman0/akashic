\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripts/view.f - The scripts screen's view of the runner
\ =====================================================================
\  Desk's scripts screen (tui/applets/desk/script-surface.f) shows the
\  runner's scripts and acts on them through a view the runner lends
\  under PSCRIPT-SCREEN$ (runtime/practice-script.f), so Desk names no
\  script.  The view is rows of text, each with the actions it offers.
\
\  In the list, each script has a row with its label and state, a row
\  for each of its triggers, "When Inbox reports added", with the
\  changes waiting and what holds it, and a row for each run the store
\  keeps of it, newest first, with its outcome, why it stopped and its
\  note.  A run opened shows a row with its outcome and a row for each
\  call it made: the operation, the bindings its row lies within, its
\  status and whether it changed something, never content.
\
\  A script's row offers Approve when it needs the person's approval,
\  Disable or Enable, Run now when its policy lets the person run it and
\  it is approved and enabled, Stop while its run goes, and Skip to now
\  while changes wait or a trigger holds or missed some; a trigger's row
\  offers Skip to now as well.  A run's row opens it, and offers Run
\  again when it ended any way but completed; a run opened offers Back.
\
\  The view's revision moves whenever the runner's does or a run opens
\  or closes.  It asks for the person's attention while a script waits
\  for approval, changed since it was approved, cannot run here, or
\  follows a feed that is blocked: Desk then shows [Practice: script].
\
\  Public API:
\    PSRV-SIZE    ( -- bytes )
\    PSRV-INIT    ( runner view -- )
\    PSRV-FINI    ( view -- )
\    PSRV-RECORD  ( view -- record )
\ =====================================================================

PROVIDED akashic-pscript-view

REQUIRE runner.f

\ The view: the record Desk calls, the runner, the run open, a counter
\ that moves as a run opens or closes, and a row's text.
  0 CONSTANT _PSRV-RECORD
PSCV-SIZE CONSTANT _PSRV-RUNNER
_PSRV-RUNNER 8 + CONSTANT _PSRV-OPEN    \ the serial of the run open, 0 for the list
_PSRV-OPEN 8 + CONSTANT _PSRV-REV
_PSRV-REV 8 + CONSTANT _PSRV-TEXT       \ address, room, used
_PSRV-TEXT 24 + CONSTANT PSRV-SIZE

: _PSRV.RUNNER  ( view -- a ) _PSRV-RUNNER + ;
: _PSRV.OPEN    ( view -- a ) _PSRV-OPEN + ;
: _PSRV.REV     ( view -- a ) _PSRV-REV + ;
: _PSRV.TEXT    ( view -- buffer ) _PSRV-TEXT + ;
: PSRV-RECORD   ( view -- record ) _PSRV-RECORD + ;

\ The runner, or 0 while it is not open.
: _PSRV-R  ( view -- runner | 0 )
    _PSRV.RUNNER @ DUP PSRN-VALID? 0= IF DROP 0 THEN ;

VARIABLE _PSVT-V      \ the view a row's text is built for
VARIABLE _PSVT-R      \ and its runner

: _PSVT+  ( a u -- ) _PSVT-V @ _PSRV.TEXT _PSRB+ DROP ;
: _PSVT#  ( n -- ) NUM>STR _PSVT+ ;

\ =====================================================================
\  Rows of the list
\ =====================================================================

\ How many watches script place P has.
: _PSRV-WATCHES  ( p runner -- n )
    0 SWAP DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH _PSRW.SCRIPT @ 3 PICK = IF SWAP 1+ SWAP THEN
    LOOP
    DROP NIP ;

\ The K-th watch of script place P, or 0.
: _PSRV-WATCH  ( k p runner -- w | 0 )
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH DUP _PSRW.SCRIPT @ 3 PICK = IF
            3 PICK 0= IF NIP NIP NIP UNLOOP EXIT THEN
            DROP ROT 1- -ROT
        ELSE
            DROP
        THEN
    LOOP
    DROP 2DROP 0 ;

\ How many runs the store keeps of script S.
: _PSRV-RUNS  ( s runner -- n )
    0 SWAP PSRN-STORE DUP PSST-RUN-COUNT@ 0 ?DO
        I OVER PSST-RUN-NTH PSST-R.SCRIPT 3 PICK _PSRS.RID RID= IF SWAP 1+ SWAP THEN
    LOOP
    DROP NIP ;

\ The K-th newest run the store keeps of script S, or 0.
: _PSRV-RUN  ( k s runner -- run | 0 )
    PSRN-STORE DUP PSST-RUN-COUNT@ 0 ?DO              ( k s store )
        DUP PSST-RUN-COUNT@ 1- I - OVER PSST-RUN-NTH   ( k s store run )
        DUP PSST-R.SCRIPT 3 PICK _PSRS.RID RID= IF
            3 PICK 0= IF NIP NIP NIP UNLOOP EXIT THEN
            DROP ROT 1- -ROT
        ELSE
            DROP
        THEN
    LOOP
    DROP 2DROP 0 ;

: _PSRV-LIST-ROWS  ( runner -- n )
    0 OVER _PSRN-SCOUNT 0 ?DO
        1+ I 2 PICK _PSRV-WATCHES +
        I 2 PICK _PSRN-SNTH 2 PICK _PSRV-RUNS +
    LOOP
    NIP ;

\ What row I of the list is, with its script's place in _PSVL-S and its
\ watch or run in _PSVL-X.
0 CONSTANT _PSRV-K-NONE
1 CONSTANT _PSRV-K-SCRIPT
2 CONSTANT _PSRV-K-TRIGGER
3 CONSTANT _PSRV-K-RUN
VARIABLE _PSVL-R
VARIABLE _PSVL-I
VARIABLE _PSVL-S
VARIABLE _PSVL-X
: _PSRV-LOCATE  ( i runner -- kind )
    _PSVL-R ! _PSVL-I ! 0 _PSVL-X !
    _PSVL-R @ _PSRN-SCOUNT 0 ?DO
        I _PSVL-S !
        _PSVL-I @ 0= IF _PSRV-K-SCRIPT UNLOOP EXIT THEN
        -1 _PSVL-I +!
        I _PSVL-R @ _PSRV-WATCHES
        _PSVL-I @ OVER < IF
            DROP _PSVL-I @ I _PSVL-R @ _PSRV-WATCH _PSVL-X !
            _PSRV-K-TRIGGER UNLOOP EXIT
        THEN
        NEGATE _PSVL-I +!
        I _PSVL-R @ _PSRN-SNTH _PSVL-R @ _PSRV-RUNS
        _PSVL-I @ OVER < IF
            DROP _PSVL-I @ I _PSVL-R @ _PSRN-SNTH _PSVL-R @ _PSRV-RUN _PSVL-X !
            _PSRV-K-RUN UNLOOP EXIT
        THEN
        NEGATE _PSVL-I +!
    LOOP
    _PSRV-K-NONE ;

\ =====================================================================
\  What the rows say
\ =====================================================================

\ Why a script cannot run, or needs the person, in words.
: _PSRV-WHY$  ( why -- a u )
    CASE
        PSRN-R-REFUSED OF S" you refused it" ENDOF
        PSRN-R-NO-STEP OF S" its code is not in this image" ENDOF
        PSRN-R-STORE OF S" the scripts' records cannot be used" ENDOF
        PSRN-R-FEED OF S" its feed answered what it cannot read" ENDOF
        PSRN-R-BROKER OF S" Desk's broker cannot be reached" ENDOF
        SACT-R-NOT-APPROVED OF S" needs your approval" ENDOF
        SACT-R-CHANGED OF S" changed; needs your approval again" ENDOF
        SACT-R-REVOKED OF S" its permission was revoked" ENDOF
        >R R@ SACT-REASON$ R>
    ENDCASE ;

\ Whether script S is disabled.
: _PSRV-DISABLED?  ( s runner -- flag )
    _PSRN-STORED ?DUP IF PSST-S.FLAGS @ PSST-SF-DISABLED AND 0<> ELSE 0 THEN ;

\ Whether the run in progress is script place P's.
: _PSRV-RUNNING?  ( p runner -- flag )
    DUP _PSRN.R-PHASE @ DUP _PSRN-P-STEP = SWAP _PSRN-P-CALL = OR 0= IF 2DROP 0 EXIT THEN
    _PSRN.R-SCRIPT @ = ;

\ Script place P's row: "Label: state", with "; disabled" and
\ "; running" when so.
: _PSRV-SCRIPT-TEXT  ( p -- )
    DUP _PSVT-R @ _PSRN-LABEL$ _PSVT+ S" : " _PSVT+
    DUP _PSVT-R @ _PSRN-SNTH
    DUP _PSRS.APPROVAL @ CASE
        PSRN-A-APPROVED OF S" approved" _PSVT+ ENDOF
        PSRN-A-ASKING OF S" waits for your approval" _PSVT+ ENDOF
        PSRN-A-NEEDED OF DUP _PSRS.WHY @ _PSRV-WHY$ _PSVT+ ENDOF
        PSRN-A-UNAVAILABLE OF
            S" cannot run: " _PSVT+ DUP _PSRS.WHY @ _PSRV-WHY$ _PSVT+
        ENDOF
        >R S" not asked about yet" _PSVT+ R>
    ENDCASE
    _PSVT-R @ _PSRV-DISABLED? IF S" ; disabled" _PSVT+ THEN
    _PSVT-R @ _PSRV-RUNNING? IF S" ; running" _PSVT+ THEN ;

\ How many runs of watch W's trigger wait.
: _PSRV-W-WAITING  ( w runner -- n )
    0 SWAP PSRN-STORE DUP PSST-RUN-COUNT@ 0 ?DO
        I OVER PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-WAITING =
        SWAP PSST-R.TRIGGER 4 PICK _PSRW.KEY RID= AND IF SWAP 1+ SWAP THEN
    LOOP
    DROP NIP ;

\ Watch W's row: "When <binding> reports <kind> or <kind>: <n> waiting",
\ with what holds it.
: _PSRV-TRIGGER-TEXT  ( w -- )
    S"   When " _PSVT+
    DUP _PSRW.ROW @ _PSVT-R @ _PSRN-PTRIGGER
    DUP PPOL-TRIGGER.BINDING _PSVT-R @ _PSRN-PSTR _PSVT-R @ _PSRN-BINDING$ _PSVT+
    S"  reports " _PSVT+
    -1 PPOL-TRIGGERS _PSVT-R @ _PSRN-RECORD PPOL-COUNT 0 ?DO   ( w trig first )
        I _PSVT-R @ _PSRN-PTRIGGER
        DUP PPOL-TRIGGER.SCRIPT @ 3 PICK PPOL-TRIGGER.SCRIPT @ =
        OVER PPOL-TRIGGER.OPERATION @ 4 PICK PPOL-TRIGGER.OPERATION @ = AND
        OVER PPOL-TRIGGER.BINDING _PSVT-R @ _PSRN-PSTR
            5 PICK PPOL-TRIGGER.BINDING _PSVT-R @ _PSRN-PSTR STR-STR= AND IF
            SWAP 0= IF S"  or " _PSVT+ THEN
            PPOL-TRIGGER.KIND _PSVT-R @ _PSRN-PSTR _PSVT+ 0
        ELSE
            DROP
        THEN
    LOOP
    2DROP
    S" : " _PSVT+ DUP _PSVT-R @ _PSRV-W-WAITING _PSVT# S"  waiting" _PSVT+
    DUP _PSVT-R @ _PSRN-WTRIGGER ?DUP IF
        PSST-T.FLAGS @
        DUP PSST-TF-HELD AND IF S" ; more wait than its backlog" _PSVT+ THEN
        PSST-TF-GAP AND IF S" ; changes were missed" _PSVT+ THEN
    THEN
    DUP _PSRW.STATE @ PSRN-W-BLOCKED = IF
        S" ; blocked: " _PSVT+ _PSRW.WHY @ _PSRV-WHY$ _PSVT+
    ELSE
        DROP
    THEN ;

\ A run's words: waiting, running, or how it ended and why, by hand,
\ and its note.
: _PSRV-RUN-WORDS  ( run -- )
    DUP PSST-R.PHASE @ CASE
        PSST-WAITING OF S" waits its turn" _PSVT+ ENDOF
        PSST-STARTED OF S" running" _PSVT+ ENDOF
        >R DUP PSST-R.OUTCOME @ SACT-OUTCOME$ _PSVT+
        DUP PSST-R.OUTCOME @ SACT-O-COMPLETED <> IF
            DUP PSST-R.REASON @ SACT-REASON$ DUP IF S" : " _PSVT+ _PSVT+ ELSE 2DROP THEN
        THEN
        R>
    ENDCASE
    DUP PSST-R.KIND @ SDSP-K-MANUAL = IF S"  (by hand)" _PSVT+ THEN
    PSST-R.NOTE BSLOT$ DUP IF S"  - " _PSVT+ _PSVT+ ELSE 2DROP THEN ;

\ A run's row: "#<serial> <words>".
: _PSRV-RUN-TEXT  ( run -- )
    S"   #" _PSVT+ DUP PSST-R.SERIAL @ _PSVT# S"  " _PSVT+ _PSRV-RUN-WORDS ;

\ =====================================================================
\  A run opened
\ =====================================================================

: _PSRV-OPEN-RUN  ( view -- run | 0 )
    DUP _PSRV-R ?DUP 0= IF DROP 0 EXIT THEN
    SWAP _PSRV.OPEN @ SWAP PSRN-STORE PSST-RUN-SERIAL ;

\ The labels of the bindings the scope rows of policy operation OP name,
\ run together, after " within ".
: _PSRV-WITHIN  ( op -- )
    -1 PPOL-SCOPES _PSVT-R @ _PSRN-RECORD PPOL-COUNT 0 ?DO      ( op first )
        I PPOL-SCOPES _PSVT-R @ _PSRN-RECORD PPOL-ENTRY
        DUP PPOL-SCOPE.OPERATION @ 3 PICK = IF
            SWAP IF S"  within " ELSE S" , " THEN _PSVT+
            PPOL-SCOPE.BINDING _PSVT-R @ _PSRN-PSTR _PSVT-R @ _PSRN-BINDING$ _PSVT+ 0
        ELSE
            DROP
        THEN
    LOOP
    2DROP ;

\ Call K of RUN, whose script is S: "<k>. <operation> within <bindings>:
\ <status>", with ", a change" and ", its result withheld".
: _PSRV-CALL-TEXT  ( k run -- )
    S"   " _PSVT+ OVER 1+ _PSVT# S" . " _PSVT+
    2DUP PSST-LOG@                                   ( k run op status flags )
    >R >R
    OVER PSST-R.SCRIPT _PSVT-R @ _PSRN-SBY-RID ?DUP IF
        _PSRS.INDEX @ _PSVT-R @ _PSRN-HELD DUP 0< IF
            DROP S" an operation no longer held" _PSVT+
        ELSE
            DUP _PSVT-R @ _PSRN-POP PPOL-OP.ID _PSVT-R @ _PSRN-PSTR _PSVT+
            _PSRV-WITHIN
        THEN
    ELSE
        DROP S" an operation of a script no longer held" _PSVT+
    THEN
    S" : " _PSVT+
    R> DUP -1 = IF DROP S" sent; no answer kept" ELSE _PSRN-STATUS$ THEN _PSVT+
    R> DUP PSST-LF-CHANGE AND IF S" , a change" _PSVT+ THEN
    PSST-LF-SUPPRESSED AND IF S" , its result withheld" _PSVT+ THEN
    2DROP ;

\ =====================================================================
\  The view's words
\ =====================================================================

: _PSRV-ROWS  ( view -- n )
    DUP _PSRV-R 0= IF DROP 0 EXIT THEN
    DUP _PSRV.OPEN @ IF
        _PSRV-OPEN-RUN ?DUP IF PSST-LOG-N 1+ ELSE 1 THEN EXIT
    THEN
    _PSRV-R _PSRV-LIST-ROWS ;

: _PSRV-ROW  ( i view -- a u )
    DUP _PSVT-V ! DUP _PSRV-R ?DUP 0= IF 2DROP 0 0 EXIT THEN _PSVT-R !
    DUP _PSRV.TEXT _PSRB-CLEAR
    DUP _PSRV.OPEN @ IF
        _PSRV-OPEN-RUN ?DUP 0= IF DROP S" This run is no longer kept" EXIT THEN
        OVER 0= IF
            NIP S" Run #" _PSVT+ DUP PSST-R.SERIAL @ _PSVT# S" : " _PSVT+ _PSRV-RUN-WORDS
        ELSE
            SWAP 1- SWAP _PSRV-CALL-TEXT
        THEN
        _PSVT-V @ _PSRV.TEXT _PSRB$ EXIT
    THEN
    DROP _PSVT-R @ _PSRV-LOCATE CASE
        _PSRV-K-SCRIPT OF _PSVL-S @ _PSRV-SCRIPT-TEXT ENDOF
        _PSRV-K-TRIGGER OF _PSVL-X @ ?DUP IF _PSRV-TRIGGER-TEXT THEN ENDOF
        _PSRV-K-RUN OF _PSVL-X @ ?DUP IF _PSRV-RUN-TEXT THEN ENDOF
    ENDCASE
    _PSVT-V @ _PSRV.TEXT _PSRB$ ;

\ Whether script S has changes waiting, or a trigger that holds or
\ missed some: what Skip to now clears.
: _PSRV-SKIPPABLE?  ( s runner -- flag )
    2DUP _PSRN-WAITING IF 2DROP -1 EXIT THEN
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH DUP _PSRW.SCRIPT @ 3 PICK _PSRS.INDEX @ = IF
            OVER _PSRN-WTRIGGER ?DUP IF
                PSST-T.FLAGS @ PSST-TF-HELD PSST-TF-GAP OR AND IF 2DROP -1 UNLOOP EXIT THEN
            THEN
        ELSE
            DROP
        THEN
    LOOP
    2DROP 0 ;

\ What a script's row offers.
: _PSRV-SCRIPT-ACTIONS  ( p runner -- mask )
    2DUP _PSRN-SNTH >R 0
    R@ _PSRS.APPROVAL @ PSRN-A-NEEDED = IF PSCV-A-APPROVE OR THEN
    R@ 2 PICK _PSRN-STORED ?DUP IF
        PSST-S.FLAGS @ PSST-SF-DISABLED AND IF PSCV-A-ENABLE ELSE PSCV-A-DISABLE THEN OR
    THEN
    R@ 2 PICK _PSRN-LIVE? IF
        R@ _PSRS.INDEX @ 2 PICK _PSRN-PSCRIPT PPOL-SCRIPT.FLAGS @ PPOL-SCRIPT-F-RUN-NOW AND IF
            PSCV-A-RUN-NOW OR
        THEN
    THEN
    2 PICK 2 PICK _PSRV-RUNNING? IF PSCV-A-STOP OR THEN
    R> 2 PICK _PSRV-SKIPPABLE? IF PSCV-A-SKIP OR THEN
    NIP NIP ;

\ What a run's row offers: it opens, and runs again when it ended any
\ way but completed.
: _PSRV-RUN-ACTIONS  ( run -- mask )
    PSCV-A-OPEN SWAP
    DUP PSST-R.PHASE @ PSST-ENDED = SWAP PSST-R.OUTCOME @ SACT-O-COMPLETED <> AND IF
        PSCV-A-RUN-AGAIN OR
    THEN ;

: _PSRV-ACTIONS  ( i view -- mask )
    DUP _PSRV-R ?DUP 0= IF 2DROP 0 EXIT THEN          ( i view runner )
    OVER _PSRV.OPEN @ IF
        DROP PSCV-A-BACK -ROT                        ( mask i view )
        SWAP 0= IF _PSRV-OPEN-RUN ?DUP IF _PSRV-RUN-ACTIONS PSCV-A-OPEN INVERT AND OR THEN
        ELSE DROP THEN
        EXIT
    THEN
    NIP DUP >R _PSRV-LOCATE CASE
        _PSRV-K-SCRIPT OF _PSVL-S @ R@ _PSRV-SCRIPT-ACTIONS ENDOF
        _PSRV-K-TRIGGER OF
            _PSVL-S @ R@ _PSRN-SNTH R@ _PSRV-SKIPPABLE? IF PSCV-A-SKIP ELSE 0 THEN
        ENDOF
        _PSRV-K-RUN OF _PSVL-X @ ?DUP IF _PSRV-RUN-ACTIONS ELSE 0 THEN ENDOF
        >R 0 R>
    ENDCASE
    R> DROP ;

\ The runner's answer as the view's.
: _PSRV-STATUS  ( psrn-status -- pscv-status )
    DUP PSRN-S-OK = IF DROP PSCV-S-OK EXIT THEN
    PSRN-S-STORE = IF PSCV-S-STORE ELSE PSCV-S-NOT-NOW THEN ;

: _PSRV-MOVED  ( view -- ) 1 SWAP _PSRV.REV +! ;

: _PSRV-ACT  ( action i view -- status )
    2DUP _PSRV-ACTIONS 3 PICK AND 0= IF 2DROP DROP PSCV-S-NOT-NOW EXIT THEN
    DUP _PSRV-R _PSVT-R !
    DUP _PSRV.OPEN @ IF
        NIP SWAP CASE
            PSCV-A-BACK OF 0 OVER _PSRV.OPEN ! _PSRV-MOVED PSCV-S-OK ENDOF
            PSCV-A-RUN-AGAIN OF
                _PSRV.OPEN @ _PSVT-R @ PSRN-RUN-AGAIN _PSRV-STATUS
            ENDOF
            >R DROP PSCV-S-NOT-NOW R>
        ENDCASE
        EXIT
    THEN
    SWAP _PSVT-R @ _PSRV-LOCATE DROP SWAP              ( view action )
    CASE
        PSCV-A-APPROVE OF DROP _PSVL-S @ _PSVT-R @ PSRN-APPROVE _PSRV-STATUS ENDOF
        PSCV-A-DISABLE OF DROP 0 _PSVL-S @ _PSVT-R @ PSRN-ENABLE _PSRV-STATUS ENDOF
        PSCV-A-ENABLE OF DROP -1 _PSVL-S @ _PSVT-R @ PSRN-ENABLE _PSRV-STATUS ENDOF
        PSCV-A-RUN-NOW OF DROP _PSVL-S @ _PSVT-R @ PSRN-RUN-NOW _PSRV-STATUS ENDOF
        PSCV-A-STOP OF DROP _PSVT-R @ PSRN-STOP _PSRV-STATUS ENDOF
        PSCV-A-SKIP OF DROP _PSVL-S @ _PSVT-R @ PSRN-SKIP _PSRV-STATUS ENDOF
        PSCV-A-RUN-AGAIN OF
            DROP _PSVL-X @ PSST-R.SERIAL @ _PSVT-R @ PSRN-RUN-AGAIN _PSRV-STATUS
        ENDOF
        PSCV-A-OPEN OF
            _PSVL-X @ PSST-R.SERIAL @ OVER _PSRV.OPEN ! _PSRV-MOVED PSCV-S-OK
        ENDOF
        >R DROP PSCV-S-NOT-NOW R>
    ENDCASE ;

: _PSRV-REVISION  ( view -- n )
    DUP _PSRV.REV @ SWAP _PSRV-R ?DUP IF _PSRN.REVISION @ + THEN ;

\ Whether a script needs the person: it waits for approval, changed
\ since it was approved, cannot run here, or follows a feed that is
\ blocked.  A script the person refused, revoked or disabled does not.
: _PSRV-ATTENTION?  ( view -- flag )
    _PSRV-R ?DUP 0= IF 0 EXIT THEN
    DUP _PSRN-SCOUNT 0 ?DO
        I OVER _PSRN-SNTH DUP _PSRS.APPROVAL @
        DUP PSRN-A-ASKING = OVER PSRN-A-UNAVAILABLE = OR
        SWAP PSRN-A-NEEDED = 2 PICK _PSRS.WHY @ DUP SACT-R-NOT-APPROVED =
            SWAP SACT-R-CHANGED = OR AND OR
        NIP IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DUP _PSRN-WCOUNT 0 ?DO
        I OVER _PSRN-WNTH _PSRW.STATE @ PSRN-W-BLOCKED = IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

\ PSRV-INIT ( runner view -- )
\   Makes VIEW, PSRV-SIZE bytes, the scripts screen's view of RUNNER;
\   PSRV-RECORD gives the record the runner lends.
: PSRV-INIT  ( runner view -- )
    DUP PSRV-SIZE 0 FILL
    TUCK _PSRV.RUNNER !
    DUP ['] _PSRV-ROWS ['] _PSRV-ROW ['] _PSRV-ACTIONS ['] _PSRV-ACT
        ['] _PSRV-REVISION ['] _PSRV-ATTENTION? 7 PICK PSRV-RECORD PSCV-INIT
    DROP ;

\ PSRV-FINI ( view -- )
\   Frees what VIEW holds and wipes it.
: PSRV-FINI  ( view -- )
    DUP _PSRV.TEXT _PSRB-FREE PSRV-SIZE 0 FILL ;
