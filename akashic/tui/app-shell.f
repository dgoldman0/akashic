\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  app-shell.f — Applet Host Runtime
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: ASHELL- / _ASHELL-
\  Depends on: akashic-tui-term-init, akashic-tui-keys,
\              akashic-tui-screen, akashic-tui-region,
\              akashic-tui-draw, akashic-tui-uidl-tui,
\              akashic-tui-focus
\
\  Runtime host for APPLETS (app-desc.f descriptors).  Owns the
\  terminal, event loop, paint cycle, and UIDL integration.
\  Applets provide passive callbacks; the shell drives everything.
\
\  This is the applet-side counterpart to app.f (standalone apps).
\  Standalone apps own their own terminal via app.f → APP-RUN.
\  Applets are hosted here — one at a time via ASHELL-RUN, or
\  many at a time via desk.f which is itself an applet.
\
\  Both paths share terminal primitives from term-init.f
\  (APP-INIT / APP-SHUTDOWN / APP-TITLE!), but this file does
\  NOT depend on app.f.
\
\  Lifecycle:
\    1. Terminal init (APP-INIT)
\    2. Optional terminal owner negotiation
\    3. Root region created
\    4. UIDL document loaded (if provided)
\    5. App init callback
\    6. Initial paint + flush
\    7. Non-blocking event loop:
\       a. Service the optional owner, then poll its normalized input or
\          fall back to KEY-POLL
\       b. Drain deferred actions
\       c. Timer tick → app tick
\       d. Paint: UTUI-PAINT + app paint → SCR-FLUSH
\       e. IDLE-UNTIL the next deadline when the pass did nothing
\       f. YIELD?
\       Each pass checks core 0's two stacks at its start and after each
\       of its phases (§11b).
\    8. Retained UIDL and bounded descriptor quiesce
\    9. Synchronized optional-owner close
\   10. App shutdown, UIDL detach, and terminal release
\
\  Public API:
\    ASHELL-RUN       ( desc -- )      Main entry (blocks until quit)
\    ASHELL-QUIT      ( -- )           Signal event loop to exit
\    ASHELL-DIRTY!    ( -- )           Request repaint next frame
\    ASHELL-REGION    ( -- rgn )       Root region
\    ASHELL-TICK-MS!  ( ms -- )        Set tick interval (default 50)
\    ASHELL-POST      ( xt -- status ) Enqueue deferred action
\    ASHELL-NOTICE    ( addr u ms severity -- )  Show a notice
\    ASHELL-TOAST     ( addr u ms -- ) Show a neutral notice
\    ASHELL-TOAST-WARNING / ASHELL-TOAST-ERROR ( addr u ms -- )
\                                      Show a warning or a failure
\    ASHELL-NOTICE-CAPTURE ( dst cap -- bytes status )  The notice a
\                                      paint shows, as a UDLG model
\    ASHELL-UIDL?     ( -- flag )      Is a UIDL document loaded?
\    ASHELL-DESC      ( -- desc )      Current app descriptor
\    ASHELL-ACTIVE-CTX ( -- uctx )     Active child UIDL context
\    ASHELL-CTX-FORGET ( uctx -- )     Forget a matching active context
\    ASHELL-CTX-SWITCH ( uctx -- )     Switch the unique live child context
\    ASHELL-CTX-SAVE   ( uctx -- )     Save the exact active child context
\    ASHELL-PAINT-CHILD ( uctx rgn has-uidl desc instance -- )
\                                      Paint one context-local child
\    ASHELL-FREE-UIDL-BUF ( buf -- )   Release ASHELL-LOAD-UIDL storage
\    ASHELL-REQUEST-CLOSE ( reason -- decision )  Negotiate a close
\    ASHELL-TERMINAL-INIT ( context preflight-xt acquire-xt service-xt
\                            poll-xt close-xt pending-xt held-xt
\                            deadline-xt owner -- status )
\    ASHELL-TERMINAL! ( owner -- status )  Configure optional ownership
\    ASHELL-TERMINAL-RELEASE-CHECK ( owner -- status )
\                                             Read-only release eligibility
\    ASHELL-TERMINAL-RELEASE ( owner -- status )  Exact idle release
\    ASHELL-TERMINAL-QUARANTINED? ( -- flag )  Live shell quarantined
\    ASHELL-PAINT-PENDING? ( -- flag )  A paint is due or still going out
\    ASHELL-STACK-FAULTS ( -- addr )   How many stack checks have found a
\                                      difference since boot (§11b)
\    ASHELL-STACK-PHASE ( -- c-addr u )  The first difference's phase
\    ASHELL-STACK-DATA ( -- addr )     Its change in data-stack cells
\    ASHELL-STACK-RETURN ( -- addr )   Its change in return-stack cells
\    ASHELL-STACK-E-LOST ( -- -3212 )  A run's code when a phase took
\                                      stack cells the shell owns
\
\  Hard-gate failure preserves the whole live shell for an externally proven
\  attachment hard-reset/drain plus fresh module/image initialization.  No
\  in-process shell retry or owner release clears that quarantine.  When the
\  dependent gates succeed, APP-SHUTDOWN's ANSI restoration runs only after
\  the optional owner has proved the byte stream safe.
\ =================================================================

PROVIDED akashic-tui-app-shell

REQUIRE cogs/term-init.f
REQUIRE keys.f
REQUIRE screen.f
REQUIRE region.f
REQUIRE draw.f
REQUIRE ../text/cell-width.f
REQUIRE ../text/grapheme.f
REQUIRE ../text/bidi.f
REQUIRE focus.f
REQUIRE uidl-tui.f
REQUIRE dialog-model.f
REQUIRE ../utils/term.f
REQUIRE app-desc.f
REQUIRE ../utils/fs/vfs.f
REQUIRE ../interop/place-resource.f

CREATE _ASHELL-OWNED-START
VARIABLE _ASHELL-OWNED-LIMIT
0 _ASHELL-OWNED-LIMIT !

: ASHELL-STORAGE-DISJOINT? ( a u -- flag )
    DUP 0< IF 2DROP FALSE EXIT THEN
    DUP 0= IF 2DROP TRUE EXIT THEN
    OVER 0= IF 2DROP FALSE EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP FALSE EXIT THEN
    _ASHELL-OWNED-START _ASHELL-OWNED-LIMIT @ _ASHELL-OWNED-START -
        MSPAN-OVERLAP? 0= ;

\ =====================================================================
\  §1 — Context Switch & Child Painting  (browser API)
\ =====================================================================
\
\  UCTX-ALLOC / UCTX-FREE / UCTX-SAVE / UCTX-RESTORE / UCTX-CLEAR /
\  UCTX-LIVE? / UCTX-LIVE-DISOWN
\  are defined in uidl-tui.f §18b (which owns the private variables
\  they serialise).  The shell uses only the public API.

VARIABLE _ASHELL-ACTIVE-CTX   \ currently active UCTX buffer (0 = none)
0 _ASHELL-ACTIVE-CTX !
-3209 CONSTANT ASHELL-CTX-E-AUTHORITY

\ ASHELL-ACTIVE-CTX ( -- uctx )
\   Return the currently active UIDL context, or 0 when no child context
\   is active.  Hosts use this to preserve context identity without
\   reaching into shell-private state.
: ASHELL-ACTIVE-CTX  ( -- uctx )
    _ASHELL-ACTIVE-CTX @ ;

\ ASHELL-CTX-FORGET ( uctx -- )
\   Clear the shell's active-context identity only when it still names
\   uctx.  This does not save, restore, or free the context.
: ASHELL-CTX-FORGET  ( uctx -- )
    DUP 0= IF DROP EXIT THEN
    DUP _ASHELL-ACTIVE-CTX @ = IF
        DUP UCTX-LIVE? IF
            DROP ASHELL-CTX-E-AUTHORITY THROW
        THEN
        0 _ASHELL-ACTIVE-CTX !
    THEN
    DROP ;

\ ASHELL-CTX-SWITCH ( uctx -- )
\   Save the current UIDL context (if any), then restore the given
\   context.  Pass 0 to deactivate without loading a new context.
: ASHELL-CTX-SWITCH  ( uctx -- )
    DUP _ASHELL-ACTIVE-CTX @ = IF
        DUP UCTX-LIVE? IF DROP EXIT THEN
        DROP ASHELL-CTX-E-AUTHORITY THROW
    THEN
    _ASHELL-ACTIVE-CTX @ ?DUP IF
        UCTX-SAVE
        UCTX-LIVE-DISOWN
    THEN
    0 _ASHELL-ACTIVE-CTX !
    DUP ?DUP IF UCTX-RESTORE THEN
    _ASHELL-ACTIVE-CTX ! ;

\ _ASHELL-OWN-UIDL? ( -- flag )
\   The UIDL globals are the shell application's own: no child context is
\   restored over them.  A child's context stays current after the child
\   paints or is captured, so its dialog is then in the globals; that
\   dialog is its host's to run, and the shell must not take it as its own
\   application's.
: _ASHELL-OWN-UIDL?  ( -- flag )  _ASHELL-ACTIVE-CTX @ 0= ;

\ ASHELL-CTX-SAVE ( uctx -- )
\   Force-save the current globals into uctx.  Used when a sub-app
\   event handler has mutated state and the caller wants to persist
\   the changes before returning (no switch happens).
: ASHELL-CTX-SAVE  ( uctx -- )
    ?DUP IF
        DUP _ASHELL-ACTIVE-CTX @ <> IF
            DROP ASHELL-CTX-E-AUTHORITY THROW
        THEN
        UCTX-SAVE
    THEN ;

\ ASHELL-PAINT-CHILD ( uctx rgn has-uidl desc instance -- )
\   The browser's per-child paint primitive.  Context-switches to
\   uctx, sets the region, calls UTUI-PAINT (if has-uidl), then
\   calls the app descriptor's paint callback (if any).  Projection observes
\   the same active UCTX only after that ordinary child draw is complete.
VARIABLE _ASPC-HAS-UIDL
VARIABLE _ASPC-DESC
VARIABLE _ASPC-INST
VARIABLE _ASPC-INVALIDATE

: _ASPC-DRAW-BODY  ( -- )
    _ASPC-DESC @ APP.ACTIVATE-XT @ ?DUP IF
        _ASPC-INST @ SWAP EXECUTE
    THEN
    _ASPC-HAS-UIDL @ IF
        _ASPC-INVALIDATE @ IF UTUI-INVALIDATE THEN
        UTUI-PAINT
    THEN
    _ASPC-DESC @ APP.PAINT-XT @ ?DUP IF
        _ASPC-INST @ SWAP EXECUTE
    THEN
    \ A dialog the child shows is its context's, over everything it paints.
    _ASPC-HAS-UIDL @ IF DLG-HOST-PAINT THEN ;

\ The widgets a paint changes ask for no paint pass of their own.
: _ASPC-PAINT  ( -- )  ['] _ASPC-DRAW-BODY UTUI-PAINTING ;

: _ASHELL-PAINT-CHILD  ( uctx rgn has-uidl desc instance invalidate? -- )
    _ASPC-INVALIDATE !
    _ASPC-INST ! _ASPC-DESC ! _ASPC-HAS-UIDL !
    SWAP ASHELL-CTX-SWITCH
    ?DUP IF RGN-USE THEN
    _ASPC-HAS-UIDL @ IF
        ['] _ASPC-PAINT UTUI-DRAW-OBSERVE 0= IF
            UTUI-DRAW-COMPLETE
        THEN
    ELSE
        _ASPC-PAINT
    THEN
    0 _ASPC-INVALIDATE ! ;

: ASHELL-PAINT-CHILD  ( uctx rgn has-uidl desc instance -- )
    0 _ASHELL-PAINT-CHILD ;

\ ASHELL-REPAINT-CHILD ( uctx rgn has-uidl desc instance -- )
\   Paint a child completely, for one drawn over since its last paint.
: ASHELL-REPAINT-CHILD  ( uctx rgn has-uidl desc instance -- )
    -1 _ASHELL-PAINT-CHILD ;

\ =====================================================================
\  §1b — Optional Terminal Owner ABI
\ =====================================================================
\
\  app-shell has no dependency on any enhanced terminal.  A separately
\  loaded integration may configure this caller-owned descriptor before
\  ASHELL-RUN.  Callback contracts are:
\
\    preflight ( context -- status ansi-safe )
\    acquire   ( context -- status owns-stream )
\    service   ( context -- status owns-stream )
\    poll      ( event context -- status has-event )
\    close     ( reason context -- status owns-stream )
\    pending   ( context -- flag )
\    held      ( context -- flag )
\    deadline  ( context -- ms|-1 )
\
\  Acquire and close are bounded synchronous ownership boundaries.  Acquire
\  does not return while a negotiation byte could race application output;
\  close returns OK/FALSE only after ANSI is safe.  A lost owner returns
\  SESSION-LOST/TRUE and retains binary ownership until an external reset.
\  Pending is read-only and true while the owner holds work for its next
\  service or poll that no input interrupt announces; the event loop sleeps
\  only while it is false.  Held is read-only and true while the owner holds
\  the rest of an input event it has received, which its next polls give,
\  such as a scroll's further detents or a text's further characters; the
\  event loop paints only while it is false, so a paint shows the event whole.
\  Deadline is read-only: the next moment the owner must act without input,
\  such as a check that falls due while the screen is shown, or -1.  The
\  event loop wakes for it, as it does for the next tick.

 0 CONSTANT _ASHT-O-CONTEXT
 8 CONSTANT _ASHT-O-PREFLIGHT-XT
16 CONSTANT _ASHT-O-ACQUIRE-XT
24 CONSTANT _ASHT-O-SERVICE-XT
32 CONSTANT _ASHT-O-POLL-XT
40 CONSTANT _ASHT-O-CLOSE-XT
48 CONSTANT _ASHT-O-PENDING-XT
56 CONSTANT _ASHT-O-HELD-XT
64 CONSTANT _ASHT-O-DEADLINE-XT
72 CONSTANT _ASHT-O-MAGIC
80 CONSTANT ASHELL-TERMINAL-DESC-SIZE

HEX 4153485445524D01 CONSTANT _ASHT-MAGIC DECIMAL

: _ASHT.CONTEXT      ( owner -- field ) _ASHT-O-CONTEXT + ;
: _ASHT.PREFLIGHT-XT ( owner -- field ) _ASHT-O-PREFLIGHT-XT + ;
: _ASHT.ACQUIRE-XT   ( owner -- field ) _ASHT-O-ACQUIRE-XT + ;
: _ASHT.SERVICE-XT   ( owner -- field ) _ASHT-O-SERVICE-XT + ;
: _ASHT.POLL-XT      ( owner -- field ) _ASHT-O-POLL-XT + ;
: _ASHT.CLOSE-XT     ( owner -- field ) _ASHT-O-CLOSE-XT + ;
: _ASHT.PENDING-XT   ( owner -- field ) _ASHT-O-PENDING-XT + ;
: _ASHT.HELD-XT      ( owner -- field ) _ASHT-O-HELD-XT + ;
: _ASHT.DEADLINE-XT  ( owner -- field ) _ASHT-O-DEADLINE-XT + ;
: _ASHT.MAGIC        ( owner -- field ) _ASHT-O-MAGIC + ;

: ASHELL-TERMINAL-VALID?  ( owner -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP _ASHT.PREFLIGHT-XT @ 0<>
    OVER _ASHT.ACQUIRE-XT @ 0<> AND
    OVER _ASHT.SERVICE-XT @ 0<> AND
    OVER _ASHT.POLL-XT @ 0<> AND
    OVER _ASHT.CLOSE-XT @ 0<> AND
    OVER _ASHT.PENDING-XT @ 0<> AND
    OVER _ASHT.HELD-XT @ 0<> AND
    OVER _ASHT.DEADLINE-XT @ 0<> AND
    SWAP _ASHT.MAGIC @ _ASHT-MAGIC = AND ;

VARIABLE _ASHTI-OWNER
VARIABLE _ASHTI-CONTEXT
VARIABLE _ASHTI-PREFLIGHT
VARIABLE _ASHTI-ACQUIRE
VARIABLE _ASHTI-SERVICE
VARIABLE _ASHTI-POLL
VARIABLE _ASHTI-CLOSE
VARIABLE _ASHTI-PENDING
VARIABLE _ASHTI-HELD
VARIABLE _ASHTI-DEADLINE

\ ASHELL-TERMINAL-INIT
\   ( context preflight-xt acquire-xt service-xt poll-xt close-xt
\     pending-xt held-xt deadline-xt owner -- status )
: ASHELL-TERMINAL-INIT
    _ASHTI-OWNER ! _ASHTI-DEADLINE ! _ASHTI-HELD ! _ASHTI-PENDING !
    _ASHTI-CLOSE ! _ASHTI-POLL ! _ASHTI-SERVICE !
    _ASHTI-ACQUIRE ! _ASHTI-PREFLIGHT ! _ASHTI-CONTEXT !
    _ASHTI-OWNER @ 0=
    _ASHTI-PREFLIGHT @ 0= OR _ASHTI-ACQUIRE @ 0= OR
    _ASHTI-SERVICE @ 0= OR _ASHTI-POLL @ 0= OR
    _ASHTI-CLOSE @ 0= OR _ASHTI-PENDING @ 0= OR
    _ASHTI-HELD @ 0= OR _ASHTI-DEADLINE @ 0= OR IF SCB-S-INVALID EXIT THEN
    _ASHTI-CONTEXT @   _ASHTI-OWNER @ _ASHT.CONTEXT !
    _ASHTI-PREFLIGHT @ _ASHTI-OWNER @ _ASHT.PREFLIGHT-XT !
    _ASHTI-ACQUIRE @   _ASHTI-OWNER @ _ASHT.ACQUIRE-XT !
    _ASHTI-SERVICE @   _ASHTI-OWNER @ _ASHT.SERVICE-XT !
    _ASHTI-POLL @      _ASHTI-OWNER @ _ASHT.POLL-XT !
    _ASHTI-CLOSE @     _ASHTI-OWNER @ _ASHT.CLOSE-XT !
    _ASHTI-PENDING @   _ASHTI-OWNER @ _ASHT.PENDING-XT !
    _ASHTI-HELD @      _ASHTI-OWNER @ _ASHT.HELD-XT !
    _ASHTI-DEADLINE @  _ASHTI-OWNER @ _ASHT.DEADLINE-XT !
    _ASHT-MAGIC        _ASHTI-OWNER @ _ASHT.MAGIC !
    SCB-S-OK ;

\ =====================================================================
\  §2 — Shell State
\ =====================================================================

VARIABLE _ASHELL-RGN          \ Root region (0 = not created)
0 _ASHELL-RGN !

VARIABLE _ASHELL-DESC         \ Current app descriptor (0 = not running)
0 _ASHELL-DESC !

VARIABLE _ASHELL-INST         \ Current component instance
0 _ASHELL-INST !

VARIABLE _ASHELL-RUNNING      \ Event loop active flag
0 _ASHELL-RUNNING !

VARIABLE _ASHELL-DIRTY        \ Repaint requested flag
0 _ASHELL-DIRTY !

VARIABLE _ASHELL-OUTPUT-PENDING
0 _ASHELL-OUTPUT-PENDING !

VARIABLE _ASHELL-TERM-OWNER
0 _ASHELL-TERM-OWNER !

VARIABLE _ASHELL-TERM-OWNS
0 _ASHELL-TERM-OWNS !

\ APP-SHUTDOWN is valid only after APP-INIT has begun.  In particular, an
\ optional-owner preflight collision must unwind without emitting terminal
\ bytes into the other owner's binary stream.
VARIABLE _ASHELL-TERM-STARTED
FALSE _ASHELL-TERM-STARTED !

\ Descriptor lifecycle boundaries are separate from terminal initialization.
\ They remain set through a quarantined unwind so no later cleanup path can
\ invent quiesce or repeat a claimed application shutdown.
VARIABLE _ASHELL-APP-INIT-STARTED
FALSE _ASHELL-APP-INIT-STARTED !

VARIABLE _ASHELL-APP-QUIESCED
FALSE _ASHELL-APP-QUIESCED !

VARIABLE _ASHELL-APP-SHUTDOWN-CLAIMED
FALSE _ASHELL-APP-SHUTDOWN-CLAIMED !

\ This latch survives teardown.  Once false, a new APP-INIT must not emit
\ ANSI until the environment has hard-reset/drained the attachment and
\ reloaded the owner state.
VARIABLE _ASHELL-TERM-ANSI-SAFE
TRUE _ASHELL-TERM-ANSI-SAFE !

VARIABLE _ASHELL-TERM-STATUS
VARIABLE _ASHELL-TERM-FLAG

\ A post-OPEN loss can make every arbitrary cleanup callback unsafe.  One
\ top-level instance is retained until the whole external reset/reload boundary;
\ the sticky ANSI-unsafe latch prevents a second run in the same loss epoch.
VARIABLE _ASHELL-QUARANTINED-INST
0 _ASHELL-QUARANTINED-INST !

VARIABLE _ASHELL-QUARANTINE-IOR
0 _ASHELL-QUARANTINE-IOR !

VARIABLE _ASHELL-HAS-UIDL     \ UIDL document loaded flag
0 _ASHELL-HAS-UIDL !

VARIABLE _ASHELL-UIDL-BUF     \ Shell-loaded UIDL file buffer (0 = not ours)
0 _ASHELL-UIDL-BUF !

VARIABLE _ASHELL-TICK-MS      \ Tick interval in milliseconds
50 _ASHELL-TICK-MS !

VARIABLE _ASHELL-LAST-TICK    \ MS@ snapshot of last tick
0 _ASHELL-LAST-TICK !

\ --- Notice state ---
\  The notice ASHELL-NOTICE raised last: its text, copied into a buffer
\  the shell owns and grows when a longer one is raised, or the shell's
\  fixed text when memory could not hold the copy, its severity,
\  its serial number, how long it lasts and, once a paint has shown it,
\  when it ends.
CREATE _ASHELL-TOAST-MSG  2 CELLS ALLOT   \ addr + len of the notice's text
0 _ASHELL-TOAST-MSG !
0 _ASHELL-TOAST-MSG CELL+ !

VARIABLE _ASHELL-TOAST-EXPIRY             \ MS@ deadline, once armed
0 _ASHELL-TOAST-EXPIRY !

VARIABLE _ASHELL-TOAST-MS                 \ its duration in milliseconds
0 _ASHELL-TOAST-MS !

VARIABLE _ASHELL-TOAST-ARMED              \ a paint has shown it: it ends
0 _ASHELL-TOAST-ARMED !

VARIABLE _ASHELL-TOAST-WAS-VIS            \ was-visible flag
0 _ASHELL-TOAST-WAS-VIS !

VARIABLE _ASHELL-TOAST-BUF                \ the owned text, or 0
0 _ASHELL-TOAST-BUF !
VARIABLE _ASHELL-TOAST-CAP                \ its buffer's bytes
0 _ASHELL-TOAST-CAP !
VARIABLE _ASHELL-TOAST-SEVERITY
0 _ASHELL-TOAST-SEVERITY !
VARIABLE _ASHELL-TOAST-SERIAL             \ one more for each notice raised
0 _ASHELL-TOAST-SERIAL !

\  The notice a paint shows, decided once as the paint begins: its text as
\  it fits the screen, copied into a second owned buffer, so a notice
\  raised while the paint runs shows from the next paint and never changes
\  what this one draws or publishes.
VARIABLE _ASHELL-TOAST-SHOWN              \ the last paint showed a notice
0 _ASHELL-TOAST-SHOWN !
VARIABLE _ASHELL-SHOWN-BUF                \ the text it shows, or 0
0 _ASHELL-SHOWN-BUF !
VARIABLE _ASHELL-SHOWN-CAP                \ its buffer's bytes
0 _ASHELL-SHOWN-CAP !
VARIABLE _ASHELL-SHOWN-U                  \ the text's bytes
0 _ASHELL-SHOWN-U !
VARIABLE _ASHELL-SHOWN-CELLS              \ and cells
0 _ASHELL-SHOWN-CELLS !
VARIABLE _ASHELL-SHOWN-SERIAL             \ the notice laid out
0 _ASHELL-SHOWN-SERIAL !
VARIABLE _ASHELL-SHOWN-SEVERITY
0 _ASHELL-SHOWN-SEVERITY !
VARIABLE _ASHELL-SHOWN-REVISION           \ one more for each layout
0 _ASHELL-SHOWN-REVISION !
VARIABLE _ASHELL-SHOWN-SW                 \ the screen width laid out for
0 _ASHELL-SHOWN-SW !
VARIABLE _ASHELL-SHOWN-ROW                \ where the notice's bar lies
0 _ASHELL-SHOWN-ROW !
VARIABLE _ASHELL-SHOWN-COL
0 _ASHELL-SHOWN-COL !
VARIABLE _ASHELL-SHOWN-W
0 _ASHELL-SHOWN-W !

\ --- Shell cursor state ---
\  A keyboard-driven pointer activated by Alt+Arrow.
\  Visible only while Alt-modified keys are being pressed.
VARIABLE _ASHELL-CUR-ROW
VARIABLE _ASHELL-CUR-COL
VARIABLE _ASHELL-CUR-VIS        \ 0 = hidden, -1 = visible
VARIABLE _ASHELL-CUR-SAVED      \ back-buffer cell saved before draw
VARIABLE _ASHELL-CUR-SROW       \ row where we saved from
VARIABLE _ASHELL-CUR-SCOL       \ col where we saved from
VARIABLE _ASHELL-CUR-ACTIVE     \ -1 if a saved cell needs restoring

0 _ASHELL-CUR-ROW !
0 _ASHELL-CUR-COL !
0 _ASHELL-CUR-VIS !
0 _ASHELL-CUR-ACTIVE !

\ Button constants for ASHELL-CUR-CLICK / UTUI-DISPATCH-MOUSE
0 CONSTANT ASHELL-BTN-LEFT
1 CONSTANT ASHELL-BTN-MIDDLE
2 CONSTANT ASHELL-BTN-RIGHT

\ =====================================================================
\  §3 — Deferred Action Queue (FIFO)
\ =====================================================================
\ The queue holds 16 actions here; an action that finds it full doubles
\ it on the heap, the queued actions copied, while memory allows.  HEAD
\ and TAIL count the actions queued and run; an action's slot is its
\ count modulo the room.

CREATE _ASHELL-POST-Q0  16 CELLS ALLOT

\ The heap block the queue grew into, or 0 for _ASHELL-POST-Q0, and the
\ actions it holds.
VARIABLE _ASHELL-POST-A
0 _ASHELL-POST-A !
VARIABLE _ASHELL-POST-N
0 _ASHELL-POST-N !

VARIABLE _ASHELL-POST-HEAD
0 _ASHELL-POST-HEAD !

VARIABLE _ASHELL-POST-TAIL
0 _ASHELL-POST-TAIL !

-3211 CONSTANT ASHELL-POST-E-NOMEM

: _ASHELL-POST-Q  ( -- addr )
    _ASHELL-POST-A @ ?DUP 0= IF _ASHELL-POST-Q0 THEN ;
: _ASHELL-POST-ROOM  ( -- n )
    _ASHELL-POST-N @ ?DUP 0= IF 16 THEN ;
: _ASHELL-POST-SLOT  ( count -- addr )
    _ASHELL-POST-ROOM MOD CELLS _ASHELL-POST-Q + ;

\ Twice the room, each queued action copied to its slot there.
: _ASHELL-POST-GROW  ( -- ok? )
    _ASHELL-POST-ROOM 2* DUP CELLS ALLOCATE IF 2DROP 0 EXIT THEN
    _ASHELL-POST-HEAD @ _ASHELL-POST-TAIL @ ?DO
        I _ASHELL-POST-SLOT @ OVER I 4 PICK MOD CELLS + !
    LOOP
    _ASHELL-POST-A @ ?DUP IF FREE THEN
    _ASHELL-POST-A ! _ASHELL-POST-N ! -1 ;

\ The queue is empty, in its own 16 slots again.
: _ASHELL-POST-RESET  ( -- )
    _ASHELL-POST-A @ ?DUP IF FREE THEN
    0 _ASHELL-POST-A ! 0 _ASHELL-POST-N !
    0 _ASHELL-POST-HEAD ! 0 _ASHELL-POST-TAIL ! ;

\ ASHELL-POST ( xt -- status )
\   Queue an action to run before the next paint, after those queued
\   before it: 0, or ASHELL-POST-E-NOMEM, with nothing queued, when
\   memory cannot hold the queue.
: ASHELL-POST  ( xt -- status )
    _ASHELL-POST-HEAD @ _ASHELL-POST-TAIL @ -
    _ASHELL-POST-ROOM >= IF
        _ASHELL-POST-GROW 0= IF DROP ASHELL-POST-E-NOMEM EXIT THEN
    THEN
    _ASHELL-POST-HEAD @ _ASHELL-POST-SLOT !
    1 _ASHELL-POST-HEAD +! 0 ;

: _ASHELL-DRAIN-POSTED  ( -- drained? )
    FALSE
    BEGIN
        _ASHELL-POST-TAIL @ _ASHELL-POST-HEAD @ <
        _ASHELL-RUNNING @ AND
    WHILE
        DROP
        _ASHELL-POST-TAIL @ _ASHELL-POST-SLOT @
        1 _ASHELL-POST-TAIL +!
        EXECUTE
        TRUE
    REPEAT ;

\ =====================================================================
\  §4 — Public Accessors
\ =====================================================================

: ASHELL-TERMINAL@  ( -- owner|0 )
    _ASHELL-TERM-OWNER @ ;

: ASHELL-TERMINAL-OWNS?  ( -- flag )
    _ASHELL-TERM-OWNS @ 0<> ;

: ASHELL-TERMINAL-QUARANTINED?  ( -- flag )
    _ASHELL-QUARANTINED-INST @ 0<>
    _ASHELL-QUARANTINE-IOR @ 0<> OR ;

\ ASHELL-TERMINAL! ( owner -- status )
\   Configure an optional owner only while the shell and stream are idle.
\   Reinstalling the identical owner is idempotent; replacing or anonymously
\   clearing a configured owner is forbidden because it may retain an exact
\   key-source lease.  Use ASHELL-TERMINAL-RELEASE with that owner instead.
: ASHELL-TERMINAL!  ( owner -- status )
    _ASHELL-RUNNING @ _ASHELL-TERM-OWNS @ OR
    _ASHELL-TERM-ANSI-SAFE @ 0= OR
    ASHELL-TERMINAL-QUARANTINED? OR IF DROP SCB-S-INVALID EXIT THEN
    DUP 0= IF DROP SCB-S-INVALID EXIT THEN
    DUP ASHELL-TERMINAL-VALID? 0= IF DROP SCB-S-INVALID EXIT THEN
    _ASHELL-TERM-OWNER @ ?DUP IF
        OVER <> IF DROP SCB-S-INVALID EXIT THEN
    THEN
    _ASHELL-TERM-OWNER !
    SCB-S-OK ;

\ ASHELL-TERMINAL-RELEASE-CHECK ( owner -- status )
\   Read-only form of the exact synchronized-idle predicate.  Composite
\   owners use this before releasing subordinate identities so every failure
\   precedes mutation.  The cooperative foreground-owner contract keeps the
\   predicate stable through their non-yielding release sequence.
: ASHELL-TERMINAL-RELEASE-CHECK  ( owner -- status )
    _ASHELL-RUNNING @ _ASHELL-TERM-OWNS @ OR
    _ASHELL-TERM-ANSI-SAFE @ 0= OR
    ASHELL-TERMINAL-QUARANTINED? OR IF DROP SCB-S-INVALID EXIT THEN
    DUP 0= IF DROP SCB-S-INVALID EXIT THEN
    _ASHELL-TERM-OWNER @ = IF SCB-S-OK ELSE SCB-S-INVALID THEN ;

\ ASHELL-TERMINAL-RELEASE ( owner -- status )
\   Remove only the exact configured owner at a synchronized idle boundary.
\   An unsafe-loss latch cannot be cleared by forgetting the descriptor;
\   only an external attachment reset plus module reinitialisation may do so.
: ASHELL-TERMINAL-RELEASE  ( owner -- status )
    ASHELL-TERMINAL-RELEASE-CHECK
    DUP SCB-S-OK <> IF EXIT THEN DROP
    0 _ASHELL-TERM-OWNER !
    SCB-S-OK ;

: _ASHELL-TERM-THROW  ( status -- )
    -3200 SWAP - THROW ;

: _ASHELL-TERM-RESULT!  ( status owns-stream -- status )
    0<> _ASHELL-TERM-FLAG !
    _ASHELL-TERM-STATUS !
    _ASHELL-TERM-STATUS @ SCB-S-OK = IF
        _ASHELL-TERM-FLAG @ DUP _ASHELL-TERM-OWNS !
        0= _ASHELL-TERM-ANSI-SAFE !
    ELSE
        \ A failed callback cannot authorize raw bytes, even if its tuple says
        \ it no longer owns the stream.  Teardown must retry close or retain
        \ quiet ownership until an external reset proves the boundary safe.
        TRUE _ASHELL-TERM-OWNS !
        FALSE _ASHELL-TERM-ANSI-SAFE !
    THEN
    _ASHELL-TERM-STATUS @ ;

: _ASHELL-TERM-PREFLIGHT  ( -- )
    ASHELL-TERMINAL-QUARANTINED? IF
        SCB-S-SESSION-LOST _ASHELL-TERM-THROW
    THEN
    _ASHELL-TERM-ANSI-SAFE @ 0= IF
        SCB-S-SESSION-LOST _ASHELL-TERM-THROW
    THEN
    _ASHELL-TERM-OWNER @ ?DUP 0= IF EXIT THEN
    DUP _ASHT.CONTEXT @ SWAP _ASHT.PREFLIGHT-XT @ EXECUTE
    0<> DUP _ASHELL-TERM-FLAG ! _ASHELL-TERM-ANSI-SAFE !
    _ASHELL-TERM-STATUS !
    _ASHELL-TERM-STATUS @ SCB-S-OK <> IF
        _ASHELL-TERM-STATUS @ _ASHELL-TERM-THROW
    THEN
    _ASHELL-TERM-FLAG @ 0= IF
        SCB-S-SESSION-LOST _ASHELL-TERM-THROW
    THEN ;

: _ASHELL-TERM-ACQUIRE  ( -- )
    _ASHELL-TERM-OWNER @ ?DUP 0= IF
        FALSE _ASHELL-TERM-OWNS ! EXIT
    THEN
    \ Pessimistically cover the whole callback.  If it THROWs after emitting
    \ a probe or claiming input, teardown must attempt close and must never
    \ select raw ANSI merely because no result tuple was returned.
    TRUE _ASHELL-TERM-OWNS !
    FALSE _ASHELL-TERM-ANSI-SAFE !
    DUP _ASHT.CONTEXT @ SWAP _ASHT.ACQUIRE-XT @ EXECUTE
    _ASHELL-TERM-RESULT!
    DUP SCB-S-OK <> IF _ASHELL-TERM-THROW THEN
    DROP ;

: _ASHELL-TERM-SERVICE  ( -- )
    _ASHELL-TERM-OWNS @ 0= IF EXIT THEN
    _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
    SWAP _ASHT.SERVICE-XT @ EXECUTE
    _ASHELL-TERM-RESULT!
    DUP SCB-S-OK = OVER SCB-S-WOULD-BLOCK = OR IF DROP EXIT THEN
    _ASHELL-TERM-THROW ;

\ ASHELL-QUIT ( -- )
\   Idempotent aligned stop signal.  It does not provide a general
\   cross-core synchronization boundary; lifecycle ownership and result
\   publication remain the host's responsibility.
: ASHELL-QUIT  ( -- )
    0 _ASHELL-RUNNING ! ;

\ ASHELL-QUIT-PENDING? ( -- flag )
\   True if a sub-app has called ASHELL-QUIT but the host hasn't
\   processed it yet.
: ASHELL-QUIT-PENDING?  ( -- flag )
    _ASHELL-RUNNING @ 0= ;

\ ASHELL-CANCEL-QUIT ( -- )
\   Owner-lifecycle inverse of ASHELL-QUIT: cancel a pending quit and
\   re-arm the event loop.  It is likewise only an aligned signal store,
\   not a cross-core synchronization primitive.  Used by Desk to intercept
\   sub-app ASHELL-QUIT and close only that slot.
: ASHELL-CANCEL-QUIT  ( -- )
    -1 _ASHELL-RUNNING ! ;

VARIABLE _ASHELL-CLOSE-REASON

: _ASHELL-CALL-REQUEST-CLOSE  ( -- decision )
    _ASHELL-DESC @ APP.REQUEST-CLOSE-XT @ ?DUP 0= IF
        APP-CLOSE-D-ALLOW EXIT
    THEN
    _ASHELL-CLOSE-REASON @ _ASHELL-INST @ ROT EXECUTE ;

\ ASHELL-REQUEST-CLOSE ( reason -- decision )
\   Ask the current app whether a normal close may proceed.  Missing
\   callbacks allow.  A THROW or an invalid decision fails closed.
: ASHELL-REQUEST-CLOSE  ( reason -- decision )
    _ASHELL-CLOSE-REASON !
    ['] _ASHELL-CALL-REQUEST-CLOSE CATCH ?DUP IF
        DROP APP-CLOSE-D-CANCEL EXIT
    THEN
    DUP APP-CLOSE-DECISION-VALID? 0= IF
        DROP APP-CLOSE-D-CANCEL
    THEN ;

\ ASHELL-DIRTY! ( -- )
\   Mark the screen as needing repaint.
: ASHELL-DIRTY!  ( -- )
    -1 _ASHELL-DIRTY ! ;

\ ASHELL-REGION ( -- rgn )
\   The root region that covers the full screen.
: ASHELL-REGION  ( -- rgn )
    _ASHELL-RGN @ ;

\ --- Mouse event helpers ---
\ Extract fields from a synthetic mouse event (type=KEY-T-MOUSE).
: ASHELL-MOUSE-ROW  ( ev -- row )  16 + @ 16 RSHIFT ;
: ASHELL-MOUSE-COL  ( ev -- col )  16 + @ 0xFFFF AND ;
: ASHELL-MOUSE-BTN  ( ev -- btn )  8 + @ ;
: ASHELL-MOUSE?     ( ev -- flag ) @ KEY-T-MOUSE = ;

\ ASHELL-LOAD-UIDL ( path-a path-u rgn -- buf | 0 )
\   Storage DMA reaches Bank 0 only.  Read through a 512-byte DMA bounce
\   into retained XMEM, parse it, and return that XMEM buffer to the caller.
8192 CONSTANT _ASHELL-UIDL-FILE-MAX
 512 CONSTANT _ASHELL-UIDL-DMA-SIZE

\ ASHELL-FREE-UIDL-BUF ( buf -- )
\   Release a retained buffer returned by ASHELL-LOAD-UIDL.  The shell
\   owns the allocation size so callers do not depend on private bounds.
\   A zero buffer is accepted as a no-op.
: ASHELL-FREE-UIDL-BUF  ( buf -- )
    ?DUP IF _ASHELL-UIDL-FILE-MAX XMEM-FREE-BLOCK THEN ;

VARIABLE _ALUF-RGN
VARIABLE _ALUF-PLACE
VARIABLE _ALUF-FD
VARIABLE _ALUF-BUF
VARIABLE _ALUF-DMA
VARIABLE _ALUF-TOTAL

: _ALUF-FREE-BUF  ( -- 0 )
    _ALUF-BUF @ ASHELL-FREE-UIDL-BUF 0 ;

: _ALUF-REJECT-PARSE  ( -- 0 )
    UIDL-RESET _ALUF-FREE-BUF ;

: _ALUF-REJECT-THROW  ( -- 0 )
    ['] UTUI-DETACH CATCH DROP UIDL-RESET _ALUF-FREE-BUF ;

: _ALUF-READ  ( -- ior )
    0 _ALUF-TOTAL !
    BEGIN _ALUF-TOTAL @ _ASHELL-UIDL-FILE-MAX < WHILE
        _ALUF-DMA @
        _ASHELL-UIDL-FILE-MAX _ALUF-TOTAL @ -
        _ASHELL-UIDL-DMA-SIZE MIN _ALUF-FD @ VFS-READ?
        DUP IF NIP EXIT THEN DROP
        DUP 0= IF DROP 0 EXIT THEN
        >R _ALUF-DMA @ _ALUF-BUF @ _ALUF-TOTAL @ + R@ CMOVE
        R> _ALUF-TOTAL +!
    REPEAT
    0 ;

\ The document reads its own files, its media, from the place it was read
\ from, for the length of the load.
: _ALUF-PARSE  ( -- flag )
    _ALUF-PLACE @ UTUI-FILES!
    _ALUF-BUF @ _ALUF-TOTAL @ _ALUF-RGN @ UTUI-LOAD ;

: ASHELL-LOAD-UIDL  ( path-a path-u place rgn -- buf | 0 )
    _ALUF-RGN ! _ALUF-PLACE !
    VFS-FF-READ _ALUF-PLACE @ PLACE-OPEN IF DROP 0 EXIT THEN _ALUF-FD !
    _ASHELL-UIDL-FILE-MAX XMEM-ALLOT? IF
        DROP _ALUF-FD @ VFS-CLOSE? DROP 0 EXIT
    THEN
    _ALUF-BUF !
    _ASHELL-UIDL-DMA-SIZE DMA-ALLOCATE IF
        DROP _ALUF-FD @ VFS-CLOSE? DROP _ALUF-FREE-BUF EXIT
    THEN
    _ALUF-DMA !
    _ALUF-READ _ALUF-FD @ VFS-CLOSE? OR
    _ALUF-DMA @ DMA-FREE
    IF _ALUF-FREE-BUF EXIT THEN
    ['] _ALUF-PARSE CATCH  0 UTUI-FILES!  ?DUP IF
        DROP _ALUF-REJECT-THROW EXIT
    THEN
    IF _ALUF-BUF @ ELSE _ALUF-REJECT-PARSE THEN ;

\ ASHELL-TICK-MS! ( ms -- )
\   Set the tick callback interval.
: ASHELL-TICK-MS!  ( ms -- )
    _ASHELL-TICK-MS ! ;

\ ASHELL-UIDL? ( -- flag )
\   True if a UIDL document is currently loaded.
: ASHELL-UIDL?  ( -- flag )
    _ASHELL-HAS-UIDL @ ;

\ ASHELL-DESC ( -- desc )
\   The currently running app descriptor (0 if not running).
: ASHELL-DESC  ( -- desc )
    _ASHELL-DESC @ ;

: ASHELL-INSTANCE  ( -- instance )
    _ASHELL-INST @ ;

: _ASHELL-ACTIVATE  ( -- )
    _ASHELL-DESC @ ?DUP IF
        APP.ACTIVATE-XT @ ?DUP IF _ASHELL-INST @ SWAP EXECUTE THEN
    THEN ;

\ ASHELL-TOAST-VISIBLE? ( -- flag )
\   True while the notice raised last has not ended.  A notice no output
\   has shown yet has not begun to end: its time counts from when the first
\   output that shows it has gone out, so output that comes late, after a
\   late paint or a slow frame, still shows it.
: ASHELL-TOAST-VISIBLE?  ( -- flag )
    \ Avoid an eight-byte RTC read on every event-loop and paint pass
    \ when no toast is active.  _ASHELL-TOAST-WAS-VIS is set by
    \ ASHELL-NOTICE and cleared by the expiry path.
    _ASHELL-TOAST-WAS-VIS @ 0= IF 0 EXIT THEN
    _ASHELL-TOAST-ARMED @ 0= IF -1 EXIT THEN
    _ASHELL-TOAST-EXPIRY @ MS@ > ;

\ Have UIDL repaint the cells the notice on screen covers.
: _ASHELL-DIRTY-TOAST-RECT  ( -- )
    _ASHELL-HAS-UIDL @ 0= IF EXIT THEN
    _ASHELL-TOAST-SHOWN @ 0= IF EXIT THEN
    _ASHELL-SHOWN-ROW @ _ASHELL-SHOWN-COL @ 1 _ASHELL-SHOWN-W @
    _UTUI-DIRTY-RECT-D ;

\ Severities a notice carries, a status field's: neutral, info, success,
\ warning and error.
0 CONSTANT ASHELL-SEVERITY-NEUTRAL
1 CONSTANT ASHELL-SEVERITY-INFO
2 CONSTANT ASHELL-SEVERITY-SUCCESS
3 CONSTANT ASHELL-SEVERITY-WARNING
4 CONSTANT ASHELL-SEVERITY-ERROR

\ _ASHELL-ROOM ( bytes cap-var buf-var -- ok? )
\   Grow the owned buffer BUF-VAR holds, of CAP-VAR's bytes, to hold
\   BYTES: to twice its size, or to BYTES when that is more.  What it held
\   is not kept.
: _ASHELL-ROOM  ( bytes cap-var buf-var -- ok? )
    >R OVER OVER @ U> 0= IF 2DROP R> DROP TRUE EXIT THEN
    DUP @ 2* ROT MAX
    DUP ALLOCATE IF 2DROP DROP R> DROP FALSE EXIT THEN
    R@ @ ?DUP IF FREE THEN
    R> ! SWAP ! TRUE ;

\ ASHELL-NOTICE ( addr u ms severity -- )
\   Show a notice for MS milliseconds from the first paint that shows it:
\   the text, with its meaning.  The shell keeps its own copy of the text,
\   so the caller may reuse its buffer.  A severity the shell does not
\   know is neutral.  With no memory for the copy, the notice shows a fixed
\   text from the shell's code instead, at its own severity and for its own
\   time, saying that a notice could not be shown for want of memory; the
\   owned buffer stays as it was, for the shell to free.
VARIABLE _ASHELL-NT-MS
VARIABLE _ASHELL-NT-SEVERITY
: _ASHELL-NOTICE-SHORT$  ( -- addr u )
    S" A notice could not be shown: memory was too short." ;
: ASHELL-NOTICE  ( addr u ms severity -- )
    DUP ASHELL-SEVERITY-ERROR U> IF DROP ASHELL-SEVERITY-NEUTRAL THEN
    _ASHELL-NT-SEVERITY ! _ASHELL-NT-MS !
    _ASHELL-DIRTY-TOAST-RECT
    DUP _ASHELL-TOAST-CAP _ASHELL-TOAST-BUF _ASHELL-ROOM IF
        _ASHELL-TOAST-BUF @ SWAP DUP >R MOVE
        _ASHELL-TOAST-BUF @ R> _ASHELL-TOAST-MSG 2!
    ELSE
        2DROP _ASHELL-NOTICE-SHORT$ _ASHELL-TOAST-MSG 2!
    THEN
    _ASHELL-NT-SEVERITY @ _ASHELL-TOAST-SEVERITY !
    1 _ASHELL-TOAST-SERIAL +!
    _ASHELL-NT-MS @ _ASHELL-TOAST-MS ! 0 _ASHELL-TOAST-ARMED !
    -1 _ASHELL-TOAST-WAS-VIS !
    ASHELL-DIRTY! ;

\ ASHELL-TOAST ( addr u ms -- )   A neutral notice.
: ASHELL-TOAST  ( addr u ms -- )
    ASHELL-SEVERITY-NEUTRAL ASHELL-NOTICE ;
\ ASHELL-TOAST-WARNING ( addr u ms -- )   A notice that warns.
: ASHELL-TOAST-WARNING  ( addr u ms -- )
    ASHELL-SEVERITY-WARNING ASHELL-NOTICE ;
\ ASHELL-TOAST-ERROR ( addr u ms -- )   A notice that something failed.
: ASHELL-TOAST-ERROR  ( addr u ms -- )
    ASHELL-SEVERITY-ERROR ASHELL-NOTICE ;

\ _ASHELL-TOAST-FIT ( a u limit -- bytes cells whole? )
\   The leading characters of the text that fit LIMIT cells: all of them,
\   or else those that leave a cell for an ellipsis.
CREATE _ASHELL-FIT-CURSOR GR-CURSOR-SIZE ALLOT
VARIABLE _ASHELL-FIT-A
VARIABLE _ASHELL-FIT-U
VARIABLE _ASHELL-FIT-LIMIT
VARIABLE _ASHELL-FIT-CELLS
VARIABLE _ASHELL-FIT-U1
VARIABLE _ASHELL-FIT-C1
: _ASHELL-TOAST-FIT  ( a u limit -- bytes cells whole? )
    _ASHELL-FIT-LIMIT ! 2DUP _ASHELL-FIT-U ! _ASHELL-FIT-A !
    0 _ASHELL-FIT-CELLS ! 0 _ASHELL-FIT-U1 ! 0 _ASHELL-FIT-C1 !
    0 _ASHELL-FIT-CURSOR GR-CURSOR-INIT
    BEGIN _ASHELL-FIT-CURSOR GR-NEXT WHILE
        _ASHELL-FIT-CELLS @ _ASHELL-FIT-CURSOR GR-C-WIDTH +
        DUP _ASHELL-FIT-LIMIT @ > IF
            DROP _ASHELL-FIT-U1 @ _ASHELL-FIT-C1 @ FALSE EXIT
        THEN
        DUP _ASHELL-FIT-CELLS !
        _ASHELL-FIT-LIMIT @ < IF
            _ASHELL-FIT-CURSOR GR-C-ADDR _ASHELL-FIT-CURSOR GR-C-BYTES +
                _ASHELL-FIT-A @ - _ASHELL-FIT-U1 !
            _ASHELL-FIT-CELLS @ _ASHELL-FIT-C1 !
        THEN
    REPEAT
    _ASHELL-FIT-U @ _ASHELL-FIT-CELLS @ TRUE ;

\ _ASHELL-TOAST-LAYOUT ( -- ok? )
\   Lay out the notice raised last for the screen's width: the text that
\   fits four cells less than the screen, ending in an ellipsis when cut,
\   in the shown buffer, and a bar four cells wider than it.
VARIABLE _ASHELL-LAY-WHOLE
: _ASHELL-TOAST-LAYOUT  ( -- ok? )
    _ASHELL-TOAST-MSG 2@ SCR-W 4 - _ASHELL-TOAST-FIT
    _ASHELL-LAY-WHOLE ! _ASHELL-SHOWN-CELLS ! _ASHELL-SHOWN-U !
    _ASHELL-SHOWN-U @ 3 + _ASHELL-SHOWN-CAP _ASHELL-SHOWN-BUF _ASHELL-ROOM
        0= IF FALSE EXIT THEN
    _ASHELL-TOAST-MSG 2@ DROP _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-U @ MOVE
    _ASHELL-LAY-WHOLE @ 0= IF
        \ U+2026 HORIZONTAL ELLIPSIS
        _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-U @ +
        0xE2 OVER C!  0x80 OVER 1+ C!  0xA6 SWAP 2 + C!
        3 _ASHELL-SHOWN-U +!  1 _ASHELL-SHOWN-CELLS +!
    THEN
    _ASHELL-SHOWN-CELLS @ 4 + _ASHELL-SHOWN-W !
    _ASHELL-TOAST-SERIAL @ _ASHELL-SHOWN-SERIAL !
    _ASHELL-TOAST-SEVERITY @ _ASHELL-SHOWN-SEVERITY !
    SCR-W _ASHELL-SHOWN-SW !
    1 _ASHELL-SHOWN-REVISION +! TRUE ;

\ _ASHELL-TOAST-HIDE ( -- )
\   Show no notice: have its cells repainted, and give back the text the
\   paint showed, and the notice's own once it has ended.  A notice holds
\   memory only while it lasts.
: _ASHELL-TOAST-HIDE  ( -- )
    _ASHELL-DIRTY-TOAST-RECT
    0 _ASHELL-TOAST-SHOWN !
    _ASHELL-SHOWN-BUF @ ?DUP IF FREE THEN
    0 _ASHELL-SHOWN-BUF ! 0 _ASHELL-SHOWN-CAP !
    ASHELL-TOAST-VISIBLE? IF EXIT THEN
    _ASHELL-TOAST-BUF @ ?DUP IF FREE THEN
    0 _ASHELL-TOAST-BUF ! 0 _ASHELL-TOAST-CAP !
    0 0 _ASHELL-TOAST-MSG 2! ;

\ _ASHELL-TOAST-ARM ( -- )
\   The first output that shows the notice raised last starts its time once
\   it has gone out.
: _ASHELL-TOAST-ARM  ( -- )
    _ASHELL-TOAST-ARMED @ IF EXIT THEN
    MS@ _ASHELL-TOAST-MS @ + _ASHELL-TOAST-EXPIRY !
    -1 _ASHELL-TOAST-ARMED ! ;

\ _ASHELL-TOAST-LATCH ( -- )
\   Decide the notice this paint shows: the one raised last while it has
\   not ended, centred on the bottom row.  Its layout is kept while the
\   notice and the screen's width stay the same.  A screen too narrow for
\   a bar's four cells of padding and one of text shows none.
: _ASHELL-TOAST-LATCH  ( -- )
    ASHELL-TOAST-VISIBLE? SCR-W 5 < 0= AND SCR-H 0> AND 0= IF
        _ASHELL-TOAST-HIDE EXIT
    THEN
    _ASHELL-TOAST-SHOWN @
    _ASHELL-SHOWN-SERIAL @ _ASHELL-TOAST-SERIAL @ = AND
    _ASHELL-SHOWN-SW @ SCR-W = AND 0= IF
        _ASHELL-TOAST-LAYOUT 0= IF _ASHELL-TOAST-HIDE EXIT THEN
    THEN
    SCR-H 1- _ASHELL-SHOWN-ROW !
    SCR-W _ASHELL-SHOWN-W @ - 2/ _ASHELL-SHOWN-COL !
    -1 _ASHELL-TOAST-SHOWN ! ;

\ _ASHELL-NOTICE-STYLE ( severity -- )
\   The bar's colours: grey when neutral, then blue, green, amber and red
\   from info to error.
: _ASHELL-NOTICE-STYLE  ( severity -- )
    CASE
        ASHELL-SEVERITY-INFO    OF 255  24 0 ENDOF
        ASHELL-SEVERITY-SUCCESS OF 255  28 0 ENDOF
        ASHELL-SEVERITY-WARNING OF  16 214 0 ENDOF
        ASHELL-SEVERITY-ERROR   OF 255 124 1 ENDOF
        >R 253 236 0 R>
    ENDCASE DRW-STYLE! ;

\ _ASHELL-DRAW-TOAST ( -- )
\   Draw the notice the paint shows: its bar in its severity's colours,
\   and its text as untrusted text, two cells in.
: _ASHELL-DRAW-TOAST-BODY  ( -- )
    RGN-ROOT
    _ASHELL-SHOWN-SEVERITY @ _ASHELL-NOTICE-STYLE
    32 _ASHELL-SHOWN-ROW @ _ASHELL-SHOWN-COL @ 1 _ASHELL-SHOWN-W @
        DRW-FILL-RECT
    _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-U @
        _ASHELL-SHOWN-ROW @ _ASHELL-SHOWN-COL @ 2 + DRW-TEXT-UNTRUSTED
    DRW-STYLE-RESET ;

: _ASHELL-DRAW-TOAST  ( -- )
    ['] _ASHELL-DRAW-TOAST-BODY DRW-OVERLAY ;

\ _ASHELL-ON-NOTICE? ( ev -- flag )
\   A press or a wheel turn on the notice the screen shows lands on the
\   notice, which takes none, as it does where a renderer shows the notice
\   in a region of its own.  A gesture begun elsewhere goes on: drags,
\   releases and the positions a renderer names still reach their targets.
: _ASHELL-ON-NOTICE?  ( ev -- flag )
    _ASHELL-TOAST-SHOWN @ 0= IF DROP 0 EXIT THEN
    DUP 8 + @ KEY-MOUSE-BUTTON
    DUP KEY-MOUSE-RIGHT U> OVER KEY-MOUSE-SCROLL-UP <> AND
        SWAP KEY-MOUSE-SCROLL-DN <> AND IF DROP 0 EXIT THEN
    16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    SWAP _ASHELL-SHOWN-ROW @ <> IF DROP 0 EXIT THEN
    _ASHELL-SHOWN-COL @ - _ASHELL-SHOWN-W @ U< ;

\ ASHELL-NOTICE-SHOWN? ( -- flag )
\   Whether the paint shows a notice.
: ASHELL-NOTICE-SHOWN?  ( -- flag )  _ASHELL-TOAST-SHOWN @ 0<> ;

\ ASHELL-NOTICE-ROOT ( -- row col height width )
\   The cells the paint's notice lies in; all zero when it shows none.
: ASHELL-NOTICE-ROOT  ( -- row col height width )
    _ASHELL-TOAST-SHOWN @ 0= IF 0 0 0 0 EXIT THEN
    _ASHELL-SHOWN-ROW @ _ASHELL-SHOWN-COL @ 1 _ASHELL-SHOWN-W @ ;

\ ASHELL-NOTICE-CAPTURE ( dst cap -- bytes status )
\   Write the notice the paint shows as a UDLG model at DST, an aligned
\   span apart from the shell's storage: a notice of the severity it was
\   raised with, keyed by its serial number, one row high, its text on
\   that row two cells in.  The text's direction controls go out as inert
\   stand-ins, as the paint ignored them.  With DST 0 and CAP 0 only
\   measure it.  UNSUPPORTED when the paint shows no notice or its text is
\   not clean single-line text, which then stays painted.
VARIABLE _ASHELL-NC-DST
: ASHELL-NOTICE-CAPTURE  ( dst cap -- bytes status )
    _ASHELL-TOAST-SHOWN @ 0= IF 2DROP 0 UDLG-S-UNSUPPORTED EXIT THEN
    _ASHELL-SHOWN-U @ IF
        _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-U @ USF-TEXT?
        _ASHELL-SHOWN-CELLS @ 0> AND 0= IF 2DROP 0 UDLG-S-UNSUPPORTED EXIT THEN
    THEN
    0 _ASHELL-SHOWN-U @ UDLG-TEXT-BYTES >R
    OVER 0= OVER 0= AND IF 2DROP R> UDLG-S-OK EXIT THEN
    R@ U< IF DROP R> UDLG-S-CAPACITY EXIT THEN
    DUP 7 AND IF DROP R> UDLG-S-INVALID EXIT THEN
    DUP R@ UDLG-STORAGE-DISJOINT? 0= IF DROP R> UDLG-S-INVALID EXIT THEN
    DUP R@ _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-CAP @ MSPAN-OVERLAP? IF
        DROP R> UDLG-S-INVALID EXIT
    THEN
    _ASHELL-NC-DST !
    _ASHELL-SHOWN-SERIAL @ _ASHELL-SHOWN-REVISION @ _ASHELL-SHOWN-W @ 1
        UDLG-F-NOTICE _ASHELL-SHOWN-SEVERITY @ _ASHELL-NC-DST @ UDLG-START
    _ASHELL-SHOWN-U @ IF
        0 2 1 _ASHELL-SHOWN-CELLS @ _ASHELL-NC-DST @ UDLG-MESSAGE-SLOT!
        _ASHELL-SHOWN-BUF @ _ASHELL-SHOWN-U @ _ASHELL-NC-DST @ UDLG-LINE+
        _ASHELL-NC-DST @ UDLG-MESSAGE@ BIDI-INERT
    THEN
    R> UDLG-S-OK ;

\ _ASHELL-TOAST-FREE ( -- )
\   Give back both text buffers and show no notice.
: _ASHELL-TOAST-FREE  ( -- )
    _ASHELL-TOAST-BUF @ ?DUP IF FREE THEN
    _ASHELL-SHOWN-BUF @ ?DUP IF FREE THEN
    0 _ASHELL-TOAST-BUF ! 0 _ASHELL-TOAST-CAP !
    0 _ASHELL-SHOWN-BUF ! 0 _ASHELL-SHOWN-CAP !
    0 0 _ASHELL-TOAST-MSG 2!
    0 _ASHELL-TOAST-WAS-VIS ! 0 _ASHELL-TOAST-SHOWN ! ;

\ =====================================================================
\  §5 — Key Event Buffer
\ =====================================================================

CREATE _ASHELL-EV  24 ALLOT     \ 3-cell key event descriptor

: _ASHELL-POLL-INPUT  ( -- has-event )
    _ASHELL-TERM-OWNS @ IF
        _ASHELL-EV
        _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
        SWAP _ASHT.POLL-XT @ EXECUTE
        0<> _ASHELL-TERM-FLAG !
        _ASHELL-TERM-STATUS !
        _ASHELL-TERM-STATUS @ SCB-S-OK = IF
            _ASHELL-TERM-FLAG @ EXIT
        THEN
        _ASHELL-TERM-STATUS @ SCB-S-WOULD-BLOCK = IF FALSE EXIT THEN
        \ The owner still holds the stream; a polling fault cannot silently
        \ route subsequent binary bytes into the legacy decoder.
        FALSE _ASHELL-TERM-ANSI-SAFE !
        _ASHELL-TERM-STATUS @ _ASHELL-TERM-THROW
    THEN
    _ASHELL-EV KEY-POLL ;

\ =====================================================================
\  §5b — Shell Cursor (keyboard-driven pointer)
\ =====================================================================
\
\  Alt+Arrow moves a one-cell cursor (⊹ U+22B9).  Visible only while
\  Alt-modified keys are pressed — any non-Alt key hides it.
\  Alt+Del/End/PgDn synthesise left/middle/right clicks via
\  UTUI-DISPATCH-MOUSE (or the app's event handler for routing).

\ _ASHELL-CUR-CLAMP ( -- )
\   Clamp cursor position to valid screen coordinates.
: _ASHELL-CUR-CLAMP  ( -- )
    _ASHELL-CUR-ROW @ 0 MAX SCR-H 1- MIN _ASHELL-CUR-ROW !
    _ASHELL-CUR-COL @ 0 MAX SCR-W 1- MIN _ASHELL-CUR-COL ! ;

\ _ASHELL-CUR-INIT ( -- )
\   Centre the cursor on the screen.
: _ASHELL-CUR-INIT  ( -- )
    SCR-H 2/ _ASHELL-CUR-ROW !
    SCR-W 2/ _ASHELL-CUR-COL !
    0 _ASHELL-CUR-VIS ! ;

\ Forward reference — resolved in §7 after _ASHELL-DISPATCH-MOUSE
\   is defined.
DEFER _ASHELL-DISPATCH-MOUSE

\ _ASHELL-CUR-MOVE ( drow dcol -- )
\   Shift cursor position by delta, clamp, show, and dirty.
: _ASHELL-CUR-MOVE  ( drow dcol -- )
    _ASHELL-CUR-COL +!
    _ASHELL-CUR-ROW +!
    _ASHELL-CUR-CLAMP
    -1 _ASHELL-CUR-VIS !
    ASHELL-DIRTY! ;

\ ASHELL-CUR-CLICK ( btn -- )
\   Synthesise a click at the cursor position.  Builds a synthetic
\   mouse event (type=KEY-T-MOUSE, code=btn, mods=row<<16|col) and
\   routes it through the normal dispatch chain.  This way the app's
\   EVENT-XT (e.g. DESK-EVENT-CB) sees it and can do tile routing.
\   If the app doesn't consume it, UIDL mouse dispatch runs.
: ASHELL-CUR-CLICK  ( btn -- )
    \ Build synthetic mouse event in _ASHELL-EV
    KEY-T-MOUSE _ASHELL-EV !           \ type = mouse
    _ASHELL-EV 8 + !                   \ code = btn
    _ASHELL-CUR-ROW @ 16 LSHIFT
    _ASHELL-CUR-COL @ OR
    _ASHELL-EV 16 + !                  \ mods = row<<16 | col
    _ASHELL-EV _ASHELL-DISPATCH-MOUSE ;

\ _ASHELL-CUR-KEY? ( ev -- flag )
\   Check if the event is an Alt+Arrow/Alt+Del/Alt+End/Alt+PgDn.
\   If so, handle it and return TRUE.  Otherwise return FALSE.
VARIABLE _ACK-CODE    VARIABLE _ACK-MODS

: _ASHELL-CUR-KEY?  ( ev -- flag )
    DUP @ KEY-T-SPECIAL <> IF DROP 0 EXIT THEN
    DUP 16 + @ _ACK-MODS !
    8 + @ _ACK-CODE !
    _ACK-MODS @ KEY-MOD-ALT AND 0= IF 0 EXIT THEN
    \ Alt+Arrow → move
    _ACK-CODE @
    DUP KEY-UP    = IF DROP -1  0 _ASHELL-CUR-MOVE -1 EXIT THEN
    DUP KEY-DOWN  = IF DROP  1  0 _ASHELL-CUR-MOVE -1 EXIT THEN
    DUP KEY-LEFT  = IF DROP  0 -1 _ASHELL-CUR-MOVE -1 EXIT THEN
    DUP KEY-RIGHT = IF DROP  0  1 _ASHELL-CUR-MOVE -1 EXIT THEN
    \ Alt+Del → left click
    DUP KEY-DEL   = IF DROP ASHELL-BTN-LEFT   ASHELL-CUR-CLICK -1 EXIT THEN
    \ Alt+End → middle click
    DUP KEY-END   = IF DROP ASHELL-BTN-MIDDLE ASHELL-CUR-CLICK -1 EXIT THEN
    \ Alt+PgDn → right click
    DUP KEY-PGDN  = IF DROP ASHELL-BTN-RIGHT  ASHELL-CUR-CLICK -1 EXIT THEN
    DROP 0 ;

\ _ASHELL-CUR-RESTORE ( -- )
\   If we previously overwrote a cell with the cursor glyph,
\   put the original content back into the back buffer.
: _ASHELL-CUR-RESTORE  ( -- )
    _ASHELL-CUR-ACTIVE @ 0= IF EXIT THEN
    _ASHELL-CUR-SAVED @
    _ASHELL-CUR-SROW @
    _ASHELL-CUR-SCOL @
    SCR-SET
    0 _ASHELL-CUR-ACTIVE ! ;

\ _ASHELL-DRAW-CURSOR ( -- )
\   Save the cell underneath, then draw cursor glyph ⊹ (U+22B9).
\   The saved cell is restored at the start of the next paint
\   via _ASHELL-CUR-RESTORE so the cursor never corrupts content.
: _ASHELL-DRAW-CURSOR-BODY  ( -- )
    RGN-ROOT
    \ Save the cell currently at the cursor position
    _ASHELL-CUR-ROW @ _ASHELL-CUR-COL @ SCR-GET
    _ASHELL-CUR-SAVED !
    _ASHELL-CUR-ROW @ _ASHELL-CUR-SROW !
    _ASHELL-CUR-COL @ _ASHELL-CUR-SCOL !
    -1 _ASHELL-CUR-ACTIVE !
    \ Draw the cursor glyph on top
    15 DRW-FG!  0 DRW-BG!  1 DRW-ATTR!   \ bright white, bold
    0x22B9
    _ASHELL-CUR-ROW @
    _ASHELL-CUR-COL @
    DRW-CHAR
    DRW-STYLE-RESET ;

: _ASHELL-DRAW-CURSOR  ( -- )
    ['] _ASHELL-DRAW-CURSOR-BODY DRW-OVERLAY ;

\ =====================================================================
\  §6 — Resize Handling
\ =====================================================================

: _ASHELL-ON-RESIZE  ( w h -- )
    SCR-RESIZE
    \ Preserve the root descriptor identity borrowed by UIDL and any optional
    \ output binding.  Setup is the only allocating boundary.
    _ASHELL-RGN @ ?DUP IF
        DROP 0 0 SCR-H SCR-W _ASHELL-RGN @ RGN-BOUNDS!
    ELSE
        0 0 SCR-H SCR-W RGN-NEW _ASHELL-RGN !
    THEN
    \ Clamp cursor to new dimensions
    _ASHELL-CUR-CLAMP
    \ Re-layout UIDL tree if loaded
    _ASHELL-HAS-UIDL @ IF
        UTUI-RELAYOUT
    THEN
    ASHELL-DIRTY! ;

\ =====================================================================
\  §7 — Event Dispatch
\ =====================================================================

\ _ASHELL-DISPATCH-KEY ( ev -- )
\   Route a key event through cursor handling, then the app's handler,
\   then UIDL dispatch.
: _ASHELL-DISPATCH-KEY  ( ev -- )
    \ 0. Shell cursor intercepts Alt+Arrow / Alt+Click keys first
    DUP _ASHELL-CUR-KEY? IF DROP EXIT THEN
    \ Any non-cursor key hides the cursor (Alt was not an arrow/click)
    _ASHELL-CUR-VIS @ IF
        0 _ASHELL-CUR-VIS !
        ASHELL-DIRTY!
    THEN
    _ASHELL-ACTIVATE
    \ 1. A dialog the app shows takes all its input
    _ASHELL-OWN-UIDL? IF DUP DLG-HOST-EVENT IF DROP ASHELL-DIRTY! EXIT THEN THEN
    \ 2. App's event handler gets first crack
    _ASHELL-DESC @ APP.EVENT-XT @ ?DUP IF
        OVER _ASHELL-INST @ ROT EXECUTE  ( ev consumed? )
        IF DROP ASHELL-DIRTY! EXIT THEN
    THEN
    \ 3. UIDL dispatch (shortcuts, focused element)
    _ASHELL-HAS-UIDL @ IF
        DUP UTUI-DISPATCH-KEY        ( ev consumed? )
        IF ASHELL-DIRTY! THEN
    THEN
    DROP ;

\ _ASHELL-DISPATCH-MOUSE-IMPL ( ev -- )
\   Route a mouse event through the app's handler, then UIDL dispatch.
\   ev layout: +0=KEY-T-MOUSE, +8=btn, +16=row<<16|col
: _ASHELL-DISPATCH-MOUSE-IMPL  ( ev -- )
    \ 0. The notice on screen takes a press on it
    DUP _ASHELL-ON-NOTICE? IF DROP EXIT THEN
    _ASHELL-ACTIVATE
    \ 1. A dialog the app shows takes all its input
    _ASHELL-OWN-UIDL? IF DUP DLG-HOST-EVENT IF DROP ASHELL-DIRTY! EXIT THEN THEN
    \ 2. App's event handler gets first crack
    _ASHELL-DESC @ APP.EVENT-XT @ ?DUP IF
        OVER _ASHELL-INST @ ROT EXECUTE  ( ev consumed? )
        IF DROP ASHELL-DIRTY! EXIT THEN
    THEN
    \ 3. UIDL mouse dispatch
    _ASHELL-HAS-UIDL @ IF
        DUP 16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND   ( ev row col )
        2 PICK 8 + @                                 ( ev row col btn )
        UTUI-DISPATCH-MOUSE          ( ev handled? )
        IF ASHELL-DIRTY! THEN
    THEN
    DROP ;
' _ASHELL-DISPATCH-MOUSE-IMPL IS _ASHELL-DISPATCH-MOUSE

\ _ASHELL-CHECK-RESIZE ( ev -- )
\   If the event is a resize, handle it.
: _ASHELL-CHECK-RESIZE  ( ev -- )
    DUP @ KEY-T-RESIZE = IF
        DUP 8 + @                    \ width  (code field)
        OVER 16 + @                   \ height (mods field)
        _ASHELL-ON-RESIZE
    THEN
    DROP ;

\ _ASHELL-CHECK-HW-RESIZE ( -- )
\   Poll hardware RESIZED? flag.
: _ASHELL-CHECK-HW-RESIZE  ( -- )
    TERM-RESIZED? IF
        TERM-SIZE _ASHELL-ON-RESIZE
    THEN ;

\ =====================================================================
\  §8 — Timer Tick
\ =====================================================================

VARIABLE _ASHELL-TICK-TMP

\ _ASHELL-CHECK-SERVICE ( -- worked? )
\   Runs the document's pending media work, then the app's optional
\   per-pass service.
: _ASHELL-CHECK-SERVICE  ( -- worked? )
    _ASHELL-HAS-UIDL @ IF UTUI-SERVICE ELSE FALSE THEN
    _ASHELL-DESC @ APP.SERVICE-XT @ ?DUP IF
        _ASHELL-ACTIVATE
        _ASHELL-INST @ SWAP EXECUTE OR
    THEN
    _UTUI-NEEDS-PAINT @ IF
        0 _UTUI-NEEDS-PAINT !
        ASHELL-DIRTY!
    THEN ;

: _ASHELL-CHECK-TICK  ( -- ticked? )
    FALSE
    _ASHELL-DESC @ APP.TICK-XT @ IF
        MS@ _ASHELL-TICK-TMP !
        _ASHELL-TICK-TMP @ _ASHELL-LAST-TICK @ -
        _ASHELL-TICK-MS @ >= IF
            DROP TRUE
            _ASHELL-TICK-TMP @ _ASHELL-LAST-TICK !
            _ASHELL-ACTIVATE
            _ASHELL-INST @ _ASHELL-DESC @ APP.TICK-XT @ EXECUTE
            \ If tick caused any UIDL/widget changes, auto-dirty
            _UTUI-NEEDS-PAINT @ IF
                0 _UTUI-NEEDS-PAINT !
                ASHELL-DIRTY!
            THEN
        THEN
    THEN
    \ Toast expiry: if toast just expired, trigger repaint to clear it
    ASHELL-TOAST-VISIBLE? 0= IF
        _ASHELL-TOAST-WAS-VIS @ IF
            _ASHELL-DIRTY-TOAST-RECT
            0 _ASHELL-TOAST-WAS-VIS !
            ASHELL-DIRTY!
        THEN
    THEN ;

\ =====================================================================
\  §9 — Paint
\ =====================================================================

\ Terminal-free observation of the complete ordinary root paint transaction.
\ BEGIN precedes every write. COMPLETE follows the final toast/cursor and
\ SCR-DRAW-COMPLETE, and is absent when app paint throws.
\ Observers borrow (phase root-instance context), return no values, and may
\ not change shell state. Their exceptions remain diagnostic and do not
\ interrupt ordinary CELL publication. The installer owns callback lifetime.
0 CONSTANT ASHELL-DRAW-BEGIN
1 CONSTANT ASHELL-DRAW-COMPLETE
VARIABLE _ASHELL-DRAW-OBSERVER
VARIABLE _ASHELL-DRAW-OBSERVER-CTX
VARIABLE _ASHELL-DRAW-PHASE
VARIABLE _ASHELL-DRAW-OBSERVER-IOR
0 _ASHELL-DRAW-OBSERVER ! 0 _ASHELL-DRAW-OBSERVER-CTX !
0 _ASHELL-DRAW-OBSERVER-IOR !
: ASHELL-DRAW-OBSERVE! ( xt context -- )
    _ASHELL-DRAW-OBSERVER-CTX ! _ASHELL-DRAW-OBSERVER ! ;
: ASHELL-DRAW-OBSERVER@ ( -- xt context )
    _ASHELL-DRAW-OBSERVER @ _ASHELL-DRAW-OBSERVER-CTX @ ;
: _ASHELL-DRAW-OBSERVE-CALL ( -- )
    _ASHELL-DRAW-PHASE @ _ASHELL-INST @
    _ASHELL-DRAW-OBSERVER-CTX @ _ASHELL-DRAW-OBSERVER @ EXECUTE ;
\ An observer that throws is detached, so its half-finished observation is
\ never resumed, and its error is kept for ASHELL-DRAW-OBSERVER-IOR@.  CELL
\ output does not depend on it.
: _ASHELL-DRAW-OBSERVE ( phase -- ior )
    _ASHELL-DRAW-PHASE !
    _ASHELL-DRAW-OBSERVER @ 0= IF 0 EXIT THEN
    ['] _ASHELL-DRAW-OBSERVE-CALL CATCH DUP IF
        0 0 ASHELL-DRAW-OBSERVE!
        DUP _ASHELL-DRAW-OBSERVER-IOR !
    THEN ;
: ASHELL-DRAW-OBSERVER-IOR@ ( -- ior ) _ASHELL-DRAW-OBSERVER-IOR @ ;

: _ASHELL-PAINT-BODY  ( -- )
    \ The notice this paint shows, for the app's paint to read
    _ASHELL-TOAST-LATCH
    \ Restore the cell that the cursor glyph overwrote last frame
    _ASHELL-CUR-RESTORE
    _ASHELL-ACTIVATE
    RGN-ROOT
    \ UIDL elements first (they own the background/structure)
    _ASHELL-HAS-UIDL @ IF
        UTUI-PAINT
    THEN
    \ App's custom widget painting (on top of UIDL)
    _ASHELL-DESC @ APP.PAINT-XT @ ?DUP IF
        _ASHELL-INST @ SWAP EXECUTE
    THEN
    \ A dialog the app shows, over everything the app paints
    _ASHELL-OWN-UIDL? IF DLG-HOST-PAINT THEN
    \ The notice (drawn last, on top of everything)
    _ASHELL-TOAST-SHOWN @ IF
        _ASHELL-DRAW-TOAST
    THEN
    \ Shell cursor (drawn above toast)
    _ASHELL-CUR-VIS @ IF
        _ASHELL-DRAW-CURSOR
    THEN
    \ Publish only after the complete top-level draw.  Projection failure
    \ remains diagnostic; CELL is still the universal output.
    _ASHELL-HAS-UIDL @ IF UTUI-DRAW-COMPLETE THEN ;

: _ASHELL-PAINT  ( -- )
    \ Check UIDL needs-paint flag (set by UIDL-DIRTY! hook)
    _UTUI-NEEDS-PAINT @ IF
        0 _UTUI-NEEDS-PAINT !
        ASHELL-DIRTY!
    THEN
    _ASHELL-DIRTY @ IF
        0 _ASHELL-DIRTY !
        ASHELL-DRAW-BEGIN _ASHELL-DRAW-OBSERVE DROP
        \ The widgets this paint changes ask for no paint pass of their own.
        ['] _ASHELL-PAINT-BODY UTUI-PAINTING
        SCR-DRAW-COMPLETE
        ASHELL-DRAW-COMPLETE _ASHELL-DRAW-OBSERVE DROP
        RGN-ROOT
        -1 _ASHELL-OUTPUT-PENDING !
    THEN

    \ A refused backend transaction retries the latest back buffer without
    \ rerunning application paint.  Session loss remains pending until the
    \ stream owner proves a synchronized ANSI handoff; never emit a raw
    \ fallback transaction from the paint path itself.
    _ASHELL-OUTPUT-PENDING @ SCR-DIRTY? OR 0= IF EXIT THEN
    SCR-FLUSH? SCB-S-OK = IF
        0 _ASHELL-OUTPUT-PENDING !
        \ The output that shows a notice has gone out: its time starts.
        _ASHELL-TOAST-SHOWN @ IF _ASHELL-TOAST-ARM THEN
    THEN ;

\ =====================================================================
\  §10 — Lifecycle: Init
\ =====================================================================

\ _ASHELL-LOAD-UIDL-FILE ( path-a path-u -- flag )
\   Thin wrapper around ASHELL-LOAD-UIDL that uses the shell's root
\   region and stashes the buffer for _ASHELL-TEARDOWN to FREE.
: _ASHELL-LOAD-UIDL-FILE  ( path-a path-u -- flag )
    _ASHELL-INST @ CINST-ORIGIN _ASHELL-RGN @ ASHELL-LOAD-UIDL    ( buf | 0 )
    DUP _ASHELL-UIDL-BUF !
    0<> ;

: _ASHELL-SETUP  ( desc -- )
    \ Refuse all raw terminal setup after an unsynchronized owner loss.
    _ASHELL-TERM-PREFLIGHT
    FALSE _ASHELL-APP-INIT-STARTED !
    FALSE _ASHELL-APP-QUIESCED !
    FALSE _ASHELL-APP-SHUTDOWN-CLAIMED !
    DUP APP-DESC-VALID? 0= ABORT" ashell: invalid app descriptor"
    DUP _ASHELL-DESC !
    DUP APP.COMP-DESC @ CINST-NEW
    0<> ABORT" ashell: component instance allocation failed"
    _ASHELL-INST !
    \ 1. Terminal init.  Filesystem composition is supplied by the host;
    \    app-shell consumes only the active abstract VFS.
    TRUE _ASHELL-TERM-STARTED !
    DUP APP.WIDTH @ OVER APP.HEIGHT @  APP-INIT
    \ 2. Terminal title
    DUP APP.TITLE-A @ ?DUP IF
        OVER APP.TITLE-U @  APP-TITLE!
    THEN
    \ 3. Complete optional negotiation and bind its screen backend.  This
    \    boundary returns only after the stream is either exclusively owned
    \    or safely back in ANSI mode.
    _ASHELL-TERM-ACQUIRE
    \ 4. Root region (full screen)
    0 0 SCR-H SCR-W RGN-NEW _ASHELL-RGN !
    \ 4b. Centre shell cursor
    _ASHELL-CUR-INIT
    \ 5. UIDL document
    \   Priority: inline UIDL-A > file UIDL-FILE-A > none
    DUP APP.UIDL-A @ ?DUP IF
        \ --- inline UIDL (existing path) ---
        OVER APP.UIDL-U @           ( desc uidl-a uidl-u )
        _ASHELL-RGN @               ( desc uidl-a uidl-u rgn )
        UTUI-LOAD                   ( desc flag )
        IF -1 ELSE 0 THEN
        _ASHELL-HAS-UIDL !
    ELSE
        \ --- UIDL file path (new: shell loads from VFS) ---
        DUP APP.UIDL-FILE-A @ ?DUP IF
            OVER APP.UIDL-FILE-U @  ( desc path-a path-u )
            _ASHELL-LOAD-UIDL-FILE  ( desc flag )
            _ASHELL-HAS-UIDL !
        ELSE 0 _ASHELL-HAS-UIDL ! THEN
    THEN
    \ 6. Prepare runtime state (BEFORE init callback so quit-from-init works)
    -1 _ASHELL-RUNNING !
    0 _ASHELL-OUTPUT-PENDING !
    MS@ _ASHELL-LAST-TICK !
    \ 7. App init callback
    _ASHELL-ACTIVATE
    TRUE _ASHELL-APP-INIT-STARTED !
    DUP APP.INIT-XT @ ?DUP IF
        _ASHELL-INST @ SWAP EXECUTE
    THEN
    \ 8. Escape sequence timeout
    1 KEY-TIMEOUT!
    \ 9. Initial paint
    ASHELL-DIRTY!
    \ Init may immediately request close.  Reach negotiation before
    \ invoking another app callback or touching the terminal surface.
    _ASHELL-RUNNING @ IF _ASHELL-PAINT THEN
    DROP ;

\ =====================================================================
\  §11 — Lifecycle: Shutdown
\ =====================================================================

VARIABLE _ASHELL-TD-IOR

-3210 CONSTANT ASHELL-TEARDOWN-E-STATE

\ Keep the first teardown failure.  Dependent lifecycle gates quarantine and
\ return immediately; only later local releases remain best-effort.
: _ASHELL-TD-REMEMBER  ( ior -- )
    ?DUP IF
        _ASHELL-TD-IOR @ 0= IF _ASHELL-TD-IOR ! ELSE DROP THEN
    THEN ;

: _ASHELL-TD-QUARANTINE  ( -- )
    _ASHELL-TD-IOR @ _ASHELL-QUARANTINE-IOR !
    _ASHELL-QUARANTINED-INST @ 0= IF
        _ASHELL-INST @ _ASHELL-QUARANTINED-INST !
    THEN
    0 _ASHELL-RUNNING ! ;

: _ASHELL-TD-QUIESCE  ( -- )
    \ Retained UIDL sources are a host-owned barrier and may exist even when
    \ setup did not reach the application-init callback boundary.
    _ASHELL-HAS-UIDL @ IF
        UTUI-QUIESCE ?DUP IF THROW THEN
    THEN
    _ASHELL-APP-INIT-STARTED @ 0= IF
        TRUE _ASHELL-APP-QUIESCED ! EXIT
    THEN
    _ASHELL-APP-QUIESCED @ IF EXIT THEN
    _ASHELL-INST @ 0= IF ASHELL-TEARDOWN-E-STATE THROW THEN
    _ASHELL-DESC @ 0= IF ASHELL-TEARDOWN-E-STATE THROW THEN
    _ASHELL-DESC @ APP.QUIESCE-XT @ ?DUP IF
        _ASHELL-ACTIVATE
        _ASHELL-INST @ SWAP EXECUTE ?DUP IF THROW THEN
    THEN
    TRUE _ASHELL-APP-QUIESCED ! ;

: _ASHELL-TD-APP  ( -- )
    \ Arbitrary app cleanup is not trusted to avoid EMIT/TYPE/ANSI.  Run it
    \ only after the terminal close stage proves raw output safe.
    _ASHELL-TERM-ANSI-SAFE @ 0= IF EXIT THEN
    _ASHELL-APP-INIT-STARTED @ 0= IF EXIT THEN
    _ASHELL-APP-SHUTDOWN-CLAIMED @ IF EXIT THEN
    \ A descriptor may have been stored before CINST-NEW failed.  Never
    \ invoke an app callback without the live instance required by its ABI.
    _ASHELL-INST @ 0= IF ASHELL-TEARDOWN-E-STATE THROW THEN
    _ASHELL-DESC @ 0= IF ASHELL-TEARDOWN-E-STATE THROW THEN
    TRUE _ASHELL-APP-SHUTDOWN-CLAIMED !
    _ASHELL-ACTIVATE
    _ASHELL-DESC @ APP.SHUTDOWN-XT @ ?DUP IF
        _ASHELL-INST @ SWAP EXECUTE
    THEN ;

: _ASHELL-TD-UIDL  ( -- )
    \ A dialog the app never answered goes with it.
    _ASHELL-OWN-UIDL? IF DLG-DISCARD THEN
    _ASHELL-HAS-UIDL @ IF
        UTUI-DETACH
        0 _ASHELL-HAS-UIDL !
    THEN ;

: _ASHELL-TD-UIDL-BUF  ( -- )
    _ASHELL-UIDL-BUF DUP @ SWAP 0 SWAP ! ?DUP IF
        ASHELL-FREE-UIDL-BUF
    THEN ;

: _ASHELL-TD-REGION  ( -- )
    _ASHELL-RGN DUP @ SWAP 0 SWAP ! ?DUP IF
        RGN-FREE
    THEN ;

: _ASHELL-TD-TERM-CLOSE  ( -- )
    _ASHELL-TERM-OWNS @ 0= IF EXIT THEN
    \ Fail closed before invoking owner code.  A THROW or any result other
    \ than OK/FALSE therefore leaves the complete shell in quarantine.
    FALSE _ASHELL-TERM-ANSI-SAFE !
    0
    _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
    SWAP _ASHT.CLOSE-XT @ EXECUTE
    _ASHELL-TERM-RESULT!
    DUP SCB-S-OK <> IF _ASHELL-TERM-THROW THEN
    DROP
    _ASHELL-TERM-OWNS @ IF
        SCB-S-SESSION-LOST _ASHELL-TERM-THROW
    THEN ;

: _ASHELL-TD-TERM-RELEASE  ( -- )
    _ASHELL-TERM-STARTED @ 0= IF EXIT THEN
    _ASHELL-TERM-ANSI-SAFE @ IF
        APP-SHUTDOWN
    ELSE
        APP-SHUTDOWN-QUIET
    THEN ;

: _ASHELL-TD-INST  ( -- )
    \ CINST-FREE invokes the component's arbitrary state finalizer.  Once the
    \ binary stream is lost, retain the live instance and its nested resources
    \ for the same outer reset/reload boundary instead of risking terminal I/O
    \ or silently freeing state without its owner cleanup.
    _ASHELL-TERM-ANSI-SAFE @ 0= IF
        _ASHELL-QUARANTINED-INST @ 0= IF
            _ASHELL-INST @ ?DUP IF
                DUP _ASHELL-QUARANTINED-INST !
                0 _ASHELL-INST !
                DROP
            THEN
        THEN
        EXIT
    THEN
    _ASHELL-INST DUP @ SWAP 0 SWAP ! ?DUP IF CINST-FREE THEN ;

\ _ASHELL-TEARDOWN ( -- ior )
\   Nonthrowing ordered teardown.  Quiesce, terminal close, app shutdown, and
\   UIDL detach are hard gates: failure preserves every later resource and
\   latches quarantine.  After those gates, local releases are best-effort.
\   ASHELL-RUN decides whether a primary execution error takes precedence.
: _ASHELL-TEARDOWN  ( -- ior )
    ASHELL-TERMINAL-QUARANTINED? IF
        _ASHELL-QUARANTINE-IOR @ DUP 0= IF
            DROP ASHELL-TEARDOWN-E-STATE
        THEN
        EXIT
    THEN
    0 _ASHELL-TD-IOR !
    ['] _ASHELL-TD-QUIESCE CATCH _ASHELL-TD-REMEMBER
    _ASHELL-TD-IOR @ IF
        _ASHELL-TD-QUARANTINE _ASHELL-TD-IOR @ EXIT
    THEN
    ['] _ASHELL-TD-TERM-CLOSE CATCH _ASHELL-TD-REMEMBER
    _ASHELL-TD-IOR @ IF
        _ASHELL-TD-QUARANTINE _ASHELL-TD-IOR @ EXIT
    THEN
    ['] _ASHELL-TD-APP      CATCH _ASHELL-TD-REMEMBER
    _ASHELL-TD-IOR @ IF
        _ASHELL-TD-QUARANTINE _ASHELL-TD-IOR @ EXIT
    THEN
    ['] _ASHELL-TD-UIDL     CATCH _ASHELL-TD-REMEMBER
    _ASHELL-TD-IOR @ IF
        _ASHELL-TD-QUARANTINE _ASHELL-TD-IOR @ EXIT
    THEN
    ['] _ASHELL-TD-UIDL-BUF CATCH _ASHELL-TD-REMEMBER
    ['] _ASHELL-TD-REGION   CATCH _ASHELL-TD-REMEMBER
    ['] _ASHELL-TD-TERM-RELEASE CATCH _ASHELL-TD-REMEMBER
    ['] _ASHELL-TD-INST     CATCH _ASHELL-TD-REMEMBER
    \ Every dependent gate succeeded.  Reset shell state after the remaining
    \ best-effort local releases so no stale handle can reach a later run.
    0 _ASHELL-DESC !
    _ASHELL-TERM-ANSI-SAFE @ IF 0 _ASHELL-INST ! THEN
    0 _ASHELL-RGN !
    0 _ASHELL-HAS-UIDL !
    0 _ASHELL-UIDL-BUF !
    0 _ASHELL-ACTIVE-CTX !
    0 _ASHELL-RUNNING !
    0 _ASHELL-DIRTY !
    0 _ASHELL-OUTPUT-PENDING !
    FALSE _ASHELL-TERM-STARTED !
    FALSE _ASHELL-APP-INIT-STARTED !
    FALSE _ASHELL-APP-QUIESCED !
    FALSE _ASHELL-APP-SHUTDOWN-CLAIMED !
    0 _ASHELL-QUARANTINE-IOR !
    _ASHELL-POST-RESET
    0 _ASHELL-CUR-VIS !
    _ASHELL-TOAST-FREE
    _ASHELL-TD-IOR @ ;

\ =====================================================================
\  §11b — Stack Balance
\ =====================================================================
\
\  A pass of the loop must leave core 0's two stacks where it began, and
\  so must each of its phases: the terminal service, input, the posted
\  actions, the service, the tick and the paint.  Only the shell knows
\  that, so the shell checks it.  The loop's first check records the
\  data-stack pointer (R14) and the return-stack pointer (R15), and each
\  later check compares them with that record: at the start of every
\  pass, which covers the loop's work between passes and a close the app
\  refused, and after each phase.  The checks read the pointers, since
\  DEPTH counts from core 0's foreground stack base and is wrong in any
\  other context, and the pass calls every one of them itself, so each
\  sees the return stack at the same depth.
\
\  A difference names its phase and the change in cells.  Cells a phase
\  left on the data stack are removed: the check puts the pointer back
\  where the pass began, and the loop goes on.  Cells a phase took from
\  it belonged to the shell or its callers and are gone.  The return
\  stack holds the return addresses the pass and its callers go back
\  through, and no word returns with cells left above its own return
\  address, so a difference there means a word set the pointer itself or
\  a THROW unwound to a frame that was gone, and no check can rebuild the
\  frame it is called from.  A phase that took data-stack cells or moved
\  the return stack either way therefore closes the shell: the check
\  throws ASHELL-STACK-E-LOST, which ASHELL-RUN passes on after its
\  teardown.
\
\  The report lasts for the session.  ASHELL-STACK-FAULTS counts every
\  check that found a difference, and the first difference's phase and
\  its change on each stack stay as that check found them.  The first
\  difference a run goes on past is also said in an error notice.  The
\  checks run in every build and have no switch, unlike the checks
\  every-frame mode adds (check-mode.f): a balanced check costs 26
\  simulator steps, and a switch that is off by default would leave runs
\  unguarded.

\ The phases a check names.  A check at a pass's start names the loop
\ between passes.
0 CONSTANT _ASHELL-PH-LOOP
1 CONSTANT _ASHELL-PH-TERMINAL
2 CONSTANT _ASHELL-PH-INPUT
3 CONSTANT _ASHELL-PH-POSTED
4 CONSTANT _ASHELL-PH-SERVICE
5 CONSTANT _ASHELL-PH-TICK
6 CONSTANT _ASHELL-PH-PAINT

\ _ASHELL-PHASE$ ( phase -- c-addr u )
\   The phase's name, as the report and the notice give it.  The text is
\   compiled here, so it lasts as long as the shell.
: _ASHELL-PHASE$  ( phase -- c-addr u )
    CASE
        _ASHELL-PH-LOOP     OF S" the loop between passes" ENDOF
        _ASHELL-PH-TERMINAL OF S" the terminal service" ENDOF
        _ASHELL-PH-INPUT    OF S" input" ENDOF
        _ASHELL-PH-POSTED   OF S" the posted actions" ENDOF
        _ASHELL-PH-SERVICE  OF S" the service" ENDOF
        _ASHELL-PH-TICK     OF S" the tick" ENDOF
        _ASHELL-PH-PAINT    OF S" the paint" ENDOF
        >R S" a phase" R>
    ENDCASE ;

-3212 CONSTANT ASHELL-STACK-E-LOST

\ The record every check compares with, which the loop's first check
\ makes: the data-stack and return-stack pointers it saw, 0 until then.
VARIABLE _ASHELL-SP0
0 _ASHELL-SP0 !
VARIABLE _ASHELL-RP0
0 _ASHELL-RP0 !

\ The report: how many checks have found a difference since boot, and the
\ first one's phase and its change on each stack in cells, more than zero
\ when the phase left cells and less when it took them.
VARIABLE ASHELL-STACK-FAULTS
0 ASHELL-STACK-FAULTS !
VARIABLE ASHELL-STACK-PHASE-A
0 ASHELL-STACK-PHASE-A !
VARIABLE ASHELL-STACK-PHASE-U
0 ASHELL-STACK-PHASE-U !
VARIABLE ASHELL-STACK-DATA
0 ASHELL-STACK-DATA !
VARIABLE ASHELL-STACK-RETURN
0 ASHELL-STACK-RETURN !

\ ASHELL-STACK-PHASE ( -- c-addr u )
\   The first difference's phase, or 0 0 while no check has found one.
: ASHELL-STACK-PHASE  ( -- c-addr u )
    ASHELL-STACK-PHASE-A @ ASHELL-STACK-PHASE-U @ ;

\ The difference the check in hand found, and whether this run has said
\ one in a notice yet.
VARIABLE _ASHELL-SF-A
VARIABLE _ASHELL-SF-U
VARIABLE _ASHELL-SF-D
VARIABLE _ASHELL-SF-R
VARIABLE _ASHELL-SF-SAID
0 _ASHELL-SF-SAID !

\ The notice that says what a check removed: the phase, and how many
\ cells it left.  It is written in a heap block as long as its parts,
\ which a first pass with no block measures.  The shell's notice keeps its
\ own copy, so the block goes back at once.  Without memory for the block
\ the notice says the same without the phase and the count.
VARIABLE _ASHELL-SN-A     \ the block, or 0 while the parts are measured
VARIABLE _ASHELL-SN-U     \ the bytes written or measured
0 _ASHELL-SN-A !
0 _ASHELL-SN-U !
10000 CONSTANT _ASHELL-SN-MS

: _ASHELL-SN+  ( c-addr u -- )
    _ASHELL-SN-A @ IF
        DUP >R _ASHELL-SN-A @ _ASHELL-SN-U @ + SWAP MOVE R>
    ELSE
        NIP
    THEN
    _ASHELL-SN-U +! ;

: _ASHELL-SN-TEXT  ( -- )
    S" Stack check: " _ASHELL-SN+
    _ASHELL-SF-A @ _ASHELL-SF-U @ _ASHELL-SN+
    S"  left " _ASHELL-SN+
    _ASHELL-SF-D @ NUM>STR _ASHELL-SN+
    _ASHELL-SF-D @ 1 = IF
        S"  cell on the data stack, and the shell removed it."
    ELSE
        S"  cells on the data stack, and the shell removed them."
    THEN _ASHELL-SN+ ;

: _ASHELL-STACK-NOTICE  ( -- )
    0 _ASHELL-SN-A !  0 _ASHELL-SN-U !  _ASHELL-SN-TEXT
    _ASHELL-SN-U @ ALLOCATE IF
        DROP
        S" Stack check: cells were left on the data stack, and the shell removed them."
        _ASHELL-SN-MS ASHELL-SEVERITY-ERROR ASHELL-NOTICE EXIT
    THEN
    _ASHELL-SN-A !  0 _ASHELL-SN-U !  _ASHELL-SN-TEXT
    _ASHELL-SN-A @ _ASHELL-SN-U @
        _ASHELL-SN-MS ASHELL-SEVERITY-ERROR ASHELL-NOTICE
    _ASHELL-SN-A @ FREE  0 _ASHELL-SN-A ! ;

\ _ASHELL-CELLS ( bytes -- cells )
\   A stack pointer's change in bytes as the change in its stack's cells,
\   more than zero when the stack grew.  Both stacks grow down.
: _ASHELL-CELLS  ( bytes -- cells )  NEGATE 1 CELLS / ;

\ _ASHELL-STACK-REPORT ( phase data-bytes return-bytes -- close? )
\   Report a difference a check found after PHASE: how far each stack
\   pointer moved from the record.  True when the shell must close, since
\   the phase took data-stack cells or moved the return stack.  Otherwise
\   the shell goes on, and a notice says so the first time in a run.
: _ASHELL-STACK-REPORT  ( phase data-bytes return-bytes -- close? )
    _ASHELL-CELLS _ASHELL-SF-R !  _ASHELL-CELLS _ASHELL-SF-D !
    _ASHELL-PHASE$ _ASHELL-SF-U ! _ASHELL-SF-A !
    ASHELL-STACK-FAULTS @ 0= IF
        _ASHELL-SF-A @ ASHELL-STACK-PHASE-A !
        _ASHELL-SF-U @ ASHELL-STACK-PHASE-U !
        _ASHELL-SF-D @ ASHELL-STACK-DATA !
        _ASHELL-SF-R @ ASHELL-STACK-RETURN !
    THEN
    1 ASHELL-STACK-FAULTS +!
    _ASHELL-SF-R @ 0<> _ASHELL-SF-D @ 0< OR IF TRUE EXIT THEN
    _ASHELL-SF-SAID @ 0= IF
        TRUE _ASHELL-SF-SAID !  _ASHELL-STACK-NOTICE
    THEN
    FALSE ;

\ _ASHELL-STACKS ( phase -- )
\   The check after PHASE.  The loop's first check records both stack
\   pointers; each later one compares them with the record.  Cells the
\   phase left are removed, and the pass goes on; a phase that took cells
\   or moved the return stack throws ASHELL-STACK-E-LOST.  Every check
\   reads the pointers with PHASE on the data stack and one call below the
\   pass, as the record was made, so a balanced pass finds both the same.
\   That comparison comes first, since it is all a balanced pass runs.
\   Until the record is made _ASHELL-SP0 holds 0, which no stack pointer
\   equals, so the loop's first check goes on to make it.
: _ASHELL-STACKS  ( phase -- )
    SP@ _ASHELL-SP0 @ XOR  RP@ _ASHELL-RP0 @ XOR  OR 0= IF DROP EXIT THEN
    _ASHELL-SP0 @ 0= IF
        SP@ _ASHELL-SP0 !  RP@ _ASHELL-RP0 !  DROP EXIT
    THEN
    SP@ _ASHELL-SP0 @ -  RP@ _ASHELL-RP0 @ -
    \ PHASE and both changes wait on the return stack while the data stack
    \ goes back to where the pass began, one cell above the record, which
    \ was the cell PHASE took.
    >R >R >R  _ASHELL-SP0 @ CELL+ SP!  R> R> R>
    _ASHELL-STACK-REPORT IF ASHELL-STACK-E-LOST THROW THEN ;

\ _ASHELL-STACKS-ARM ( -- )
\   The loop starts: its first check records the stacks, and the first
\   difference the run goes on past will be said in a notice.
: _ASHELL-STACKS-ARM  ( -- )  0 _ASHELL-SP0 !  FALSE _ASHELL-SF-SAID ! ;

\ =====================================================================
\  §12 — Event Loop
\ =====================================================================

\ Idle waiting.  A pass that did no work and left nothing pending sleeps
\ until input arrives, an interrupt is requested, or the next moment the
\ shell must act.  Every further pass before then would find the same state
\ and do nothing, so the sleep skips only redundant passes.  IDLE-UNTIL may
\ return early; the loop then checks everything as usual.  Another core
\ that posts or quits must also wake this one, for example with an IPI.

: _ASHELL-UMIN  ( a b -- min )
    2DUP U< IF DROP ELSE NIP THEN ;

\ _ASHELL-PAINT-DUE? ( -- flag )
\   True when paint has drawing to do or a refused flush to retry.
: _ASHELL-PAINT-DUE?  ( -- flag )
    _ASHELL-DIRTY @ _UTUI-NEEDS-PAINT @ OR _ASHELL-OUTPUT-PENDING @ OR
    0<> SCR-DIRTY? OR ;

\ ASHELL-PAINT-PENDING? ( -- flag )
\   True while a paint is due or its output has not gone out: a change has
\   asked for a paint that has not run, or the last paint's frame is still
\   being published.  A terminal owner asks it before work that must find
\   every counted change drawn.
: ASHELL-PAINT-PENDING?  ( -- flag )  _ASHELL-PAINT-DUE? ;

\ _ASHELL-TERM-PENDING? ( -- flag )
\   True while a live optional owner holds work for its next service or
\   poll that no input interrupt announces.
: _ASHELL-TERM-PENDING?  ( -- flag )
    _ASHELL-TERM-OWNS @ 0= IF FALSE EXIT THEN
    _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
    SWAP _ASHT.PENDING-XT @ EXECUTE 0<> ;

\ _ASHELL-TERM-HELD? ( -- flag )
\   True while a live optional owner holds the rest of an input event it
\   has received, which its next polls give.
: _ASHELL-TERM-HELD?  ( -- flag )
    _ASHELL-TERM-OWNS @ 0= IF FALSE EXIT THEN
    _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
    SWAP _ASHT.HELD-XT @ EXECUTE 0<> ;

\ _ASHELL-TERM-DEADLINE ( -- ms|-1 )
\   The next moment a live optional owner must act without input, or -1.
: _ASHELL-TERM-DEADLINE  ( -- ms|-1 )
    _ASHELL-TERM-OWNS @ 0= IF -1 EXIT THEN
    _ASHELL-TERM-OWNER @ DUP _ASHT.CONTEXT @
    SWAP _ASHT.DEADLINE-XT @ EXECUTE ;

: _ASHELL-WORK-PENDING?  ( -- flag )
    _ASHELL-POST-TAIL @ _ASHELL-POST-HEAD @ < IF TRUE EXIT THEN
    _ASHELL-PAINT-DUE? IF TRUE EXIT THEN
    _ASHELL-TERM-PENDING? ;

\ _ASHELL-TICK-DEADLINE ( -- ms|-1 )
\   When the next tick falls due, or -1 for an app without a tick.
: _ASHELL-TICK-DEADLINE  ( -- ms|-1 )
    _ASHELL-DESC @ APP.TICK-XT @ 0= IF -1 EXIT THEN
    _ASHELL-LAST-TICK @ _ASHELL-TICK-MS @ + ;

\ _ASHELL-NEXT-DEADLINE ( -- ms|-1 )
\   The next moment the shell must act without input: the next tick, a
\   shown toast's expiry, or the terminal owner's deadline.  A toast no
\   paint has shown yet has no expiry;
\   raising it asked for the paint that starts its time.  Nothing wakes a
\   sleeping core when the terminal is resized, so without an owner,
\   which reports resizes as input, the hardware flag is still polled
\   once a tick.
: _ASHELL-NEXT-DEADLINE  ( -- ms|-1 )
    _ASHELL-TICK-DEADLINE
    _ASHELL-TOAST-WAS-VIS @ _ASHELL-TOAST-ARMED @ AND IF
        _ASHELL-TOAST-EXPIRY @ _ASHELL-UMIN
    THEN
    _ASHELL-TERM-DEADLINE _ASHELL-UMIN
    _ASHELL-TERM-OWNS @ 0= IF MS@ _ASHELL-TICK-MS @ + _ASHELL-UMIN THEN ;

: _ASHELL-DISPATCH-EVENT  ( -- )
    \ Resize events first, then the established event-specific path.
    _ASHELL-EV _ASHELL-CHECK-RESIZE
    _ASHELL-EV @ DUP KEY-T-MOUSE = IF
        DROP _ASHELL-EV _ASHELL-DISPATCH-MOUSE
    ELSE
        KEY-T-RESIZE <> IF _ASHELL-EV _ASHELL-DISPATCH-KEY THEN
    THEN ;

\ Whether the pass consumed input, ran a posted action, a service or a
\ tick, or had a paint to do.  It is kept here rather than on the data
\ stack, so at each of the pass's checks the stacks stand where it began.
VARIABLE _ASHELL-WORKED
0 _ASHELL-WORKED !
: _ASHELL-WORKED+  ( flag -- )  IF TRUE _ASHELL-WORKED ! THEN ;

\ _ASHELL-PASS ( -- )
\   One pass of the event loop.  _ASHELL-WORKED says whether it consumed
\   input, ran a posted action, a service or a tick, or painted.  The pass
\   checks core 0's stacks as it starts and after each phase (§11b).
: _ASHELL-PASS  ( -- )
    _ASHELL-PH-LOOP _ASHELL-STACKS
    FALSE _ASHELL-WORKED !
    \ 1. Advance the exclusive owner before any application callback.
    \    A safe remote close may clear ownership and resume KEY-POLL;
    \    an unsafe loss THROWs directly to quiet teardown.
    _ASHELL-TERM-SERVICE
    _ASHELL-PH-TERMINAL _ASHELL-STACKS
    \ 2. Non-blocking normalized or legacy input poll
    _ASHELL-POLL-INPUT DUP IF _ASHELL-DISPATCH-EVENT THEN _ASHELL-WORKED+
    \ 3. Enhanced resize is authoritative while its owner is live.
    _ASHELL-TERM-OWNS @ 0= IF _ASHELL-CHECK-HW-RESIZE THEN
    _ASHELL-PH-INPUT _ASHELL-STACKS
    \ 4. Deferred actions
    _ASHELL-DRAIN-POSTED _ASHELL-WORKED+
    _ASHELL-PH-POSTED _ASHELL-STACKS
    \ A deferred action may request close.  Return to the negotiation
    \ boundary before any further app callback, paint, or scheduler hop.
    _ASHELL-RUNNING @ 0= IF EXIT THEN
    \ 5. Work due now that no input announces, then the timer tick
    _ASHELL-CHECK-SERVICE _ASHELL-WORKED+
    _ASHELL-PH-SERVICE _ASHELL-STACKS
    _ASHELL-RUNNING @ 0= IF EXIT THEN
    _ASHELL-CHECK-TICK _ASHELL-WORKED+
    _ASHELL-PH-TICK _ASHELL-STACKS
    \ A tick may request close.  Treat that as another hard
    \ lifecycle boundary before paint or a scheduler hop.
    _ASHELL-RUNNING @ 0= IF EXIT THEN
    \ 6. Paint (only if dirty).  While the owner holds the rest of an input
    \    event, such as a scroll's further detents, the passes that take it
    \    come first, so the paint shows the event whole: a frame of the steps
    \    between would be overtaken before it could be shown.
    _ASHELL-PAINT-DUE? _ASHELL-WORKED+
    _ASHELL-TERM-HELD? 0= IF _ASHELL-PAINT THEN
    _ASHELL-PH-PAINT _ASHELL-STACKS ;

: _ASHELL-LOOP  ( -- )
    \ _ASHELL-RUNNING and _ASHELL-LAST-TICK already set by _ASHELL-SETUP
    BEGIN
        _ASHELL-RUNNING @
    WHILE
        _ASHELL-PASS
        _ASHELL-RUNNING @ IF
            \ 7. Sleep through passes that would do nothing.
            _ASHELL-WORKED @ _ASHELL-WORK-PENDING? OR 0= IF
                _ASHELL-NEXT-DEADLINE IDLE-UNTIL
            THEN
            \ 8. Cooperative yield.
            YIELD?
        THEN
    REPEAT ;

\ _ASHELL-LOOP-UNTIL-CLOSED ( -- )
\   A normal ASHELL-QUIT is only a request.  CANCEL and DEFER both keep
\   the app alive; DEFER remains distinct so an app can report pending
\   work and issue ASHELL-QUIT again when that work completes.  The stack
\   checks keep one record across a close the app refuses, so the first
\   pass after it covers the close's own callback.
: _ASHELL-LOOP-UNTIL-CLOSED  ( -- )
    _ASHELL-STACKS-ARM
    BEGIN
        _ASHELL-LOOP
        APP-CLOSE-R-QUIT ASHELL-REQUEST-CLOSE
        APP-CLOSE-D-ALLOW = IF EXIT THEN
        ASHELL-CANCEL-QUIT
    AGAIN ;

\ =====================================================================
\  §13 — Main Entry Point
\ =====================================================================

\ ASHELL-RUN ( desc -- )
\   Run an application.  Blocks until ASHELL-QUIT is called or the
\   app's init/event/tick/paint callback THROWs.  Ordered teardown either
\   completes or preserves the whole live shell at its first hard-gate
\   failure for external attachment hard-reset/drain and reinitialization.
VARIABLE _ASHELL-RUN-IOR

: _ASHELL-RUN-FINISH  ( primary-ior -- )
    _ASHELL-RUN-IOR !
    _ASHELL-TEARDOWN                 ( cleanup-ior )
    _ASHELL-RUN-IOR @ ?DUP IF
        NIP THROW                    \ primary execution error wins
    THEN
    ?DUP IF THROW THEN ;             \ otherwise surface cleanup failure

: ASHELL-RUN  ( desc -- )
    ['] _ASHELL-SETUP CATCH ?DUP IF
        _ASHELL-RUN-FINISH
    THEN
    ['] _ASHELL-LOOP-UNTIL-CLOSED CATCH _ASHELL-RUN-FINISH ;

\ =====================================================================
\  §14 — Guard (Concurrency Safety)
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _ashell-guard

' ASHELL-RUN     CONSTANT _ashell-run-xt
' ASHELL-QUIT    CONSTANT _ashell-quit-xt
' ASHELL-DIRTY!  CONSTANT _ashell-dirty-xt
' ASHELL-REGION  CONSTANT _ashell-region-xt
' ASHELL-TICK-MS! CONSTANT _ashell-tick-ms-xt
' ASHELL-POST    CONSTANT _ashell-post-xt
' ASHELL-UIDL?   CONSTANT _ashell-uidl-xt
' ASHELL-DESC    CONSTANT _ashell-desc-xt
' ASHELL-INSTANCE CONSTANT _ashell-inst-xt
' ASHELL-REQUEST-CLOSE CONSTANT _ashell-request-close-xt
' ASHELL-TOAST   CONSTANT _ashell-toast-xt
' ASHELL-TOAST-WARNING CONSTANT _ashell-toast-warning-xt
' ASHELL-TOAST-ERROR CONSTANT _ashell-toast-error-xt
' ASHELL-NOTICE  CONSTANT _ashell-notice-xt
' ASHELL-TOAST-VISIBLE? CONSTANT _ashell-toast-vis-xt
' ASHELL-PAINT-PENDING? CONSTANT _ashell-paint-pending-xt

\ ASHELL-RUN is an owner-core lifecycle driver and deliberately does not
\ hold WITH-GUARD across its yielding event loop.  CATCH is task-aware and
\ may span TASK-YIELD; a lifetime guard still must not monopolize shared
\ shell metadata while the owner task is parked.  Short bounded mutation
\ and accessor entry points remain guarded below.
: ASHELL-RUN      _ashell-run-xt EXECUTE ;
\ ASHELL-QUIT is an idempotent aligned stop signal.  Keep it lock-free so
\ callbacks and worker/host control paths can request negotiation even if a
\ bounded shell operation currently owns the metadata guard.
: ASHELL-QUIT     _ashell-quit-xt EXECUTE ;
: ASHELL-DIRTY!   _ashell-dirty-xt    _ashell-guard WITH-GUARD ;
: ASHELL-REGION   _ashell-region-xt   _ashell-guard WITH-GUARD ;
: ASHELL-TICK-MS! _ashell-tick-ms-xt  _ashell-guard WITH-GUARD ;
: ASHELL-POST     _ashell-post-xt     _ashell-guard WITH-GUARD ;
: ASHELL-UIDL?    _ashell-uidl-xt     _ashell-guard WITH-GUARD ;
: ASHELL-DESC     _ashell-desc-xt     _ashell-guard WITH-GUARD ;
: ASHELL-INSTANCE _ashell-inst-xt     _ashell-guard WITH-GUARD ;
\ Close negotiation dispatches arbitrary app code and may park for user
\ confirmation.  It is owner-core lifecycle work, never a guarded metadata
\ critical section; cross-core callers must post the request to the owner.
: ASHELL-REQUEST-CLOSE _ashell-request-close-xt EXECUTE ;
: ASHELL-TOAST    _ashell-toast-xt    _ashell-guard WITH-GUARD ;
: ASHELL-TOAST-WARNING _ashell-toast-warning-xt _ashell-guard WITH-GUARD ;
: ASHELL-TOAST-ERROR _ashell-toast-error-xt _ashell-guard WITH-GUARD ;
: ASHELL-NOTICE   _ashell-notice-xt   _ashell-guard WITH-GUARD ;
: ASHELL-TOAST-VISIBLE? _ashell-toast-vis-xt _ashell-guard WITH-GUARD ;
: ASHELL-PAINT-PENDING? _ashell-paint-pending-xt _ashell-guard WITH-GUARD ;
[THEN] [THEN]
HERE _ASHELL-OWNED-LIMIT !
