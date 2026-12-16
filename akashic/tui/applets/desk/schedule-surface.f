\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  schedule-surface.f - Desk's screens for scheduled runs
\ =====================================================================
\  Two overlays Desk opens above its tiles.  Each is an ordinary UIDL
\  document with a canonical list, so it lowers to rich output like any
\  applet's list:
\
\    the approval     shows a schedule a source of scheduled work asks
\                     Desk's user to approve through Desk's broker
\                     (schedule-broker.f): why the Practice's agent
\                     could not run it, when it could not, then its
\                     title, when it runs, the model, provider and
\                     limits it names, the document it reads, as its
\                     owner describes it when the approval opens, and
\                     its prompt in full.  For a Practice script it
\                     shows why the script cannot run, when it cannot,
\                     then its label and name, its code by engine, id
\                     and version, when it runs, each operation it may
\                     read or change in its capability's own words with
\                     the Practice's bindings it lies within, as Desk
\                     words them (SBRK-SAY-HELD), and its budgets;
\    the permissions  lists the permissions the user granted, each named
\                     by its schedule's title, and revokes them;
\    the shutdown     asks whether to shut Desk down while a scheduled
\                     run is in flight or waiting, which would cancel it,
\                     naming what is in flight: an agent's run, a
\                     script's run, or both.
\
\  Each overlay keeps its state in its own instance.  Desk launches it,
\  binds it to the broker, sends it every key while it is open, and after
\  each key and each tick calls SCHS-SERVICE, which carries out what the
\  user chose outside the overlay's own callbacks and says whether to
\  close it.
\
\  The approval and the shutdown question speak of the Practice's agent
\  principal by the name Desk binds them with, the title of that
\  component's built-in, and of "the agent" when Desk has none.
\
\  The approval shows the broker's oldest approval awaiting an answer,
\  and only while it still waits: once the broker withdraws it, the
\  overlay shows nothing of it and closes unanswered.  A allows, and R or
\  Escape refuses.  Allow is locked until the view has shown the
\  request's last line, and is not offered when the agent could not run
\  the schedule on its model: the catalog does not offer the model, or
\  the prompt is too large for it; nor for a script the Practice's policy
\  no longer holds as the request names it.  An agent or a script runner
\  that only is not connected does not stop it: the run is checked again
\  as it starts.  Allow checks
\  again before it grants, and a grant the permission store refuses
\  keeps the approval open and says why.
\
\  In the permissions, R revokes the selected one, which cancels any run
\  in flight under it, and Escape closes.
\
\  The shutdown question's rows are Keep running, then Shut down, so
\  Enter alone keeps running, and so does Escape.  Shut down runs the
\  word Desk bound it with, which closes Desk.
\
\  Public API:
\    SCHS-APPROVE-DESC SCHS-PERMS-DESC SCHS-SHUTDOWN-DESC   ( -- desc )
\    SCHS-OVERLAY?       ( desc -- flag )
\    SCHS-BOX            ( desc -- row col h w )
\    SCHS-APPROVE-BIND   ( id broker name-a name-u style-xt instance -- )
\    SCHS-PERMS-BIND     ( broker label-xt label-context style-xt instance -- )
\    SCHS-SHUTDOWN-BIND  ( confirm-xt broker name-a name-u style-xt instance -- )
\    SCHS-SERVICE        ( now instance -- close? )
\ =====================================================================

PROVIDED akashic-desk-schedule-surface

REQUIRE ../../app-desc.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widgets/list.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../runtime/practice-policy.f
REQUIRE schedule-broker.f

\ =====================================================================
\  Text
\ =====================================================================
\  A text is built in a buffer that grows to what it needs.  Its parts
\  are added twice: once counted, then, given room, written.

  0 CONSTANT _SCHT-BUF
  8 CONSTANT _SCHT-CAP
 16 CONSTANT _SCHT-LEN
 24 CONSTANT _SCHT-WRITE     \ whether parts are written, or only counted
 32 CONSTANT _SCHT-STAMP     \ an RFC 3339 instant, formatted
_SCHT-STAMP DT-RFC3339-UTC-S-LENGTH + 7 + -8 AND CONSTANT _SCHT-SIZE

: _SCHT.BUF    ( t -- a ) _SCHT-BUF + ;
: _SCHT.CAP    ( t -- a ) _SCHT-CAP + ;
: _SCHT.LEN    ( t -- a ) _SCHT-LEN + ;
: _SCHT.WRITE  ( t -- a ) _SCHT-WRITE + ;
: _SCHT.STAMP  ( t -- a ) _SCHT-STAMP + ;

: _SCHT$  ( t -- address length ) DUP _SCHT.BUF @ SWAP _SCHT.LEN @ ;

: _SCHT-FREE  ( t -- )
    DUP _SCHT.BUF @ ?DUP IF FREE THEN _SCHT-SIZE 0 FILL ;

\ Adds text: its bytes, or, while counting, only its length.
: _SCHT+  ( address length t -- )
    >R R@ _SCHT.WRITE @ IF
        R@ _SCHT.BUF @ R@ _SCHT.LEN @ + SWAP DUP >R MOVE R>
    ELSE
        NIP
    THEN
    R> _SCHT.LEN +! ;

\ Room for U bytes; whether there was memory for it.
: _SCHT-ROOM  ( u t -- flag )
    2DUP _SCHT.CAP @ > 0= IF 2DROP -1 EXIT THEN
    OVER ALLOCATE IF 2DROP DROP 0 EXIT THEN          ( u t new )
    OVER _SCHT.BUF @ ?DUP IF FREE THEN
    OVER _SCHT.BUF !
    _SCHT.CAP ! -1 ;

\ Runs XT ( x t -- ), which adds a text's parts, once counting them and
\ again, given room, writing them: the text, or 0 0 without memory.
: _SCHT-COMPOSE  ( x xt t -- address length )
    >R 0 R@ _SCHT.WRITE ! 0 R@ _SCHT.LEN !
    2DUP R@ SWAP EXECUTE                             ( x xt )
    R@ _SCHT.LEN @ R@ _SCHT-ROOM 0= IF 2DROP R> DROP 0 0 EXIT THEN
    -1 R@ _SCHT.WRITE ! 0 R@ _SCHT.LEN !
    R@ SWAP EXECUTE
    R> _SCHT$ ;

\ An agent run's limits, in the catalog's words.
: _SCHT-LIMITS+  ( time disclosure output t -- ) ['] _SCHT+ SWAP SACT-SAY-LIMITS ;

\ An instant in milliseconds, "YYYY-MM-DD HH:MM UTC", or that it is not
\ known.  The RFC 3339 form is reshaped: its T becomes a space, and its
\ seconds and Z the zone's name.
: _SCHT-WHEN+  ( ms t -- )
    >R DUP 0> IF
        1000 / R@ _SCHT.STAMP DT-RFC3339-UTC-S-LENGTH DT-RFC3339-UTC-S NIP 0= IF
            BL R@ _SCHT.STAMP 10 + C!
            S"  UTC" R@ _SCHT.STAMP 16 + SWAP MOVE
            R@ _SCHT.STAMP DT-RFC3339-UTC-S-LENGTH R> _SCHT+ EXIT
        THEN
    ELSE
        DROP
    THEN
    S" at a time not known" R> _SCHT+ ;

\ =====================================================================
\  State
\ =====================================================================

1 CONSTANT _SCHS-K-APPROVE
2 CONSTANT _SCHS-K-PERMS
3 CONSTANT _SCHS-K-SHUTDOWN

\ What the user chose.
1 CONSTANT _SCHS-C-ALLOW
2 CONSTANT _SCHS-C-REFUSE
3 CONSTANT _SCHS-C-REVOKE
4 CONSTANT _SCHS-C-KEEP
5 CONSTANT _SCHS-C-SHUT-DOWN

  0 CONSTANT _SCHS-KIND
  8 CONSTANT _SCHS-BROKER
 16 CONSTANT _SCHS-STYLE
 24 CONSTANT _SCHS-LIST
 32 CONSTANT _SCHS-LIST-RGN
 40 CONSTANT _SCHS-E-LIST
 48 CONSTANT _SCHS-E-STATUS
 56 CONSTANT _SCHS-E-HINT
 64 CONSTANT _SCHS-ASK-ID
 72 CONSTANT _SCHS-REQUEST
 80 CONSTANT _SCHS-REASON
 88 CONSTANT _SCHS-READ
 96 CONSTANT _SCHS-CHOICE
104 CONSTANT _SCHS-ROW
112 CONSTANT _SCHS-DONE
120 CONSTANT _SCHS-SHOWN
128 CONSTANT _SCHS-LABEL-XT
136 CONSTANT _SCHS-LABEL-CTX
144 CONSTANT _SCHS-CONFIRM-XT
152 CONSTANT _SCHS-AGENT-A
160 CONSTANT _SCHS-AGENT-U
168 CONSTANT _SCHS-E-SCREEN
176 CONSTANT _SCHS-TITLED
184 CONSTANT _SCHS-RID       \ 32 bytes: a permission's RID, as it is revoked
216 CONSTANT _SCHS-HELD      \ how many operations a script approved holds
224 CONSTANT _SCHS-OP        \ the one a row's text says
232 CONSTANT _SCHS-FLIGHT    \ what is in flight, for the shutdown question
240 CONSTANT _SCHS-TEXT      \ a row's text, or the title
_SCHS-TEXT _SCHT-SIZE + CONSTANT _SCHS-STATUS     \ the status line
_SCHS-STATUS _SCHT-SIZE + CONSTANT _SCHS-FACTS    \ what the document's owner said
_SCHS-FACTS SDSP-FACTS-SIZE + CONSTANT _SCHS-DOC  \ and the status it said it with
_SCHS-DOC 8 + CONSTANT _SCHS-DOC-TITLE
_SCHS-DOC-TITLE RCON-TITLE-MAX + 7 + -8 AND CONSTANT _SCHS-SIZE

\ The broker, and Desk's style for each element.
: _SCHS.KIND       ( s -- a ) _SCHS-KIND + ;
: _SCHS.BROKER     ( s -- a ) _SCHS-BROKER + ;
: _SCHS.STYLE      ( s -- a ) _SCHS-STYLE + ;
: _SCHS.LIST       ( s -- a ) _SCHS-LIST + ;
: _SCHS.LIST-RGN   ( s -- a ) _SCHS-LIST-RGN + ;
: _SCHS.E-LIST     ( s -- a ) _SCHS-E-LIST + ;
: _SCHS.E-STATUS   ( s -- a ) _SCHS-E-STATUS + ;
: _SCHS.E-HINT     ( s -- a ) _SCHS-E-HINT + ;
\ The approval shown: its id, its request as the broker last gave it (0
\ once it no longer waits), why the agent could not run it, and whether
\ its last line has been shown.
: _SCHS.ASK-ID     ( s -- a ) _SCHS-ASK-ID + ;
: _SCHS.REQUEST    ( s -- a ) _SCHS-REQUEST + ;
: _SCHS.REASON     ( s -- a ) _SCHS-REASON + ;
: _SCHS.READ       ( s -- a ) _SCHS-READ + ;
\ The user's choice, the row it is for, and whether Escape closed the
\ permissions.
: _SCHS.CHOICE     ( s -- a ) _SCHS-CHOICE + ;
: _SCHS.ROW        ( s -- a ) _SCHS-ROW + ;
: _SCHS.DONE       ( s -- a ) _SCHS-DONE + ;
\ Whether the status line is on screen.
: _SCHS.SHOWN      ( s -- a ) _SCHS-SHOWN + ;
\ What names a permission's schedule: ( rid context -- address length ).
: _SCHS.LABEL-XT   ( s -- a ) _SCHS-LABEL-XT + ;
: _SCHS.LABEL-CTX  ( s -- a ) _SCHS-LABEL-CTX + ;
\ What the shutdown question runs on Shut down: ( -- ).
: _SCHS.CONFIRM-XT  ( s -- a ) _SCHS-CONFIRM-XT + ;
\ The name Desk gives the Practice's agent, borrowed; the dialog that
\ shows the title, and whether the title shown is current.
: _SCHS.AGENT-A    ( s -- a ) _SCHS-AGENT-A + ;
: _SCHS.AGENT-U    ( s -- a ) _SCHS-AGENT-U + ;
: _SCHS.E-SCREEN   ( s -- a ) _SCHS-E-SCREEN + ;
: _SCHS.TITLED     ( s -- a ) _SCHS-TITLED + ;
: _SCHS.RID        ( s -- rid ) _SCHS-RID + ;
: _SCHS.HELD       ( s -- a ) _SCHS-HELD + ;
: _SCHS.OP         ( s -- a ) _SCHS-OP + ;
: _SCHS.FLIGHT     ( s -- a ) _SCHS-FLIGHT + ;
: _SCHS.TEXT       ( s -- t ) _SCHS-TEXT + ;
: _SCHS.STATUS     ( s -- t ) _SCHS-STATUS + ;
\ What the owner of the document the approval's request names said of
\ it as the approval opened, with the title it said, and the status.
: _SCHS.FACTS      ( s -- facts ) _SCHS-FACTS + ;
: _SCHS.DOC        ( s -- a ) _SCHS-DOC + ;
: _SCHS.DOC-TITLE  ( s -- a ) _SCHS-DOC-TITLE + ;

: _SCHS-APPROVE?  ( s -- flag ) _SCHS.KIND @ _SCHS-K-APPROVE = ;
: _SCHS-SHUTDOWN?  ( s -- flag ) _SCHS.KIND @ _SCHS-K-SHUTDOWN = ;

\ Whether the approval shows a Practice script's request.
: _SCHS-SCRIPT?  ( s -- flag )
    _SCHS.REQUEST @ DUP IF SDSP-R.ACTION @ SACT-SCRIPT-RUN = THEN ;

\ The name the screens give the Practice's agent: the one Desk bound,
\ or "agent" when Desk had none.
: _SCHS-AGENT$  ( s -- a u )
    DUP _SCHS.AGENT-U @ IF DUP _SCHS.AGENT-A @ SWAP _SCHS.AGENT-U @ EXIT THEN
    DROP S" agent" ;

\ Sets the status line to one text, or two.
: _SCHS-SAY2  ( a1 u1 a2 u2 s -- )
    >R 2 PICK OVER + R@ _SCHS.STATUS _SCHT-ROOM IF
        -1 R@ _SCHS.STATUS _SCHT.WRITE ! 0 R@ _SCHS.STATUS _SCHT.LEN !
        2SWAP R@ _SCHS.STATUS _SCHT+ R@ _SCHS.STATUS _SCHT+
    ELSE
        2DROP 2DROP 0 R@ _SCHS.STATUS _SCHT.LEN !
    THEN
    0 R> _SCHS.SHOWN ! ;

: _SCHS-SAY  ( address length s -- ) >R 0 0 R> _SCHS-SAY2 ;

\ Why the permission store refused.
: _SCHS-WHY$  ( sperm-status -- address length )
    CASE
        SPERM-S-IO OF S" the permissions could not be written" ENDOF
        SPERM-S-NOMEM OF S" memory ran out" ENDOF
        SPERM-S-BLOCKED OF S" the permissions are blocked" ENDOF
        SPERM-S-NOT-FOUND OF S" it is no longer there" ENDOF
        >R S" the permissions refused" R>
    ENDCASE ;

\ =====================================================================
\  The approval
\ =====================================================================
\  Its rows: a note, when the agent could not run the schedule, then the
\  schedule's title, when it runs, the model, the provider, the limits,
\  the document, when it names one, and the prompt.  Their ids are -1
\  for the note, then 0 to 6.  A script's rows: the note, when it cannot
\  run, then the script, its code, when it runs, each operation it holds
\  and its limits, whose ids are -1, 100 to 102, 1000 and up, and 103.

100 CONSTANT _SCHS-R-SCRIPT
101 CONSTANT _SCHS-R-CODE
102 CONSTANT _SCHS-R-WHEN
103 CONSTANT _SCHS-R-LIMITS
1000 CONSTANT _SCHS-R-HELD     \ and the operation's index past it

\ Whether the agent, or the script, could not run the schedule.
: _SCHS-NOTE?  ( s -- flag ) _SCHS.REASON @ 0<> ;

\ Whether Allow is offered: the request could run, or only its agent or
\ its script runner is not connected now.
: _SCHS-ALLOWABLE?  ( s -- flag )
    _SCHS.REASON @ DUP 0= OVER SACT-R-AGENT-UNAVAILABLE = OR
    SWAP SACT-R-RUNNER = OR ;

\ The document an Agent run's request names, or 0.
: _SCHS-LOCATOR  ( s -- locator|0 )
    _SCHS.REQUEST @ DUP 0= IF EXIT THEN
    DUP SDSP-R.ACTION @ SACT-AGENT-RUN <> IF DROP 0 EXIT THEN
    SDSP-OPERANDS$ DROP SACT-O.CONTEXT ;

\ Row INDEX as the approval's own id: past the note, if any, and with no
\ document row when the request names none; a script's past its
\ operations.
: _SCHS-APPROVE-ROW  ( index s -- row )
    TUCK _SCHS-NOTE? IF 1- THEN
    OVER _SCHS-SCRIPT? IF
        DUP 0< IF NIP EXIT THEN
        DUP 3 < IF NIP _SCHS-R-SCRIPT + EXIT THEN
        3 - DUP 2 PICK _SCHS.HELD @ < IF NIP _SCHS-R-HELD + EXIT THEN
        2DROP _SCHS-R-LIMITS EXIT
    THEN
    DUP 5 < IF NIP EXIT THEN
    SWAP _SCHS-LOCATOR IF EXIT THEN 1+ ;

: _SCHS-HEADER$  ( row -- address length )
    CASE
        -1 OF S" Note" ENDOF
         0 OF S" Schedule" ENDOF
         1 OF S" When" ENDOF
         2 OF S" Model" ENDOF
         3 OF S" Provider" ENDOF
         4 OF S" Limits" ENDOF
         5 OF S" Document" ENDOF
        _SCHS-R-SCRIPT OF S" Script" ENDOF
        _SCHS-R-CODE OF S" Code" ENDOF
        _SCHS-R-WHEN OF S" When" ENDOF
        _SCHS-R-LIMITS OF S" Limits" ENDOF
        >R S" Prompt" R>
    ENDCASE ;

\ Takes no text: a count of a script's operations needs their kinds.
: _SCHS-NO-TEXT  ( a u context -- ) DROP 2DROP ;

\ The kind of operation INDEX of those the script the approval shows
\ holds: 1 an observation, 2 a change, 0 none.
: _SCHS-HELD-KIND  ( index s -- kind )
    >R R@ _SCHS.REQUEST @ SWAP ['] _SCHS-NO-TEXT 0 R> _SCHS.BROKER @ SBRK-SAY-HELD ;

\ How many operations the script the approval shows holds.
: _SCHS-COUNT-HELD  ( s -- )
    0 OVER _SCHS.HELD !
    DUP _SCHS-SCRIPT? 0= IF DROP EXIT THEN
    BEGIN DUP _SCHS.HELD @ OVER _SCHS-HELD-KIND WHILE 1 OVER _SCHS.HELD +! REPEAT
    DROP ;

\ The header of ROW: an operation of a script's reads or changes.
: _SCHS-HEAD$  ( row s -- address length )
    OVER _SCHS-R-HELD < IF DROP _SCHS-HEADER$ EXIT THEN
    SWAP _SCHS-R-HELD - SWAP _SCHS-HELD-KIND 2 = IF S" Changes" ELSE S" Reads" THEN ;

\ Why the script cannot run, as text parts of T.
: _SCHS-SCRIPT-NOTE+  ( s t -- )
    >R _SCHS.REASON @ CASE
        SACT-R-RUNNER OF
            S" The script runner is not running now. Its runs start once it is."
        ENDOF
        SACT-R-CHANGED OF
            S" The Practice no longer holds this script as it asks, so it cannot be allowed."
        ENDOF
        SACT-R-INVALID OF
            S" This request does not name the Practice's script, so it cannot be allowed."
        ENDOF
        >R S" This script cannot run as it asks, so it cannot be allowed." R>
    ENDCASE
    R> _SCHT+ ;

\ What the note says, as text parts of T: why the agent could not run
\ the schedule, or why the script cannot run.
: _SCHS-NOTE+  ( s t -- )
    OVER _SCHS-SCRIPT? IF _SCHS-SCRIPT-NOTE+ EXIT THEN
    >R DUP _SCHS.REASON @ SACT-R-TOO-LARGE = IF
        _SCHS-LOCATOR IF
            S" The prompt and its document are too large for this model, so this cannot be allowed."
        ELSE
            S" The prompt is too large for this model, so this cannot be allowed."
        THEN
        R> _SCHT+ EXIT
    THEN
    S" The " R@ _SCHT+ DUP _SCHS-AGENT$ R@ _SCHT+
    _SCHS.REASON @ CASE
        SACT-R-MODEL-UNAVAILABLE OF
            S"  does not offer this model, so this cannot be allowed."
        ENDOF
        SACT-R-AGENT-UNAVAILABLE OF
            S"  is not connected now. A run due while it is not ends blocked."
        ENDOF
        >R S"  cannot run this request, so it cannot be allowed." R>
    ENDCASE
    R> _SCHT+ ;

\ The model the request names, with its effort, tier and verbosity, in
\ the catalog's words.
: _SCHS-MODEL+  ( request t -- )
    >R SDSP-OPERANDS$ DROP ['] _SCHT+ R> SACT-SAY-MODEL ;

: _SCHS-LIMITS+  ( request t -- )
    >R SDSP-OPERANDS$ DROP
    DUP SACT-O.TIME @ OVER SACT-O.DISCLOSURE @ ROT SACT-O.OUTPUT @
    R> _SCHT-LIMITS+ ;

\ Asks the owner of the document the request names what it is now, for
\ the approval to show.  Titles are bounded by the resource contract, so
\ the approval holds any in full.
: _SCHS-DESCRIBE  ( s -- )
    >R R@ _SCHS.DOC-TITLE RCON-TITLE-MAX R@ _SCHS.FACTS SDSP-FACTS-INIT
    SDSP-S-UNAVAILABLE R@ _SCHS.DOC !
    R@ _SCHS.REQUEST @ 0= IF R> DROP EXIT THEN
    R@ _SCHS-LOCATOR ?DUP 0= IF R> DROP EXIT THEN
    R@ _SCHS.FACTS R@ _SCHS.BROKER @ _SBRK-DESCRIBE R> _SCHS.DOC ! ;

\ The document: its title, the revision the run reads and its size, as
\ its owner said when the approval opened.  One whose owner could not
\ say is named by that revision alone; one that has changed since, so
\ that a run would stop for review, says so.
: _SCHS-DOCUMENT+  ( s t -- )
    >R DUP _SCHS-LOCATOR QLOC.DOMAIN-REVISION @            ( s revision )
    OVER _SCHS.DOC @ IF
        S" A document at revision " R@ _SCHT+ NUM>STR R@ _SCHT+
        DROP S" ; its owner cannot say more now" R> _SCHT+ EXIT
    THEN
    OVER _SCHS.FACTS SDSP-FACTS-TITLE$ R@ _SCHT+
    S" , revision " R@ _SCHT+ DUP NUM>STR R@ _SCHT+
    S" , " R@ _SCHT+ OVER _SCHS.FACTS SDSP-F.SIZE @ NUM>STR R@ _SCHT+
    S"  bytes" R@ _SCHT+
    SWAP _SCHS.FACTS SDSP-F.REVISION @ <> IF
        S" ; it has changed since, so a run would stop for review" R@ _SCHT+
    THEN
    R> DROP ;

\ The script, by its label and its name.
: _SCHS-SCRIPT+  ( s t -- )
    >R _SCHS.REQUEST @ DUP SDSP-TITLE$ R@ _SCHT+
    S"  (" R@ _SCHT+ SDSP-OPERANDS$ DROP SACT-SCRIPT-NAME$ R@ _SCHT+ S" )" R> _SCHT+ ;

\ Its code, by engine, id and version.
: _SCHS-CODE+  ( s t -- )
    >R _SCHS.REQUEST @ SDSP-OPERANDS$ DROP
    DUP SACT-SR.ENGINE @ PPOL-ENGINE$ R@ _SCHT+ S"  " R@ _SCHT+
    DUP SACT-SCRIPT-CODE$ R@ _SCHT+ S" , version " R@ _SCHT+
    SACT-SR.VERSION @ NUM>STR R> _SCHT+ ;

\ Its budgets, in the catalog's words.
: _SCHS-SCRIPT-LIMITS+  ( request t -- )
    >R SDSP-OPERANDS$ DROP ['] _SCHT+ R> SACT-SAY-SCRIPT ;

\ Operation _SCHS.OP of those it holds, in Desk's words.
: _SCHS-HELD+  ( s t -- )
    >R DUP _SCHS.REQUEST @ OVER _SCHS.OP @ ['] _SCHT+ R> 4 ROLL _SCHS.BROKER @
    SBRK-SAY-HELD DROP ;

\ The text of the approval's ROW.  A request the approval forgot has no
\ rows, so no row's text is asked for.
: _SCHS-BODY$  ( row s -- address length )
    >R
    DUP _SCHS-R-HELD < 0= IF
        _SCHS-R-HELD - R@ _SCHS.OP ! R@ ['] _SCHS-HELD+ R> _SCHS.TEXT _SCHT-COMPOSE EXIT
    THEN
    CASE
        -1 OF R@ ['] _SCHS-NOTE+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
         0 OF R@ _SCHS.REQUEST @ SDSP-TITLE$ ENDOF
         1 OF R@ _SCHS.REQUEST @ SDSP-TRIGGER$ ENDOF
         2 OF R@ _SCHS.REQUEST @ ['] _SCHS-MODEL+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
         3 OF R@ _SCHS.REQUEST @ SDSP-OPERANDS$ DROP SACT-PROVIDER$ ENDOF
         4 OF R@ _SCHS.REQUEST @ ['] _SCHS-LIMITS+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
         5 OF R@ ['] _SCHS-DOCUMENT+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
         6 OF R@ _SCHS.REQUEST @ SDSP-OPERANDS$ DROP SACT-PROMPT$ ENDOF
        _SCHS-R-SCRIPT OF R@ ['] _SCHS-SCRIPT+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
        _SCHS-R-CODE OF R@ ['] _SCHS-CODE+ R@ _SCHS.TEXT _SCHT-COMPOSE ENDOF
        _SCHS-R-WHEN OF R@ _SCHS.REQUEST @ SDSP-TRIGGER$ ENDOF
        _SCHS-R-LIMITS OF
            R@ _SCHS.REQUEST @ ['] _SCHS-SCRIPT-LIMITS+ R@ _SCHS.TEXT _SCHT-COMPOSE
        ENDOF
        >R 0 0 R>
    ENDCASE
    R> DROP ;

: _SCHS-APPROVE-KEY  ( index widget -- key ) DROP 1+ ;

: _SCHS-APPROVE-FIELD  ( index column widget -- address length )
    LST-CONTEXT@ >R
    SWAP R@ _SCHS-APPROVE-ROW SWAP
    IF R> _SCHS-BODY$ ELSE R> _SCHS-HEAD$ THEN ;

\ Whether the approval still waits: the broker's oldest approval
\ awaiting an answer is still the one shown.  Its request, which the
\ broker may have moved, is taken again, or forgotten.
: _SCHS-ASKING?  ( s -- flag )
    DUP _SCHS.BROKER @ SBRK-ASKING                   ( s id request )
    OVER 3 PICK _SCHS.ASK-ID @ = OVER 0<> AND IF
        NIP SWAP _SCHS.REQUEST ! -1 EXIT
    THEN
    2DROP 0 SWAP _SCHS.REQUEST ! 0 ;

\ The status the approval shows.
: _SCHS-APPROVE-STATUS  ( s -- )
    DUP _SCHS-ALLOWABLE? 0= IF S" This cannot be allowed" ROT _SCHS-SAY EXIT THEN
    DUP _SCHS.READ @ 0= IF S" Read it to the end to allow it" ROT _SCHS-SAY EXIT THEN
    DUP _SCHS-SCRIPT? IF S" A allows it to run on its triggers" ROT _SCHS-SAY EXIT THEN
    S" A allows it to run when it is due" ROT _SCHS-SAY ;

\ The approval's rows; none once it no longer waits.
: _SCHS-APPROVE-N  ( s -- n )
    DUP _SCHS.REQUEST @ 0= IF DROP 0 EXIT THEN
    DUP _SCHS-SCRIPT? IF
        4 OVER _SCHS.HELD @ + SWAP _SCHS-NOTE? IF 1+ THEN EXIT
    THEN
    6 OVER _SCHS-NOTE? IF 1+ THEN SWAP _SCHS-LOCATOR IF 1+ THEN ;

\ Gives the list N rows, its view at the top: a log's rows would show its
\ end, and an approval would seem read before its top was shown.
: _SCHS-ROWS!  ( n s -- )
    _SCHS.LIST @ ?DUP IF TUCK LST-ROWS! 0 SWAP LST-SCROLL-SET ELSE DROP THEN ;

: _SCHS-APPROVE-SERVICE  ( now s -- close? )
    DUP _SCHS-ASKING? 0= IF 2DROP -1 EXIT THEN
    DUP _SCHS.CHOICE @ ?DUP 0= IF 2DROP 0 EXIT THEN
    0 2 PICK _SCHS.CHOICE !
    _SCHS-C-ALLOW <> IF
        DUP _SCHS.ASK-ID @ 0 3 PICK 3 PICK _SCHS.BROKER @ SBRK-ANSWER DROP
        2DROP -1 EXIT
    THEN
    DUP _SCHS.READ @ 0= IF NIP _SCHS-APPROVE-STATUS 0 EXIT THEN
    \ The agent, or the script, may have changed since the approval opened.
    DUP _SCHS.REQUEST @ OVER _SCHS.BROKER @ SBRK-VET OVER _SCHS.REASON !
    DUP _SCHS-ALLOWABLE? 0= IF
        DUP _SCHS-APPROVE-N OVER _SCHS-ROWS! 0 OVER _SCHS.READ !
        NIP _SCHS-APPROVE-STATUS 0 EXIT
    THEN
    DUP _SCHS.ASK-ID @ -1 3 PICK 3 PICK _SCHS.BROKER @ SBRK-ANSWER
    ?DUP IF
        _SCHS-WHY$ S" Not allowed: " 2SWAP 4 PICK _SCHS-SAY2 2DROP 0 EXIT
    THEN
    2DROP -1 ;

\ =====================================================================
\  The permissions
\ =====================================================================

: _SCHS-STORE  ( s -- store ) _SCHS.BROKER @ SBRK-STORE ;

: _SCHS-READY?  ( s -- flag )
    DUP _SCHS.BROKER @ SBRK-VALID? 0= IF DROP 0 EXIT THEN
    _SCHS-STORE SPERM-STATE@ SPERM-READY = ;

: _SCHS-PERMS-N  ( s -- n )
    DUP _SCHS-READY? IF _SCHS-STORE SPERM-COUNT@ ELSE DROP 0 THEN ;

\ The permission row INDEX shows, or 0.
: _SCHS-PERM  ( index s -- permission|0 )
    OVER 0< OVER _SCHS-PERMS-N 3 PICK > 0= OR IF 2DROP 0 EXIT THEN
    _SCHS-STORE SPERM-NTH ;

\ "Granted WHEN; LIMITS", the limits as its action has them.
: _SCHS-PERMISSION+  ( permission t -- )
    >R S" Granted " R@ _SCHT+
    DUP SPERM-P.GRANTED @ R@ _SCHT-WHEN+
    S" ; " R@ _SCHT+
    DUP SPERM-P.ACTION @ OVER SPERM-P.TIME @ 2 PICK SPERM-P.DISCLOSURE @
    3 PICK SPERM-P.OUTPUT @ ['] _SCHT+ R> SACT-SAY-GRANT DROP ;

\ A permission's schedule's title, as the source that holds the broker's
\ client names it.
: _SCHS-TITLE$  ( permission s -- address length )
    >R SPERM-P.SCHEDULE R@ _SCHS.LABEL-CTX @ R> _SCHS.LABEL-XT @
    ?DUP IF EXECUTE ELSE 2DROP 0 0 THEN
    DUP 0= IF 2DROP S" A schedule its source no longer has" THEN ;

\ A permission's key: its serial, which never moves.
: _SCHS-PERMS-KEY  ( index widget -- key )
    LST-CONTEXT@ _SCHS-PERM ?DUP IF SPERM-P.SERIAL @ ELSE 1 THEN ;

: _SCHS-PERMS-FIELD  ( index column widget -- address length )
    LST-CONTEXT@ >R SWAP R@ _SCHS-PERM ?DUP 0= IF DROP R> DROP 0 0 EXIT THEN
    SWAP IF ['] _SCHS-PERMISSION+ R> _SCHS.TEXT _SCHT-COMPOSE EXIT THEN
    R> _SCHS-TITLE$ ;

\ The status the permissions open with.
: _SCHS-PERMS-STATUS  ( s -- )
    DUP _SCHS-READY? 0= IF S" The permissions cannot be read" ROT _SCHS-SAY EXIT THEN
    DUP _SCHS-PERMS-N 0= IF S" No scheduled run has been allowed" ROT _SCHS-SAY EXIT THEN
    S" " ROT _SCHS-SAY ;

\ Revokes the permission the user chose, by a copy of its RID: revoking
\ removes the record.
\ A revoke removed a row or changed what one shows; the list keeps its
\ place as far as its rows allow.
: _SCHS-PERMS-CHANGED  ( s -- )
    DUP _SCHS.LIST @ ?DUP 0= IF DROP EXIT THEN
    >R _SCHS-PERMS-N R@ LST-RECOUNT R> LST-REFRESH ;

: _SCHS-PERMS-SERVICE  ( now s -- close? )
    NIP
    DUP _SCHS.DONE @ IF DROP -1 EXIT THEN
    DUP _SCHS.CHOICE @ _SCHS-C-REVOKE <> IF DROP 0 EXIT THEN
    0 OVER _SCHS.CHOICE !
    DUP _SCHS.ROW @ OVER _SCHS-PERM ?DUP 0= IF DROP 0 EXIT THEN
    SPERM-P.RID OVER _SCHS.RID RID-COPY
    DUP _SCHS.RID OVER _SCHS.BROKER @ SBRK-REVOKE ?DUP IF
        _SCHS-WHY$ S" Not revoked: " 2SWAP 4 PICK _SCHS-SAY2
    ELSE
        S" Revoked; any run under it is cancelled" 2 PICK _SCHS-SAY
    THEN
    _SCHS-PERMS-CHANGED 0 ;

\ =====================================================================
\  The shutdown question
\ =====================================================================

: _SCHS-SHUTDOWN-KEY  ( index widget -- key ) DROP 1+ ;

: _SCHS-SHUTDOWN-FIELD  ( index column widget -- address length )
    2DROP IF S" Shut down" ELSE S" Keep running" THEN ;

: _SCHS-SHUTDOWN-OPENED  ( index widget -- )
    LST-CONTEXT@ SWAP IF _SCHS-C-SHUT-DOWN ELSE _SCHS-C-KEEP THEN
    SWAP _SCHS.CHOICE ! ;

\ Either answer closes the question; Shut down first runs Desk's word.
: _SCHS-SHUTDOWN-SERVICE  ( now s -- close? )
    NIP DUP _SCHS.CHOICE @ ?DUP 0= IF DROP 0 EXIT THEN
    0 2 PICK _SCHS.CHOICE !
    _SCHS-C-SHUT-DOWN = IF
        _SCHS.CONFIRM-XT @ ?DUP IF EXECUTE THEN
    ELSE
        DROP
    THEN
    -1 ;

\ =====================================================================
\  Overlay lifecycle
\ =====================================================================

: _SCHS-UIDL  ( -- a u )
    S" <uidl arrange=stack><dialog id=screen><label id=status/><label id=hint/><region id=rows/></dialog></uidl>" ;

\ The overlay's title, as text parts of T.
: _SCHS-TITLE+  ( s t -- )
    >R DUP _SCHS-SHUTDOWN? IF DROP S" Shut down Desk?" R> _SCHT+ EXIT THEN
    DUP _SCHS-APPROVE? 0= IF DROP S" Scheduled run permissions" R> _SCHT+ EXIT THEN
    DUP _SCHS-SCRIPT? IF DROP S" Approve a Practice script" R> _SCHT+ EXIT THEN
    S" Approve a scheduled " R@ _SCHT+ _SCHS-AGENT$ R@ _SCHT+ S"  run" R> _SCHT+ ;

\ Shows the title, once Desk has bound the overlay or whenever the title
\ shown is no longer current; without memory for it, it tries again.
: _SCHS-TITLE!  ( s -- )
    DUP _SCHS.TITLED @ IF DROP EXIT THEN
    DUP _SCHS.E-SCREEN @ 0= IF DROP EXIT THEN
    >R R@ ['] _SCHS-TITLE+ R@ _SCHS.TEXT _SCHT-COMPOSE
    DUP 0= IF 2DROP R> DROP EXIT THEN
    R@ _SCHS.E-SCREEN @ -ROT S" title" 2SWAP UTUI-SET-ATTR
    -1 R> _SCHS.TITLED ! ;

: _SCHS-HINT$  ( s -- a u )
    DUP _SCHS-SHUTDOWN? IF DROP S" Up/Down choose  Enter answer  Esc keep running" EXIT THEN
    DUP _SCHS-APPROVE? 0= IF DROP S" Up/Down choose  R revoke  Esc close" EXIT THEN
    _SCHS-ALLOWABLE? IF
        S" Up/Down/PgUp/PgDn read  A allow  R or Esc refuse"
    ELSE
        S" Up/Down/PgUp/PgDn read  R or Esc refuse"
    THEN ;

CREATE _SCHS-COLUMNS 2 LST-COLUMN-SIZE * ALLOT

: _SCHS-COLUMNS-INIT  ( -- )
    _SCHS-COLUMNS 2 LST-COLUMN-SIZE * 0 FILL
    LST-TEXT-COLUMN _SCHS-COLUMNS LST-COLUMN-KIND + !
    _SCHS-COLUMNS LST-COLUMN-SIZE +
        LST-TEXT-COLUMN OVER LST-COLUMN-KIND + !
        LST-COLUMN-WRAP SWAP LST-COLUMN-FLAGS + ! ;

: _SCHS-ROW-N  ( s -- n )
    DUP _SCHS-SHUTDOWN? IF DROP 2 EXIT THEN
    DUP _SCHS-APPROVE? IF _SCHS-APPROVE-N EXIT THEN
    _SCHS-PERMS-N ;

: _SCHS-STYLE-ALL  ( s -- )
    _SCHS.STYLE @ ?DUP IF UTUI-EACH-ELEM THEN ;

\ Activation runs with the overlay's UIDL context current, before each of
\ its events, ticks and paints.  It keeps the request, the style, the
\ title, the rows, the hint and the status line current.
: _SCHS-ACTIVATE  ( instance -- )
    CINST-STATE >R
    R@ _SCHS-APPROVE? IF R@ _SCHS-ASKING? DROP THEN
    R@ _SCHS-STYLE-ALL
    R@ _SCHS-TITLE!
    R@ _SCHS.LIST @ ?DUP IF
        R@ _SCHS-ROW-N SWAP LST-COUNT OVER <> IF R@ _SCHS-ROWS! ELSE DROP THEN
    THEN
    R@ _SCHS.E-HINT @ ?DUP IF S" text" R@ _SCHS-HINT$ UTUI-SET-ATTR THEN
    R@ _SCHS.SHOWN @ 0= IF
        -1 R@ _SCHS.SHOWN !
        R@ _SCHS.E-STATUS @ ?DUP IF
            S" text" R@ _SCHS.STATUS _SCHT$ UTUI-SET-ATTR
        THEN
    THEN
    R> DROP ;

\ An approval whose view shows its last line has been read, for good.
: _SCHS-SEEN  ( s -- )
    DUP _SCHS-APPROVE? 0= IF DROP EXIT THEN
    DUP _SCHS.READ @ IF DROP EXIT THEN
    DUP _SCHS.LIST @ ?DUP 0= IF DROP EXIT THEN
    DUP LST-COUNT 0= IF 2DROP EXIT THEN
    LST-SCROLL-INFO + > IF DROP EXIT THEN
    -1 OVER _SCHS.READ !
    _SCHS-APPROVE-STATUS ;

\ After the overlay is drawn, at the size it is shown at.
: _SCHS-PAINT  ( instance -- ) CINST-STATE _SCHS-SEEN ;

: _SCHS-INIT  ( instance kind -- )
    SWAP CINST-STATE >R
    R@ _SCHS-SIZE 0 FILL
    R@ _SCHS.KIND !
    -1 R@ _SCHS.SHOWN !
    S" status" UTUI-BY-ID R@ _SCHS.E-STATUS !
    S" hint" UTUI-BY-ID R@ _SCHS.E-HINT !
    S" screen" UTUI-BY-ID R@ _SCHS.E-SCREEN !
    S" rows" UTUI-BY-ID DUP R@ _SCHS.E-LIST ! 0= IF R> DROP EXIT THEN
    R@ _SCHS.E-LIST @ UTUI-ELEM-RGN RGN-NEW DUP R@ _SCHS.LIST-RGN !
    R@ _SCHS-SHUTDOWN? IF
        ['] _SCHS-SHUTDOWN-KEY ['] _SCHS-SHUTDOWN-FIELD LST-NEW
        ['] _SCHS-SHUTDOWN-OPENED OVER LST-ON-OPEN
        DUP R@ _SCHS.LIST !
        _SCHS-COLUMNS 1 ROT LST-COLUMNS!
    ELSE
        R@ _SCHS-APPROVE? IF
            ['] _SCHS-APPROVE-KEY ['] _SCHS-APPROVE-FIELD LST-NEW
            LST-CARDS LST-LOG OR LST-UNTRUSTED OR
        ELSE
            ['] _SCHS-PERMS-KEY ['] _SCHS-PERMS-FIELD LST-NEW
            LST-CARDS LST-UNTRUSTED OR
        THEN
        OVER LST-MODE!
        DUP R@ _SCHS.LIST !
        _SCHS-COLUMNS 2 ROT LST-COLUMNS!
    THEN
    R@ R@ _SCHS.LIST @ LST-CONTEXT!
    R@ _SCHS.LIST @ R@ _SCHS.E-LIST @ UTUI-WIDGET-SET
    R@ _SCHS.E-LIST @ UTUI-FOCUS!
    R> DROP ;

: _SCHS-APPROVE-INIT  ( instance -- ) _SCHS-K-APPROVE _SCHS-INIT ;
: _SCHS-PERMS-INIT  ( instance -- ) _SCHS-K-PERMS _SCHS-INIT ;
: _SCHS-SHUTDOWN-INIT  ( instance -- ) _SCHS-K-SHUTDOWN _SCHS-INIT ;

: _SCHS-SHUTDOWN  ( instance -- )
    CINST-STATE >R
    R@ _SCHS.E-LIST @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    R@ _SCHS.LIST @ ?DUP IF LST-FREE THEN
    R@ _SCHS.LIST-RGN @ ?DUP IF RGN-FREE THEN
    R@ _SCHS.TEXT _SCHT-FREE
    R@ _SCHS.STATUS _SCHT-FREE
    R> _SCHS-SIZE 0 FILL ;

: _SCHS-EV-TYPE  ( ev -- type ) @ ;
: _SCHS-EV-CODE  ( ev -- code ) 8 + @ ;
: _SCHS-EV-PLAIN?  ( ev -- flag )
    16 + @ KEY-MOD-CTRL KEY-MOD-ALT OR AND 0= ;

\ Escape refuses the approval, closes the permissions and keeps Desk
\ running.  In the approval, A allows and R refuses; in the permissions,
\ R revokes the selected one.  Every other key goes to the list.
: _SCHS-EVENT  ( ev instance -- handled? )
    CINST-STATE >R
    DUP _SCHS-EV-TYPE KEY-T-SPECIAL = IF
        DUP _SCHS-EV-CODE KEY-ESC = IF
            DROP
            R@ _SCHS-SHUTDOWN? IF _SCHS-C-KEEP R> _SCHS.CHOICE ! -1 EXIT THEN
            R@ _SCHS-APPROVE? IF
                _SCHS-C-REFUSE R@ _SCHS.CHOICE !
            ELSE
                -1 R@ _SCHS.DONE !
            THEN
            R> DROP -1 EXIT
        THEN
    THEN
    R@ _SCHS-SHUTDOWN? IF DROP R> DROP 0 EXIT THEN
    DUP _SCHS-EV-TYPE KEY-T-CHAR = OVER _SCHS-EV-PLAIN? AND IF
        DUP _SCHS-EV-CODE 32 OR
        R@ _SCHS-APPROVE? IF
            DUP [CHAR] a = IF 2DROP _SCHS-C-ALLOW R> _SCHS.CHOICE ! -1 EXIT THEN
            [CHAR] r = IF DROP _SCHS-C-REFUSE R> _SCHS.CHOICE ! -1 EXIT THEN
        ELSE
            [CHAR] r = IF
                DROP _SCHS-C-REVOKE R@ _SCHS.CHOICE !
                R@ _SCHS.LIST @ ?DUP IF LST-SELECTED ELSE -1 THEN
                R> _SCHS.ROW ! -1 EXIT
            THEN
        THEN
    THEN
    DROP R> DROP 0 ;

\ =====================================================================
\  Descriptors and Desk's interface
\ =====================================================================

CREATE SCHS-APPROVE-DESC APP-DESC ALLOT
CREATE SCHS-PERMS-DESC APP-DESC ALLOT
CREATE SCHS-SHUTDOWN-DESC APP-DESC ALLOT
CREATE _SCHS-APPROVE-COMP COMP-DESC ALLOT
CREATE _SCHS-PERMS-COMP COMP-DESC ALLOT
CREATE _SCHS-SHUTDOWN-COMP COMP-DESC ALLOT

: _SCHS-DESC!  ( init-xt title-a title-u id-a id-u comp desc -- )
    >R
    DUP COMP-DESC-INIT
    TUCK COMP.ID-U ! TUCK COMP.ID-A !
    S" 1.0.0" 2 PICK COMP.VERSION-U ! OVER COMP.VERSION-A !
    _SCHS-SIZE OVER COMP.STATE-SIZE !
    R@ APP-DESC-INIT
    R@ APP.COMP-DESC !
    R@ APP.TITLE-U ! R@ APP.TITLE-A !
    R@ APP.INIT-XT !
    ['] _SCHS-SHUTDOWN R@ APP.SHUTDOWN-XT !
    ['] _SCHS-ACTIVATE R@ APP.ACTIVATE-XT !
    ['] _SCHS-EVENT R@ APP.EVENT-XT !
    ['] _SCHS-PAINT R@ APP.PAINT-XT !
    _SCHS-UIDL R@ APP.UIDL-U ! R> APP.UIDL-A ! ;

: _SCHS-SETUP  ( -- )
    _SCHS-COLUMNS-INIT
    ['] _SCHS-APPROVE-INIT S" Approve a run"
        S" org.akashic.desk.schedule-approval" _SCHS-APPROVE-COMP
        SCHS-APPROVE-DESC _SCHS-DESC!
    ['] _SCHS-PERMS-INIT S" Run permissions"
        S" org.akashic.desk.schedule-permissions" _SCHS-PERMS-COMP
        SCHS-PERMS-DESC _SCHS-DESC!
    ['] _SCHS-SHUTDOWN-INIT S" Shut down"
        S" org.akashic.desk.schedule-shutdown" _SCHS-SHUTDOWN-COMP
        SCHS-SHUTDOWN-DESC _SCHS-DESC! ;

_SCHS-SETUP

: SCHS-OVERLAY?  ( desc -- flag )
    DUP SCHS-APPROVE-DESC = OVER SCHS-PERMS-DESC = OR
    SWAP SCHS-SHUTDOWN-DESC = OR ;

\ The centred box an overlay of DESC takes, its dialog's: the shutdown
\ question's frame, with the title on its top edge, its status and hint
\ lines, and its two rows and a spare one; another as tall as the screen
\ allows less the taskbar and a row each side; each as wide as a reading
\ column.
: SCHS-BOX  ( desc -- row col h w )
    SCHS-SHUTDOWN-DESC = IF 7 ELSE SCR-H 3 - 6 MAX THEN
    SCR-W 4 - 76 MIN DUP 24 < IF DROP SCR-W 2 - THEN
    OVER SCR-H SWAP - 1- 2 / 0 MAX
    OVER SCR-W SWAP - 2 / 0 MAX
    2SWAP ;

\ Binds a launched approval to the broker's approval ID.  NAME is what
\ the approval calls the Practice's agent, which it borrows while it is
\ open, or empty for "agent".  STYLE-XT ( elem -- ) styles each element,
\ or is 0.  Why the agent could not run it is asked once here, and again
\ as it is allowed.
: SCHS-APPROVE-BIND  ( id broker name-a name-u style-xt instance -- )
    CINST-STATE >R
    R@ _SCHS.STYLE ! R@ _SCHS.AGENT-U ! R@ _SCHS.AGENT-A !
    R@ _SCHS.BROKER ! R@ _SCHS.ASK-ID !
    0 R@ _SCHS.READ ! 0 R@ _SCHS.TITLED !
    R@ _SCHS-ASKING? IF
        R@ _SCHS.REQUEST @ R@ _SCHS.BROKER @ SBRK-VET R@ _SCHS.REASON !
    THEN
    R@ _SCHS-COUNT-HELD
    R@ _SCHS-DESCRIBE
    R@ _SCHS-ROW-N R@ _SCHS-ROWS!
    R> _SCHS-APPROVE-STATUS ;

\ Binds a launched permissions list to the broker.  LABEL-XT ( rid
\ context -- address length ) names a permission's schedule, or gives
\ 0 0 for one it does not know.
: SCHS-PERMS-BIND  ( broker label-xt label-context style-xt instance -- )
    CINST-STATE >R
    R@ _SCHS.STYLE ! R@ _SCHS.LABEL-CTX ! R@ _SCHS.LABEL-XT ! R@ _SCHS.BROKER !
    R@ _SCHS-ROW-N R@ _SCHS-ROWS!
    R> _SCHS-PERMS-STATUS ;

\ What is in flight as the shutdown question opens.
1 CONSTANT _SCHS-F-AGENT
2 CONSTANT _SCHS-F-SCRIPT

\ Asks the broker what is in flight: an agent's run, a script's, both.
: _SCHS-FLIGHT!  ( s -- )
    >R SACT-AGENT-RUN R@ _SCHS.BROKER @ SBRK-IN-FLIGHT _SCHS-F-AGENT AND
    SACT-SCRIPT-RUN R@ _SCHS.BROKER @ SBRK-IN-FLIGHT _SCHS-F-SCRIPT AND OR
    R> _SCHS.FLIGHT ! ;

\ The shutdown question, as text parts of T: it names what is in
\ flight, an agent's run, a script's run or both.
: _SCHS-SHUTDOWN-ASK+  ( s t -- )
    >R DUP _SCHS.FLIGHT @
    DUP _SCHS-F-AGENT AND IF
        S" A scheduled " R@ _SCHT+ OVER _SCHS-AGENT$ R@ _SCHT+ S"  run" R@ _SCHT+
        _SCHS-F-SCRIPT AND IF
            S"  and a Practice script's run are in progress or waiting. Shut down anyway? They will be cancelled."
        ELSE
            S"  is in progress or waiting. Shut down anyway? It will be cancelled."
        THEN
        R> _SCHT+ DROP EXIT
    THEN
    _SCHS-F-SCRIPT AND IF
        S" A Practice script's run is in progress or waiting. Shut down anyway? It will be cancelled."
    ELSE
        S" A scheduled run is in progress or waiting. Shut down anyway? It will be cancelled."
    THEN
    R> _SCHT+ DROP ;

\ Sets the status line to the shutdown question, or leaves it empty when
\ there is no memory for it.
: _SCHS-SHUTDOWN-SAY  ( s -- )
    >R R@ ['] _SCHS-SHUTDOWN-ASK+ R@ _SCHS.STATUS _SCHT-COMPOSE NIP 0= IF
        0 R@ _SCHS.STATUS _SCHT.LEN !
    THEN
    0 R> _SCHS.SHOWN ! ;

\ Binds a launched shutdown question.  CONFIRM-XT ( -- ) runs when the
\ user chooses Shut down.  The broker says what is in flight, once, as
\ the question opens.  NAME is what the question calls the Practice's
\ agent, as for an approval.
: SCHS-SHUTDOWN-BIND  ( confirm-xt broker name-a name-u style-xt instance -- )
    CINST-STATE >R
    R@ _SCHS.STYLE ! R@ _SCHS.AGENT-U ! R@ _SCHS.AGENT-A ! R@ _SCHS.BROKER !
    R@ _SCHS.CONFIRM-XT !
    R@ _SCHS-FLIGHT!
    R@ _SCHS-ROW-N R@ _SCHS-ROWS!
    R> _SCHS-SHUTDOWN-SAY ;

\ Carries out what the user chose and says whether Desk should close the
\ overlay.  NOW is the wall clock in milliseconds, or -1 while it is not
\ set, for a permission granted.  Desk calls it after the host dispatches
\ each key and on each tick, never from inside the overlay's callbacks.
: SCHS-SERVICE  ( now instance -- close? )
    CINST-STATE DUP _SCHS-SHUTDOWN? IF _SCHS-SHUTDOWN-SERVICE EXIT THEN
    DUP _SCHS-APPROVE? IF _SCHS-APPROVE-SERVICE EXIT THEN
    _SCHS-PERMS-SERVICE ;
