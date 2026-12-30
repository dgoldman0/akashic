\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  desk.f — TUI Multi-App Desktop (APP-DESC Application)
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: DESK- / _DESK-
\  Depends on: akashic-tui-app-shell, akashic-tui-applet-host,
\              akashic-tui-app-desc,
\              akashic-tui-uidl-tui, akashic-tui-screen,
\              akashic-tui-region, akashic-tui-draw,
\              akashic-tui-keys, akashic-liraq-uidl
\
\  Multi-app desktop with dynamic tiling.  Runs as a normal
\  APP-DESC app inside app-shell.f — no private event loop.
\
\
\  Tiling algorithm:
\    Given N visible apps and usable area W × H:
\    - cols = ceil(sqrt(N)), rows = ceil(N / cols)  (V-pref)
\    - rows = ceil(sqrt(N)), cols = ceil(N / rows)  (H-pref)
\    - tile-w = (W - (cols-1)) / cols, tile-h = (H - (rows-1)) / rows
\    - remainder to last col/row
\    - 1-cell dividers between adjacent tiles
\    - Taskbar occupies the bottom row
\
\  Public API:
\    DESK-LAUNCH       ( desc -- id )  Launch sub-app, return slot ID
\    DESK-CLOSE-ID     ( id -- )       Close sub-app by ID
\    DESK-REQUEST-CLOSE-ID ( id reason -- decision )  Negotiate/close
\    DESK-FOCUS-ID     ( id -- )       Focus sub-app by ID
\    DESK-MINIMIZE-ID  ( id -- )       Minimize by ID
\    DESK-RESTORE      ( -- )          Restore last minimized
\    DESK-FULLFRAME!   ( flag -- )     Toggle full-frame focused
\    DESK-TOGGLE-VH    ( -- )          Toggle V/H tiling pref
\    DESK-RELAYOUT     ( -- )          Recompute tile grid
\    DESK-SLOT-COUNT   ( -- n )        Number of live slots
\    DESK-VCOUNT       ( -- n )        Number of visible slots
\    DESK-SANDBOX-CONFIGURE ( policy|0 capacity slice allowance workers -- status )
\                                      Configure the sandbox before run
\    DESK-PRACTICE     ( -- head | 0 )  Active validated Practice head
\    DESK-CONTEXT      ( -- ctx | 0 )   Active root Context
\    DESK-RECOVERY?    ( -- flag )      Practice in recovery: places read-only, no Practice residents or sandbox
\    DESK-PRACTICE-POLICY ( -- record | 0 ) The policy the head pins, when Desk has it
\    DESK-PRACTICE-BINDINGS ( -- record | 0 ) The bindings the head pins, when it binds any
\    DESK-CATALOG      ( -- catalog|0 ) Installed app catalog
\    DESK-TRY-LAUNCH   ( desc -- id ior ) Transactional sub-app launch
\    DESK-QUEUE-BUILTIN ( desc flags -- ) Install a built-in before run
\    DESK-QUEUE-COMPONENT ( comp-desc -- ) Install a component with no lens before run
\    DESK-HOST-LIFECYCLE! ( init fini context -- ) Set host composition hooks
\    DESK-PACKAGE-RESOLVER! ( xt context -- ) Set lazy package resolver
\    DESK-PACKAGE-RELEASER! ( xt context -- ) Set descriptor releaser
\    DESK-RUN          ( -- )          Fill desc, call ASHELL-RUN
\ =================================================================

PROVIDED akashic-tui-desk

REQUIRE ../../app-shell.f
REQUIRE ../../status-field-model.f
REQUIRE ../../applet-host/host.f
REQUIRE ../../app-desc.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../screen.f
REQUIRE ../../region.f
REQUIRE ../../draw.f
REQUIRE ../../keys.f
REQUIRE ../../color.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/list.f
REQUIRE ../../app-catalog.f
REQUIRE ../../app-loader.f
REQUIRE ../../app-builder.f
REQUIRE ../../../utils/toml.f
REQUIRE ../../../liraq/uidl.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../runtime/practice-activation.f
REQUIRE ../../../runtime/practice-script.f
REQUIRE ../../../runtime/chiplet-bridge.f
REQUIRE ../../../runtime/vfs-practice-policy.f
REQUIRE ../../../runtime/vfs-practice-manifest.f
REQUIRE ../../../runtime/vfs-practice-binding.f
REQUIRE ../../../runtime/resident.f
REQUIRE ../../../runtime/resource-registry.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../interop/qualified-locator.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/intent-locator.f
REQUIRE ../../../interop/job.f
REQUIRE ../../../net/tls-trust-registry.f
REQUIRE ../../../net/web-roots.f
REQUIRE ../../../net/external-io.f
REQUIRE ../../../interop/capability-facet.f
REQUIRE ../../../utils/fs/held-files.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../utils/later-root.f
REQUIRE schedule-broker.f
REQUIRE desk-web.f
REQUIRE ../../../interop/run-authority.f
REQUIRE ../../../interop/sandbox-capability.f
REQUIRE ../../../interop/resource-owners.f
REQUIRE sandbox-surface.f
REQUIRE schedule-surface.f
REQUIRE script-surface.f
REQUIRE keyring-surface.f
REQUIRE install-surface.f
REQUIRE review-surface.f
REQUIRE ../../../atproto/account-service.f

\ =====================================================================
\  §1 — Host Slot Compatibility Views
\ =====================================================================
\
\  The generic host owns allocation and lifecycle. Desk keeps these aliases
\  for its layout/chrome code and focused compatibility fixtures.
\
\  State values:
\    0 = empty (should not appear in live list)
\    1 = running (visible, not focused)
\    2 = minimized (alive but hidden)
\    3 = focused (visible + receives input)

AHS-SIZE CONSTANT _SLOT-SZ

AHS-S-EMPTY     CONSTANT _ST-EMPTY
AHS-S-RUNNING   CONSTANT _ST-RUNNING
AHS-S-MINIMIZED CONSTANT _ST-MINIMIZED
AHS-S-FOCUSED   CONSTANT _ST-FOCUSED

CREATE DESK-COMP-DESC COMP-DESC ALLOT
CREATE DESK-DESC      APP-DESC ALLOT

\ Slot field access helpers  ( slot-addr -- field-addr )
: _SL-DESC     ( sa -- a ) AHS.DESC ;
: _SL-INST     ( sa -- a ) AHS.INST ;
: _SL-RGN      ( sa -- a ) AHS.RGN ;
: _SL-STATE    ( sa -- a ) AHS.STATE ;
: _SL-UCTX     ( sa -- a ) AHS.UCTX ;
: _SL-HAS-UIDL ( sa -- a ) AHS.HAS-UIDL ;
: _SL-NEXT     ( sa -- a ) AHS.NEXT ;
: _SL-ID       ( sa -- a ) AHS.ID ;
: _SL-UIDL-BUF ( sa -- a ) AHS.UIDL-BUF ;
: _SL-DIRTY    ( sa -- a ) AHS.DIRTY ;
: _SL-SEEN-REV ( sa -- a ) AHS.SEEN-REV ;

: _SL-VISIBLE?  ( sa -- flag ) AHS-VISIBLE? ;
: _SL-ALIVE?    ( sa -- flag ) AHS-ALIVE? ;
: _SL-CALLABLE? ( sa -- flag ) AHS-CALLABLE? ;

\ Tiled: live, visible, and not an overlay such as the launcher.
: _SL-LAYOUT?  ( sa -- flag )
    DUP _SL-CALLABLE? OVER _SL-VISIBLE? AND SWAP AHS-OVERLAY? 0= AND ;

\ =====================================================================
\  §2 — DESK Global State
\ =====================================================================
\
\  Simplified from compositor: no _COMP-RUNNING, _COMP-DIRTY,
\  _COMP-TICK-MS, _COMP-LAST-TICK — the shell owns all of those.

VARIABLE _DESK-CURRENT-STATE
0 _DESK-CURRENT-STATE !
CMP-LAYOUT-BEGIN

_DESK-CURRENT-STATE AHOST-SIZE CMP-FIELD: _DESK-HOST

_DESK-CURRENT-STATE CMP-CELL: _DESK-HOST-INIT-XT
_DESK-CURRENT-STATE CMP-CELL: _DESK-HOST-FINI-XT
_DESK-CURRENT-STATE CMP-CELL: _DESK-HOST-LIFECYCLE-CTX
_DESK-CURRENT-STATE CMP-CELL: _DESK-HOST-LIFECYCLE-PHASE

: _DESK-HEAD        ( -- a ) _DESK-HOST AHOST.HEAD ;
: _DESK-FOCUS-SA    ( -- a ) _DESK-HOST AHOST.FOCUS ;
: _DESK-NEXT-ID     ( -- a ) _DESK-HOST AHOST.NEXT-ID ;
: _DESK-LAST-MIN-SA ( -- a ) _DESK-HOST AHOST.LAST-MIN ;

_DESK-CURRENT-STATE CMP-CELL: _DESK-VH         \ tiling preference
_DESK-CURRENT-STATE CMP-CELL: _DESK-FULLFRAME

\ Active UIDL context tracking lives in the shell.
\ Desk delegates via ASHELL-CTX-SWITCH.

\ Pre-instance constructor inputs.  These are consumed by DESK-INIT-CB;
\ live Desk state is instance-relative below.
VARIABLE _DESK-CFG-A   VARIABLE _DESK-CFG-L
0 _DESK-CFG-A !  0 _DESK-CFG-L !
VARIABLE _DESK-PENDING-SBOX-POLICY
0 _DESK-PENDING-SBOX-POLICY !
VARIABLE _DESK-PENDING-SBOX-CAPACITY
0 _DESK-PENDING-SBOX-CAPACITY !
VARIABLE _DESK-PENDING-SBOX-SLICE
0 _DESK-PENDING-SBOX-SLICE !
VARIABLE _DESK-PENDING-SBOX-ALLOWANCE
0 _DESK-PENDING-SBOX-ALLOWANCE !
VARIABLE _DESK-PENDING-SBOX-WORKERS
0 _DESK-PENDING-SBOX-WORKERS !

: _DESK-PENDING-SBOX-CLEAR  ( -- )
    0 _DESK-PENDING-SBOX-POLICY !
    0 _DESK-PENDING-SBOX-CAPACITY !
    0 _DESK-PENDING-SBOX-SLICE !
    0 _DESK-PENDING-SBOX-ALLOWANCE !
    0 _DESK-PENDING-SBOX-WORKERS ! ;

\ Built-ins are constructor inputs: the applets the image holds, each
\ entry (APP-DESC, default catalog flags) in a table that grows with them.
\ The catalog lists them, and the Practice's manifest says which of them
\ open when it activates and which Desk offers on its launcher.
16 CONSTANT _DESK-BUILTIN-SZ
CREATE _DESK-BUILTINS RTAB-SIZE ALLOT
_DESK-BUILTINS RTAB-SIZE 0 FILL

VARIABLE _DESK-PENDING-RESOLVER-XT
VARIABLE _DESK-PENDING-RESOLVER-CTX
VARIABLE _DESK-PENDING-RELEASER-XT
VARIABLE _DESK-PENDING-RELEASER-CTX
VARIABLE _DESK-PENDING-HOST-INIT-XT
VARIABLE _DESK-PENDING-HOST-FINI-XT
VARIABLE _DESK-PENDING-HOST-LIFECYCLE-CTX
0 _DESK-PENDING-RESOLVER-XT !
0 _DESK-PENDING-RESOLVER-CTX !
0 _DESK-PENDING-RELEASER-XT !
0 _DESK-PENDING-RELEASER-CTX !
0 _DESK-PENDING-HOST-INIT-XT !
0 _DESK-PENDING-HOST-FINI-XT !
0 _DESK-PENDING-HOST-LIFECYCLE-CTX !

: _DESK-BUILTIN-COUNT  ( -- n ) _DESK-BUILTINS RTAB-COUNT@ ;

: _DESK-BUILTIN-ENTRY  ( index -- a )
    _DESK-BUILTINS _DESK-BUILTIN-SZ RTAB-NTH ;

\ Components the image holds that open no lens, such as the runner of a
\ Practice's scripts: their component descriptors, in a table that grows
\ with them.  Desk trusts each as it trusts a built-in applet's
\ component, so the Practice's manifest may run its resident and its
\ policy may lend it services and name it for scheduled work; the
\ catalog and the launcher list no lens of it.
CREATE _DESK-COMPONENTS RTAB-SIZE ALLOT
_DESK-COMPONENTS RTAB-SIZE 0 FILL

: _DESK-COMPONENT-COUNT  ( -- n ) _DESK-COMPONENTS RTAB-COUNT@ ;
: _DESK-COMPONENT  ( index -- comp-desc ) _DESK-COMPONENTS 8 RTAB-NTH @ ;

VARIABLE _DBQ-DESC
VARIABLE _DBQ-FLAGS

\ A descriptor queued again keeps its first row.  A queue memory cannot
\ hold throws ANS -59 (ALLOCATE), with the queue as it was; a boot that
\ does not catch it stops there.
: _DESK-QUEUE-BUILTIN-RAW  ( desc flags -- )
    _DBQ-FLAGS ! _DBQ-DESC !
    _DESK-BUILTIN-COUNT 0 ?DO
        I _DESK-BUILTIN-ENTRY @ _DBQ-DESC @ = IF UNLOOP EXIT THEN
    LOOP
    _DESK-BUILTINS _DESK-BUILTIN-SZ RTAB-RESERVE IF -59 THROW THEN
    _DESK-BUILTIN-COUNT _DESK-BUILTINS _DESK-BUILTIN-SZ RTAB-INSERT >R
    _DBQ-DESC @ R@ ! _DBQ-FLAGS @ R> 8 + ! ;

_DESK-CURRENT-STATE CMP-CELL: _DESK-BG-DIRTY
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAST-W
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAST-H
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAST-LGEN

\ =====================================================================
\  §2b — Theme
\ =====================================================================
\  14 colour slots used by the taskbar, dividers, hotbar, and clock.
\  _DESK-THEME-DEFAULTS sets a dark-blue palette.  _DESK-LOAD-THEME
\  overrides any slot that appears in [desk.theme] of a TOML config.

_DESK-CURRENT-STATE CMP-CELL: _DTH-TBAR-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-TBAR-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-TBAR-ATTR
_DESK-CURRENT-STATE CMP-CELL: _DTH-ACT-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-ACT-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-ACT-ATTR
_DESK-CURRENT-STATE CMP-CELL: _DTH-MIN-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-MIN-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-PIN-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-PIN-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-DIV-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-DIV-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-CLOCK-FG
_DESK-CURRENT-STATE CMP-CELL: _DTH-CLOCK-BG
_DESK-CURRENT-STATE CMP-CELL: _DTH-DESK-BG

: _DESK-THEME-DEFAULTS  ( -- )
    15 _DTH-TBAR-FG !   17 _DTH-TBAR-BG !   0 _DTH-TBAR-ATTR !
     0 _DTH-ACT-FG  !   12 _DTH-ACT-BG  !   1 _DTH-ACT-ATTR  !
     8 _DTH-MIN-FG  !   17 _DTH-MIN-BG  !
   244 _DTH-PIN-FG  !    0 _DTH-PIN-BG  !
   240 _DTH-DIV-FG  !    0 _DTH-DIV-BG  !
    14 _DTH-CLOCK-FG !  17 _DTH-CLOCK-BG !
    17 _DTH-DESK-BG ! ;
\ Helper: try to load a colour key from a TOML table into a variable.
: _DTH-TRY  ( tbl-a tbl-l key-a key-l var -- )
    >R TOML-KEY?
    IF   TOML-GET-STRING TUI-PARSE-COLOR
         IF R> ! EXIT THEN DROP
    ELSE 2DROP
    THEN R> DROP ;

: _DESK-LOAD-THEME  ( toml-a toml-l -- )
    S" desk.theme" TOML-FIND-TABLE?
    0= IF 2DROP EXIT THEN
    2DUP S" taskbar-fg"     _DTH-TBAR-FG   _DTH-TRY
    2DUP S" taskbar-bg"     _DTH-TBAR-BG   _DTH-TRY
    2DUP S" active-fg"      _DTH-ACT-FG    _DTH-TRY
    2DUP S" active-bg"      _DTH-ACT-BG    _DTH-TRY
    2DUP S" minimized-fg"   _DTH-MIN-FG    _DTH-TRY
    2DUP S" minimized-bg"   _DTH-MIN-BG    _DTH-TRY
    2DUP S" pinned-fg"      _DTH-PIN-FG    _DTH-TRY
    2DUP S" pinned-bg"      _DTH-PIN-BG    _DTH-TRY
    2DUP S" divider-fg"     _DTH-DIV-FG    _DTH-TRY
    2DUP S" divider-bg"     _DTH-DIV-BG    _DTH-TRY
    2DUP S" clock-fg"       _DTH-CLOCK-FG  _DTH-TRY
    2DUP S" clock-bg"       _DTH-CLOCK-BG  _DTH-TRY
         S" desk-bg"        _DTH-DESK-BG   _DTH-TRY ;

\ =====================================================================
\  §2c — Hotbar
\ =====================================================================
\  The hotbar shows the first twelve non-running lenses the Practice's
\  manifest offers, in its order, and then of the app catalog's own
\  non-running pinned rows; an app already open as a task on the left
\  is omitted from the hotbar until it closes.

12 CONSTANT _DESK-HOTBAR-PINS

\ Desk's service registry.  Entries borrow their immutable ID strings and
\ late-bind each service through a getter ( caller context -- service | 0 )
\ so owner availability changes are observed without rebuilding the
\ registry; CONTEXT is the entry's, 0 for Desk's own services and the
\ resident's state for a resident's exports.  An entry names the
\ component the service belongs to, whose trusted built-in may always
\ borrow it, or none for Desk's own services; a shared entry goes to
\ every caller.
 0 CONSTANT _DSS-ID-A
 8 CONSTANT _DSS-ID-U
16 CONSTANT _DSS-GET-XT
24 CONSTANT _DSS-OWNER-A      \ the component it belongs to; 0 for Desk's own
32 CONSTANT _DSS-OWNER-U
40 CONSTANT _DSS-FLAGS
48 CONSTANT _DSS-CONTEXT
56 CONSTANT _DSS-ENTRY-SIZE

1 CONSTANT _DSS-F-SHARED      \ lent to every caller

\ A lending rule lends a service to one more component.
 0 CONSTANT _DSL-SERVICE-A
 8 CONSTANT _DSL-SERVICE-U
16 CONSTANT _DSL-COMPONENT-A
24 CONSTANT _DSL-COMPONENT-U
32 CONSTANT _DSL-SIZE

0 CONSTANT _DSS-S-OK
1 CONSTANT _DSS-S-INVALID
2 CONSTANT _DSS-S-DUPLICATE
3 CONSTANT _DSS-S-NOMEM

\ Generic runtime and interoperability ownership.
_DESK-CURRENT-STATE CMP-CELL: _DESK-REGISTRY
_DESK-CURRENT-STATE CMP-CELL: _DESK-RREG
_DESK-CURRENT-STATE CMP-CELL: _DESK-POLICY
_DESK-CURRENT-STATE CMP-CELL: _DESK-BUS
_DESK-CURRENT-STATE CMP-CELL: _DESK-AUTHORITY
_DESK-CURRENT-STATE CMP-CELL: _DESK-INTENTS
_DESK-CURRENT-STATE CMP-CELL: _DESK-JOBS
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-POLICY
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-CAPACITY
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-SLICE
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-ALLOWANCE
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-WORKERS
\ The hosted shared sandbox capability instance, or 0 when it is off.
_DESK-CURRENT-STATE CMP-CELL: _DESK-SANDBOX
\ How giving it module storage went: SBOX-CAPABILITY-S-OK, or why the
\ sandbox runs without installed modules.
_DESK-CURRENT-STATE CMP-CELL: _DESK-SBOX-MODULES-STATUS
_DESK-CURRENT-STATE XIO-SERVICE-SIZE CMP-FIELD: _DESK-EXTERNAL-IO
\ The machine's web listener, open while the system settings name a port.
_DESK-CURRENT-STATE DWEB-SIZE CMP-FIELD: _DESK-WEB
\ Scheduled runs: the broker that starts what the Practice's sources of
\ scheduled work hand over, through the handler the component the
\ Practice names registers for each action.
_DESK-CURRENT-STATE SBRK-SIZE CMP-FIELD: _DESK-BROKER
\ The resource owners the running applets publish, which a scheduled
\ run's document is read through.
_DESK-CURRENT-STATE ROWN-SIZE CMP-FIELD: _DESK-OWNERS
\ The service registry and the lending rules, record tables that grow with
\ what they hold, so memory bounds them, not a count.
_DESK-CURRENT-STATE RTAB-SIZE CMP-FIELD: _DESK-SERVICES
_DESK-CURRENT-STATE RTAB-SIZE CMP-FIELD: _DESK-LENDING
: _DESK-SERVICE-COUNT  ( -- a ) _DESK-SERVICES RTAB.COUNT ;
_DESK-CURRENT-STATE IENDPOINT-SIZE CMP-FIELD: _DESK-ENDPOINT
\ The installed apps' descriptors, in a record table of addresses that
\ doubles as apps are installed, so only memory bounds how many.
_DESK-CURRENT-STATE RTAB-SIZE CMP-FIELD: _DESK-INSTALLED
: _DESK-INSTALLED-N  ( -- a ) _DESK-INSTALLED RTAB.COUNT ;
\ The requests held for the person's review (section "Reviews of what
\ leaves the machine"), in a record table that grows with them.
_DESK-CURRENT-STATE RTAB-SIZE CMP-FIELD: _DESK-REVIEWS
_DESK-CURRENT-STATE CMP-CELL: _DESK-CATALOG
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-ID       \ open launcher's slot, or 0
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-STATUS   \ last open's status, or 0
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-SHOWN    \ status on the status line
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-OPEN-REQ \ row to open plus one, or 0
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-LIST
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-LIST-RGN
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-E-ENTRIES
_DESK-CURRENT-STATE CMP-CELL: _DESK-LAUNCHER-E-STATUS
\ The open Desk screen's slot, or 0: a sandbox screen, or a schedule's.
_DESK-CURRENT-STATE CMP-CELL: _DESK-SCREEN-ID
\ Whether the user chose to shut down while a scheduled run was in flight:
\ the next close goes ahead once.
_DESK-CURRENT-STATE CMP-CELL: _DESK-SHUTDOWN-ARMED
_DESK-CURRENT-STATE PACT-SIZE CMP-FIELD: _DESK-PRACTICE-ACTIVATION
\ The policy the Practice's head pins (runtime/vfs-practice-policy.f), and
\ how loading it went.
_DESK-CURRENT-STATE PRECVFS-SIZE CMP-FIELD: _DESK-PRACTICE-POLICY
_DESK-CURRENT-STATE CMP-CELL: _DESK-POLICY-STATUS
\ The manifest the head pins (runtime/vfs-practice-manifest.f), how
\ loading it went, and the residents it named that Desk runs.
_DESK-CURRENT-STATE PRECVFS-SIZE CMP-FIELD: _DESK-PRACTICE-MANIFEST
_DESK-CURRENT-STATE CMP-CELL: _DESK-MANIFEST-STATUS
\ The binding record the head pins (runtime/vfs-practice-binding.f), how
\ loading it went (PRECVFS-S-NONE when the head binds nothing), and how
\ the activation took its places (PACT-BIND).
_DESK-CURRENT-STATE PRECVFS-SIZE CMP-FIELD: _DESK-PRACTICE-BINDINGS
_DESK-CURRENT-STATE CMP-CELL: _DESK-BINDINGS-STATUS
_DESK-CURRENT-STATE CMP-CELL: _DESK-BIND-STATUS
_DESK-CURRENT-STATE RTAB-SIZE CMP-FIELD: _DESK-RESIDENTS
\ How many residents the manifest names, which should run, did not open:
\ memory refused one, its OPEN refused, or the registry refused an export.
_DESK-CURRENT-STATE CMP-CELL: _DESK-RESIDENTS-SHORT
\ The view of the Practice's scripts that the script runner's resident
\ lends, found once the residents have opened, or 0.
_DESK-CURRENT-STATE CMP-CELL: _DESK-SCRIPTS
\ How many entry lenses the manifest names did not open: the image holds
\ no applet of the component, its catalog row is disabled or quarantined,
\ or its launch was refused; and how many lenses, opened at activation or
\ from the launcher, did not take the binding their rows name.
_DESK-CURRENT-STATE CMP-CELL: _DESK-LENSES-SHORT
\ The authority service Desk lends the Practice's agent principal.
_DESK-CURRENT-STATE AUTHSVC-SIZE CMP-FIELD: _DESK-AUTH-SVC
_DESK-CURRENT-STATE MAND-SIZE CMP-FIELD: _DESK-AUTH-MANDATE
\ Desk's one prompt on the taskbar row: the quick prompt, whose text goes
\ to the resident the Practice gives the prompt role, and the keyring's
\ and the account's questions.
_DESK-CURRENT-STATE CMP-CELL: _DESK-PROMPT
_DESK-CURRENT-STATE CMP-CELL: _DESK-PROMPT-RGN
\ The machine's passphrase keyring, in Desk's own home, or 0 when Desk has
\ none, and the status its opening gave; what the keyring's screen chose,
\ for Desk to carry out once the screen has closed; the derivation Desk
\ started, or 0, and the tenths of it last told; what Desk's prompt asks
\ for; and the first entry of a new passphrase, until the second entry
\ confirms it.
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-STATUS
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-CHOSEN
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-OP
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-TOLD
_DESK-CURRENT-STATE CMP-CELL: _DESK-PROMPT-MODE
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-FIRST-U
_DESK-CURRENT-STATE CMP-CELL: _DESK-KEYRING-FIRST
\ The Bluesky account: the service Desk lends as the Practice's policy
\ says; whether its sheet
\ was asked for (1, then 2 once the notice of the part's loading has been
\ painted); and the account part's own state, once it has opened.
_DESK-CURRENT-STATE ATAS-SIZE CMP-FIELD: _DESK-ACCOUNT-SERVICE
_DESK-CURRENT-STATE CMP-CELL: _DESK-ACCOUNT-WANTED
_DESK-CURRENT-STATE CMP-CELL: _DESK-ACCOUNT

\ Completed-shell banks.  The text arena owns labels/titles/action IDs;
\ observers never borrow slots.  A bank starts small and is replaced by one
\ twice as large whenever a build runs out of room for its entries or text,
\ so neither has a fixed size.  The cells hold the banks' addresses.
16 CONSTANT _DESK-SHELL-FIRST-ENTRIES
1024 CONSTANT _DESK-SHELL-FIRST-TEXT
_DESK-CURRENT-STATE CMP-CELL: _DESK-SHELL-A
_DESK-CURRENT-STATE CMP-CELL: _DESK-SHELL-B
_DESK-CURRENT-STATE CMP-CELL: _DESK-SHELL-ACTIVE
_DESK-CURRENT-STATE CMP-CELL: _DESK-SHELL-EPOCH

CMP-LAYOUT-SIZE CONSTANT _DESK-STATE-SIZE

: _DESK-USE-STATE  ( instance -- )
    CINST-STATE _DESK-CURRENT-STATE ! ;

: _DESK-SBOX-READY?  ( -- flag )
    _DESK-SANDBOX @ 0<> ;

: _DESK-XIO-READY?  ( -- flag )
    _DESK-EXTERNAL-IO XIO-SERVICE-BOUND? ;

: _DESK-XIO-INIT  ( -- status )
    _DESK-EXTERNAL-IO XIO-SERVICE-INIT ;

: _DESK-XIO-FINI  ( -- status )
    _DESK-XIO-READY? 0= IF XIO-S-OK EXIT THEN
    _DESK-EXTERNAL-IO XIO-SERVICE-FINI ;

VARIABLE _DXIO-INST
VARIABLE _DXIO-OP
VARIABLE _DXIO-FIRST
VARIABLE _DXIO-RESET-STATUS

: _DESK-XIO-REMEMBER  ( status -- )
    ?DUP IF
        _DXIO-FIRST @ XIO-S-OK = IF _DXIO-FIRST ! ELSE DROP THEN
    THEN ;

: _DESK-XIO-OP-OWNER?  ( operation instance -- flag )
    >R
    DUP XIOO.OWNER-ID @ R@ CINST.ID @ =
    SWAP XIOO.OWNER-GENERATION @ R> CINST.GENERATION @ = AND ;

\ A successful operation is retained until its owner consumes or discards
\ the result.  If its wipe callback reports a fault, XIO deliberately keeps
\ it retained; a second reset observes the exact-once wipe flag and releases
\ the service without invoking untrusted cleanup twice.
: _DESK-XIO-RESET-RETAINED  ( operation -- status )
    _DXIO-OP !
    _DESK-EXTERNAL-IO _DXIO-OP @ XIO-RESET DUP _DXIO-RESET-STATUS !
    XIO-S-CALLBACK = IF
        _DESK-EXTERNAL-IO _DXIO-OP @ XIO-RESET DROP
    THEN
    _DXIO-RESET-STATUS @ ;

\ Release only work bound to the component instance that is about to lose
\ its state.  This is a host-lifecycle safety net; ordinary applet shutdown
\ still gets the first opportunity to consume results and cancel its work.
: _DESK-XIO-RELEASE-OWNER  ( instance -- status )
    _DXIO-INST ! XIO-S-OK _DXIO-FIRST !
    _DESK-XIO-READY? 0= IF XIO-S-OK EXIT THEN
    _DESK-EXTERNAL-IO XIO-ACTIVE-OP ?DUP IF
        DUP _DXIO-INST @ _DESK-XIO-OP-OWNER? IF
            _DESK-EXTERNAL-IO SWAP XIO-CANCEL _DESK-XIO-REMEMBER
        ELSE
            DROP
        THEN
    THEN
    _DESK-EXTERNAL-IO XIOS.RETAINED @ ?DUP IF
        DUP _DXIO-INST @ _DESK-XIO-OP-OWNER? IF
            _DESK-XIO-RESET-RETAINED _DESK-XIO-REMEMBER
        ELSE
            DROP
        THEN
    THEN
    _DXIO-FIRST @ ;

\ Final Desk teardown also covers work owned directly by a Desk service
\ rather than a child.  At this point child-specific cleanup has already run.
: _DESK-XIO-DRAIN  ( -- status )
    XIO-S-OK _DXIO-FIRST !
    _DESK-XIO-READY? 0= IF XIO-S-OK EXIT THEN
    _DESK-EXTERNAL-IO XIO-ACTIVE-OP ?DUP IF
        _DESK-EXTERNAL-IO SWAP XIO-CANCEL _DESK-XIO-REMEMBER
    THEN
    _DESK-EXTERNAL-IO XIOS.RETAINED @ ?DUP IF
        _DESK-XIO-RESET-RETAINED _DESK-XIO-REMEMBER
    THEN
    _DXIO-FIRST @ ;

: DESK-PRACTICE  ( -- practice-head | 0 )
    _DESK-PRACTICE-ACTIVATION DUP PACT-RECOVERY? IF
        DROP 0 EXIT
    THEN
    DUP PACT-ACTIVE? IF
        PACT-HEAD
    ELSE
        DROP 0
    THEN ;

: DESK-CONTEXT  ( -- context | 0 )
    _DESK-PRACTICE-ACTIVATION PACT.CONTEXT @ ;

: DESK-RECOVERY?  ( -- flag )
    _DESK-PRACTICE-ACTIVATION PACT-RECOVERY? ;

\ The policy the Practice's head pins, or 0 when Desk has none: in
\ recovery, or when the head names none, or no slot holds the record it
\ names whole.  The status field says when Desk has none.
: DESK-PRACTICE-POLICY  ( -- record | 0 )
    _DESK-POLICY-STATUS @ PRECVFS-S-OK = IF
        _DESK-PRACTICE-POLICY PRECVFS-RECORD
    ELSE
        0
    THEN ;

\ Loads the policy the active head pins, from the place that holds the
\ head.  In recovery there is no head, and so no policy.
: _DESK-POLICY-LOAD  ( -- )
    PRECVFS-S-NONE _DESK-POLICY-STATUS !
    DESK-PRACTICE ?DUP 0= IF EXIT THEN
    _DESK-PRACTICE-ACTIVATION PACT-STORE PHEADVFS.PLACE @
        _DESK-PRACTICE-POLICY PPOLVFS-INIT
    ?DUP IF _DESK-POLICY-STATUS ! DROP EXIT THEN
    PHEAD.GRANT-ROOT _DESK-PRACTICE-POLICY PRECVFS-LOAD
        _DESK-POLICY-STATUS ! ;

\ The manifest the Practice's head pins, or 0 when Desk has none: in
\ recovery, or when the head names none, or no slot holds the record it
\ names whole.  Without one Desk runs no resident.
: DESK-PRACTICE-MANIFEST  ( -- record | 0 )
    _DESK-MANIFEST-STATUS @ PRECVFS-S-OK = IF
        _DESK-PRACTICE-MANIFEST PRECVFS-RECORD
    ELSE
        0
    THEN ;

\ Loads the manifest the active head pins, beside its policy.
: _DESK-MANIFEST-LOAD  ( -- )
    PRECVFS-S-NONE _DESK-MANIFEST-STATUS !
    DESK-PRACTICE ?DUP 0= IF EXIT THEN
    _DESK-PRACTICE-ACTIVATION PACT-STORE PHEADVFS.PLACE @
        _DESK-PRACTICE-MANIFEST PMANVFS-INIT
    ?DUP IF _DESK-MANIFEST-STATUS ! DROP EXIT THEN
    PHEAD.MANIFEST-ROOT _DESK-PRACTICE-MANIFEST PRECVFS-LOAD
        _DESK-MANIFEST-STATUS ! ;

\ The binding record the Practice's head pins, or 0 when Desk has none:
\ in recovery, when the head binds nothing, or when no slot holds the
\ record it names whole, which the status field says.
: DESK-PRACTICE-BINDINGS  ( -- record | 0 )
    _DESK-BINDINGS-STATUS @ PRECVFS-S-OK = IF
        _DESK-PRACTICE-BINDINGS PRECVFS-RECORD
    ELSE
        0
    THEN ;

\ Whether the head names a binding record that Desk could not load, or
\ the activation could not take its places, or a place it binds cannot be
\ used now or had its folder made again.
: _DESK-BINDINGS-LOST?  ( -- flag )
    _DESK-BINDINGS-STATUS @ DUP PRECVFS-S-OK <> SWAP PRECVFS-S-NONE <> AND
    _DESK-BIND-STATUS @ PACT-S-OK <> OR
    _DESK-PRACTICE-ACTIVATION PACT-BINDINGS-SHORT 0<> OR ;

\ Loads the binding record the active head pins, beside its manifest,
\ and takes the places it binds into the activation, so every instance
\ Desk makes after it is given those the Practice grants its component.
: _DESK-BINDINGS-LOAD  ( -- )
    _DESK-PRACTICE-ACTIVATION PACT-UNBIND
    PRECVFS-S-NONE _DESK-BINDINGS-STATUS !
    PACT-S-OK _DESK-BIND-STATUS !
    DESK-PRACTICE ?DUP 0= IF EXIT THEN
    _DESK-PRACTICE-ACTIVATION PACT-STORE PHEADVFS.PLACE @
        _DESK-PRACTICE-BINDINGS PBNDVFS-INIT
    ?DUP IF _DESK-BINDINGS-STATUS ! DROP EXIT THEN
    PHEAD.BINDING-ROOT _DESK-PRACTICE-BINDINGS PRECVFS-LOAD
        _DESK-BINDINGS-STATUS !
    DESK-PRACTICE-BINDINGS ?DUP IF
        _DESK-PRACTICE-ACTIVATION PACT-BIND _DESK-BIND-STATUS !
    THEN ;

\ A bound place that needs attention is said once, when the Practice
\ activates, in a warning notice: the first such place's label and what
\ happened to it, and how many more need attention.  The notice is built in a
\ heap block sized to its parts, which goes back once it is said, since
\ the toast keeps its own copy; when memory cannot hold the block, a fixed
\ notice says the same without the parts.
10000 CONSTANT _DESK-BINDING-NOTICE-MS
VARIABLE _DBN-A  VARIABLE _DBN-U
VARIABLE _DBN-LA VARIABLE _DBN-LU
VARIABLE _DBN-WA VARIABLE _DBN-WU
VARIABLE _DBN-FIRST
VARIABLE _DBN-MORE

: _DBN+  ( a u -- )  _DBN-A @ _DBN-U @ + SWAP DUP _DBN-U +! MOVE ;
: _DESK-BINDING-LEAD$  ( -- a u )  S" Bound place " ;
: _DESK-BINDING-MORE$  ( -- a u )  S"  more need attention" ;
: _DESK-BINDING-ONE-MORE$  ( -- a u )  S" ; one more needs attention" ;
: _DESK-BINDING-SHORT$  ( -- a u )
    S" A place the Practice binds cannot be used, or its folder was made again." ;

\ What happened to place binding INDEX, as the notice says it.
: _DESK-BINDING-WHY$  ( index -- a u )
    _DESK-PRACTICE-ACTIVATION PACT-BOUND
    PBND-STATE-F-MADE AND IF
        2DROP S" its folder was missing and is made again, empty" EXIT
    THEN
    OVER IF DROP PLACE-WHY EXIT THEN
    NIP VFS-IOR-REASON VFS-R-EXISTS = IF
        S" its name is another place's"
    ELSE
        S" it cannot be used"
    THEN ;

\ Whether place binding INDEX needs attention: it is unavailable, cannot
\ be used now, or had its folder made again.
: _DESK-BINDING-ATTEND?  ( index -- flag )
    _DESK-PRACTICE-ACTIVATION PACT-BOUND
    PBND-STATE-F-MADE AND 0<> SWAP 0<> OR SWAP 0= OR ;

: _DESK-SAY-BINDINGS  ( -- )
    _DESK-PRACTICE-ACTIVATION PACT-BINDINGS ?DUP 0= IF EXIT THEN
    -1 _DBN-FIRST ! 0 _DBN-MORE !
    PBND-PLACES SWAP PBND-COUNT 0 ?DO
        I _DESK-BINDING-ATTEND? IF
            _DBN-FIRST @ 0< IF I _DBN-FIRST ! ELSE 1 _DBN-MORE +! THEN
        THEN
    LOOP
    _DBN-FIRST @ 0< IF EXIT THEN
    _DBN-FIRST @ PBND-PLACES _DESK-PRACTICE-ACTIVATION PACT-BINDINGS PBND-LABEL$
        _DBN-LU ! _DBN-LA !
    _DBN-FIRST @ _DESK-BINDING-WHY$ _DBN-WU ! _DBN-WA !
    _DESK-BINDING-LEAD$ NIP _DBN-LU @ + 2 + _DBN-WU @ + 1+
    _DBN-MORE @ IF 22 + _DESK-BINDING-MORE$ NIP + THEN
    DUP ALLOCATE IF
        2DROP _DESK-BINDING-SHORT$ _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING
        EXIT
    THEN
    _DBN-A ! DROP 0 _DBN-U !
    _DESK-BINDING-LEAD$ _DBN+  _DBN-LA @ _DBN-LU @ _DBN+  S" : " _DBN+
    _DBN-WA @ _DBN-WU @ _DBN+
    _DBN-MORE @ 1 = IF
        _DESK-BINDING-ONE-MORE$ _DBN+
    ELSE _DBN-MORE @ IF
        S" ; " _DBN+ _DBN-MORE @ NUM>STR _DBN+ _DESK-BINDING-MORE$ _DBN+
    THEN THEN
    S" ." _DBN+
    _DBN-A @ _DBN-U @ _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING
    _DBN-A @ FREE ;

\ Desk's own stores keep each component's records in that component's
\ home (PACT-STORE-PLACES), the folder its own instances are given: the
\ applet catalog and the schedule permissions are Desk's, and the module
\ store is the sandbox's; each resident's stores take a set Desk makes the
\ same way.  Each set is made when Desk composes its stores and freed
\ when it closes them.  A store whose set has no home, or a home that is
\ unavailable, opens as a service that says why.
VARIABLE _DESK-OWN-PLACES
VARIABLE _DESK-SBOX-PLACES

: _DESK-HOME-IN  ( set-variable -- place | 0 )
    @ ?DUP IF PLSET-HOME ELSE 0 THEN ;

: DESK-CATALOG  ( -- catalog | 0 )
    _DESK-CATALOG @ ;

: _DESK-PACKAGE-RESOLVER  ( entry context -- desc status )
    DROP ACE-MANIFEST$ _DESK-CATALOG @ ACAT-PLACE ALOAD-PATH ;

: _DESK-PACKAGE-RELEASER  ( desc context -- )
    DROP ALOAD-DESC-FREE ;

: DESK-PACKAGE-RESOLVER!  ( xt context -- )
    \ Hook replacement is a constructor operation.  Swapping ownership
    \ policy while descriptors are cached could free with the wrong hook.
    _DESK-CURRENT-STATE @ IF 2DROP EXIT THEN
    _DESK-PENDING-RESOLVER-CTX !
    _DESK-PENDING-RESOLVER-XT !
    0 _DESK-PENDING-RELEASER-XT !
    0 _DESK-PENDING-RELEASER-CTX ! ;

: DESK-PACKAGE-RELEASER!  ( xt context -- )
    _DESK-CURRENT-STATE @ IF 2DROP EXIT THEN
    _DESK-PENDING-RELEASER-CTX !
    _DESK-PENDING-RELEASER-XT ! ;

\ Constructor-only lifecycle around the generic host.  INIT and FINI both use
\ ( host context -- ior ); Desk stores no backend state and does not
\ interpret the opaque context.  A zero pair selects the baseline path.
: DESK-HOST-LIFECYCLE!  ( init-xt fini-xt context -- )
    _DESK-CURRENT-STATE @ IF 3DROP EXIT THEN
    _DESK-PENDING-HOST-LIFECYCLE-CTX !
    _DESK-PENDING-HOST-FINI-XT !
    _DESK-PENDING-HOST-INIT-XT ! ;

: _DESK-HOST-COMPOSE  ( -- )
    _DESK-HOST-INIT-XT @ 0= IF
        _DESK-HOST-FINI-XT @
        ABORT" desk: incomplete host lifecycle hooks"
        EXIT
    THEN
    _DESK-HOST-FINI-XT @ 0=
    ABORT" desk: incomplete host lifecycle hooks"
    1 _DESK-HOST-LIFECYCLE-PHASE !
    _DESK-HOST _DESK-HOST-LIFECYCLE-CTX @
    _DESK-HOST-INIT-XT @ EXECUTE ?DUP IF THROW THEN ;

: _DESK-HOST-DECOMPOSE  ( -- )
    _DESK-HOST-LIFECYCLE-PHASE @ DUP 0= SWAP 2 = OR IF EXIT THEN
    _DESK-HOST-LIFECYCLE-PHASE @ 1 <>
    ABORT" desk: invalid host lifecycle phase"
    _DESK-HOST _DESK-HOST-LIFECYCLE-CTX @
    _DESK-HOST-FINI-XT @ EXECUTE ?DUP IF THROW THEN
    2 _DESK-HOST-LIFECYCLE-PHASE ! ;

' _DESK-PACKAGE-RESOLVER 0 DESK-PACKAGE-RESOLVER!
' _DESK-PACKAGE-RELEASER 0 DESK-PACKAGE-RELEASER!

VARIABLE _DIF-COMP

: _DESK-INSTALLED-FIND  ( comp-desc -- app-desc | 0 )
    _DIF-COMP !
    _DESK-INSTALLED-N @ 0 ?DO
        I _DESK-INSTALLED 8 RTAB-NTH @ DUP APP.COMP-DESC @
        _DIF-COMP @ = IF UNLOOP EXIT THEN
        DROP
    LOOP
    0 ;

VARIABLE _DII-APP
VARIABLE _DII-COMP

: DESK-INSTALL  ( app-desc -- ior )
    DUP APP-DESC-VALID? 0= IF DROP CREG-E-NOT-FOUND EXIT THEN
    _DII-APP !
    _DII-APP @ APP.COMP-DESC @ _DII-COMP !
    _DII-COMP @ _DESK-INSTALLED-FIND IF 0 EXIT THEN
    \ Room first, so an app memory cannot hold leaves nothing registered.
    _DESK-INSTALLED 8 RTAB-RESERVE IF CREG-E-NOMEM EXIT THEN
    _DII-COMP @ _DESK-REGISTRY @ CREG-TYPE-ENSURE ?DUP IF EXIT THEN
    _DII-COMP @ _DESK-INTENTS @ CINT-REGISTER-COMP ?DUP IF EXIT THEN
    _DII-APP @
    _DESK-INSTALLED-N @ _DESK-INSTALLED 8 RTAB-NTH !
    1 _DESK-INSTALLED-N +!
    0 ;

VARIABLE _DCED-DESC
VARIABLE _DCED-ID

: _DESK-CATALOG-ENTRY-FOR-DESC  ( desc -- entry | 0 )
    _DCED-DESC !
    _DESK-CATALOG @ ?DUP 0= IF 0 EXIT THEN >R
    _DCED-DESC @ APP-DESC-VALID? 0= IF R> DROP 0 EXIT THEN
    _DCED-DESC @ APP.COMP-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @
    R> ACAT-FIND-ID ;

: _DESK-CATALOG-MARK-DESC  ( desc slot-id -- )
    _DCED-ID ! _DCED-DESC !
    _DCED-DESC @ _DESK-CATALOG-ENTRY-FOR-DESC ?DUP IF
        _DCED-ID @ SWAP _DESK-CATALOG @ ACAT-MARK-SLOT
    THEN ;

\ The close mark a hotbar entry's label ends with.
VARIABLE _DHBC-CLOSE

VARIABLE _DCX-CAT

\ The index of the catalog row whose id A U names, or -1.
: _DESK-CATALOG-INDEX  ( a u -- index | -1 )
    _DESK-CATALOG @ DUP _DCX-CAT ! 0= IF 2DROP -1 EXIT THEN
    _DCX-CAT @ ACAT-COUNT 0 ?DO
        2DUP I _DCX-CAT @ ACAT-NTH ACE-ID$ STR-STR= IF
            2DROP I UNLOOP EXIT
        THEN
    LOOP
    2DROP -1 ;

\ Whether the Practice's manifest offers the component A U names on
\ Desk's launcher.
: _DESK-OFFERED?  ( a u -- flag )
    DESK-PRACTICE-MANIFEST ?DUP 0= IF 2DROP 0 EXIT THEN
    PMAN-LENS? IF PMAN-LENS-F-OFFER AND 0<> ELSE DROP 0 THEN ;

\ The hotbar's rows, as catalog indices, while a paint builds it: the
\ non-running lenses the Practice's manifest offers, in its order, each
\ through its catalog row, then the catalog's own non-running pinned rows
\ the manifest does not offer, such as a package a person built and pinned.
\ A lens that already has an open task on the left, or that the catalog
\ has no row for, has no hotbar entry.
CREATE _DESK-HOTBAR-ROWS _DESK-HOTBAR-PINS CELLS ALLOT
VARIABLE _DESK-HOTBAR-N

: _DESK-HOTBAR+  ( index -- )
    DUP _DESK-CATALOG @ ACAT-NTH ACE.SLOT @ IF DROP EXIT THEN
    _DESK-HOTBAR-N @ _DESK-HOTBAR-PINS < IF
        _DESK-HOTBAR-N @ CELLS _DESK-HOTBAR-ROWS + !
        1 _DESK-HOTBAR-N +!
    ELSE
        DROP
    THEN ;

: _DESK-HOTBAR-COLLECT  ( -- )
    0 _DESK-HOTBAR-N !
    _DESK-CATALOG @ 0= IF EXIT THEN
    DESK-PRACTICE-MANIFEST ?DUP IF
        PMAN-LENSES OVER PMAN-COUNT 0 ?DO
            I PMAN-LENSES 2 PICK PMAN-ENTRY PMAN-E.FLAGS @
            PMAN-LENS-F-OFFER AND IF
                I PMAN-LENSES 2 PICK PMAN-COMPONENT$ _DESK-CATALOG-INDEX
                DUP 0< IF DROP ELSE _DESK-HOTBAR+ THEN
            THEN
        LOOP
        DROP
    THEN
    _DESK-CATALOG @ ACAT-COUNT 0 ?DO
        I _DESK-CATALOG @ ACAT-NTH DUP ACE-PINNED? IF
            ACE-ID$ _DESK-OFFERED? 0= IF I _DESK-HOTBAR+ THEN
        ELSE
            DROP
        THEN
    LOOP ;

\ =====================================================================
\  §2d — Config Loader
\ =====================================================================

: DESK-LOAD-CONFIG  ( addr len -- )
    _DESK-LOAD-THEME ;

\ =====================================================================
\  §3 — Linked-List Helpers
\ =====================================================================

\ Count all live slots.
: DESK-SLOT-COUNT  ( -- n )
    _DESK-HOST AHOST-SLOT-COUNT ;

\ Count visible (non-minimized) slots.
: DESK-VCOUNT  ( -- n )
    _DESK-HOST AHOST-VCOUNT ;

\ Find slot by ID.  Returns slot address or 0.
: _DESK-FIND-ID  ( id -- sa | 0 )
    _DESK-HOST AHOST-FIND-ID ;

\ =====================================================================
\  §4 — Visible Slots
\ =====================================================================
\  The layout tiles every slot _SL-LAYOUT? takes, in the slot list's
\  order, walking the list itself, so every visible slot has a tile.

: _DESK-COUNT-VISIBLE  ( -- n )
    0 _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-LAYOUT? IF SWAP 1+ SWAP THEN
        _SL-NEXT @
    REPEAT ;

\ =====================================================================
\  §5 — Dynamic Tiling Layout Engine
\ =====================================================================
\
\  Uses SCR-W and SCR-H at call time.
\  Usable area: W = SCR-W,  H = SCR-H - 1  (last row = taskbar).

\ Integer ceiling of sqrt via Newton iteration.
: _DESK-ISQRT  ( n -- root )
    DUP 1 <= IF EXIT THEN
    DUP                               ( n x )
    BEGIN
        OVER OVER /                   ( n x n/x )
        OVER +  2 /                   ( n x x' )
        DUP 2 PICK < WHILE           \ while x' < x
        NIP                           ( n x' )
    REPEAT
    NIP NIP ;

\ Ceiling divide: ( a b -- ceil(a/b) )
: _DESK-CDIV  ( a b -- q )
    DUP >R  1- +  R> / ;

\ Layout work variables
VARIABLE _DL-W   VARIABLE _DL-H
VARIABLE _DL-COLS  VARIABLE _DL-ROWS
VARIABLE _DL-TW    VARIABLE _DL-TH
VARIABLE _DL-LW    VARIABLE _DL-LH

: _DESK-MARK-ALL-CHILDREN  ( -- )
    _DESK-HOST AHOST-MARK-ALL ;

\ Compute grid dimensions for N visible apps.
: _DESK-GRID  ( n -- )
    DUP 0 <= IF DROP 0 _DL-COLS ! 0 _DL-ROWS ! EXIT THEN
    DUP 1 = IF DROP 1 _DL-COLS ! 1 _DL-ROWS ! EXIT THEN
    _DESK-VH @ 0= IF
        \ V-pref: cols = ceil(sqrt(N)), rows = ceil(N/cols)
        DUP _DESK-ISQRT                  ( n s )
        DUP DUP * 2 PICK < IF 1+ THEN   ( n cols )
        DUP _DL-COLS !
        _DESK-CDIV _DL-ROWS !
    ELSE
        \ H-pref: rows = ceil(sqrt(N)), cols = ceil(N/rows)
        DUP _DESK-ISQRT                  ( n s )
        DUP DUP * 2 PICK < IF 1+ THEN   ( n rows )
        DUP _DL-ROWS !
        _DESK-CDIV _DL-COLS !
    THEN ;

\ Taskbar height and top row from negotiated layout metrics.
: _DESK-TB-H  ( -- h )
    SCR-MIN-CONTROL-ROWS SCR-H 1- MIN 1 MAX ;

: _DESK-TB-ROW  ( -- row )
    SCR-H _DESK-TB-H - ;

\ Compute tile sizes from current grid, screen, and negotiated layout metrics.
\ More tiles than the screen has cells for get no cells, never a negative size.
: _DESK-TILE-SIZES  ( -- )
    SCR-W _DL-W !
    _DESK-TB-ROW _DL-H !
    _DL-W @  _DL-COLS @ 1- SCR-PANE-GAP-COLS * -  _DL-COLS @  /  0 MAX _DL-TW !
    _DL-H @  _DL-ROWS @ 1- SCR-PANE-GAP-ROWS * -  _DL-ROWS @  /  0 MAX _DL-TH !
    _DL-W @  _DL-COLS @ 1- SCR-PANE-GAP-COLS * -  _DL-TW @ _DL-COLS @ 1- * -  0 MAX _DL-LW !
    _DL-H @  _DL-ROWS @ 1- SCR-PANE-GAP-ROWS * -  _DL-TH @ _DL-ROWS @ 1- * -  0 MAX _DL-LH ! ;

\ Assign the IDX-th tile's region to visible slot SA.
VARIABLE _DA-R   VARIABLE _DA-C
VARIABLE _DA-TW  VARIABLE _DA-TH
VARIABLE _DA-SA

: _DESK-TILE-RECT  ( idx -- r c h w )
    DUP _DL-COLS @ /                  ( idx grow )
    SWAP _DL-COLS @ MOD               ( grow gcol )
    DUP _DL-TW @ SCR-PANE-GAP-COLS + * _DA-C !
    DUP _DL-COLS @ 1- = IF
        _DL-LW @
    ELSE
        _DL-TW @
    THEN _DA-TW !
    DROP                              ( grow )
    DUP _DL-TH @ SCR-PANE-GAP-ROWS + * _DA-R !
    _DL-ROWS @ 1- = IF
        _DL-LH @
    ELSE
        _DL-TH @
    THEN _DA-TH !
    _DA-R @ _DA-C @ _DA-TH @ _DA-TW @ ;

: _DESK-INSET-RECT  ( r c h w -- ir ic ih iw )
    _DA-TW ! _DA-TH ! _DA-C ! _DA-R !
    _DA-TW @ SCR-PANE-INSET-L SCR-PANE-INSET-R + > IF
        SCR-PANE-INSET-L _DA-C +!
        SCR-PANE-INSET-L SCR-PANE-INSET-R + NEGATE _DA-TW +!
    THEN
    _DA-TH @ SCR-PANE-INSET-T SCR-PANE-INSET-B + > IF
        SCR-PANE-INSET-T _DA-R +!
        SCR-PANE-INSET-T SCR-PANE-INSET-B + NEGATE _DA-TH +!
    THEN
    _DA-R @ _DA-C @ _DA-TH @ _DA-TW @ ;

: _DESK-ASSIGN-TILE  ( sa idx -- )
    SWAP _DA-SA !
    _DESK-TILE-RECT _DESK-INSET-RECT
    _DA-SA @ _SL-RGN @ ?DUP IF
        RGN-BOUNDS!
    ELSE
        RGN-NEW _DA-SA @ _SL-RGN !
    THEN ;

\ =====================================================================
\  §6 — UIDL Context Switching
\ =====================================================================

: _DESK-CTX-SAVE  ( sa -- )
    AHS-CTX-SAVE ;

: _DESK-ACTIVATE-CHILD  ( sa -- )
    AHS-ACTIVATE ;

: _DESK-CTX-SWITCH  ( sa -- )
    AHS-CTX-SWITCH ;

: _DESK-SYNC-HIDDEN  ( -- )
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-CALLABLE?
        OVER _SL-STATE @ _ST-MINIMIZED = AND IF
            DUP _SL-HAS-UIDL @ IF
                DUP _DESK-CTX-SWITCH
                FALSE UTUI-VISIBLE!
                DUP _DESK-CTX-SAVE
            THEN
        THEN
        _SL-NEXT @
    REPEAT ;

VARIABLE _DFF-RGN

\ The catalog launcher (section 13b) is Desk's one overlay slot.
CREATE DESK-LAUNCHER-DESC APP-DESC ALLOT

: _DESK-LAUNCHER-PAGE  ( -- n )
    SCR-H 8 - 1 MAX 10 MIN ;

\ The centred box holds the launcher's dialog: its frame, with the title
\ on the top edge, the status and hint rows, and a page of entries.
VARIABLE _DLB-W
VARIABLE _DLB-H
: _DESK-LAUNCHER-BOX  ( -- row col h w )
    SCR-W 4 - 68 MIN DUP 24 < IF DROP SCR-W 2 - THEN _DLB-W !
    _DESK-LAUNCHER-PAGE 4 + _DLB-H !
    SCR-H _DLB-H @ - 2 / 0 MAX
    SCR-W _DLB-W @ - 2 / 0 MAX
    _DLB-H @ _DLB-W @ ;


: _DESK-FULLFRAME-ACTIVE?  ( -- flag )
    _DESK-FULLFRAME @ 0= IF FALSE EXIT THEN
    _DESK-FOCUS-SA @ ?DUP IF _SL-LAYOUT? ELSE FALSE THEN ;

: _DESK-EXPAND-FULLFRAME  ( -- )
    _DESK-FULLFRAME-ACTIVE? 0= IF EXIT THEN
    _DESK-FOCUS-SA @
    _SL-RGN @ DUP 0= IF DROP EXIT THEN _DFF-RGN !
    0 0 _DL-H @ _DL-W @ _DESK-INSET-RECT _DFF-RGN @ RGN-BOUNDS! ;

\ Publish a slot's updated region to its UIDL, hiding ordinary tiles that
\ full-frame currently covers so their retained controls stay off screen.
: _DESK-PUBLISH-REGION  ( sa -- )
    -1 OVER _SL-DIRTY !
    DUP _SL-HAS-UIDL @ IF
        DUP _DESK-CTX-SWITCH
        DUP _SL-RGN @ UTUI-RGN!
        UTUI-RELAYOUT
        DUP _DESK-FULLFRAME-ACTIVE? _DESK-HOST AHOST-PRESENTED? UTUI-VISIBLE!
        DUP _DESK-CTX-SAVE
    THEN
    DROP ;

\ --- The Bluesky account's part ---
\
\  Desk holds the Bluesky account owner (atproto/account.f) and its sheet
\  in a part of its own, desk-account.f, which Desk loads the first time
\  they are used: Alt+B, or a sign-in an applet asks for through the
\  account service.  The part is Desk's later root (utils/later-root.f):
\  KDOS's module loader loads it as a boot's REQUIRE does, and it stays
\  loaded.  A system that does not carry the module says so.  Loading
\  registers the part's entries, which Desk then calls:
\    DACP-OPEN      ( -- )            show the sheet
\    DACP-TICK      ( -- )            step the owner; follow sheet and prompts
\    DACP-OVERLAY?  ( desc -- flag )  whether DESC is the sheet's
\    DACP-BOX       ( desc -- row col h w )
\    DACP-SERVICE   ( instance -- )   after each key and tick while open
\    DACP-SUBMIT    ( prompt -- )     Desk's prompt answered for the part
\    DACP-CANCEL    ( prompt -- )     Desk's prompt left unanswered
\    DACP-FINI      ( -- )            Desk is shutting down
\    DACP-LEND      ( exchange -- status )  lend the session (ATACCT-LEND)
\    DACP-RETURN    ( exchange -- status )  take it back (ATACCT-RETURN)
\    DACP-HANDLE    ( -- a u )        the signed-in handle, or empty
\    DACP-DID       ( -- a u )        the signed-in DID, or empty
 0 CONSTANT DACP-OPEN
 8 CONSTANT DACP-TICK
16 CONSTANT DACP-OVERLAY?
24 CONSTANT DACP-BOX
32 CONSTANT DACP-SERVICE
40 CONSTANT DACP-SUBMIT
48 CONSTANT DACP-CANCEL
56 CONSTANT DACP-FINI
64 CONSTANT DACP-LEND
72 CONSTANT DACP-RETURN
80 CONSTANT DACP-HANDLE
88 CONSTANT DACP-DID
96 CONSTANT DACP-SIZE

VARIABLE _DESK-ACCOUNT-PART      0 _DESK-ACCOUNT-PART !

LATER-ROOT _DESK-ACCOUNT-ROOT /tui/applets/desk/desk-account.f

\ DESK-ACCOUNT-PART! ( part -- )  The part registers its entries.
: DESK-ACCOUNT-PART!  ( part -- )  _DESK-ACCOUNT-PART ! ;

\ DESK-ACCOUNT-NET! ( net -- )  The composition may lend the account a
\ way to the network of its own, in place of the part's KDOS TLS lease:
\ a DANET-SIZE record of a context, the HTTP resource's bind and release
\ callbacks over it, and ( context -- reason|0 ), why no request can go
\ out now.  0, the default, lends none.
 0 CONSTANT DANET-CONTEXT
 8 CONSTANT DANET-BIND
16 CONSTANT DANET-RELEASE
24 CONSTANT DANET-REFUSAL
32 CONSTANT DANET-SIZE
VARIABLE _DESK-ACCOUNT-NET       0 _DESK-ACCOUNT-NET !
: DESK-ACCOUNT-NET!  ( net -- )  _DESK-ACCOUNT-NET ! ;

: _DESK-ACCOUNT-CALL  ( i*x entry -- j*x )  _DESK-ACCOUNT-PART @ + @ EXECUTE ;

: _DESK-ACCOUNT-SHEET?  ( desc -- flag )
    _DESK-ACCOUNT-PART @ IF DACP-OVERLAY? _DESK-ACCOUNT-CALL ELSE DROP 0 THEN ;

\ Whether the module source finds the part.
: _DESK-ACCOUNT-CARRIED?  ( -- flag )  _DESK-ACCOUNT-ROOT LATER-CARRIED? ;

\ Loads the part through KDOS's module loader, as a boot's REQUIRE does.
\ A load that fails is rolled back by the loader and leaves Desk without
\ the part.
: _DESK-ACCOUNT-LOAD  ( -- )  _DESK-ACCOUNT-ROOT LATER-LOAD DROP ;

\ Asks for the sheet, which Desk's tick opens once no other screen or
\ prompt is open.  Until the part has loaded, a notice says why the
\ next moment pauses.
: _DESK-ACCOUNT-ASK  ( -- )
    _DESK-ACCOUNT-WANTED @ IF EXIT THEN
    _DESK-ACCOUNT-PART @ 0= IF
        _DESK-ACCOUNT-CARRIED? 0= IF
            S" Bluesky sign-in is not part of this system" 2000
            ASHELL-TOAST-WARNING EXIT
        THEN
        S" Loading Bluesky sign-in" 1600 ASHELL-TOAST
    THEN
    1 _DESK-ACCOUNT-WANTED !  ASHELL-DIRTY! ;

\ The account service's request, from an applet's callback: Desk only
\ notes it.
: _DESK-ACCOUNT-REQUEST  ( desk-instance -- )
    _DESK-USE-STATE _DESK-ACCOUNT-ASK ;

\ The account service's lend, return, handle and DID go to the account part,
\ which holds the account; before it has loaded there is no session.
: _DESK-ACCOUNT-LEND  ( exchange desk-instance -- status )
    _DESK-USE-STATE
    _DESK-ACCOUNT-PART @ 0= IF DROP ATACCT-S-SIGNED-OUT EXIT THEN
    DACP-LEND _DESK-ACCOUNT-CALL ;

: _DESK-ACCOUNT-RETURN  ( exchange desk-instance -- status )
    _DESK-USE-STATE
    _DESK-ACCOUNT-PART @ 0= IF DROP ATACCT-S-INVALID EXIT THEN
    DACP-RETURN _DESK-ACCOUNT-CALL ;

: _DESK-ACCOUNT-HANDLE  ( desk-instance -- a u )
    _DESK-USE-STATE
    _DESK-ACCOUNT-PART @ 0= IF 0 0 EXIT THEN
    DACP-HANDLE _DESK-ACCOUNT-CALL ;

: _DESK-ACCOUNT-DID  ( desk-instance -- a u )
    _DESK-USE-STATE
    _DESK-ACCOUNT-PART @ 0= IF 0 0 EXIT THEN
    DACP-DID _DESK-ACCOUNT-CALL ;

\ An overlay of Desk's own takes its centred box above the tiles: the
\ launcher's, a sandbox screen's, or the Bluesky account's sheet.
: _DESK-OVERLAY-BOX  ( desc -- row col h w true | false )
    DUP DESK-LAUNCHER-DESC = IF DROP _DESK-LAUNCHER-BOX TRUE EXIT THEN
    DUP SBXS-OVERLAY? IF SBXS-BOX TRUE EXIT THEN
    DUP SCHS-OVERLAY? IF SCHS-BOX TRUE EXIT THEN
    DUP SCRS-OVERLAY? IF SCRS-BOX TRUE EXIT THEN
    DUP KRS-OVERLAY? IF KRS-BOX TRUE EXIT THEN
    DUP KIS-OVERLAY? IF KIS-BOX TRUE EXIT THEN
    DUP RVS-OVERLAY? IF RVS-BOX TRUE EXIT THEN
    DUP _DESK-ACCOUNT-SHEET? IF DACP-BOX _DESK-ACCOUNT-CALL TRUE EXIT THEN
    DROP FALSE ;

VARIABLE _DPO-SA
: _DESK-PLACE-OVERLAYS  ( -- )
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP AHS-OVERLAY? OVER _SL-CALLABLE? AND IF
            DUP _DPO-SA !
            DUP _SL-DESC @ _DESK-OVERLAY-BOX IF
                _DPO-SA @ _SL-RGN @ ?DUP IF
                    RGN-BOUNDS!
                ELSE
                    RGN-NEW _DPO-SA @ _SL-RGN !
                THEN
                _DPO-SA @ _DESK-PUBLISH-REGION
            THEN
        THEN
        _SL-NEXT @
    REPEAT ;

\ Master relayout.
VARIABLE _DRL-INDEX
: DESK-RELAYOUT  ( -- )
    0 _DESK-HOST AHOST-SHELL-MODEL!
    _DESK-SYNC-HIDDEN
    _DESK-COUNT-VISIBLE DUP _DESK-GRID IF
        _DESK-TILE-SIZES
        0 _DRL-INDEX !
        _DESK-HEAD @
        BEGIN ?DUP WHILE
            DUP _SL-LAYOUT? IF
                DUP _DRL-INDEX @ _DESK-ASSIGN-TILE  1 _DRL-INDEX +!
            THEN
            _SL-NEXT @
        REPEAT
        \ Keep each nonfocused live child on its ordinary tile, but give the
        \ focused child the whole usable screen while full-frame is active.
        \ Retaining hidden regions keeps their UIDL and tick contexts valid,
        \ and the generic host gives the overlapping focused region pointer
        \ priority.
        _DESK-EXPAND-FULLFRAME
        _DESK-HEAD @
        BEGIN ?DUP WHILE
            DUP _SL-LAYOUT? IF DUP _DESK-PUBLISH-REGION THEN
            _SL-NEXT @
        REPEAT
    THEN
    _DESK-PLACE-OVERLAYS
    -1 _DESK-BG-DIRTY !
    ASHELL-DIRTY! ;

: _DESK-SYNC-GEOMETRY  ( -- )
    SCR-W _DESK-LAST-W @ <>
    SCR-H _DESK-LAST-H @ <> OR
    SCR-LAYOUT-GEN@ _DESK-LAST-LGEN @ <> OR 0= IF EXIT THEN
    SCR-W _DESK-LAST-W !
    SCR-H _DESK-LAST-H !
    SCR-LAYOUT-GEN@ _DESK-LAST-LGEN !
    DESK-RELAYOUT ;

\ =====================================================================
\  §7 — App Launch & Close
\ =====================================================================
\
\  Key difference from compositor: no APP-INIT calls.  The shell
\  owns the terminal.  Sub-app INIT-XT is called, but terminal
\  setup is not the sub-app's job.

AHOST-LAUNCH-E-DESC     CONSTANT DESK-LAUNCH-E-DESC
AHOST-LAUNCH-E-INSTANCE CONSTANT DESK-LAUNCH-E-INSTANCE
AHOST-LAUNCH-E-REGISTRY CONSTANT DESK-LAUNCH-E-REGISTRY
AHOST-LAUNCH-E-SLOT     CONSTANT DESK-LAUNCH-E-SLOT
AHOST-LAUNCH-E-CONTEXT  CONSTANT DESK-LAUNCH-E-CONTEXT
AHOST-LAUNCH-E-UIDL     CONSTANT DESK-LAUNCH-E-UIDL
\ Desk's own refusal: a lens whose component's resident needs a Practice
\ does not launch while the Practice is in recovery.  The applet host's
\ launch and close codes run from -1400 to -1411.
-1420 CONSTANT DESK-LAUNCH-E-RECOVERY

\ The generic host owns child mechanics. Desk injects only the product
\ projections and resources which remain Desk-specific.
: _DESK-HOST-RELAYOUT  ( desk-instance -- )
    _DESK-USE-STATE DESK-RELAYOUT ;

VARIABLE _DHR-INST
VARIABLE _DHR-FIRST

: _DHR-REMEMBER  ( status -- )
    ?DUP IF
        _DHR-FIRST @ 0= IF _DHR-FIRST ! ELSE DROP THEN
    THEN ;

: _DESK-HOST-RELEASE  ( child-instance desk-instance -- ior )
    _DESK-USE-STATE _DHR-INST !
    0 _DHR-FIRST !
    _DESK-SBOX-READY? IF
        _DHR-INST @ CINST.ID @ _DHR-INST @ CINST.GENERATION @
        _DESK-SANDBOX @ SBOX-CAPABILITY-OWNER-DRAIN _DHR-REMEMBER
    THEN
    _DHR-INST @ _DESK-XIO-RELEASE-OWNER _DHR-REMEMBER
    \ Its routes leave the web listener before its places go, so no
    \ request starts in a place it no longer holds.
    _DHR-INST @ CINST.ID @ _DHR-INST @ CINST.GENERATION @
        _DESK-WEB DWEB-RELEASE-OWNER
    \ The applet has shut down, so its place set goes with what else Desk
    \ lent it.
    _DHR-INST @ _DESK-PRACTICE-ACTIVATION PACT-PLACES-RELEASE
    _DHR-FIRST @ ;

\ A launcher row shows its catalog entry's state, which Desk changes as it
\ opens and closes applets, so each such change refreshes the rows.
: _DESK-LAUNCHER-ENTRIES-CHANGED  ( -- )
    _DESK-LAUNCHER-LIST @ ?DUP IF LST-REFRESH THEN ;

: _DESK-HOST-CLOSED  ( slot-id desk-instance -- )
    _DESK-USE-STATE
    0 _DESK-HOST AHOST-SHELL-MODEL!
    DUP _DESK-LAUNCHER-ID @ = IF
        0 _DESK-LAUNCHER-ID !
        -1 _DESK-BG-DIRTY !
        _DESK-MARK-ALL-CHILDREN
        ASHELL-DIRTY!
    THEN
    DUP _DESK-SCREEN-ID @ = IF
        0 _DESK-SCREEN-ID !
        -1 _DESK-BG-DIRTY !
        _DESK-MARK-ALL-CHILDREN
        ASHELL-DIRTY!
    THEN
    _DESK-CATALOG @ ?DUP IF ACAT-SLOT-CLOSED ELSE DROP THEN
    _DESK-LAUNCHER-ENTRIES-CHANGED ;

VARIABLE _DTL-DESC

\ Whether a lens of DESC may not launch in recovery: its component's
\ resident needs a Practice (runtime/resident.f).
: _DESK-NEEDS-PRACTICE?  ( desc -- flag )
    APP.COMP-DESC @ ?DUP 0= IF 0 EXIT THEN
    COMP.RESIDENT @ ?DUP 0= IF 0 EXIT THEN
    DUP RES-VALID? IF RES-PRACTICE? ELSE DROP 0 THEN ;

: _DTL-PREFLIGHT  ( -- )
    _DTL-DESC @ APP-DESC-VALID? 0= IF
        DESK-LAUNCH-E-DESC THROW
    THEN
    DESK-RECOVERY? IF
        _DTL-DESC @ _DESK-NEEDS-PRACTICE? IF DESK-LAUNCH-E-RECOVERY THROW THEN
    THEN
    _DTL-DESC @ DESK-INSTALL ?DUP IF
        THROW
    THEN ;

: DESK-TRY-LAUNCH  ( desc -- id ior )
    _DTL-DESC !
    ['] _DTL-PREFLIGHT CATCH ?DUP IF -1 SWAP EXIT THEN
    _DTL-DESC @ _DESK-HOST AHOST-TRY-LAUNCH
    DUP 0= IF
        _DTL-DESC @ 2 PICK _DESK-CATALOG-MARK-DESC
    THEN ;

: DESK-LAUNCH  ( desc -- id )
    DESK-TRY-LAUNCH DUP IF 2DROP -1 ELSE DROP THEN ;

: DESK-REQUEST-CLOSE-ID  ( id reason -- decision )
    _DESK-HOST AHOST-REQUEST-CLOSE-ID ;

: DESK-CLOSE-ID  ( id -- )
    APP-CLOSE-R-WINDOW DESK-REQUEST-CLOSE-ID DROP ;

\ =====================================================================
\  §8 — Focus, Minimize, Restore
\ =====================================================================

VARIABLE _DFI-OLD-FOCUS
VARIABLE _DFI-HOST-RELAYOUT?

: DESK-FOCUS-ID  ( id -- )
    _DESK-FOCUS-SA @ _DFI-OLD-FOCUS !
    0 _DFI-HOST-RELAYOUT? !
    DUP _DESK-FIND-ID ?DUP IF
        _SL-STATE @ _ST-MINIMIZED = _DFI-HOST-RELAYOUT? !
    THEN
    _DESK-HOST AHOST-FOCUS-ID
    _DESK-FOCUS-SA @ _DFI-OLD-FOCUS @ <> IF
        0 _DESK-HOST AHOST-SHELL-MODEL!
    THEN
    \ A normal tiled focus change needs only repaint.  Full-frame also moves
    \ the expanded region to a newly focused live child.  Restoring a
    \ minimized target already invoked Desk's injected relayout in the host.
    _DESK-FULLFRAME @
    _DFI-HOST-RELAYOUT? @ 0= AND
    _DESK-FOCUS-SA @ _DFI-OLD-FOCUS @ <> AND IF DESK-RELAYOUT THEN ;

: DESK-MINIMIZE-ID  ( id -- )
    _DESK-HOST AHOST-MINIMIZE-ID ;

: DESK-RESTORE  ( -- )
    _DESK-HOST AHOST-RESTORE ;

: DESK-FULLFRAME!  ( flag -- )
    _DESK-FULLFRAME !
    DESK-RELAYOUT ;

: DESK-TOGGLE-VH  ( -- )
    _DESK-VH @ 0= _DESK-VH !
    DESK-RELAYOUT ;

\ --- A lens on a binding ---
\
\  A lens row, entry or offered, may name a binding of the Practice
\  (manifest format 2).  However such a lens opens, when the Practice
\  activates or from the launcher, Desk sends it the binding as a
\  resource.open request, through the capability its component's own
\  intent table maps that intent to: a bound place as vfs://<name>/, a
\  bound resource as its locator.  The request comes from the system
\  principal, so the bus's policy decides as for any request.  A lens with
\  no such intent, or one that refuses the resource, is counted with the
\  lenses that did not open, and a notice says so.  Desk names no lens.

VARIABLE _DLB-I
VARIABLE _DLB-TABLE
VARIABLE _DLB-INDEX
VARIABLE _DLB-DESC
VARIABLE _DLB-INST
VARIABLE _DLB-CAP
VARIABLE _DLB-REQ
CREATE _DLB-LOC-RAW QLOC-SIZE 7 + ALLOT
: _DLB-LOC  ( -- locator ) _DLB-LOC-RAW 7 + -8 AND ;

: _DESK-LENS-REFUSED$  ( -- a u )
    S" A lens did not open on the binding the Practice gives it." ;

\ A lens that did not open on its binding: counted, and said.
: _DESK-LENS-REFUSED  ( -- )
    1 _DESK-LENSES-SHORT +!
    _DESK-LENS-REFUSED$ _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING ;

\ The capability the component DESC's own intent table maps INTENT to,
\ or 0.
: _DESK-INTENT-CAP  ( intent-a intent-u desc -- cap | 0 )
    DUP COMP.INTENTS-N @ 0 ?DO
        DUP COMP.INTENTS-A @ I CINT-DESC-SIZE * +
        DUP CINTD.ID-A @ OVER CINTD.ID-U @ 5 PICK 5 PICK STR-STR= IF
            CINTD.CAP @ NIP NIP NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 2DROP 0 ;

\ The request's argument: the bound place as vfs://<name>/, or the bound
\ resource's locator.
: _DESK-LENS-BINDING-ARGS  ( -- ior )
    _DLB-TABLE @ PBND-PLACES = IF
        _DLB-INDEX @ _DESK-PRACTICE-ACTIVATION PACT-BOUND 2DROP
        ?DUP 0= IF -1 EXIT THEN
        S" /" ROT _DLB-REQ @ CBR.ARGS IRES-PLACE! EXIT
    THEN
    _DLB-INDEX @ DESK-PRACTICE-BINDINGS _DLB-LOC PBND-QLOC! ?DUP IF EXIT THEN
    _DLB-LOC _DLB-REQ @ CBR.ARGS QLOC-VALUE! ;

: _DESK-LENS-BINDING-DONE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF _DESK-LENS-REFUSED THEN
    CBR-FREE ;

VARIABLE _DLD-DESC

\ The instance of the first open lens of the component DESC, or 0.
\ Intents and bindings go to a lens; a resident's instance, which Desk
\ registers when the resident answers its component's operations, takes
\ neither.
: _DESK-LENS-BY-DESC  ( desc -- instance | 0 )
    _DLD-DESC !
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-INST @ ?DUP IF
            CINST-DESC _DLD-DESC @ = IF _SL-INST @ EXIT THEN
        THEN
        _SL-NEXT @
    REPEAT
    0 ;

\ Sends the lens of manifest row INDEX, which has just opened, the binding
\ the row names, when it names one.
: _DESK-LENS-ON-BINDING  ( index -- )
    DUP _DLB-I !
    DESK-PRACTICE-MANIFEST PMAN-LENS-BINDING$ DUP 0= IF 2DROP EXIT THEN
    DESK-PRACTICE-BINDINGS ?DUP 0= IF 2DROP _DESK-LENS-REFUSED EXIT THEN
    PBND-FIND DUP 0< IF 2DROP _DESK-LENS-REFUSED EXIT THEN
    _DLB-INDEX ! _DLB-TABLE !
    _DLB-I @ PMAN-LENSES DESK-PRACTICE-MANIFEST PMAN-COMPONENT$
    _DESK-REGISTRY @ CREG-TYPE-FIND DUP _DLB-DESC ! 0= IF
        _DESK-LENS-REFUSED EXIT
    THEN
    _DLB-DESC @ _DESK-LENS-BY-DESC DUP _DLB-INST ! 0= IF
        _DESK-LENS-REFUSED EXIT
    THEN
    S" resource.open" _DLB-DESC @ _DESK-INTENT-CAP DUP _DLB-CAP ! 0= IF
        _DESK-LENS-REFUSED EXIT
    THEN
    CBR-NEW IF DROP _DESK-LENS-REFUSED EXIT THEN _DLB-REQ !
    CPRINC-SYSTEM _DLB-REQ @ CBR.PRINCIPAL !
    _DESK-LENS-BINDING-ARGS IF _DLB-REQ @ CBR-FREE _DESK-LENS-REFUSED EXIT THEN
    _DLB-INST @ _DLB-REQ @ CBR-TARGET!
    _DLB-CAP @ _DLB-REQ @ CBR.CAP !
    ['] _DESK-LENS-BINDING-DONE _DLB-REQ @ CBR.COMPLETE-XT !
    _DLB-REQ @ _DESK-BUS @ CBUS-POST IF
        _DLB-REQ @ CBR-FREE _DESK-LENS-REFUSED
    THEN ;

\ Sends the lens DESC has just opened as the binding its manifest row
\ names, when the manifest names its component as a lens.
: _DESK-LENS-OPENED  ( desc -- )
    APP.COMP-DESC @ ?DUP 0= IF EXIT THEN
    DUP COMP.ID-A @ SWAP COMP.ID-U @
    DESK-PRACTICE-MANIFEST ?DUP 0= IF 2DROP EXIT THEN
    PMAN-LENS-INDEX DUP 0< IF DROP EXIT THEN
    _DESK-LENS-ON-BINDING ;

VARIABLE _DCO-ENTRY
VARIABLE _DCO-SLOT
VARIABLE _DCO-DESC
VARIABLE _DCO-STATUS


: _DESK-OPEN-ENTRY  ( entry -- status )
    _DCO-ENTRY !
    _DCO-ENTRY @ ACE.SLOT @ DUP _DCO-SLOT ! IF
        _DCO-SLOT @ _DESK-FIND-ID IF
            _DCO-SLOT @ DESK-FOCUS-ID ACAT-S-OK EXIT
        THEN
        0 _DCO-ENTRY @ _DESK-CATALOG @ ACAT-MARK-SLOT
    THEN
    _DCO-ENTRY @ _DESK-CATALOG @ ACAT-RESOLVE
    _DCO-STATUS ! _DCO-DESC !
    _DCO-STATUS @ IF _DCO-STATUS @ EXIT THEN
    _DCO-DESC @ DESK-TRY-LAUNCH
    _DCO-STATUS ! _DCO-SLOT !
    _DCO-STATUS @ IF
        ACAT-R-FAILED _DCO-ENTRY @ ACE.STATE !
        _DCO-STATUS @ _DCO-ENTRY @ ACE.ERROR !
        _DCO-STATUS @ EXIT
    THEN
    _DCO-SLOT @ _DCO-ENTRY @ _DESK-CATALOG @ ACAT-MARK-SLOT
    ACAT-R-LOADED _DCO-ENTRY @ ACE.STATE !
    0 _DCO-ENTRY @ ACE.ERROR !
    _DCO-DESC @ _DESK-LENS-OPENED
    ACAT-S-OK ;

: _DESK-OPEN-CATALOG-ENTRY  ( entry -- status )
    _DESK-OPEN-ENTRY _DESK-LAUNCHER-ENTRIES-CHANGED ;

\ --- Entry lenses ---
\
\  The Practice's manifest names the lenses that form its entry
\  (runtime/practice-manifest.f): Desk opens each entry lens when the
\  Practice activates, after the residents, in the manifest's order, and
\  offers each offered lens on its launcher.  The Practice declares them;
\  Desk owns their layout, focus and the order it opens them in.

\ The image's built-in whose component COMPONENT names, or 0.
: _DESK-BUILTIN-FOR  ( component-a component-u -- desc | 0 )
    _DESK-BUILTIN-COUNT 0 ?DO
        I _DESK-BUILTIN-ENTRY @ DUP APP.COMP-DESC @ ?DUP IF
            DUP COMP.ID-A @ SWAP COMP.ID-U @ 4 PICK 4 PICK STR-STR= IF
                NIP NIP UNLOOP EXIT
            THEN
        THEN
        DROP
    LOOP
    2DROP 0 ;

\ Opens the entry lens of the component COMPONENT names: through its
\ catalog row, so the row's enabled and quarantine state and its lazy
\ resolution hold as they do for an open from the launcher, or through
\ the image's built-in of that component when the catalog keeps no row
\ for it, as a catalog read-only by recovery of its own file keeps none
\ for a built-in new to it.  Either way the lens opens on its row's
\ binding.  Answers whether the lens opened.
: _DESK-LENS-OPEN  ( component-a component-u -- opened? )
    _DESK-CATALOG @ ?DUP IF
        >R 2DUP R> ACAT-FIND-ID ?DUP IF
            NIP NIP _DESK-OPEN-CATALOG-ENTRY ACAT-S-OK = EXIT
        THEN
    THEN
    _DESK-BUILTIN-FOR ?DUP 0= IF 0 EXIT THEN
    DUP DESK-TRY-LAUNCH NIP IF DROP 0 EXIT THEN
    _DESK-LENS-OPENED -1 ;

\ Opens the entry lenses the Practice's manifest names, in its order,
\ each on the binding its row names, and counts each that did not open,
\ or not on its binding, which Desk's status field then says.  Without a
\ manifest, in recovery among other times, none opens.
: _DESK-LENSES-OPEN  ( -- )
    0 _DESK-LENSES-SHORT !
    DESK-PRACTICE-MANIFEST ?DUP 0= IF EXIT THEN
    PMAN-LENSES OVER PMAN-COUNT 0 ?DO
        I PMAN-LENSES 2 PICK PMAN-ENTRY PMAN-E.FLAGS @ PMAN-LENS-F-ENTRY AND IF
            I PMAN-LENSES 2 PICK PMAN-COMPONENT$ _DESK-LENS-OPEN 0= IF
                1 _DESK-LENSES-SHORT +!
            THEN
        THEN
    LOOP
    DROP ;

\ =====================================================================
\  §8b — Runtime Registry and Interoperability Endpoint
\ =====================================================================

VARIABLE _DFI-INST

: _DESK-FOCUS-INSTANCE  ( instance -- )
    _DFI-INST !
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-INST @ _DFI-INST @ = IF
            _SL-ID @ DESK-FOCUS-ID EXIT
        THEN
        _SL-NEXT @
    REPEAT ;

: _DESK-ENDPOINT-POST  ( request desk-instance -- status )
    _DESK-USE-STATE
    _DESK-BUS @ CBUS-POST ;

VARIABLE _DTC-A
VARIABLE _DTC-U
VARIABLE _DTC-FOUND
VARIABLE _DTC-DESC

\ Takes _DTC-DESC when its id is the one asked for: true when another
\ descriptor already claimed that id, which then trusts neither.
: _DESK-TRUSTED-CHECK  ( -- clash? )
    _DTC-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @ _DTC-A @ _DTC-U @ STR-STR= 0= IF
        0 EXIT
    THEN
    _DTC-FOUND @ ?DUP IF _DTC-DESC @ <> EXIT THEN
    _DTC-DESC @ _DTC-FOUND ! 0 ;

\ Resolve authority only from the exact component descriptor pointer carried
\ by Desk's trusted built-in constructor lists, of applets and of
\ components with no lens, or Desk's own system component.  Registry text
\ identity alone is insufficient because an installed descriptor may
\ impersonate a built-in component id.
: _DESK-TRUSTED-COMP  ( id-a id-u -- descriptor | 0 )
    _DTC-U ! _DTC-A ! 0 _DTC-FOUND !
    \ Desk's own shared sandbox capability is trusted like a built-in.
    SBOX-CAPABILITY-COMPONENT DUP COMP.ID-A @ SWAP COMP.ID-U @
        _DTC-A @ _DTC-U @ STR-STR= IF
        SBOX-CAPABILITY-COMPONENT _DTC-FOUND !
    THEN
    _DESK-BUILTIN-COUNT 0 ?DO
        I _DESK-BUILTIN-ENTRY @ APP.COMP-DESC @ _DTC-DESC !
        _DTC-DESC @ IF _DESK-TRUSTED-CHECK IF 0 UNLOOP EXIT THEN THEN
    LOOP
    \ So is a component the image holds that opens no lens.
    _DESK-COMPONENT-COUNT 0 ?DO
        I _DESK-COMPONENT _DTC-DESC !
        _DESK-TRUSTED-CHECK IF 0 UNLOOP EXIT THEN
    LOOP
    _DTC-FOUND @ ;

\ The registry contains only routing metadata.  Service ownership and
\ lifetime remain with whoever registered the entry; getters make those
\ lifetimes visible at lookup time.  An entry that is not shared goes only
\ to an instance of the trusted built-in descriptor of the component the
\ service belongs to, or of a component a lending rule lends it to.
\ Applets share one address space, so this keeps each to its own services;
\ it is not a boundary against native code, which the sandbox is.
: _DESK-SERVICE-ENTRY  ( index -- entry )
    _DESK-SERVICES _DSS-ENTRY-SIZE RTAB-NTH ;

: _DESK-LENDING-RULE  ( index -- rule )
    _DESK-LENDING _DSL-SIZE RTAB-NTH ;

VARIABLE _DSSF-ID-A
VARIABLE _DSSF-ID-U
VARIABLE _DSSF-ENTRY

\ The index of the entry whose ID matches exactly, or -1.
: _DESK-SERVICE-INDEX  ( id-a id-u -- index | -1 )
    _DSSF-ID-U ! _DSSF-ID-A !
    _DESK-SERVICE-COUNT @ 0 ?DO
        I _DESK-SERVICE-ENTRY _DSSF-ENTRY !
        _DSSF-ID-A @ _DSSF-ID-U @
        _DSSF-ENTRY @ _DSS-ID-A + @
        _DSSF-ENTRY @ _DSS-ID-U + @ STR-STR= IF
            I UNLOOP EXIT
        THEN
    LOOP
    -1 ;

: _DESK-SERVICE-FIND  ( id-a id-u -- entry | 0 )
    _DESK-SERVICE-INDEX DUP 0< IF DROP 0 EXIT THEN
    _DESK-SERVICE-ENTRY ;

VARIABLE _DSSA-ID-A
VARIABLE _DSSA-ID-U
VARIABLE _DSSA-OWNER-A
VARIABLE _DSSA-OWNER-U
VARIABLE _DSSA-FLAGS
VARIABLE _DSSA-GET-XT
VARIABLE _DSSA-CONTEXT
VARIABLE _DSSA-ENTRY

\ Whether a string is named whole or not at all: an address with a
\ positive length, or 0 0.
: _DESK-WHOLE-OR-NONE?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    0= SWAP 0= = ;

: _DESK-SERVICE-PUT
  ( id-a id-u owner-a owner-u flags getter-xt context -- status )
    _DSSA-CONTEXT ! _DSSA-GET-XT ! _DSSA-FLAGS !
    _DSSA-OWNER-U ! _DSSA-OWNER-A ! _DSSA-ID-U ! _DSSA-ID-A !
    _DSSA-ID-A @ 0= _DSSA-ID-U @ 0> 0= OR
    _DSSA-GET-XT @ 0= OR IF _DSS-S-INVALID EXIT THEN
    _DSSA-OWNER-A @ _DSSA-OWNER-U @ _DESK-WHOLE-OR-NONE? 0= IF
        _DSS-S-INVALID EXIT
    THEN
    _DSSA-ID-A @ _DSSA-ID-U @ _DESK-SERVICE-FIND IF
        _DSS-S-DUPLICATE EXIT
    THEN
    _DESK-SERVICES _DSS-ENTRY-SIZE RTAB-RESERVE IF _DSS-S-NOMEM EXIT THEN
    _DESK-SERVICE-COUNT @ _DESK-SERVICES _DSS-ENTRY-SIZE RTAB-INSERT
    _DSSA-ENTRY !
    _DSSA-ID-A @ _DSSA-ENTRY @ _DSS-ID-A + !
    _DSSA-ID-U @ _DSSA-ENTRY @ _DSS-ID-U + !
    _DSSA-GET-XT @ _DSSA-ENTRY @ _DSS-GET-XT + !
    _DSSA-OWNER-A @ _DSSA-ENTRY @ _DSS-OWNER-A + !
    _DSSA-OWNER-U @ _DSSA-ENTRY @ _DSS-OWNER-U + !
    _DSSA-FLAGS @ _DSSA-ENTRY @ _DSS-FLAGS + !
    _DSSA-CONTEXT @ _DSSA-ENTRY @ _DSS-CONTEXT + !
    _DSS-S-OK ;

\ No component: a service of Desk's own, lent only by rule.
: _DESK-OWN  ( -- 0 0 ) 0 0 ;

\ Adds the service ID names, which GETTER-XT ( caller 0 -- service | 0 )
\ gets for the runtime instance asking.  It belongs to the component OWNER
\ names, whose trusted built-in may borrow it, or to Desk for _DESK-OWN;
\ the lending rules lend it to further components.  Refuses an ID already
\ there, and answers _DSS-S-NOMEM when the registry cannot grow.
: _DESK-SERVICE+  ( id-a id-u owner-a owner-u getter-xt -- status )
    0 SWAP 0 _DESK-SERVICE-PUT ;

\ Adds the service ID names, lent to every caller.
: _DESK-SERVICE-SHARED+  ( id-a id-u getter-xt -- status )
    >R _DESK-OWN _DSS-F-SHARED R> 0 _DESK-SERVICE-PUT ;

\ Removes the entry ID names, if there is one, wiping its record.
: _DESK-SERVICE-  ( id-a id-u -- )
    _DESK-SERVICE-INDEX DUP 0< IF DROP EXIT THEN
    _DESK-SERVICES _DSS-ENTRY-SIZE RTAB-DELETE ;

VARIABLE _DLA-SERVICE-A
VARIABLE _DLA-SERVICE-U
VARIABLE _DLA-COMPONENT-A
VARIABLE _DLA-COMPONENT-U
VARIABLE _DLA-RULE

\ Lends the service SERVICE names to the component COMPONENT names, as
\ well as to the component it belongs to.  The rule borrows both strings.
\ Refuses a rule already there, and answers _DSS-S-NOMEM when the rules
\ cannot grow.
: _DESK-LEND+  ( service-a service-u component-a component-u -- status )
    _DLA-COMPONENT-U ! _DLA-COMPONENT-A ! _DLA-SERVICE-U ! _DLA-SERVICE-A !
    _DLA-SERVICE-A @ 0= _DLA-SERVICE-U @ 0> 0= OR
    _DLA-COMPONENT-A @ 0= OR _DLA-COMPONENT-U @ 0> 0= OR IF
        _DSS-S-INVALID EXIT
    THEN
    _DESK-LENDING RTAB-COUNT@ 0 ?DO
        I _DESK-LENDING-RULE _DLA-RULE !
        _DLA-SERVICE-A @ _DLA-SERVICE-U @
        _DLA-RULE @ _DSL-SERVICE-A + @ _DLA-RULE @ _DSL-SERVICE-U + @
        STR-STR=
        _DLA-COMPONENT-A @ _DLA-COMPONENT-U @
        _DLA-RULE @ _DSL-COMPONENT-A + @ _DLA-RULE @ _DSL-COMPONENT-U + @
        STR-STR= AND IF
            _DSS-S-DUPLICATE UNLOOP EXIT
        THEN
    LOOP
    _DESK-LENDING _DSL-SIZE RTAB-RESERVE IF _DSS-S-NOMEM EXIT THEN
    _DESK-LENDING RTAB-COUNT@ _DESK-LENDING _DSL-SIZE RTAB-INSERT
    _DLA-RULE !
    _DLA-SERVICE-A @ _DLA-RULE @ _DSL-SERVICE-A + !
    _DLA-SERVICE-U @ _DLA-RULE @ _DSL-SERVICE-U + !
    _DLA-COMPONENT-A @ _DLA-RULE @ _DSL-COMPONENT-A + !
    _DLA-COMPONENT-U @ _DLA-RULE @ _DSL-COMPONENT-U + !
    _DSS-S-OK ;

\ Empties the registry and the lending rules, wiping and freeing their
\ records.
: _DESK-SERVICE-TABLE-INIT  ( -- )
    _DESK-SERVICES _DSS-ENTRY-SIZE RTAB-FREE
    _DESK-LENDING _DSL-SIZE RTAB-FREE ;

: _DESK-SERVICE-TABLE-FINI  ( -- )
    _DESK-SERVICE-TABLE-INIT ;

VARIABLE _DLN-DESC
VARIABLE _DLN-ENTRY
VARIABLE _DLN-RULE

\ Whether a lending rule lends _DLN-ENTRY's service to the component whose
\ trusted built-in descriptor is _DLN-DESC.
: _DESK-LENT-BY-RULE?  ( -- flag )
    _DESK-LENDING RTAB-COUNT@ 0 ?DO
        I _DESK-LENDING-RULE _DLN-RULE !
        _DLN-RULE @ _DSL-SERVICE-A + @ _DLN-RULE @ _DSL-SERVICE-U + @
        _DLN-ENTRY @ _DSS-ID-A + @ _DLN-ENTRY @ _DSS-ID-U + @
        STR-STR= IF
            _DLN-RULE @ _DSL-COMPONENT-A + @
            _DLN-RULE @ _DSL-COMPONENT-U + @
            _DESK-TRUSTED-COMP _DLN-DESC @ = IF -1 UNLOOP EXIT THEN
        THEN
    LOOP
    0 ;

\ Whether CALLER, the runtime instance asking, may borrow ENTRY's service:
\ any caller when the entry is shared; otherwise an instance of the trusted
\ built-in descriptor of the component the service belongs to, or of a
\ component a lending rule lends it to.  A descriptor that only claims a
\ component's id is not that component, and no instance has descriptor 0,
\ the answer when no built-in is trusted for the id.
: _DESK-LENDS?  ( caller entry -- flag )
    DUP _DSS-FLAGS + @ _DSS-F-SHARED AND IF 2DROP -1 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    _DLN-ENTRY ! CINST-DESC DUP _DLN-DESC !
    0= IF 0 EXIT THEN
    _DLN-ENTRY @ _DSS-OWNER-U + @ IF
        _DLN-ENTRY @ _DSS-OWNER-A + @ _DLN-ENTRY @ _DSS-OWNER-U + @
        _DESK-TRUSTED-COMP _DLN-DESC @ = IF -1 EXIT THEN
    THEN
    _DESK-LENT-BY-RULE? ;

: _DESK-SERVICE-XIO@  ( caller context -- service | 0 )
    2DROP
    _DESK-XIO-READY? IF _DESK-EXTERNAL-IO ELSE 0 THEN ;

\ The web listener, which only a Practice's lending rows lend.
: _DESK-SERVICE-WEB@  ( caller context -- listener | 0 )
    2DROP _DESK-WEB DWEB-LISTENER ;

: _DESK-SERVICE-REGISTRY@  ( caller context -- service | 0 )
    2DROP
    _DESK-REGISTRY @ ;

: _DESK-SERVICE-CONTEXT@  ( caller context -- service | 0 )
    2DROP
    DESK-CONTEXT ;

: _DESK-SERVICE-RESOURCE-REGISTRY@  ( caller context -- service | 0 )
    2DROP
    _DESK-RREG @ ;

: _DESK-SERVICE-REQUEST-BUS@  ( caller context -- service | 0 )
    2DROP
    _DESK-BUS @ ;

: _DESK-SERVICE-ACCOUNT@  ( caller context -- service | 0 )
    2DROP
    _DESK-ACCOUNT-SERVICE ;

\ The files that keep the documents Desk hosts, each with the service
\ that lends its document, filled from what each owner says of its own
\ file.  Desk lends the table under org.akashic.fs.held, so an applet
\ that opens such a file by its path reaches the document through its
\ owner (utils/fs/held-files.f).
CREATE _DESK-HELD HELD-SIZE ALLOT  _DESK-HELD HELD-INIT

: _DESK-SERVICE-HELD@  ( caller context -- table )  2DROP _DESK-HELD ;

\ The authority service, which compiles an agent's run authority from the
\ Practice's policy (interop/run-authority.f): only while Desk has the
\ policy its head pins, outside recovery.
: _DESK-SERVICE-AUTH@  ( caller context -- service | 0 )
    2DROP
    DESK-RECOVERY? DESK-PRACTICE-POLICY 0= OR IF 0 EXIT THEN
    _DESK-AUTH-SVC DUP AUTHSVC-VALID? 0= IF DROP 0 THEN ;

\ The broker's client, through which a source of scheduled work asks for
\ approvals and hands runs over (interop/scheduled-dispatch.f).
: _DESK-SBRK-CLIENT@  ( caller context -- client | 0 )
    2DROP
    _DESK-BROKER DUP SBRK-VALID? IF SBRK-CLIENT ELSE DROP 0 THEN ;

: _DESK-SERVICE-ENDPOINT@  ( caller context -- service )
    2DROP
    _DESK-ENDPOINT ;

: _DESK-SERVICE-OWNERS@  ( caller context -- service ) 2DROP _DESK-OWNERS ;

\ The place set CALLER works in.  The Practice activation decides it;
\ Desk names no applet here.
: _DESK-SERVICE-PLACES@  ( caller context -- set | 0 )
    DROP _DESK-PRACTICE-ACTIVATION PACT-PLACES ;

\ The Practice's bindings as every component reads them: the activation's
\ view of its binding record and each binding's state (PBVIEW-*), empty
\ when the Practice binds nothing.  It grants nothing.
: _DESK-SERVICE-BINDINGS@  ( caller context -- view )
    2DROP _DESK-PRACTICE-ACTIVATION PACT-VIEW ;

\ The Practice's script tables, the policy the head pins, which Desk
\ lends the component a lending row names (PSCRIPT-VIEW$): its scripts,
\ their triggers and the rows they hold, read in place.  It grants
\ nothing; 0 without a policy.
: _DESK-SERVICE-SCRIPTS@  ( caller context -- record | 0 )
    2DROP DESK-RECOVERY? IF 0 EXIT THEN DESK-PRACTICE-POLICY ;

\ The component the Practice's policy names as the one that runs resource
\ owner OWNER, the only one that may publish it (PPOL-PUBLISHERS): 0 0 for
\ an owner the policy names no publisher for, or without a policy.
: _DESK-OWNER-COMPONENT$  ( owner-a owner-u -- component-a component-u )
    DESK-PRACTICE-POLICY ?DUP 0= IF 2DROP 0 0 EXIT THEN
    PPOL-PUBLISHERS OVER PPOL-COUNT 0 ?DO
        I PPOL-PUBLISHERS 2 PICK PPOL-ENTRY
        DUP PPOL-PUB.OWNER 2 PICK PPOL-STR 5 PICK 5 PICK STR-STR= IF
            PPOL-PUB.COMPONENT SWAP PPOL-STR 2SWAP 2DROP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 2DROP 0 0 ;

\ The owner directory's policy: INSTANCE may publish OWNER when it is an
\ instance of the trusted built-in that runs that owner.
: _DESK-OWNER-ALLOWED?  ( owner-a owner-u instance desk-instance -- flag )
    _DESK-USE-STATE >R _DESK-OWNER-COMPONENT$
    DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    _DESK-TRUSTED-COMP DUP 0= IF R> 2DROP 0 EXIT THEN
    R> CINST-DESC = ;

\ Launches DESC minimized: it runs, but takes no tile and no focus.
: _DESK-TRY-LAUNCH-MINIMIZED  ( desc -- id ior )
    _DTL-DESC !
    ['] _DTL-PREFLIGHT CATCH ?DUP IF -1 SWAP EXIT THEN
    _DTL-DESC @ _DESK-HOST AHOST-TRY-LAUNCH-MINIMIZED
    DUP 0= IF
        _DTL-DESC @ 2 PICK _DESK-CATALOG-MARK-DESC
    THEN ;

\ The published owner named OWNER.  When its applet is not running, Desk
\ starts it minimized from the catalog, and its INIT publishes it.  0 when
\ Desk does not know the owner, or its applet runs without publishing it,
\ cannot start, or does not publish it.
: _DESK-OWNER  ( owner-a owner-u -- entry|0 )
    2DUP _DESK-OWNERS ROWN-FIND ?DUP IF NIP NIP EXIT THEN
    2DUP _DESK-OWNER-COMPONENT$ DUP 0= IF 2DROP 2DROP 0 EXIT THEN
    _DESK-CATALOG @ ?DUP 0= IF 2DROP 2DROP 0 EXIT THEN
    ACAT-FIND-ID ?DUP 0= IF 2DROP 0 EXIT THEN        ( owner-a owner-u entry )
    DUP ACE.SLOT @ ?DUP IF _DESK-FIND-ID IF DROP 2DROP 0 EXIT THEN THEN
    _DESK-CATALOG @ ACAT-RESOLVE IF DROP 2DROP 0 EXIT THEN
    _DESK-TRY-LAUNCH-MINIMIZED NIP IF 2DROP 0 EXIT THEN
    _DESK-OWNERS ROWN-FIND ;

\ Attaches LOCATOR through its owner, which Desk starts first when it is
\ not running, over Desk's own context and resource registry.
: _DESK-OWNER-ATTACH  ( locator binding result desk-instance -- status )
    _DESK-USE-STATE
    2 PICK QLOC-OWNER$ _DESK-OWNER DROP
    >R >R DESK-CONTEXT _DESK-RREG @ R> R> _DESK-OWNERS ROWN-ATTACH ;

: _DESK-SCHEDULE-CLIENT$  ( -- a u ) S" org.akashic.interop.scheduled-dispatch" ;
: _DESK-AUTHORITY$  ( -- a u ) S" org.akashic.interop.run-authority" ;

\ A rule already there lends as the new one would.
: _DESK-LENT  ( status -- status' )
    DUP _DSS-S-DUPLICATE = IF DROP _DSS-S-OK THEN ;

\ The authority service goes to the component the Practice's policy names
\ as its agent principal; the rule borrows the policy's string.
: _DESK-LEND-PRINCIPAL  ( -- status )
    DESK-PRACTICE-POLICY ?DUP 0= IF _DSS-S-OK EXIT THEN
    PPOL-PRINCIPAL$ DUP 0= IF 2DROP _DSS-S-OK EXIT THEN
    _DESK-AUTHORITY$ 2SWAP _DESK-LEND+ _DESK-LENT ;

\ Each service the Practice's policy lends across components goes to the
\ component it names (PPOL-LENDS); the rules borrow the policy's strings.
: _DESK-LEND-ROWS  ( -- status )
    DESK-PRACTICE-POLICY ?DUP 0= IF _DSS-S-OK EXIT THEN
    PPOL-LENDS OVER PPOL-COUNT 0 ?DO
        I PPOL-LENDS 2 PICK PPOL-ENTRY
        DUP PPOL-LEND.SERVICE 2 PICK PPOL-STR
        ROT PPOL-LEND.COMPONENT 3 PICK PPOL-STR
        _DESK-LEND+ _DESK-LENT ?DUP IF NIP UNLOOP EXIT THEN
    LOOP
    DROP _DSS-S-OK ;

\ The broker's client goes to the components the Practice's policy names
\ as sources of scheduled work; the rules borrow the policy's strings,
\ which Desk keeps while it runs.
: _DESK-LEND-SOURCES  ( -- status )
    DESK-PRACTICE-POLICY ?DUP 0= IF _DSS-S-OK EXIT THEN
    PPOL-SOURCES OVER PPOL-COUNT 0 ?DO
        _DESK-SCHEDULE-CLIENT$
        I PPOL-SOURCES 4 PICK PPOL-ENTRY PPOL-SOURCE.COMPONENT 3 PICK PPOL-STR
        _DESK-LEND+ _DESK-LENT ?DUP IF NIP UNLOOP EXIT THEN
    LOOP
    DROP _DSS-S-OK ;

\ Who Desk lends its own services to beyond itself, all as the Practice's
\ policy says: each service its lending rows name, such as the resource
\ owner directory and the account's sign-in, to the component they name;
\ the broker's client to the sources of scheduled work; and the authority
\ service to the agent principal.  Without a policy Desk lends nothing
\ across components.
: _DESK-LENDING-SETUP  ( -- status )
    _DESK-LEND-ROWS ?DUP IF EXIT THEN
    _DESK-LEND-SOURCES ?DUP IF EXIT THEN
    _DESK-LEND-PRINCIPAL ;

\ The registry at activation.  The shared runtime services stay open to
\ every caller; narrowing them is the Practice permission work's.
\ Residents add theirs while they run, and Desk enters the web listener
\ only while it listens.  The resource owner directory, the Bluesky
\ account's sign-in, the web listener, the broker's client, the
\ authority service and the view of the Practice's scripts are Desk's
\ own, lent by rule.
: _DESK-SERVICE-TABLE-SETUP  ( -- status )
    _DESK-SERVICE-TABLE-INIT
    S" org.akashic.net.external-io" ['] _DESK-SERVICE-XIO@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.runtime.registry" ['] _DESK-SERVICE-REGISTRY@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.runtime.context" ['] _DESK-SERVICE-CONTEXT@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.runtime.resource-registry"
        ['] _DESK-SERVICE-RESOURCE-REGISTRY@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.interop.request-bus"
        ['] _DESK-SERVICE-REQUEST-BUS@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.runtime.resource-owners" _DESK-OWN
        ['] _DESK-SERVICE-OWNERS@
        _DESK-SERVICE+ ?DUP IF EXIT THEN
    S" org.akashic.interop.endpoint" ['] _DESK-SERVICE-ENDPOINT@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.fs.held" ['] _DESK-SERVICE-HELD@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.fs.places" ['] _DESK-SERVICE-PLACES@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    S" org.akashic.practice.bindings" ['] _DESK-SERVICE-BINDINGS@
        _DESK-SERVICE-SHARED+ ?DUP IF EXIT THEN
    _DESK-WEB DWEB-OPEN? IF
        S" org.akashic.web.listener" _DESK-OWN ['] _DESK-SERVICE-WEB@
            _DESK-SERVICE+ ?DUP IF EXIT THEN
    THEN
    S" org.akashic.atproto.account" _DESK-OWN
        ['] _DESK-SERVICE-ACCOUNT@
        _DESK-SERVICE+ ?DUP IF EXIT THEN
    _DESK-SCHEDULE-CLIENT$ _DESK-OWN ['] _DESK-SBRK-CLIENT@
        _DESK-SERVICE+ ?DUP IF EXIT THEN
    _DESK-AUTHORITY$ _DESK-OWN ['] _DESK-SERVICE-AUTH@
        _DESK-SERVICE+ ?DUP IF EXIT THEN
    PSCRIPT-VIEW$ _DESK-OWN ['] _DESK-SERVICE-SCRIPTS@
        _DESK-SERVICE+ ?DUP IF EXIT THEN
    _DESK-LENDING-SETUP ;

: _DESK-ENDPOINT-SERVICE  ( id-a id-u caller desk-instance -- service | 0 )
    _DESK-USE-STATE
    >R _DESK-SERVICE-FIND ?DUP 0= IF R> DROP 0 EXIT THEN
    R@ OVER _DESK-LENDS? 0= IF DROP R> DROP 0 EXIT THEN
    R> OVER _DSS-CONTEXT + @ ROT _DSS-GET-XT + @ EXECUTE ;

\ The view of the Practice's scripts that the script runner's resident
\ lends under PSCRIPT-SCREEN$ while it runs, or 0.  Desk reads it as
\ the registry's owner, and names no script in doing so.
: _DESK-SCRIPTS-FIND  ( -- view | 0 )
    PSCRIPT-SCREEN$ _DESK-SERVICE-FIND ?DUP 0= IF 0 EXIT THEN
    0 OVER _DSS-CONTEXT + @ ROT _DSS-GET-XT + @ EXECUTE
    DUP PSCV-VALID? 0= IF DROP 0 THEN ;

\ The same, as Desk found it when its residents opened: it lasts while
\ they run, so the status field reads one cell as it paints.
: _DESK-SCRIPTS-VIEW  ( -- view | 0 ) _DESK-SCRIPTS @ ;

VARIABLE _DIR-ID-A
VARIABLE _DIR-ID-U
VARIABLE _DIR-REQ
VARIABLE _DIR-ENTRY
VARIABLE _DIR-COMP
VARIABLE _DIR-INST
CREATE _DIR-SELECTOR CINT-SELECTOR-SIZE ALLOT
\ The instance of a resident of a component's descriptor that answers
\ the component's operations, or 0 (the residents' section sets it).
DEFER _DESK-ANSWERING-RESIDENT  ( desc -- instance | 0 )

\ The live instance that projects REFERENCE in this activation's resource
\ registry, or 0: what a posted intent's locator names.
: _DESK-LIVE-INSTANCE  ( reference data -- instance | 0 )
    DROP _DESK-RREG @ ?DUP 0= IF DROP 0 EXIT THEN
    DESK-CONTEXT SWAP RREG-RESOLVE IF DROP 0 THEN ;

\ The instance that answers DESC's operations that do not navigate: a
\ lens, else a resident that answers them, else an instance Desk starts
\ minimized from its installed applets, as it starts an owner; 0 when
\ none can.
: _DESK-ANSWERING-INSTANCE  ( desc -- instance | 0 )
    DUP _DESK-LENS-BY-DESC ?DUP IF NIP EXIT THEN
    DUP _DESK-ANSWERING-RESIDENT ?DUP IF NIP EXIT THEN
    DUP _DESK-INSTALLED-FIND ?DUP 0= IF DROP 0 EXIT THEN
    _DESK-TRY-LAUNCH-MINIMIZED NIP IF DROP 0 EXIT THEN
    _DESK-LENS-BY-DESC ;

\ ---------------------------------------------------------------------
\  Reviews of what leaves the machine
\ ---------------------------------------------------------------------
\ An applet's intent for an operation whose effects reach outside the
\ machine (CAP-E-EXTERNAL) is held for the person to review before the
\ operation's owner takes it.  The handler's preview, which has no
\ effect, says what the operation would do: a map { action, content },
\ a line naming the action and the exact text that would leave.  Desk
\ keeps copies of both while the request waits, shows them on its review
\ screen (review-surface.f) one request at a time, and on Send approves
\ the request and posts it to the owner.  On Refuse it completes the
\ request DENIED; a request its asker cancels while it waits, and one
\ still held when Desk stops, it completes CANCELLED.  An operation that
\ reaches outside with no preview is refused, and the asker's own
\ approval is cleared from its request, so only the person's Send
\ approves it.

 0 CONSTANT _DRV-REQ
 8 CONSTANT _DRV-TITLE-A      \ the operation's title, borrowed from it
16 CONSTANT _DRV-TITLE-U
24 CONSTANT _DRV-ACTION-A     \ what the preview says it would do, a copy
32 CONSTANT _DRV-ACTION-U
40 CONSTANT _DRV-TEXT-A       \ the exact text that would leave, a copy
48 CONSTANT _DRV-TEXT-U
56 CONSTANT _DRV-SIZE

: _DESK-REVIEW-N  ( -- n ) _DESK-REVIEWS RTAB-COUNT@ ;
: _DESK-REVIEW  ( index -- record ) _DESK-REVIEWS _DRV-SIZE RTAB-NTH ;

VARIABLE _DRH-REQ
VARIABLE _DRH-CAP
VARIABLE _DRH-INST
VARIABLE _DRH-PREVIEW  ( holds: xt( request instance -- status ) )

\ Copies the preview's string under KEY into the cells A-CELL and U-CELL,
\ on the heap: 0, or nonzero when memory cannot hold it.  A preview that
\ gives none, or gives null, leaves them empty.
: _DESK-REVIEW-FIELD!  ( key-a key-u a-cell u-cell -- ior )
    2SWAP _DRH-REQ @ CBR.RESULT CV-MAP-FIND ?DUP 0= IF 2DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 2DROP 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@
    DUP 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP ALLOCATE IF DROP 2DROP 2DROP -1 EXIT THEN
    SWAP >R TUCK R@ CMOVE R>
    ROT ! SWAP ! 0 ;

: _DESK-REVIEW-FREE-COPIES  ( record -- )
    DUP _DRV-ACTION-A + @ ?DUP IF FREE THEN
    _DRV-TEXT-A + @ ?DUP IF FREE THEN ;

\ Holds REQUEST, which asks CAP of INSTANCE, for the person's review:
\ CBUS-S-OK while it waits.  Otherwise the request is its asker's again,
\ with the status: DENIED for an operation with no preview, the preview's
\ own refusal, or NOMEM.
: _DESK-REVIEW-HOLD  ( request cap instance -- status )
    _DRH-INST ! _DRH-CAP ! _DRH-REQ !
    _DRH-CAP @ CAP.PREVIEW-XT @ DUP _DRH-PREVIEW ! 0= IF CBUS-S-DENIED EXIT THEN
    _DRH-REQ @ CBR.ARGS _DRH-CAP @ CAP.IN-SCHEMA @ ?DUP IF
        CS-VALIDATE-DEEP IF CBUS-S-INVALID EXIT THEN
    ELSE
        DROP
    THEN
    _DRH-REQ @ CBR.FLAGS DUP @ CBR-F-APPROVED INVERT AND SWAP !
    _DRH-REQ @ CBR.RESULT CV-FREE
    _DRH-REQ @ _DRH-INST @ _DRH-PREVIEW @ EXECUTE
    ?DUP IF _DRH-REQ @ CBR.RESULT CV-FREE EXIT THEN
    _DESK-REVIEWS _DRV-SIZE RTAB-RESERVE IF
        _DRH-REQ @ CBR.RESULT CV-FREE CBUS-S-NOMEM EXIT
    THEN
    _DESK-REVIEW-N _DESK-REVIEWS _DRV-SIZE RTAB-INSERT
    DUP _DRV-SIZE 0 FILL
    _DRH-REQ @ OVER _DRV-REQ + !
    _DRH-CAP @ CAP.TITLE-A @ OVER _DRV-TITLE-A + !
    _DRH-CAP @ CAP.TITLE-U @ OVER _DRV-TITLE-U + !
    S" action" 2 PICK _DRV-ACTION-A + 3 PICK _DRV-ACTION-U + _DESK-REVIEW-FIELD!
    S" content" 3 PICK _DRV-TEXT-A + 4 PICK _DRV-TEXT-U + _DESK-REVIEW-FIELD!
    OR
    _DRH-REQ @ CBR.RESULT CV-FREE
    IF
        _DESK-REVIEW-FREE-COPIES
        _DESK-REVIEW-N 1- _DESK-REVIEWS _DRV-SIZE RTAB-DELETE
        CBUS-S-NOMEM EXIT
    THEN
    DROP
    _DRH-INST @ _DRH-REQ @ CBR-TARGET!
    _DRH-CAP @ _DRH-REQ @ CBR.CAP !
    CBUS-S-OK ;

\ Gives back held record INDEX, and gives its request back to its asker
\ completed with STATUS.
: _DESK-REVIEW-END  ( status index -- )
    DUP _DESK-REVIEW DUP _DRV-REQ + @ >R _DESK-REVIEW-FREE-COPIES
    _DESK-REVIEWS _DRV-SIZE RTAB-DELETE
    R> CBUS-DECLINE ;

\ The person sent the first held request: approved, it goes to its owner.
: _DESK-REVIEW-SEND  ( -- )
    0 _DESK-REVIEW DUP _DRV-REQ + @ >R _DESK-REVIEW-FREE-COPIES
    0 _DESK-REVIEWS _DRV-SIZE RTAB-DELETE
    R@ CBR-APPROVE
    R@ _DESK-BUS @ CBUS-POST ?DUP IF R> CBUS-DECLINE ELSE R> DROP THEN ;

\ Held requests from FROM on that their askers cancelled while they
\ waited go back CANCELLED.
: _DESK-REVIEWS-SWEEP  ( from -- )
    _DESK-REVIEW-N
    BEGIN 2DUP < WHILE
        1- DUP _DESK-REVIEW _DRV-REQ + @ CBR-CANCEL-REQUESTED? IF
            CBUS-S-CANCELLED OVER _DESK-REVIEW-END
        THEN
    REPEAT
    2DROP ;

\ Every held request goes back CANCELLED, as Desk stops.
: _DESK-REVIEWS-FINI  ( -- )
    BEGIN _DESK-REVIEW-N WHILE CBUS-S-CANCELLED 0 _DESK-REVIEW-END REPEAT
    _DESK-REVIEWS _DRV-SIZE RTAB-FREE ;

\ An intent an applet posts goes to the one handler that can serve what
\ its request's locator names: the selector names the locator's owner
\ and kind (intent-locator.f), so a handler that declares another owner
\ or kind is left out, and a tie among the rest is ambiguous.  A handler
\ whose operation navigates goes to a lens, which Desk focuses, opening
\ one when none is open.  One that does not, such as a create or a read
\ another applet asks of an owner, goes to the instance that answers the
\ component's operations (_DESK-ANSWERING-INSTANCE), and Desk neither
\ opens a lens for it nor moves the focus.  One whose effects reach
\ outside the machine is held for the person's review first.
: _DESK-ENDPOINT-INTENT  ( id-a id-u request desk-instance -- status )
    _DESK-USE-STATE
    _DIR-REQ ! _DIR-ID-U ! _DIR-ID-A !
    _DIR-SELECTOR CINT-SELECTOR-INIT
    _DIR-ID-A @ _DIR-SELECTOR CINTS.ID-A !  _DIR-ID-U @ _DIR-SELECTOR CINTS.ID-U !
    _DIR-REQ @ CBR.ARGS ['] _DESK-LIVE-INSTANCE 0 _DIR-SELECTOR CINT-LOCATOR-SELECTOR
    _DIR-SELECTOR _DESK-INTENTS @ CINT-RESOLVE-SELECTOR
    DUP CINT-S-OK = IF
        DROP _DIR-ENTRY !
    ELSE
        DUP CINT-S-NOMEM = IF 2DROP CBUS-S-NOMEM EXIT THEN
        CINT-S-AMBIGUOUS = IF
            DROP CBUS-S-AMBIGUOUS-HANDLER EXIT
        THEN
        DROP CBUS-S-NO-HANDLER EXIT
    THEN
    _DIR-ENTRY @ CIE.COMP-DESC @ _DIR-COMP !
    0 _DIR-INST !

    \ Only an operation that stays on the machine may navigate: a review
    \ shows what leaves before anything runs, and a lens it would open
    \ runs.
    _DIR-ENTRY @ CIE.CAP @ CAP.EFFECTS @
    DUP CAP-E-EXTERNAL AND SWAP CAP-E-NAVIGATE AND AND IF
        CBUS-S-DENIED EXIT
    THEN
    _DIR-ENTRY @ CIE.CAP @ CAP.EFFECTS @ CAP-E-NAVIGATE AND 0= IF
        _DIR-COMP @ _DESK-ANSWERING-INSTANCE
        ?DUP 0= IF CBUS-S-NO-HANDLER EXIT THEN
        _DIR-ENTRY @ CIE.CAP @ CAP.EFFECTS @ CAP-E-EXTERNAL AND IF
            >R _DIR-REQ @ _DIR-ENTRY @ CIE.CAP @ R> _DESK-REVIEW-HOLD EXIT
        THEN
        _DIR-REQ @ CBR-TARGET!
        _DIR-ENTRY @ CIE.CAP @ _DIR-REQ @ CBR.CAP !
        _DIR-REQ @ _DESK-BUS @ CBUS-POST EXIT
    THEN

    \ Prefer a focused compatible instance.
    _DESK-FOCUS-SA @ ?DUP IF
        _SL-INST @ DUP CINST-DESC _DIR-COMP @ = IF
            _DIR-INST !
        ELSE DROP THEN
    THEN

    \ Then any open lens of that component.
    _DIR-INST @ 0= IF
        _DIR-COMP @ _DESK-LENS-BY-DESC _DIR-INST !
    THEN

    \ Finally launch the installed TUI binding for that component type.
    _DIR-INST @ 0= IF
        _DIR-COMP @ _DESK-INSTALLED-FIND ?DUP IF
            DESK-LAUNCH DROP
            _DIR-COMP @ _DESK-LENS-BY-DESC _DIR-INST !
        THEN
    THEN
    _DIR-INST @ 0= IF CBUS-S-NO-HANDLER EXIT THEN

    _DIR-INST @ _DESK-FOCUS-INSTANCE
    _DIR-INST @ _DIR-REQ @ CBR-TARGET!
    _DIR-ENTRY @ CIE.CAP @ _DIR-REQ @ CBR.CAP !
    _DIR-REQ @ _DESK-BUS @ CBUS-POST ;

VARIABLE _DINI-INST
VARIABLE _DINI-CONTEXT
VARIABLE _DCI-CAT
VARIABLE _DCI-STATUS
VARIABLE _DSBI-INST
VARIABLE _DSBI-STATUS

\ The capability copies the policy when it binds, so Desk's borrow ends
\ here either way.
: _DESK-SBOX-STAGING-CLEAR  ( -- )
    0 _DESK-SBOX-POLICY !
    0 _DESK-SBOX-CAPACITY !
    0 _DESK-SBOX-SLICE !
    0 _DESK-SBOX-ALLOWANCE !
    0 _DESK-SBOX-WORKERS ! ;

\ The capability's status for a registry's or router's refusal IOR.
: _DESK-SBOX-REFUSAL  ( ior -- status )
    CREG-E-NOMEM = IF SBOX-CAPABILITY-S-NOMEM ELSE SBOX-CAPABILITY-S-INVALID THEN ;

\ The module store's two files, in the sandbox's home.
: _DESK-SBOX-CATALOG$  ( -- a u ) S" /sandbox-catalog.bin" ;
: _DESK-SBOX-PACK$  ( -- a u ) S" /sandbox-pack.bin" ;

\ Desk hosts the shared sandbox capability when its caller configured one,
\ registered beside the applets so the request bus reaches it like any
\ other component.  Its installed modules live in the sandbox's home;
\ when the store cannot open, the sandbox still runs without them.
: _DESK-SBOX-INIT  ( -- status )
    0 _DESK-SANDBOX !
    SBOX-CAPABILITY-S-STATE _DESK-SBOX-MODULES-STATUS !
    _DESK-SBOX-CAPACITY @ 0= IF
        _DESK-SBOX-STAGING-CLEAR SBOX-CAPABILITY-S-OK EXIT
    THEN
    SBOX-CAPABILITY-COMPONENT _DESK-REGISTRY @ CREG-TYPE-ENSURE ?DUP IF
        _DESK-SBOX-STAGING-CLEAR _DESK-SBOX-REFUSAL EXIT
    THEN
    \ Applets reach it through its intents, as they reach other components.
    SBOX-CAPABILITY-COMPONENT _DESK-INTENTS @ CINT-REGISTER-COMP ?DUP IF
        _DESK-SBOX-STAGING-CLEAR _DESK-SBOX-REFUSAL EXIT
    THEN
    SBOX-CAPABILITY-COMPONENT CINST-NEW IF
        DROP _DESK-SBOX-STAGING-CLEAR SBOX-CAPABILITY-S-NOMEM EXIT
    THEN
    _DSBI-INST !
    _DINI-CONTEXT @
    _DESK-SBOX-POLICY @
    _DESK-SBOX-SLICE @
    _DESK-SBOX-ALLOWANCE @
    _DESK-SBOX-WORKERS @
    _DESK-SBOX-CAPACITY @
    _DSBI-INST @
    SBOX-CAPABILITY-BIND _DSBI-STATUS !
    _DESK-SBOX-STAGING-CLEAR
    _DSBI-STATUS @ IF
        _DSBI-INST @ CINST-FREE 0 _DSBI-INST ! _DSBI-STATUS @ EXIT
    THEN
    _DESK-ENDPOINT _DSBI-INST @ CINST.ENDPOINT !
    _DSBI-INST @ _DESK-REGISTRY @ CREG-INST+ IF
        _DSBI-INST @ CINST-FREE 0 _DSBI-INST !
        SBOX-CAPABILITY-S-INVALID EXIT
    THEN
    _DESK-REGISTRY @ _DESK-SBOX-PLACES _DESK-HOME-IN
        _DESK-SBOX-CATALOG$ _DESK-SBOX-PACK$
        _DSBI-INST @ SBOX-CAPABILITY-MODULES _DESK-SBOX-MODULES-STATUS !
    _DSBI-INST @ _DESK-SANDBOX !
    0 _DSBI-INST !
    SBOX-CAPABILITY-S-OK ;

\ Unbinding completes every run still under way, as cancelled.
: _DESK-SBOX-FINI  ( -- status )
    _DESK-SANDBOX @ ?DUP 0= IF SBOX-CAPABILITY-S-OK EXIT THEN
    DUP SBOX-CAPABILITY-UNBIND
    OVER _DESK-REGISTRY @ CREG-INST- DROP
    SWAP CINST-FREE
    0 _DESK-SANDBOX ! ;

: _DESK-CATALOG-INIT  ( -- )
    _DESK-OWN-PLACES _DESK-HOME-IN ACAT-NEW _DCI-STATUS ! _DCI-CAT !
    _DCI-STATUS @ ACAT-S-OK <> ABORT" desk: catalog allocation failed"
    _DCI-CAT @ _DESK-CATALOG !
    _DCI-CAT @ ACAT-ACTIVATE DUP
    ACAT-S-OK = OVER ACAT-S-MISSING = OR
    OVER ACAT-S-RECOVERY = OR 0=
    ABORT" desk: catalog activation failed"
    DROP
    _DESK-PENDING-RESOLVER-XT @ ?DUP IF
        _DESK-PENDING-RESOLVER-CTX @ _DCI-CAT @ ACAT-RESOLVER!
    THEN
    _DESK-PENDING-RELEASER-XT @
    _DESK-PENDING-RELEASER-CTX @ _DCI-CAT @ ACAT-RELEASER!
    _DESK-BUILTIN-COUNT 0 ?DO
        I _DESK-BUILTIN-ENTRY DUP @ SWAP 8 + @ _DCI-CAT @
        ACAT-BIND-BUILTIN DUP ACAT-S-OK <> IF
            \ A read-only catalog, in recovery or over a read-only place,
            \ cannot keep a new built-in's row; an entry lens of it still
            \ opens through the image's built-in (_DESK-LENS-OPEN).
            _DCI-CAT @ ACAT-READONLY? 0=
            ABORT" desk: built-in catalog binding failed"
        THEN DROP
    LOOP
    _DESK-CATALOG @ ABUILD-CATALOG! ;

\ --- The keyring's prompts ---
\
\  Desk's prompt also asks for the keyring's passphrase, masked: it
\  publishes only mask characters, and Desk wipes it as soon as the
\  keyring has taken the passphrase.  A setup or a change asks twice and
\  goes ahead only when both entries match.  The derivation that follows
\  runs in Desk's ticks (_DESK-KEYRING-TICK).

0 CONSTANT _DESK-PM-ASK
1 CONSTANT _DESK-PM-UNLOCK
\ A setup's, change's or start over's first entry; the mode after it asks
\ for the second.
2 CONSTANT _DESK-PM-SETUP
3 CONSTANT _DESK-PM-SETUP-AGAIN
4 CONSTANT _DESK-PM-CHANGE
5 CONSTANT _DESK-PM-CHANGE-AGAIN
6 CONSTANT _DESK-PM-START-OVER
7 CONSTANT _DESK-PM-START-OVER-AGAIN
\ The Bluesky account's part asks through the prompt (desk-account.f).
8 CONSTANT _DESK-PM-ACCOUNT

\ The fewest characters a new passphrase takes.
8 CONSTANT _DESK-KEYRING-MIN-CHARS

: _DESK-KEYRING$  ( -- a u ) S" /keyring.bin" ;

: _DESK-KEYRING-PROMPT?  ( -- flag )
    _DESK-PROMPT-MODE @ DUP _DESK-PM-ASK <> SWAP _DESK-PM-ACCOUNT <> AND ;
: _DESK-ACCOUNT-PROMPT?  ( -- flag )  _DESK-PROMPT-MODE @ _DESK-PM-ACCOUNT = ;

\ The first entry of a new passphrase is kept in a copy of its own size,
\ wiped and freed here.
: _DESK-KEYRING-FIRST-WIPE  ( -- )
    _DESK-KEYRING-FIRST @ ?DUP IF DUP _DESK-KEYRING-FIRST-U @ 0 FILL FREE THEN
    0 _DESK-KEYRING-FIRST ! 0 _DESK-KEYRING-FIRST-U ! ;

\ Returns PROMPT to its quick-prompt question, unmasked, with no
\ passphrase left in it or in Desk.
: _DESK-KEYRING-PROMPT-END  ( prompt -- )
    DUP PRM-WIPE  0 0 2 PICK PRM-PLACEHOLDER!  0 SWAP PRM-MASK!
    _DESK-PM-ASK _DESK-PROMPT-MODE !
    _DESK-KEYRING-FIRST-WIPE ;

\ A new passphrase is asked for twice under one label, since a field's
\ label belongs to what it is: the second time, the empty field says to
\ type it again.  Starting over, the empty field first says what is lost.
: _DESK-KEYRING-LABEL$  ( mode -- a u )
    _DESK-PM-UNLOCK = IF S" Keyring passphrase:" ELSE S" New keyring passphrase:" THEN ;

: _DESK-KEYRING-HINT$  ( mode -- a u )
    CASE
        _DESK-PM-SETUP-AGAIN OF S" type it again to confirm" ENDOF
        _DESK-PM-CHANGE-AGAIN OF S" type it again to confirm" ENDOF
        _DESK-PM-START-OVER-AGAIN OF S" type it again to confirm" ENDOF
        _DESK-PM-START-OVER OF S" the saved secrets will be lost" ENDOF
        >R 0 0 R>
    ENDCASE ;

\ Opens Desk's prompt, empty and masked, for MODE.
: _DESK-KEYRING-ASK  ( mode -- )
    _DESK-PROMPT @ ?DUP 0= IF DROP EXIT THEN >R
    DUP _DESK-PROMPT-MODE !
    R@ PRM-WIPE  42 R@ PRM-MASK!
    DUP _DESK-KEYRING-HINT$ R@ PRM-PLACEHOLDER!
    _DESK-KEYRING-LABEL$ 0 0 R> PRM-SHOW
    ASHELL-DIRTY! ;

\ The characters in A U, as UTF-8 counts them.
: _DESK-UTF8-CHARS  ( a u -- n )
    0 -ROT OVER + SWAP ?DO
        I C@ 192 AND 128 <> IF 1+ THEN
    LOOP ;

\ A derivation the keyring answered STATUS to starting, for OP: Desk's
\ ticks run it from here.
: _DESK-KEYRING-STARTED  ( status op -- )
    SWAP KEYRING-S-PENDING = IF
        _DESK-KEYRING-OP !  -1 _DESK-KEYRING-TOLD !
    ELSE
        DROP S" The keyring could not start" 2000 ASHELL-TOAST-WARNING
    THEN ;

: _DESK-KEYRING-UNLOCK-SUBMIT  ( prompt -- )
    DUP PRM-GET-TEXT _DESK-KEYRING @ KEYRING-UNLOCK
    SWAP _DESK-KEYRING-PROMPT-END
    KRS-UNLOCK _DESK-KEYRING-STARTED ;

\ The first entry of a new passphrase is kept, and asked for again; one
\ too short is asked for afresh.
: _DESK-KEYRING-NEW-SUBMIT  ( prompt -- )
    PRM-GET-TEXT
    2DUP _DESK-UTF8-CHARS _DESK-KEYRING-MIN-CHARS < IF
        2DROP S" A passphrase takes at least 8 characters" 2000
        ASHELL-TOAST-WARNING
        _DESK-PROMPT-MODE @ _DESK-KEYRING-ASK EXIT
    THEN
    _DESK-KEYRING-FIRST-WIPE
    DUP ALLOCATE IF
        DROP 2DROP S" No memory is left for the passphrase" 2000
        ASHELL-TOAST-WARNING
        _DESK-PROMPT-MODE @ _DESK-KEYRING-ASK EXIT
    THEN
    _DESK-KEYRING-FIRST !
    DUP _DESK-KEYRING-FIRST-U !  _DESK-KEYRING-FIRST @ SWAP MOVE
    _DESK-PROMPT-MODE @ 1+ _DESK-KEYRING-ASK ;

\ The second entry, the same as the first, starts the setup, the change
\ or the start over; a different one asks for both again.
: _DESK-KEYRING-AGAIN-SUBMIT  ( prompt -- )
    DUP PRM-GET-TEXT _DESK-KEYRING-FIRST @ _DESK-KEYRING-FIRST-U @ COMPARE IF
        _DESK-PROMPT-MODE @ 1- >R  _DESK-KEYRING-PROMPT-END
        S" The two passphrases differ" 2000 ASHELL-TOAST-WARNING
        R> _DESK-KEYRING-ASK EXIT
    THEN
    DUP PRM-GET-TEXT KEYRING-ITERATIONS-DEFAULT _DESK-KEYRING @
    _DESK-PROMPT-MODE @ CASE
        _DESK-PM-SETUP-AGAIN OF KEYRING-SETUP KRS-SETUP ENDOF
        _DESK-PM-CHANGE-AGAIN OF KEYRING-CHANGE KRS-CHANGE ENDOF
        >R KEYRING-START-OVER KRS-START-OVER R>
    ENDCASE
    ROT _DESK-KEYRING-PROMPT-END
    _DESK-KEYRING-STARTED ;

\ Escape takes no passphrase: a setup or change starts again from its
\ first entry next time, and the keyring is no longer wanted, so that
\ Desk does not ask again until something asks for its key.
: _DESK-KEYRING-PROMPT-CANCEL  ( prompt -- )
    _DESK-KEYRING-PROMPT-END
    _DESK-KEYRING @ ?DUP IF KEYRING-WANT-CLEAR THEN
    ASHELL-DIRTY! ;

: _DESK-KEYRING-PROMPT-SUBMIT  ( prompt -- )
    _DESK-KEYRING @ 0= IF _DESK-KEYRING-PROMPT-END EXIT THEN
    _DESK-PROMPT-MODE @ CASE
        _DESK-PM-UNLOCK OF _DESK-KEYRING-UNLOCK-SUBMIT ENDOF
        _DESK-PM-SETUP OF _DESK-KEYRING-NEW-SUBMIT ENDOF
        _DESK-PM-CHANGE OF _DESK-KEYRING-NEW-SUBMIT ENDOF
        _DESK-PM-START-OVER OF _DESK-KEYRING-NEW-SUBMIT ENDOF
        >R _DESK-KEYRING-AGAIN-SUBMIT R>
    ENDCASE
    ASHELL-DIRTY! ;

\ Opens the keyring in Desk's own home.  A Desk with no home, or no
\ memory for the keyring, has none; the status says why.
: _DESK-KEYRING-INIT  ( -- )
    0 _DESK-KEYRING !  _DESK-PM-ASK _DESK-PROMPT-MODE !
    KEYRING-S-IO _DESK-KEYRING-STATUS !
    _DESK-OWN-PLACES _DESK-HOME-IN ?DUP 0= IF EXIT THEN
    KEYRING-SIZE ALLOCATE IF
        2DROP KEYRING-S-CAPACITY _DESK-KEYRING-STATUS ! EXIT
    THEN                                               ( place keyring )
    >R _DESK-KEYRING$ ROT R@ KEYRING-INIT
    DUP _DESK-KEYRING-STATUS ! IF R> FREE EXIT THEN
    R> _DESK-KEYRING ! ;

\ Wipes any passphrase Desk's prompt holds and the keyring with its key.
: _DESK-KEYRING-FINI  ( -- )
    _DESK-KEYRING-PROMPT? IF
        _DESK-PROMPT @ ?DUP IF _DESK-KEYRING-PROMPT-END THEN
    THEN
    _DESK-KEYRING @ ?DUP IF DUP KEYRING-FINI FREE THEN
    0 _DESK-KEYRING !  0 _DESK-KEYRING-OP !  0 _DESK-KEYRING-CHOSEN ! ;

VARIABLE _DMF-DESK
VARIABLE _DMF-RUN-ID
VARIABLE _DMF-CHILD
VARIABLE _DMF-TAG-A
VARIABLE _DMF-TAG-U
VARIABLE _DMF-DEST
VARIABLE _DMF-PROFILE
VARIABLE _DMF-EFFECTS
VARIABLE _DMF-SCRIPT          \ the script compiled for, or -1 for a preset
VARIABLE _DMF-TRIGGER         \ the trigger a watch is compiled for, or -1
VARIABLE _DMF-ALLOWED         \ the effects the authority may hold
VARIABLE _DMF-ID-A            \ what its ids name: a run id, or a script's
VARIABLE _DMF-ID-U            \ RID with a dispatch key or a trigger

\ Desk's registry of resources, which it lends every caller: the owners
\ that applets and residents run publish their resources into it.
\ Without memory for it, nothing publishes.
: _DESK-RREG-INIT  ( -- )
    0 _DESK-RREG !
    _DESK-REGISTRY @ DESK-CONTEXT RREG-NEW IF DROP EXIT THEN
    _DESK-RREG ! ;

\ Opens the broker over the Practice's permissions in Desk's home.  Desk
\ lends its client to the sources of scheduled work the Practice names,
\ and the residents the Practice names for an action register their
\ handlers with it as they open.  A store it cannot use still opens, and
\ says why; in recovery there is no Practice, so no broker: scheduled
\ runs are unavailable.
: _DESK-SCHEDULES-INIT  ( -- )
    _DESK-OWN-PLACES _DESK-HOME-IN DESK-PRACTICE DESK-CONTEXT
        _DESK-BROKER SBRK-INIT DROP ;

\ Cancels the scheduled runs in flight and closes the broker, while the
\ residents whose handlers run them are still open.
: _DESK-SCHEDULES-FINI  ( -- )
    _DESK-BROKER SBRK-FINI ;

\ =====================================================================
\  Residents
\ =====================================================================
\  The Practice's manifest names the residents Desk runs, in order
\  (runtime/practice-manifest.f).  Desk resolves each named component to
\  its trusted built-in descriptor and opens the resident record that
\  descriptor names (runtime/resident.f): it allocates the resident's
\  state, gives it an instance of the component over that state and an
\  activation record, enters its exports in the service registry while it
\  is open, ticks it on every pass, and closes it in reverse order inside
\  the dispatch-quiesced teardown.  A resident that answers its
\  component's operations (RES-F-ANSWERS) has its instance registered
\  while it is open, so the request bus routes those operations to it,
\  and so does an intent another applet posts for an operation that does
\  not navigate; an intent that navigates, and a lens binding, go to a
\  lens (_DESK-LENS-BY-DESC).  A component the image does not hold,
\  one whose descriptor names no resident, and a resident that needs a
\  Practice while Desk is in recovery are passed over.  One that should
\  run but does not open, because memory refused it, its OPEN refused or
\  the registry refused an export, is counted, and Desk's status field
\  says so (_DESK-RESIDENTS-SHORT).

\ A row: the resident record, its component descriptor, its state, its
\ instance, its activation record and the place set of its stores.
 0 CONSTANT _DRS-RECORD
 8 CONSTANT _DRS-DESC
16 CONSTANT _DRS-STATE
24 CONSTANT _DRS-INSTANCE
32 CONSTANT _DRS-ACTIVATION
40 CONSTANT _DRS-STORE
48 CONSTANT _DRS-SIZE

: _DESK-RESIDENT  ( index -- row ) _DESK-RESIDENTS _DRS-SIZE RTAB-NTH ;
: _DESK-RESIDENT-COUNT  ( -- n ) _DESK-RESIDENTS RTAB-COUNT@ ;

\ The notice role's word: a toast of the resident's text, which stays put
\ until the next one, and the applets repaint, so an open lens shows what
\ the notice is about.
: _DESK-RESIDENT-NOTICE  ( a u ms severity activation -- )
    DROP ASHELL-NOTICE _DESK-MARK-ALL-CHILDREN ASHELL-DIRTY! ;

VARIABLE _DRF-DESC

\ The focus role's word: focuses the lens of the resident's component,
\ the slot whose component descriptor is the trusted one Desk opened the
\ resident from, when one is open.  Desk checks the role itself too.
: _DESK-RESIDENT-FOCUS  ( activation -- )
    RES-ROLE-FOCUS OVER RES-ROLE? 0= IF DROP EXIT THEN
    RACT.INSTANCE @ CINST-DESC _DRF-DESC !
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-DESC @ APP.COMP-DESC @ _DRF-DESC @ = IF
            _SL-ID @ DESK-FOCUS-ID EXIT
        THEN
        _SL-NEXT @
    REPEAT ;

VARIABLE _DPH-ACTION  VARIABLE _DPH-A  VARIABLE _DPH-U

\ Whether the Practice's policy names the component COMPONENT names as
\ the one whose handler runs scheduled ACTION (PPOL-HANDLERS).
: _DESK-POLICY-HANDLER?  ( action component-a component-u -- flag )
    _DPH-U ! _DPH-A ! _DPH-ACTION !
    DESK-PRACTICE-POLICY ?DUP 0= IF 0 EXIT THEN
    PPOL-HANDLERS OVER PPOL-COUNT 0 ?DO
        I PPOL-HANDLERS 2 PICK PPOL-ENTRY
        DUP PPOL-HANDLER.ACTION @ _DPH-ACTION @ = IF
            PPOL-HANDLER.COMPONENT OVER PPOL-STR _DPH-A @ _DPH-U @ STR-STR= IF
                DROP -1 UNLOOP EXIT
            THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP 0 ;

\ The word through which a resident registers its component's handler of
\ a scheduled action with Desk's broker, or withdraws it for a HANDLER of
\ 0: Desk registers it, under the component's trusted descriptor, only
\ when the Practice's policy names that component for the action, and
\ refuses it otherwise.  An SDSP-S- status.
: _DESK-RESIDENT-HANDLER  ( action handler activation -- status )
    DESK-RECOVERY? _DESK-BROKER SBRK-VALID? 0= OR IF
        DROP 2DROP SDSP-S-UNAVAILABLE EXIT
    THEN
    RACT.INSTANCE @ CINST-DESC                      ( action handler desc )
    OVER 0= IF NIP _DESK-BROKER SBRK-HANDLER- SDSP-S-OK EXIT THEN
    2 PICK OVER DUP COMP.ID-A @ SWAP COMP.ID-U @ _DESK-POLICY-HANDLER? 0= IF
        DROP 2DROP SDSP-S-REFUSED EXIT
    THEN
    _DESK-BROKER SBRK-HANDLER+ ;

VARIABLE _DRO-ROW
VARIABLE _DRO-ROLES

\ Frees what row _DRO-ROW holds, its state wiped.
: _DESK-RESIDENT-FREE  ( -- )
    _DRO-ROW @ _DRS-INSTANCE + @ ?DUP IF
        DUP _DESK-PRACTICE-ACTIVATION PACT-PLACES-RELEASE CINST-FREE-OVER
    THEN
    _DRO-ROW @ _DRS-STORE + @ ?DUP IF PLSET-FREE THEN
    _DRO-ROW @ _DRS-ACTIVATION + @ ?DUP IF
        DUP RACT-SIZE 0 FILL FREE
    THEN
    _DRO-ROW @ _DRS-STATE + @ ?DUP IF
        DUP _DRO-ROW @ _DRS-RECORD + @ RES.STATE-SIZE @ 0 FILL FREE
    THEN
    _DRO-ROW @ _DRS-SIZE 0 FILL ;

\ Removes the first N exports of the resident in row _DRO-ROW from the
\ registry.
: _DESK-RESIDENT-UNEXPORT  ( n -- )
    0 ?DO
        I _DRO-ROW @ _DRS-RECORD + @ RES-EXPORT
        DUP RESX.ID-A @ SWAP RESX.ID-U @ _DESK-SERVICE-
    LOOP ;

\ Removes every export of the resident in row _DRO-ROW.
: _DESK-RESIDENT-EXPORTS-  ( -- )
    _DRO-ROW @ _DRS-RECORD + @ RES.EXPORTS-N @ _DESK-RESIDENT-UNEXPORT ;

\ Enters the exports of the resident in row _DRO-ROW in the registry,
\ each belonging to its component, with its state as the getter's
\ context; on a refusal, none of them.
: _DESK-RESIDENT-EXPORTS+  ( -- status )
    _DRO-ROW @ _DRS-RECORD + @ RES.EXPORTS-N @ 0 ?DO
        I _DRO-ROW @ _DRS-RECORD + @ RES-EXPORT >R
        R@ RESX.ID-A @ R@ RESX.ID-U @
        _DRO-ROW @ _DRS-DESC + @ DUP COMP.ID-A @ SWAP COMP.ID-U @
        R@ RESX.FLAGS @ RES-X-F-SHARED AND IF _DSS-F-SHARED ELSE 0 THEN
        R> RESX.GET-XT @ _DRO-ROW @ _DRS-STATE + @ _DESK-SERVICE-PUT
        ?DUP IF I _DESK-RESIDENT-UNEXPORT UNLOOP EXIT THEN
    LOOP
    _DSS-S-OK ;

\ Registers the instance of the resident in row _DRO-ROW, when it answers
\ its component's operations, so requests route to it: 0, or the
\ registry's refusal.
: _DESK-RESIDENT-ANSWER+  ( -- ior )
    _DRO-ROW @ _DRS-RECORD + @ RES-ANSWERS? 0= IF 0 EXIT THEN
    _DRO-ROW @ _DRS-INSTANCE + @ _DESK-REGISTRY @ CREG-INST+ ;

\ Takes the instance of the resident in row _DRO-ROW out of the registry
\ again, before it closes.
: _DESK-RESIDENT-ANSWER-  ( -- )
    _DRO-ROW @ _DRS-RECORD + @ RES-ANSWERS? 0= IF EXIT THEN
    _DRO-ROW @ _DRS-INSTANCE + @ _DESK-REGISTRY @ CREG-INST- DROP ;

\ Makes what the resident in row _DRO-ROW opens with: its state, its
\ instance, the place set of its stores and its activation record.
\ 0 when memory or the activation refuses one.
: _DESK-RESIDENT-MAKE  ( -- ok? )
    _DRO-ROW @ _DRS-RECORD + @ RES.STATE-SIZE @ 1 MAX ALLOCATE IF
        DROP 0 EXIT
    THEN
    DUP _DRO-ROW @ _DRS-RECORD + @ RES.STATE-SIZE @ 1 MAX 0 FILL
    _DRO-ROW @ _DRS-STATE + !
    _DRO-ROW @ _DRS-DESC + @ _DRO-ROW @ _DRS-STATE + @ CINST-NEW-OVER
        IF DROP 0 EXIT THEN
    _DESK-ENDPOINT OVER CINST.ENDPOINT !
    _DRO-ROW @ _DRS-INSTANCE + !
    _DRO-ROW @ _DRS-DESC + @ DUP COMP.ID-A @ SWAP COMP.ID-U @
        _DESK-PRACTICE-ACTIVATION PACT-STORE-PLACES _DRO-ROW @ _DRS-STORE + !
    RACT-SIZE ALLOCATE IF DROP 0 EXIT THEN
    DUP RACT-SIZE 0 FILL
    _DRO-ROW @ _DRS-ACTIVATION + !
    _DRO-ROW @ _DRS-ACTIVATION + @ >R
    DESK-PRACTICE R@ RACT.HEAD !
    DESK-CONTEXT R@ RACT.CONTEXT !
    _DRO-ROW @ _DRS-INSTANCE + @ _DESK-PRACTICE-ACTIVATION PACT-PLACES
        R@ RACT.PLACES !
    _DRO-ROW @ _DRS-STORE + @ R@ RACT.STORE !
    _DRO-ROW @ _DRS-INSTANCE + @ R@ RACT.INSTANCE !
    _DRO-ROLES @ R@ RACT.ROLES !
    _DESK-CURRENT-STATE @ R@ RACT.HOST !
    ['] _DESK-RESIDENT-NOTICE R@ RACT.NOTICE-XT !
    ['] _DESK-RESIDENT-FOCUS R@ RACT.FOCUS-XT !
    ['] _DESK-RESIDENT-HANDLER R> RACT.HANDLER-XT !
    -1 ;

\ Opens the resident of the component COMPONENT names, with ROLES.
: _DESK-RESIDENT-OPEN  ( component-a component-u roles -- )
    _DRO-ROLES !
    _DESK-TRUSTED-COMP ?DUP 0= IF EXIT THEN
    DUP COMP.RESIDENT @ DUP RES-VALID? 0= IF 2DROP EXIT THEN
    DUP RES-PRACTICE? DESK-RECOVERY? AND IF 2DROP EXIT THEN
    _DESK-RESIDENTS _DRS-SIZE RTAB-RESERVE IF
        2DROP 1 _DESK-RESIDENTS-SHORT +! EXIT
    THEN
    _DESK-RESIDENT-COUNT _DESK-RESIDENTS _DRS-SIZE RTAB-INSERT _DRO-ROW !
    _DRO-ROW @ _DRS-SIZE 0 FILL
    _DRO-ROW @ _DRS-RECORD + ! _DRO-ROW @ _DRS-DESC + !
    _DESK-RESIDENT-MAKE IF
        _DRO-ROW @ _DRS-ACTIVATION + @ _DRO-ROW @ _DRS-STATE + @
        _DRO-ROW @ _DRS-RECORD + @ RES-OPEN
        0= IF
            _DESK-RESIDENT-EXPORTS+ 0= IF
                _DESK-RESIDENT-ANSWER+ 0= IF EXIT THEN
                _DESK-RESIDENT-EXPORTS-
            THEN
            _DRO-ROW @ _DRS-STATE + @ _DRO-ROW @ _DRS-RECORD + @ RES-CLOSE
        THEN
    THEN
    1 _DESK-RESIDENTS-SHORT +!
    _DESK-RESIDENT-FREE
    _DESK-RESIDENT-COUNT 1- _DESK-RESIDENTS _DRS-SIZE RTAB-DELETE ;

\ Opens the residents the Practice's manifest names, in its order.
: _DESK-RESIDENTS-OPEN  ( -- )
    DESK-PRACTICE-MANIFEST ?DUP 0= IF EXIT THEN
    PMAN-RESIDENTS OVER PMAN-COUNT 0 ?DO
        I PMAN-RESIDENTS 2 PICK PMAN-COMPONENT$
        I PMAN-RESIDENTS 4 PICK PMAN-ENTRY PMAN-E.ROLES @
        _DESK-RESIDENT-OPEN
    LOOP
    DROP
    _DESK-SCRIPTS-FIND _DESK-SCRIPTS ! ;

\ The instance of the open resident of the component DESC that answers
\ the component's operations, which the component registry holds, or 0.
:NONAME  ( desc -- instance | 0 )
    _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT DUP _DRS-DESC + @ 2 PICK = IF
            DUP _DRS-RECORD + @ RES-ANSWERS? IF
                _DRS-INSTANCE + @ NIP UNLOOP EXIT
            THEN
        THEN
        DROP
    LOOP
    DROP 0 ;
IS _DESK-ANSWERING-RESIDENT

\ Ticks each open resident, in the manifest's order; true when one says
\ what Desk shows may have changed.
: _DESK-RESIDENTS-TICK  ( -- changed? )
    0 _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT DUP _DRS-STATE + @ SWAP _DRS-RECORD + @ RES-TICK OR
    LOOP ;

\ The first open resident the manifest gives ROLE, or 0.  The manifest
\ lets at most one take the prompt.
: _DESK-ROLE-RESIDENT  ( role -- row | 0 )
    _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT DUP _DRS-ACTIVATION + @ 2 PICK SWAP RES-ROLE? IF
            NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 0 ;

\ The owner directory's holder: whether the instance of ID and
\ GENERATION is the one an open resident runs with.  A resident that
\ holds an owner's store publishes the owner from that instance, which
\ the component registry holds only for a resident that answers its
\ component's operations.
: _DESK-RESIDENT-HELD?  ( id generation desk-instance -- flag )
    _DESK-USE-STATE
    _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT _DRS-INSTANCE + @ ?DUP IF
            DUP CINST.ID @ 3 PICK = SWAP CINST.GENERATION @ 2 PICK = AND IF
                2DROP -1 UNLOOP EXIT
            THEN
        THEN
    LOOP
    2DROP 0 ;

\ Closes the residents in reverse order: each one's instance and exports
\ leave the registries before it closes, and what Desk made for it goes
\ after.
: _DESK-RESIDENTS-CLOSE  ( -- )
    0 _DESK-SCRIPTS !
    BEGIN _DESK-RESIDENT-COUNT WHILE
        _DESK-RESIDENT-COUNT 1- _DESK-RESIDENT _DRO-ROW !
        _DESK-RESIDENT-ANSWER-
        _DESK-RESIDENT-EXPORTS-
        _DRO-ROW @ _DRS-STATE + @ _DRO-ROW @ _DRS-RECORD + @ RES-CLOSE
        _DESK-RESIDENT-FREE
        _DESK-RESIDENT-COUNT 1- _DESK-RESIDENTS _DRS-SIZE RTAB-DELETE
    REPEAT
    _DESK-RESIDENTS _DRS-SIZE RTAB-FREE ;

\ --- The quick prompt ---
\
\  Desk's prompt on the taskbar row (Ctrl+Space, Alt+A) asks for text for
\  the resident the Practice gives the prompt role; it also asks for the
\  keyring's passphrase and the account's handle.  The resident copies
\  what it keeps, so the prompt is wiped once the resident has the text,
\  and a closed prompt holds no memory.

: _DESK-PROMPT-SUBMIT  ( prompt -- )
    _DESK-ACCOUNT-PROMPT? IF DACP-SUBMIT _DESK-ACCOUNT-CALL EXIT THEN
    _DESK-KEYRING-PROMPT? IF _DESK-KEYRING-PROMPT-SUBMIT EXIT THEN
    RES-ROLE-PROMPT _DESK-ROLE-RESIDENT ?DUP IF
        >R DUP PRM-GET-TEXT R@ _DRS-STATE + @ R> _DRS-RECORD + @ RES-PROMPT
    THEN
    PRM-WIPE ASHELL-DIRTY! ;

: _DESK-PROMPT-CANCEL  ( prompt -- )
    _DESK-ACCOUNT-PROMPT? IF DACP-CANCEL _DESK-ACCOUNT-CALL EXIT THEN
    _DESK-KEYRING-PROMPT? IF _DESK-KEYRING-PROMPT-CANCEL EXIT THEN
    PRM-WIPE ASHELL-DIRTY! ;

\ Opens the quick prompt for the resident with the prompt role once it
\ says the prompt may ask; one that says no tells the person why itself.
: _DESK-SHOW-PROMPT  ( -- )
    _DESK-ACCOUNT-PROMPT? IF
        _DESK-PROMPT @ ?DUP IF DACP-CANCEL _DESK-ACCOUNT-CALL THEN
    THEN
    _DESK-KEYRING-PROMPT? IF
        _DESK-PROMPT @ ?DUP IF _DESK-KEYRING-PROMPT-END THEN
    THEN
    _DESK-PROMPT @ 0= IF EXIT THEN
    RES-ROLE-PROMPT _DESK-ROLE-RESIDENT ?DUP 0= IF
        DESK-RECOVERY? IF
            S" Practice recovery: the prompt is off"
        ELSE
            S" Nothing in this Practice takes the prompt"
        THEN 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _DRS-STATE + @ SWAP _DRS-RECORD + @ RES-READY 0= IF EXIT THEN
    S" Ask:" 0 0 _DESK-PROMPT @ PRM-SHOW
    ASHELL-DIRTY! ;

\ =====================================================================
\  The authority service
\ =====================================================================
\  Desk compiles an agent's run authority from the Practice's policy: a
\  facet of the operations the run's preset reaches, each bound to the
\  live instance of the trusted built-in it names, and a Mandate of the
\  preset's budgets.  The policy alone holds the rules; Desk keeps the
\  inputs only it knows: the trusted built-in descriptors, the live
\  instances, the focused slot and the activation's Context.  Without a
\  policy there is no preset, so nothing compiles.  The same compile
\  makes a Practice script's authority from the rows the script holds,
\  for the broker (see "A script's authority" below).

VARIABLE _DMA-A
VARIABLE _DMA-U
VARIABLE _DMA-EXPECTED
VARIABLE _DMA-FLAGS
VARIABLE _DMA-MAX-RESULT
VARIABLE _DMA-EFFECTS
VARIABLE _DMA-INST
VARIABLE _DMA-DESC
VARIABLE _DMA-CAP
VARIABLE _DAC-RECORD          \ the policy a run is compiled from
VARIABLE _DAC-FACET           \ the facet being filled, allocated for the run
VARIABLE _DAC-REACH           \ how many operations the run's facet takes

\ Add the focused live implementation, or otherwise the first live
\ implementation, of one explicitly named built-in operation, its result
\ bounded by its owner's figure as the row narrows it.  The first
\ is a resident that answers its component's operations, which Desk
\ registers before any lens opens, so the run reaches it whether or not
\ the lens is open, and closing the lens leaves the run's operations
\ standing; otherwise the first open lens.  A script runs for no one's
\ focus, so its authority takes the first.  Missing applets are not an
\ error; they simply do not appear in this run's frozen facet.  No
\ descriptor enumeration can expand the list.
: _DESK-MANDATE-CAP+
  ( expected-desc id-a id-u effects facet-flags max-result -- status )
    _DMA-MAX-RESULT ! _DMA-FLAGS ! _DMA-EFFECTS !
    _DMA-U ! _DMA-A ! _DMA-EXPECTED !
    _DMA-EFFECTS @ _DMF-ALLOWED @ AND
        _DMA-EFFECTS @ <> IF CFACET-S-INVALID EXIT THEN
    0 _DMA-INST !
    _DMF-SCRIPT @ 0< IF _DESK-FOCUS-SA @ ELSE 0 THEN ?DUP IF
        _SL-INST @ DUP CINST-DESC _DMA-EXPECTED @ = IF
            _DMA-INST !
        ELSE
            DROP
        THEN
    THEN
    _DMA-INST @ 0= IF
        _DMA-EXPECTED @ _DESK-REGISTRY @ CREG-INST-BY-DESC _DMA-INST !
    THEN
    _DMA-INST @ 0= IF CFACET-S-OK EXIT THEN
    _DMA-INST @ CINST-DESC _DMA-DESC !
    _DMA-A @ _DMA-U @ _DMA-DESC @ COMP-CAP-FIND DUP 0= IF
        DROP CFACET-S-OK EXIT
    THEN
    _DMA-CAP !
    _DMA-CAP @ CAP.EFFECTS @ _DMA-EFFECTS @ <> IF
        CFACET-S-INVALID EXIT
    THEN
    \ The result bound is the owner's, narrowed by the row's; an owner
    \ that states none, or a row that states more, cannot compile.
    _DMA-MAX-RESULT @ _DMA-CAP @ CAP.MAX-RESULT @ PPOL-RESULT-BOUND
    DUP 0= IF DROP CFACET-S-INVALID EXIT THEN _DMA-MAX-RESULT !
    _DMA-INST @ CINST.ID @ _DMA-INST @ CINST.GENERATION @
    _DMA-EFFECTS @ _DMA-FLAGS @ _DMA-MAX-RESULT @
    _DMA-A @ _DMA-U @ _DAC-FACET @ CFACET-ADD
    DUP IF EXIT THEN DROP
    _DMA-EFFECTS @ _DMF-EFFECTS @ OR _DMF-EFFECTS !
    CFACET-S-OK ;

\ Scopes.  A row narrowed by scope compiles only through its bindings:
\ each term's bindings resolve from the binding record, a place to its
\ name while the activation holds it usable, a resource to the locator
\ its owner realized, in its current exact state from the owner's
\ describe word (the owner directory) when the term carries that state.
\ A term none of whose bindings resolves leaves its row out of the run's
\ facet, and Desk names the binding in a notice; a scoped row never
\ compiles as an unscoped one.  The spans are written first, so the
\ facet is made with room for exactly the rows it takes and their
\ scopes.

CREATE _DAC-WRITER-RAW CFSW-SIZE 7 + ALLOT
: _DAC-WRITER  ( -- writer ) _DAC-WRITER-RAW 7 + -8 AND ;
CREATE _DAC-LOC-RAW QLOC-SIZE 7 + ALLOT
: _DAC-LOC  ( -- locator ) _DAC-LOC-RAW 7 + -8 AND ;
CREATE _DAC-EXACT-RAW QLOC-SIZE 7 + ALLOT
: _DAC-EXACT  ( -- locator ) _DAC-EXACT-RAW 7 + -8 AND ;
VARIABLE _DAC-SPANS           \ each operation's span, offset and length
VARIABLE _DAC-OP              \ the operation being compiled
VARIABLE _DAC-ROW             \ the scope row being resolved
VARIABLE _DAC-FIRST           \ the first row of the term being written
VARIABLE _DAC-STATE?          \ whether that term carries exact state
VARIABLE _DAC-NA              \ the binding being resolved
VARIABLE _DAC-NU
VARIABLE _DAC-SHORT-A         \ the first binding that left a row out
VARIABLE _DAC-SHORT-U
VARIABLE _DAC-SHORT-OP        \ and the row it left out
VARIABLE _DAC-MISS-A          \ the term's first binding that could not be used
VARIABLE _DAC-MISS-U

: _DAC-SCOPE@  ( row -- scope ) PPOL-SCOPES _DAC-RECORD @ PPOL-ENTRY ;
: _DAC-STR  ( field -- a u ) _DAC-RECORD @ PPOL-STR ;
: _DAC-TRIGGER@  ( -- trigger ) _DMF-TRIGGER @ PPOL-TRIGGERS _DAC-RECORD @ PPOL-ENTRY ;

\ Whether the holder compiled for holds operation INDEX: the run's
\ preset includes it, its script holds it, or it is the feed of the
\ trigger a watch is compiled for.
: _DAC-HELD?  ( index -- flag )
    _DMF-TRIGGER @ 0< 0= IF _DAC-TRIGGER@ PPOL-TRIGGER.OPERATION @ = EXIT THEN
    _DMF-SCRIPT @ 0< IF _DMF-PROFILE @ AAP.PRESET @ SWAP _DAC-RECORD @ PPOL-INCLUDES? EXIT THEN
    _DMF-SCRIPT @ SWAP _DAC-RECORD @ PPOL-HOLDS? ;

\ Whether scope row ROW counts toward the authority compiled: every row,
\ but for a watch only a row over the binding its trigger follows.
: _DAC-WATCHED?  ( row -- flag )
    _DMF-TRIGGER @ 0< IF DROP -1 EXIT THEN
    _DAC-SCOPE@ PPOL-SCOPE.BINDING _DAC-STR _DAC-TRIGGER@ PPOL-TRIGGER.BINDING _DAC-STR
    STR-STR= ;

\ The flags operation row FLAGS gives the entry compiled.  A script
\ run's change commits within the permission its person approved, so
\ its entry is marked so: this compile alone sets that mark.
: _DAC-FLAGS  ( flags -- flags' )
    _DMF-SCRIPT @ 0< _DMF-TRIGGER @ 0< 0= OR IF EXIT THEN
    DUP CFENTRY-F-REVIEW-COMMIT AND IF CFENTRY-F-APPROVED OR THEN ;

\ Notes the binding being resolved as one that could not be used, when it
\ is the first of the term being written.
: _DAC-UNUSABLE  ( -- )
    _DAC-MISS-U @ IF EXIT THEN
    _DAC-NA @ _DAC-MISS-A ! _DAC-NU @ _DAC-MISS-U ! ;

\ The term being written has no binding that can be used, so it leaves
\ its row out: Desk names the term's first binding, when no row was left
\ out before.  A term that keeps one of its bindings leaves out nothing.
: _DAC-SHORT!  ( -- )
    _DAC-SHORT-U @ _DAC-MISS-U @ 0= OR IF EXIT THEN
    _DAC-MISS-A @ _DAC-SHORT-A ! _DAC-MISS-U @ _DAC-SHORT-U ! _DAC-OP @ _DAC-SHORT-OP ! ;

\ The current exact state of the bound resource at _DAC-LOC, from its
\ owner's describe word, at _DAC-EXACT: an exact locator of the same
\ owner and resource, or false.
: _DAC-DESCRIBE  ( -- ok? )
    _DAC-EXACT QLOC-INIT
    _DAC-LOC _DAC-EXACT _DESK-OWNERS ROWN-DESCRIBE IF 0 EXIT THEN
    _DAC-EXACT QLOC-VALID? 0= IF 0 EXIT THEN
    _DAC-EXACT QLOC.MODE @ QLOC-M-EXACT-DOMAIN <> IF 0 EXIT THEN
    _DAC-EXACT QLOC-OWNER$ _DAC-LOC QLOC-OWNER$ STR-STR= 0= IF 0 EXIT THEN
    _DAC-EXACT QLOC.REF RREF.ID _DAC-LOC QLOC.REF RREF.ID RID= ;

\ Adds the binding scope row _DAC-ROW names to the term being written,
\ or notes that it could not be used.
: _DAC-VALUE+  ( -- )
    _DAC-ROW @ _DAC-SCOPE@ PPOL-SCOPE.BINDING _DAC-STR _DAC-NU ! _DAC-NA !
    DESK-PRACTICE-BINDINGS 0= IF _DAC-UNUSABLE EXIT THEN
    _DAC-NA @ _DAC-NU @ DESK-PRACTICE-BINDINGS PBND-FIND          ( table index )
    DUP 0< IF 2DROP _DAC-UNUSABLE EXIT THEN
    SWAP PBND-PLACES = IF
        DUP _DESK-PRACTICE-ACTIVATION PACT-BOUND DROP              ( index place status )
        SWAP 0= OR IF DROP _DAC-UNUSABLE EXIT THEN
        _DAC-NA @ _DAC-NU @ ROT PBND-PLACES DESK-PRACTICE-BINDINGS PBND-LABEL$
        _DAC-WRITER CFSW-PLACE+ EXIT
    THEN
    DUP DESK-PRACTICE-BINDINGS _DAC-LOC PBND-QLOC! IF DROP _DAC-UNUSABLE EXIT THEN
    _DAC-LOC
    _DAC-STATE? @ IF _DAC-LOC QLOC.MODE @ QLOC-M-IDENTITY = IF
        DROP _DAC-DESCRIBE 0= IF DROP _DAC-UNUSABLE EXIT THEN _DAC-EXACT
    THEN THEN                                                     ( index locator )
    SWAP PBND-RESOURCES DESK-PRACTICE-BINDINGS PBND-LABEL$ _DAC-WRITER CFSW-RESOURCE+ ;

\ Whether scope row ROW is operation _DAC-OP's with the key of row
\ _DAC-FIRST.
: _DAC-SAME-KEY?  ( row -- flag )
    _DAC-SCOPE@ DUP PPOL-SCOPE.OPERATION @ _DAC-OP @ <> IF DROP 0 EXIT THEN
    PPOL-SCOPE.KEY _DAC-STR _DAC-FIRST @ _DAC-SCOPE@ PPOL-SCOPE.KEY _DAC-STR STR-STR= ;

\ Whether scope row ROW is operation _DAC-OP's first row with its key.
: _DAC-FIRST-ROW?  ( row -- flag )
    DUP _DAC-SCOPE@ PPOL-SCOPE.OPERATION @ _DAC-OP @ <> IF DROP 0 EXIT THEN
    DUP _DAC-FIRST !
    DUP 0 ?DO I _DAC-SAME-KEY? IF DROP 0 UNLOOP EXIT THEN LOOP
    DROP -1 ;

\ Writes the term whose key scope row FIRST names, with every binding
\ the operation's rows of that key name: false, the term dropped, when
\ none of them can be used.
: _DAC-TERM  ( first -- ok? )
    0 _DAC-MISS-U !
    DUP _DAC-FIRST ! _DAC-SCOPE@ >R
    R@ PPOL-SCOPE.REVISION _DAC-STR NIP R@ PPOL-SCOPE.DIGEST _DAC-STR NIP OR 0<>
    _DAC-STATE? !
    R@ PPOL-SCOPE.KEY _DAC-STR R@ PPOL-SCOPE.REVISION _DAC-STR
    R> PPOL-SCOPE.DIGEST _DAC-STR _DAC-WRITER CFSW-TERM-BEGIN
    PPOL-SCOPES _DAC-RECORD @ PPOL-COUNT _DAC-FIRST @ ?DO
        I _DAC-SAME-KEY? I _DAC-WATCHED? AND IF I _DAC-ROW ! _DAC-VALUE+ THEN
    LOOP
    _DAC-WRITER CFSW-TERM-N IF -1 EXIT THEN
    _DAC-SHORT! _DAC-WRITER CFSW-TERM-DROP 0 ;

\ Writes operation _DAC-OP's span, a term for each key its rows name:
\ false, the span dropped, when a term has no binding that can be used.
: _DAC-SPAN  ( -- ok? )
    _DAC-WRITER CFSW-SPAN-BEGIN
    PPOL-SCOPES _DAC-RECORD @ PPOL-COUNT 0 ?DO
        I _DAC-FIRST-ROW? IF
            I _DAC-TERM 0= IF _DAC-WRITER CFSW-SPAN-DROP 0 UNLOOP EXIT THEN
        THEN
    LOOP
    -1 ;

: _DAC-SPAN@  ( index -- a ) 16 * _DAC-SPANS @ + ;

\ Resolves the scope of every operation the run's holder holds: each
\ one's span, 0 0 for one that reaches whatever its owner allows, or -1
\ for one left out or not held; how many the facet takes, in
\ _DAC-REACH.
: _DAC-SCOPES  ( -- status )
    0 _DAC-SHORT-U ! 0 _DAC-REACH !
    PPOL-OPERATIONS _DAC-RECORD @ PPOL-COUNT DUP 16 * 1 MAX ALLOCATE IF
        2DROP AUTHSVC-S-NOMEM EXIT
    THEN
    _DAC-SPANS !
    0 ?DO
        I _DAC-OP !
        -1 0 I _DAC-SPAN@ 2!
        I _DAC-HELD? IF
            I PPOL-OPERATIONS _DAC-RECORD @ PPOL-ENTRY PPOL-OP.REACH @
            PPOL-REACH-ANY = IF
                0 0 I _DAC-SPAN@ 2! 1 _DAC-REACH +!
            ELSE
                _DAC-SPAN IF
                    _DAC-WRITER CFSW-SPAN-END I _DAC-SPAN@ 2! 1 _DAC-REACH +!
                THEN
            THEN
        THEN
    LOOP
    _DAC-WRITER CFSW-STATUS IF AUTHSVC-S-NOMEM ELSE AUTHSVC-S-OK THEN ;

\ Says the first binding that left a row out, and the operation its run
\ compiles without, in a warning notice: "a run compiles without OP", or
\ "script LABEL runs without OP"; a fixed one when memory cannot hold the
\ parts.  A watch says nothing here: the runner names the watch
\ it could not send.
: _DAC-SAY-SHORT  ( -- )
    _DAC-SHORT-U @ 0= _DMF-TRIGGER @ 0< 0= OR IF EXIT THEN
    _DAC-SHORT-OP @ PPOL-OPERATIONS _DAC-RECORD @ PPOL-ENTRY PPOL-OP.ID _DAC-STR
        _DBN-WU ! _DBN-WA !
    _DMF-SCRIPT @ 0< IF 0 0 ELSE
        _DMF-SCRIPT @ PPOL-SCRIPTS _DAC-RECORD @ PPOL-ENTRY PPOL-SCRIPT.LABEL _DAC-STR
    THEN _DBN-LU ! _DBN-LA !
    _DAC-SHORT-U @ _DBN-WU @ + _DBN-LU @ + 64 + DUP ALLOCATE IF
        2DROP S" A binding cannot be used, so a run compiles without an operation."
        _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING EXIT
    THEN
    _DBN-A ! DROP 0 _DBN-U !
    S" Binding " _DBN+ _DAC-SHORT-A @ _DAC-SHORT-U @ _DBN+
    _DMF-SCRIPT @ 0< IF
        S"  cannot be used, so a run compiles without " _DBN+
    ELSE
        S"  cannot be used, so script " _DBN+ _DBN-LA @ _DBN-LU @ _DBN+
        S"  runs without " _DBN+
    THEN
    _DBN-WA @ _DBN-WU @ _DBN+ S" ." _DBN+
    _DBN-A @ _DBN-U @ _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING
    _DBN-A @ FREE ;

\ Adds the policy's operation INDEX when the run's holder holds it.
: _DESK-AUTH-OPERATION+  ( index -- status )
    DUP _DAC-HELD? 0= IF DROP CFACET-S-OK EXIT THEN
    PPOL-OPERATIONS _DAC-RECORD @ PPOL-ENTRY >R
    R@ PPOL-OP.COMPONENT _DAC-RECORD @ PPOL-STR _DESK-TRUSTED-COMP
    R@ PPOL-OP.ID _DAC-RECORD @ PPOL-STR
    R@ PPOL-OP.EFFECTS @ R@ PPOL-OP.FLAGS @ _DAC-FLAGS R> PPOL-OP.MAX-RESULT @
    _DESK-MANDATE-CAP+ ;

\ Adds operation INDEX with its span, unless it was left out or the run's
\ holder does not hold it.
: _DAC-ADD  ( index -- status )
    DUP _DAC-SPAN@ 2@ OVER 0< IF 2DROP DROP CFACET-S-OK EXIT THEN   ( index at u )
    _DAC-FACET @ CFACET.COUNT @ >R
    ROT _DESK-AUTH-OPERATION+ ?DUP IF NIP NIP R> DROP EXIT THEN
    _DAC-FACET @ CFACET.COUNT @ R> = IF 2DROP CFACET-S-OK EXIT THEN
    _DAC-FACET @ CFACET.COUNT @ 1- _DAC-FACET @ CFACET-NTH
    TUCK CFENTRY.SCOPE-U ! CFENTRY.SCOPE-AT ! CFACET-S-OK ;

: _DESK-AUTH-COMPILE-ACCESS  ( -- status )
    PPOL-OPERATIONS _DAC-RECORD @ PPOL-COUNT 0 ?DO
        I _DAC-ADD ?DUP IF UNLOOP EXIT THEN
    LOOP
    CFACET-S-OK ;

\ The id TAG names in the authority compiled, at DESTINATION: SHA3-256 of
\ the Practice, the activation's epoch, what the authority is for (the
\ run id cell of an agent's run, or a script's RID with its run's
\ dispatch key or its watch's trigger), its child Context's identity,
\ and the tag.
: _DESK-MANDATE-ID!  ( tag-a tag-u destination -- )
    _DMF-DEST ! _DMF-TAG-U ! _DMF-TAG-A !
    SHA3-256-BEGIN
    DESK-PRACTICE PHEAD.ID RID-SIZE SHA3-256-ADD
    _DESK-PRACTICE-ACTIVATION PACT.EPOCH 8 SHA3-256-ADD
    _DMF-ID-A @ _DMF-ID-U @ SHA3-256-ADD
    _DMF-CHILD @ CTX.ID 16 SHA3-256-ADD
    _DMF-TAG-A @ _DMF-TAG-U @ SHA3-256-ADD
    _DMF-DEST @ SHA3-256-END ;

\ Fills PROFILE with the policy's preset SELECTOR names; the profile
\ borrows its id and label from the policy, which lasts the activation.
: _DESK-AUTH-PRESET  ( selector profile desk-instance -- status )
    _DESK-USE-STATE
    DESK-PRACTICE-POLICY ?DUP 0= IF 2DROP AAP-S-UNAVAILABLE EXIT THEN
    PPOL-PROFILE! ;

\ Whether PROFILE is the policy's preset under its selector, unchanged.
: _DESK-AUTH-PROFILE?  ( profile desk-instance -- flag )
    _DESK-USE-STATE
    DESK-PRACTICE-POLICY ?DUP 0= IF DROP 0 EXIT THEN
    PPOL-PROFILE? ;

\ Frees what a compile holds of its own: the scope writer and the spans.
: _DAC-DONE  ( -- )
    _DAC-WRITER CFSW-FREE _DAC-SPANS @ ?DUP IF FREE THEN 0 _DAC-SPANS ! ;

: _DESK-AUTH-FAIL  ( status -- child mandate facet status )
    _DAC-DONE
    _DAC-FACET @ ?DUP IF FREE THEN 0 _DAC-FACET !
    _DMF-CHILD @ ?DUP IF CTX-FREE THEN 0 _DMF-CHILD !
    >R 0 0 0 R> ;

\ Builds the facet of the authority compiled, sized to the operations its
\ holder holds and their scopes, a row whose scope cannot resolve left
\ out and named in a notice, with its id under TAG; and its child of the
\ Practice's root Context: _DAC-FACET and _DMF-CHILD.  An AUTHSVC-
\ status; on a failure the caller frees what it made (_DESK-AUTH-FAIL).
: _DAC-BUILD  ( tag-a tag-u -- status )
    _DAC-WRITER CFSW-INIT 0 _DAC-SPANS !
    _DAC-SCOPES ?DUP IF NIP NIP EXIT THEN
    _DAC-REACH @ _DAC-WRITER CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE IF
        DROP 2DROP AUTHSVC-S-NOMEM EXIT
    THEN
    _DAC-FACET !
    DESK-CONTEXT CTX-CHILD-NEW ?DUP IF
        NIP NIP NIP CTX-E-NOMEM = IF AUTHSVC-S-NOMEM ELSE AUTHSVC-S-INVALID THEN EXIT
    THEN
    DUP _DMF-CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    _DAC-REACH @ _DAC-WRITER CFSW-BYTES NIP _DAC-FACET @ CFACET-SCOPED-INIT
    _DAC-WRITER CFSW-BYTES _DAC-FACET @ CFACET-SCOPE SWAP MOVE
    _DAC-FACET @ CFACET.ID _DESK-MANDATE-ID!
    DESK-PRACTICE PHEAD.ID _DAC-FACET @ CFACET.PRACTICE-ID RID-COPY
    DESK-CONTEXT CTX.EPOCH @ _DAC-FACET @ CFACET.EPOCH !
    _DMF-CHILD @ CTX.ID @ _DAC-FACET @ CFACET.CONTEXT-ID !
    _DMF-CHILD @ CTX.GENERATION @ _DAC-FACET @ CFACET.CONTEXT-GEN !
    1 _DAC-FACET @ CFACET.REVISION !
    0 _DMF-EFFECTS !
    _DESK-AUTH-COMPILE-ACCESS IF AUTHSVC-S-INVALID EXIT THEN
    _DAC-SAY-SHORT _DAC-DONE AUTHSVC-S-OK ;

\ Compiles one run's frozen authority under PROFILE: a child of the
\ Practice's root Context, which the run owns; a facet sized to the
\ operations the preset reaches and their scopes, a row whose scope
\ cannot resolve left out; and a read-only Mandate unless the
\ facet holds a change, with the preset's budgets.  The caller frees the
\ facet once it has copied it; the Mandate is Desk's until the next run.
: _DESK-AUTH-COMPILE  ( run-id profile desk-instance -- child mandate facet status )
    _DMF-DESK ! _DMF-PROFILE ! _DMF-RUN-ID !
    _DMF-DESK @ _DESK-USE-STATE
    0 _DAC-FACET ! 0 _DMF-CHILD ! -1 _DMF-SCRIPT ! -1 _DMF-TRIGGER !
    DESK-RECOVERY? DESK-PRACTICE 0= OR IF
        AUTHSVC-S-DENIED _DESK-AUTH-FAIL EXIT
    THEN
    _DMF-PROFILE @ 0= IF AUTHSVC-S-DENIED _DESK-AUTH-FAIL EXIT THEN
    _DMF-PROFILE @ _DMF-DESK @ _DESK-AUTH-PROFILE? 0= IF
        AUTHSVC-S-DENIED _DESK-AUTH-FAIL EXIT
    THEN
    DESK-PRACTICE-POLICY _DAC-RECORD !
    _DMF-PROFILE @ AAP.EFFECTS @ _DMF-ALLOWED !
    _DMF-RUN-ID _DMF-ID-A ! 8 _DMF-ID-U !
    \ An empty exact facet is a legitimate chat-only run and never expands
    \ into the gateway's ambient catalog.
    S" desk.agent.facet" _DAC-BUILD ?DUP IF _DESK-AUTH-FAIL EXIT THEN
    _DESK-AUTH-MANDATE MAND-INIT
    S" desk.agent.mandate" _DESK-AUTH-MANDATE MAND.ID _DESK-MANDATE-ID!
    DESK-PRACTICE PHEAD.ID
        _DESK-AUTH-MANDATE MAND.PRACTICE-ID RID-COPY
    _DAC-FACET @ CFACET.ID
        _DESK-AUTH-MANDATE MAND.INPUT-FACET-ID RID-COPY
    _DAC-FACET @ CFACET.ID
        _DESK-AUTH-MANDATE MAND.DISCLOSURE-FACET-ID RID-COPY
    DESK-CONTEXT CTX.EPOCH @
        _DESK-AUTH-MANDATE MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT _DESK-AUTH-MANDATE MAND.PRINCIPAL !
    _DMF-CHILD @ CTX.ID @ _DESK-AUTH-MANDATE MAND.CONTEXT-ID !
    _DMF-CHILD @ CTX.GENERATION @
        _DESK-AUTH-MANDATE MAND.CONTEXT-GENERATION !
    _DMF-EFFECTS @ _DESK-AUTH-MANDATE MAND.EFFECTS !
    _DMF-EFFECTS @ CAP-E-NAVIGATE CAP-E-MUTATE OR CAP-E-PERSIST OR AND IF
        _DMF-PROFILE @ AAP.DISPOSITION @
    ELSE
        MAND-D-READ-ONLY
    THEN _DESK-AUTH-MANDATE MAND.DISPOSITION !
    _DMF-PROFILE @ AAP.TIME-BUDGET-MS @
        _DESK-AUTH-MANDATE MAND.TIME-BUDGET-MS !
    _DMF-PROFILE @ AAP.MEMORY-BUDGET @
        _DESK-AUTH-MANDATE MAND.MEMORY-BUDGET !
    _DMF-PROFILE @ AAP.TOKEN-BUDGET @
        _DESK-AUTH-MANDATE MAND.TOKEN-BUDGET !
    _DAC-FACET @ CFACET.COUNT @ IF
        _DMF-PROFILE @ AAP.TOOL-BUDGET @
    ELSE
        0
    THEN _DESK-AUTH-MANDATE MAND.TOOL-BUDGET !
    _DMF-PROFILE @ AAP.DISCLOSURE-BUDGET @
        _DESK-AUTH-MANDATE MAND.DISCLOSURE-BUDGET !
    _DMF-CHILD @ _DESK-AUTH-MANDATE _DAC-FACET @ AUTHSVC-S-OK
    0 _DAC-FACET ! 0 _DMF-CHILD ! ;

\ =====================================================================
\  A script's authority
\ =====================================================================
\  Desk compiles a Practice script's authority for its broker
\  (SBRK-SCRIPTS!) with the compile above, from the rows the script holds
\  alone: no preset, no focus.  A run's facet takes every operation the
\  script holds, a scoped row only through its bindings, its changes
\  marked as committing within the approved permission; its Mandate
\  takes the script's budgets: its time, a tool budget of its calls, its
\  disclosure, the effects its rows compiled with, and the commit
\  disposition when it holds a change.  A watch's facet takes the feed
\  its trigger follows alone, observe only and narrowed to the binding
\  the trigger names, under a read-only Mandate that lasts the
\  activation.  Either compiles only while the policy holds the script
\  exactly as the request names it, which is what the person approved:
\  a policy that changed refuses it until the person approves again.

\ A watch's tool and disclosure budgets: it lasts the activation, and
\ what it observes goes to the runner, never to the script.
0x7FFFFFFFFFFFFFFF CONSTANT _DESK-UNMETERED

CREATE _DSC-IDB RID-SIZE 2* ALLOT   \ a script's RID, then a key or trigger
CREATE _DSC-RID RID-SIZE ALLOT
VARIABLE _DSC-REQUEST
VARIABLE _DSC-AUTH
VARIABLE _DSC-WHY             \ why the script does not stand
VARIABLE _DSC-OPS             \ the operands the policy gives now
VARIABLE _DSC-OPS-U

: _DSC-NAME$  ( -- a u ) _DSC-REQUEST @ SDSP-OPERANDS$ DROP SACT-SCRIPT-NAME$ ;

\ Whether the operands the policy gives script INDEX now are the
\ request's, byte for byte; _DSC-WHY says what stopped the check.
: _DSC-SAME?  ( index -- flag )
    DUP _DAC-RECORD @ 0 0 PPOL-SCRIPT-OPERANDS DROP          ( index bytes )
    DUP _DSC-REQUEST @ SDSP-OPERANDS$ NIP <> IF 2DROP 0 EXIT THEN
    DUP ALLOCATE IF 2DROP DROP SACT-R-CAPACITY _DSC-WHY ! 0 EXIT THEN
    _DSC-OPS ! _DSC-OPS-U !
    _DAC-RECORD @ _DSC-OPS @ _DSC-OPS-U @ PPOL-SCRIPT-OPERANDS NIP
    _DSC-OPS @ _DSC-OPS-U @ _DSC-REQUEST @ SDSP-OPERANDS$ COMPARE OR
    _DSC-OPS @ FREE 0= ;

\ The index of the script _DSC-REQUEST names, when the policy holds it
\ exactly as the request names it, or -1 with _DSC-WHY saying why not:
\ a script the policy no longer holds as it was approved has changed,
\ and a request whose subject is not that script's RID is invalid.
: _DSC-SCRIPT  ( -- index | -1 )
    SACT-R-CHANGED _DSC-WHY !
    _DAC-RECORD @ 0= IF -1 EXIT THEN
    _DSC-NAME$ _DAC-RECORD @ PPOL-SCRIPT-FIND DUP 0< IF EXIT THEN
    DUP _DSC-SAME? 0= IF DROP -1 EXIT THEN
    DESK-PRACTICE PHEAD.ID _DSC-NAME$ _DSC-RID PSCRIPT-RID
    _DSC-RID _DSC-REQUEST @ SDSP-R.SCHEDULE RID= 0= IF
        DROP SACT-R-INVALID _DSC-WHY ! -1
    THEN ;

\ Whether TRIGGER is -1, for a run, or one of script INDEX's triggers.
: _DSC-TRIGGER?  ( index trigger -- flag )
    DUP 0< IF 2DROP -1 EXIT THEN
    DUP PPOL-TRIGGERS _DAC-RECORD @ PPOL-COUNT < 0= IF 2DROP 0 EXIT THEN
    PPOL-TRIGGERS _DAC-RECORD @ PPOL-ENTRY PPOL-TRIGGER.SCRIPT @ = ;

\ How an authority that could not be compiled ends, for an AUTHSVC-
\ STATUS, once what the compile made is freed.
: _DSC-FAIL  ( status -- outcome reason )
    _DESK-AUTH-FAIL NIP NIP NIP
    AUTHSVC-S-NOMEM = IF SACT-O-BLOCKED SACT-R-CAPACITY ELSE SACT-O-FAILED SACT-R-INTERNAL THEN ;

\ The Mandate of the authority compiled, at MANDATE.
: _DSC-MANDATE!  ( mandate -- )
    >R R@ MAND-INIT
    _DMF-TRIGGER @ 0< IF S" desk.script.mandate" ELSE S" desk.watch.mandate" THEN
        R@ MAND.ID _DESK-MANDATE-ID!
    DESK-PRACTICE PHEAD.ID R@ MAND.PRACTICE-ID RID-COPY
    _DAC-FACET @ CFACET.ID R@ MAND.INPUT-FACET-ID RID-COPY
    _DAC-FACET @ CFACET.ID R@ MAND.DISCLOSURE-FACET-ID RID-COPY
    DESK-CONTEXT CTX.EPOCH @ R@ MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT R@ MAND.PRINCIPAL !
    _DMF-CHILD @ CTX.ID @ R@ MAND.CONTEXT-ID !
    _DMF-CHILD @ CTX.GENERATION @ R@ MAND.CONTEXT-GENERATION !
    _DMF-EFFECTS @ R@ MAND.EFFECTS !
    _DMF-EFFECTS @ PPOL-EFFECTS-CHANGE AND IF MAND-D-COMMIT ELSE MAND-D-READ-ONLY THEN
        R@ MAND.DISPOSITION !
    _DMF-TRIGGER @ 0< IF
        _DSC-REQUEST @ SDSP-OPERANDS$ DROP
        DUP SACT-SR.TIME @ R@ MAND.TIME-BUDGET-MS !
        DUP SACT-SR.CALLS @ R@ MAND.TOOL-BUDGET !
        SACT-SR.DISCLOSURE @ R@ MAND.DISCLOSURE-BUDGET !
    ELSE
        _DESK-UNMETERED R@ MAND.TOOL-BUDGET !
        _DESK-UNMETERED R@ MAND.DISCLOSURE-BUDGET !
    THEN
    R> DROP ;

\ Compiles the authority of trigger TRIGGER's watch, or of a run for
\ TRIGGER -1, of the script REQUEST names, into AUTHORITY: its child
\ Context, its facet, Desk's instance as its caller, and the Mandate at
\ AUTHORITY's MANDATE.  With AUTHORITY 0 it only checks that the script
\ stands as the request names it, and that TRIGGER is one of its own.
\ How the run or the watch ends when it cannot be compiled, or 0 0; on a
\ failure it has freed what it made.  A watch whose binding cannot be
\ used, or whose feed's owner is not running, has nothing to watch.
: _DESK-SCRIPT-COMPILE  ( request trigger authority desk-instance -- outcome reason )
    _DMF-DESK ! _DSC-AUTH ! _DMF-TRIGGER ! _DSC-REQUEST !
    _DMF-DESK @ _DESK-USE-STATE
    0 _DAC-FACET ! 0 _DMF-CHILD ! 0 _DMF-PROFILE ! -1 _DMF-SCRIPT !
    DESK-RECOVERY? DESK-PRACTICE 0= OR IF SACT-O-BLOCKED SACT-R-PRACTICE EXIT THEN
    DESK-PRACTICE-POLICY _DAC-RECORD !
    _DSC-SCRIPT DUP 0< IF DROP SACT-O-BLOCKED _DSC-WHY @ EXIT THEN
    DUP _DMF-TRIGGER @ _DSC-TRIGGER? 0= IF DROP SACT-O-BLOCKED SACT-R-INVALID EXIT THEN
    _DSC-AUTH @ 0= IF DROP 0 0 EXIT THEN
    _DMF-SCRIPT !
    \ The ids name the script, and its run's dispatch key or the trigger.
    _DSC-REQUEST @ SDSP-R.SCHEDULE _DSC-IDB RID-COPY _DSC-IDB _DMF-ID-A !
    _DMF-TRIGGER @ 0< IF
        _DSC-REQUEST @ SDSP-R.KEY _DSC-IDB RID-SIZE + RID-COPY
        RID-SIZE 2* _DMF-ID-U !
        _DSC-REQUEST @ SDSP-OPERANDS$ DROP SACT-SR.EFFECTS @ _DMF-ALLOWED !
        S" desk.script.facet"
    ELSE
        _DMF-TRIGGER @ _DSC-IDB RID-SIZE + ! RID-SIZE 8 + _DMF-ID-U !
        CAP-E-OBSERVE _DMF-ALLOWED !
        S" desk.watch.facet"
    THEN
    _DAC-BUILD ?DUP IF _DSC-FAIL EXIT THEN
    _DMF-TRIGGER @ 0< 0= _DAC-FACET @ CFACET.COUNT @ 0= AND IF
        AUTHSVC-S-OK _DESK-AUTH-FAIL 2DROP 2DROP SACT-O-BLOCKED SACT-R-BINDING EXIT
    THEN
    _DSC-AUTH @ SDSP-AUTH.MANDATE @ _DSC-MANDATE!
    _DMF-CHILD @ _DSC-AUTH @ SDSP-AUTH.CHILD !
    _DAC-FACET @ _DSC-AUTH @ SDSP-AUTH.FACET !
    _DMF-DESK @ _DSC-AUTH @ SDSP-AUTH.CALLER !
    0 _DAC-FACET ! 0 _DMF-CHILD !
    0 0 ;

\ What a script holds, in words, for the broker's approval.
VARIABLE _DSS-XT  ( holds: xt( a u context -- ) )
VARIABLE _DSS-CX
VARIABLE _DSS-N
VARIABLE _DSS-OP
VARIABLE _DSS-FIRST

: _DSS+  ( a u -- ) _DSS-CX @ _DSS-XT @ EXECUTE ;

\ The label the Practice's bindings give the binding NAME names, or NAME
\ when they bind nothing of that name.
: _DSS-LABEL$  ( name-a name-u -- a u )
    DESK-PRACTICE-BINDINGS ?DUP 0= IF EXIT THEN
    >R 2DUP R@ PBND-FIND DUP 0< IF 2DROP R> DROP EXIT THEN
    2SWAP 2DROP SWAP R> PBND-LABEL$ ;

\ Whether scope row ROW names a binding that no earlier row of operation
\ _DSS-OP names.
: _DSS-NEW-BINDING?  ( row -- flag )
    DUP _DAC-SCOPE@ PPOL-SCOPE.BINDING _DAC-STR ROT 0 ?DO          ( a u )
        I _DAC-SCOPE@ DUP PPOL-SCOPE.OPERATION @ _DSS-OP @ = IF
            PPOL-SCOPE.BINDING _DAC-STR 2OVER STR-STR= IF 2DROP 0 UNLOOP EXIT THEN
        ELSE
            DROP
        THEN
    LOOP
    2DROP -1 ;

\ Says operation _DSS-OP: its capability's own words, or its id when no
\ trusted built-in describes it, and for a scoped row the labels of the
\ bindings it lies within.  Its kind: 1 for an observation, 2 for a
\ change.
: _DSS-OP+  ( -- kind )
    _DSS-OP @ PPOL-OPERATIONS _DAC-RECORD @ PPOL-ENTRY >R
    R@ PPOL-OP.ID _DAC-STR
    R@ PPOL-OP.COMPONENT _DAC-STR _DESK-TRUSTED-COMP ?DUP IF
        >R 2DUP R> COMP-CAP-FIND ?DUP IF
            NIP NIP DUP CAP.DESC-U @ IF DUP CAP.DESC-A @ SWAP CAP.DESC-U @
            ELSE DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ THEN
        THEN
    THEN
    _DSS+
    R@ PPOL-OP.REACH @ PPOL-REACH-SCOPED = IF
        CFENTRY-WITHIN$ _DSS+ -1 _DSS-FIRST !
        PPOL-SCOPES _DAC-RECORD @ PPOL-COUNT 0 ?DO
            I _DAC-SCOPE@ PPOL-SCOPE.OPERATION @ _DSS-OP @ = IF
                I _DSS-NEW-BINDING? IF
                    _DSS-FIRST @ 0= IF S" , " _DSS+ THEN 0 _DSS-FIRST !
                    I _DAC-SCOPE@ PPOL-SCOPE.BINDING _DAC-STR _DSS-LABEL$ _DSS+
                THEN
            THEN
        LOOP
        S" ." _DSS+
    THEN
    R> PPOL-OP.FLAGS @ CFENTRY-F-REVIEW-COMMIT AND IF 2 ELSE 1 THEN ;

\ Says operation INDEX of those the script REQUEST names holds, in the
\ policy's order, through APPEND ( a u context -- ), as the Agent's
\ reduced tools say theirs.  Its kind: 1 for an observation, 2 for a
\ change, or 0 when the script holds no operation INDEX or the policy
\ holds no such script.
: _DESK-SCRIPT-SAY  ( request index append context desk-instance -- kind )
    _DESK-USE-STATE _DSS-CX ! _DSS-XT ! _DSS-N ! _DSC-REQUEST !
    DESK-RECOVERY? IF 0 EXIT THEN
    DESK-PRACTICE-POLICY DUP _DAC-RECORD ! 0= IF 0 EXIT THEN
    _DSC-NAME$ _DAC-RECORD @ PPOL-SCRIPT-FIND DUP 0< IF DROP 0 EXIT THEN
    _DMF-SCRIPT ! -1 _DMF-TRIGGER !
    PPOL-OPERATIONS _DAC-RECORD @ PPOL-COUNT 0 ?DO
        I _DAC-HELD? IF
            _DSS-N @ 0= IF I _DSS-OP ! _DSS-OP+ UNLOOP EXIT THEN
            -1 _DSS-N +!
        THEN
    LOOP
    0 ;

\ Makes the set for the stores that keep the records of the component
\ with id ID, or 0 when the activation cannot give one.
: _DESK-STORE-PLACES!  ( id-a id-u set-variable -- )
    >R _DESK-PRACTICE-ACTIVATION PACT-STORE-PLACES R> ! ;

: _DESK-STORE-PLACES-INIT  ( -- )
    DESK-COMP-DESC DUP COMP.ID-A @ SWAP COMP.ID-U @
        _DESK-OWN-PLACES _DESK-STORE-PLACES!
    SBOX-CAPABILITY-COMPONENT DUP COMP.ID-A @ SWAP COMP.ID-U @
        _DESK-SBOX-PLACES _DESK-STORE-PLACES! ;

: _DESK-STORE-PLACES-FREE1  ( set-variable -- )
    DUP @ ?DUP IF PLSET-FREE THEN 0 SWAP ! ;

\ Frees the stores' sets once every store in them is closed.
: _DESK-STORE-PLACES-FREE  ( -- )
    _DESK-OWN-PLACES _DESK-STORE-PLACES-FREE1
    _DESK-SBOX-PLACES _DESK-STORE-PLACES-FREE1 ;

\ The instance focus is on, which the authority service hands its agent
\ principal: an operation binds the focused live instance first.
: _DESK-AUTH-FOCUSED  ( desk-instance -- instance | 0 )
    _DESK-USE-STATE _DESK-HOST AHOST-FOCUSED-INSTANCE ;

: _DESK-INTEROP-INIT  ( desk-instance -- )
    DUP _DINI-INST ! _DESK-USE-STATE
    DESK-CONTEXT DUP 0= ABORT" desk: no active Practice Context"
    _DINI-CONTEXT !
    \ The global root set ships with the image's files; Desk adds it to
    \ the machine's trust as it composes it.  Without an origin there are
    \ no shipped files, and so no global anchors.
    MTRUST-STATE@ MTRUST-STATE-OPEN = IF
        _DINI-INST @ CINST-ORIGIN ?DUP IF
            WEB-ROOTS-REGISTER MTRUST-S-OK <>
            ABORT" desk: web root registration failed"
        THEN
    THEN
    MTRUST-FREEZE MTRUST-S-OK <>
    ABORT" desk: machine TLS trust unavailable"
    _DESK-XIO-INIT XIO-S-OK <>
    ABORT" desk: external I/O service unavailable"
    \ The machine's web listener, when the system settings name a port; one
    \ that cannot open leaves Desk running without it, and says so.
    _DESK-WEB DWEB-INIT
    DESK-WEB-SETTINGS _DESK-WEB DWEB-OPEN
    DUP DWEB-S-OK = OVER DWEB-S-OFF = OR IF
        DROP
    ELSE
        DWEB-WARNING _DESK-BINDING-NOTICE-MS ASHELL-TOAST-WARNING
    THEN
    \ The installed apps' first room is taken here, as Desk's other tables
    \ are, so an install while the room lasts takes no memory.
    _DESK-INSTALLED RTAB-SIZE 0 FILL
    _DESK-INSTALLED 8 RTAB-RESERVE
    ABORT" desk: installed-app table allocation failed"
    CREG-NEW 0<> ABORT" desk: registry allocation failed" _DESK-REGISTRY !
    ['] _DESK-AUTH-PRESET ['] _DESK-AUTH-PROFILE? ['] _DESK-AUTH-COMPILE
        _DINI-INST @ _DESK-AUTH-SVC AUTHSVC-INIT
    \ The agent's tool requests go out as Desk's own instance, which Desk
    \ registers, so a capability that looks its caller up finds it.
    _DINI-INST @ ['] _DESK-AUTH-FOCUSED _DESK-AUTH-SVC AUTHSVC-HOST!
    CPOLICY-SIZE ALLOCATE
    0<> ABORT" desk: policy allocation failed"
    DUP _DESK-POLICY ! CPOLICY-INIT
    CINT-NEW 0<> ABORT" desk: intent router allocation failed" _DESK-INTENTS !
    CJOB-TABLE-NEW 0<> ABORT" desk: job table allocation failed" _DESK-JOBS !
    _DESK-REGISTRY @ _DESK-POLICY @ CBUS-NEW
    0<> ABORT" desk: request bus allocation failed" _DESK-BUS !
    _DINI-CONTEXT @ CTX.EPOCH @ RANDOM AHT-NEW
    0<> ABORT" desk: authority table allocation failed" _DESK-AUTHORITY !
    _DESK-AUTHORITY @ _DESK-BUS @ CBUS-AUTHORITY!
    \ Capability handlers run from the request pump, under whichever
    \ child's UIDL context is live; each runs in its own child's instead.
    ['] AHOST-CALL-SCOPED _DESK-HOST _DESK-BUS @ CBUS-SCOPE!
    _DESK-AUTHORITY @ _DINI-CONTEXT @ CTX.AUTHORITY !
    _DESK-BUS @ _DINI-CONTEXT @ CTX.QUEUE !
    _DESK-POLICY @ _DINI-CONTEXT @ CTX.POLICY !
    _DESK-STORE-PLACES-INIT
    _DESK-KEYRING-INIT
    _DESK-RREG-INIT
    \ In recovery there is no Practice: the broker refuses to open, and
    \ scheduled runs are unavailable.  A script's authority comes from
    \ Desk's compile.
    _DESK-SCHEDULES-INIT
    ['] _DESK-SCRIPT-COMPILE ['] _DESK-SCRIPT-SAY _DINI-INST @ _DESK-BROKER SBRK-SCRIPTS!
    _DESK-REGISTRY @ _DESK-OWNERS ROWN-INIT
    _DESK-REVIEWS RTAB-SIZE 0 FILL
    ['] _DESK-OWNER-ALLOWED? _DINI-INST @ _DESK-OWNERS ROWN-POLICY!
    ['] _DESK-RESIDENT-HELD? _DINI-INST @ _DESK-OWNERS ROWN-HOLDER!
    \ A scheduled run's document is attached through its owner.
    ['] _DESK-OWNER-ATTACH _DINI-INST @ _DESK-BROKER SBRK-OWNERS!

    ['] _DESK-ACCOUNT-REQUEST _DINI-INST @ _DESK-ACCOUNT-SERVICE ATAS-INIT
    ['] _DESK-ACCOUNT-LEND ['] _DESK-ACCOUNT-RETURN ['] _DESK-ACCOUNT-HANDLE
        ['] _DESK-ACCOUNT-DID _DESK-ACCOUNT-SERVICE ATAS-LENDER!
    _DESK-SERVICE-TABLE-SETUP _DSS-S-OK <>
    ABORT" desk: service table setup failed"
    _DESK-ENDPOINT IENDPOINT-INIT
    _DINI-INST @ _DESK-ENDPOINT IEND.CONTEXT !
    ['] _DESK-ENDPOINT-POST _DESK-ENDPOINT IEND.POST-XT !
    ['] _DESK-ENDPOINT-INTENT _DESK-ENDPOINT IEND.INTENT-XT !
    ['] _DESK-ENDPOINT-SERVICE _DESK-ENDPOINT IEND.SERVICE-XT !
    _DESK-ENDPOINT _DINI-INST @ CINST.ENDPOINT !

    _DESK-CATALOG-INIT

    DESK-COMP-DESC _DESK-REGISTRY @ CREG-TYPE-ENSURE
    ABORT" desk: could not register Desk type"
    _DINI-INST @ _DESK-REGISTRY @ CREG-INST+
    ABORT" desk: could not register Desk instance"
    \ The sandbox stays off in recovery; its constructor inputs go as its
    \ initialization would take them.
    DESK-RECOVERY? IF
        _DESK-SBOX-STAGING-CLEAR
    ELSE
        _DESK-SBOX-INIT SBOX-CAPABILITY-S-OK <>
        ABORT" desk: sandbox capability initialization failed"
    THEN

    _DESK-TB-ROW 0 _DESK-TB-H SCR-W RGN-NEW DUP _DESK-PROMPT-RGN !
    \ Its text grows to what is typed or pasted into it.
    0 0 PRM-NEW DUP _DESK-PROMPT ! DUP PRM-GROWS!
    ['] _DESK-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
    ['] _DESK-PROMPT-CANCEL OVER PRM-ON-CANCEL
    _DTH-TBAR-FG @ _DTH-TBAR-BG @ ROT PRM-COLORS! ;

VARIABLE _DIFI-XIO-STATUS

: _DESK-INTEROP-FINI-QUIESCED  ( -- )
    _DESK-SBOX-FINI SBOX-CAPABILITY-S-OK <>
    ABORT" desk: sandbox capability teardown failed"
    XIO-S-OK _DIFI-XIO-STATUS !
    _DESK-XIO-DRAIN ?DUP IF _DIFI-XIO-STATUS ! THEN
    \ The account part gives its owner up once nothing is in flight, and
    \ before the service and the keyring it borrows go.
    _DESK-ACCOUNT-PART @ IF DACP-FINI _DESK-ACCOUNT-CALL THEN
    _DESK-XIO-FINI ?DUP IF
        _DIFI-XIO-STATUS @ XIO-S-OK = IF
            _DIFI-XIO-STATUS !
        ELSE
            DROP
        THEN
    THEN
    _DESK-KEYRING-FINI
    _DESK-PROMPT @ ?DUP IF PRM-FREE THEN
    _DESK-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _DESK-REVIEWS-FINI
    _DESK-BUS @ ?DUP IF
        CBUS-CANCEL-ALL DROP
    THEN
    _DESK-SERVICE-TABLE-FINI
    \ The broker cancels the runs in flight before any resident closes,
    \ while the residents whose handlers run them are still open.
    _DESK-SCHEDULES-FINI
    _DESK-RESIDENTS-CLOSE
    \ Every applet and resident has let its routes go; the listener ends its
    \ connections and stops listening.
    _DESK-WEB DWEB-CLOSE
    _DESK-OWNERS ROWN-FREE
    _DESK-RREG @ ?DUP IF RREG-FREE THEN
    _DESK-BUS @ ?DUP IF CBUS-FREE THEN
    _DESK-AUTHORITY @ ?DUP IF AHT-FREE THEN
    _DESK-JOBS @ ?DUP IF CJOB-TABLE-FREE THEN
    _DESK-INTENTS @ ?DUP IF CINT-FREE THEN
    _DESK-INSTALLED 8 RTAB-FREE
    _DESK-POLICY @ ?DUP IF FREE THEN
    _DESK-REGISTRY @ ?DUP IF CREG-FREE THEN
    0 ABUILD-CATALOG!
    _DESK-CATALOG @ ?DUP IF ACAT-FREE THEN
    _DESK-STORE-PLACES-FREE
    DESK-CONTEXT ?DUP IF
        0 OVER CTX.AUTHORITY !
        0 OVER CTX.QUEUE !
        0 SWAP CTX.POLICY !
    THEN
    0 _DESK-BUS ! 0 _DESK-AUTHORITY ! 0 _DESK-JOBS ! 0 _DESK-INTENTS !
    0 _DESK-POLICY ! 0 _DESK-REGISTRY ! 0 _DESK-RREG !
    0 _DESK-CATALOG !
    0 _DESK-SBOX-POLICY !
    0 _DESK-PROMPT ! 0 _DESK-PROMPT-RGN !
    _DESK-ENDPOINT IENDPOINT-SIZE 0 FILL
    _DIFI-XIO-STATUS @ ?DUP IF THROW THEN ;

: _DESK-INTEROP-FINI  ( -- )
    \ Children are already closed.  Keep cancellation, owner unpublication,
    \ registry teardown, and bus free inside one dispatch-quiesced boundary so
    \ no stale endpoint can begin work between those dependent lifetime steps.
    ['] _DESK-INTEROP-FINI-QUIESCED CBUS-WITH-DISPATCH-QUIESCED ;

\ =====================================================================
\  §9 — Taskbar Painter
\ =====================================================================

\ The label being built lies on the heap, in a block that grows to fit.
\ Desk's start gives the block its first room, enough for a label of
\ plain letters, and its shutdown gives the block back.
VARIABLE _DESK-TB-A    0 _DESK-TB-A !
VARIABLE _DESK-TB-CAP  0 _DESK-TB-CAP !
VARIABLE _DESK-TB-POS
64 CONSTANT _DESK-TB-FIRST

\ Room for U more bytes of label: twice the room, or the need when that
\ is more.  False, with the label as it was, when memory cannot give it.
: _DTB-FIT  ( u -- ok? )
    _DESK-TB-POS @ + DUP _DESK-TB-CAP @ > 0= IF DROP -1 EXIT THEN
    _DESK-TB-CAP @ 2* MAX
    DUP ALLOCATE IF 2DROP 0 EXIT THEN
    _DESK-TB-A @ ?DUP IF
        OVER _DESK-TB-POS @ MOVE  _DESK-TB-A @ FREE
    THEN
    _DESK-TB-A ! _DESK-TB-CAP ! -1 ;

: _DTB-FREE  ( -- )
    _DESK-TB-A @ ?DUP IF FREE THEN
    0 _DESK-TB-A !  0 _DESK-TB-CAP !  0 _DESK-TB-POS ! ;

: _DTB-CH  ( ch -- )
    _DESK-TB-A @ _DESK-TB-POS @ + C!
    1 _DESK-TB-POS +! ;

: _DTB-STR  ( addr u -- )
    0 ?DO DUP I + C@ _DTB-CH LOOP DROP ;

: _DTB-DIGIT  ( n -- )
    DUP 10 >= IF DUP 10 / RECURSE THEN
    10 MOD 48 + _DTB-CH ;

\ A slot's title, or "App" when it has none.
: _DTB-TITLE$  ( slot -- a u )
    _SL-DESC @ ?DUP 0= IF S" App" EXIT THEN
    DUP APP.TITLE-A @ ?DUP 0= IF DROP S" App" EXIT THEN
    SWAP APP.TITLE-U @ ;

\ Build the exact live-slot label used by both painting and pointer
\ hit-testing: "[", the slot's id, ":", the title within its share, "*"
\ when it has focus or "~" when minimized, and "]".  The separator cell
\ is deliberately not part of the label.  0 0 when memory cannot hold it.
: _DESK-TASKBAR-LABEL  ( slot title-cells -- addr len | 0 0 )
    0 _DESK-TB-POS !
    >R DUP _DTB-TITLE$ 2DUP DUP R> SHM-TEXT-PREFIX DROP NIP
    DUP 32 + _DTB-FIT 0= IF 2DROP DROP 0 0 EXIT THEN
    91 _DTB-CH
    2 PICK _SL-ID @ _DTB-DIGIT
    58 _DTB-CH
    _DTB-STR
    DUP _SL-STATE @ _ST-FOCUSED = IF 42 _DTB-CH THEN
    _SL-STATE @ _ST-MINIMIZED = IF 126 _DTB-CH THEN
    93 _DTB-CH
    _DESK-TB-A @ _DESK-TB-POS @ ;

VARIABLE _DTB-COL
VARIABLE _DTB-ROW

\ Desk's status field, as a status field shows it: what it is about, its
\ value, its severity and whether it asks for attention, and where it
\ lies.  Desk's own warnings about the Practice come first; otherwise it
\ is the field the resident the Practice gives the status role
\ publishes, if that resident shows one.  CELL paints it as
\ [label: value] one cell before the taskbar row's right end, and the
\ taskbar's entries keep clear of it.
VARIABLE _DSF-LA VARIABLE _DSF-LU VARIABLE _DSF-VA VARIABLE _DSF-VU
VARIABLE _DSF-SEVERITY VARIABLE _DSF-FLAGS
VARIABLE _DSF-LABEL-W VARIABLE _DSF-W VARIABLE _DSF-COL

\ A warning about the Practice: "[Practice: value]".
: _DSF-PRACTICE! ( value-a value-u -- )
    _DSF-VU ! _DSF-VA ! S" Practice" _DSF-LU ! _DSF-LA !
    ASHELL-SEVERITY-WARNING _DSF-SEVERITY ! USF-F-VISIBLE _DSF-FLAGS ! ;

: _DESK-STATUS-VALUE ( -- )
    DESK-RECOVERY? IF S" recovery" _DSF-PRACTICE! EXIT THEN
    _DESK-PRACTICE-ACTIVATION PACT-FALLBACK? IF S" fallback" _DSF-PRACTICE! EXIT THEN
    _DESK-POLICY-STATUS @ PRECVFS-S-OK <> IF S" policy" _DSF-PRACTICE! EXIT THEN
    _DESK-MANIFEST-STATUS @ PRECVFS-S-OK <> IF S" manifest" _DSF-PRACTICE! EXIT THEN
    _DESK-BINDINGS-LOST? IF S" binding" _DSF-PRACTICE! EXIT THEN
    _DESK-RESIDENTS-SHORT @ IF S" resident" _DSF-PRACTICE! EXIT THEN
    _DESK-LENSES-SHORT @ IF S" lens" _DSF-PRACTICE! EXIT THEN
    _DESK-SCRIPTS-VIEW ?DUP IF
        PSCV-ATTENTION? IF S" script" _DSF-PRACTICE! EXIT THEN
    THEN
    RES-ROLE-STATUS _DESK-ROLE-RESIDENT ?DUP IF
        DUP _DRS-STATE + @ SWAP _DRS-RECORD + @ RES-STATUS
        _DSF-FLAGS ! _DSF-SEVERITY ! _DSF-VU ! _DSF-VA ! _DSF-LU ! _DSF-LA !
        EXIT
    THEN
    0 _DSF-LA ! 0 _DSF-LU ! 0 _DSF-VA ! 0 _DSF-VU !
    ASHELL-SEVERITY-NEUTRAL _DSF-SEVERITY ! 0 _DSF-FLAGS ! ;

\ Whether Desk shows a status field.
: _DSF-VISIBLE?  ( -- flag ) _DSF-FLAGS @ USF-F-VISIBLE AND 0<> ;

: _DESK-STATUS-FIELD ( -- )
    _DESK-STATUS-VALUE
    _DSF-LA @ _DSF-LU @ GR-SWIDTH 3 + _DSF-LABEL-W !
    _DSF-VA @ _DSF-VU @ GR-SWIDTH 1+ _DSF-LABEL-W @ + _DSF-W !
    SCR-W _DSF-W @ - 1- 0 MAX _DSF-COL ! ;

: _DESK-PAINT-STATUS  ( -- )
    _DSF-VISIBLE? 0= IF EXIT THEN
    _DSF-COL @ _DTB-COL @ <= IF EXIT THEN
    _DSF-FLAGS @ USF-F-EMPHASIZED AND IF
        0 220 1 DRW-STYLE!
    ELSE
        _DTH-CLOCK-FG @ _DTH-CLOCK-BG @ 0 DRW-STYLE!
    THEN
    \ "[label: value]", drawn a piece at a time.
    S" [" _DTB-ROW @ _DSF-COL @ DRW-TEXT
    _DSF-LA @ _DSF-LU @ _DTB-ROW @ _DSF-COL @ 1+ DRW-TEXT
    S" : " _DTB-ROW @ _DSF-COL @ _DSF-LABEL-W @ + 2 - DRW-TEXT
    _DSF-VA @ _DSF-VU @ _DTB-ROW @ _DSF-COL @ _DSF-LABEL-W @ + DRW-TEXT
    S" ]" _DTB-ROW @ _DSF-COL @ _DSF-W @ + 1- DRW-TEXT ;

\ =====================================================================
\ Ordinary immutable shell projection
\ =====================================================================
VARIABLE _DSM-OK
VARIABLE _DSM-M
VARIABLE _DSM-E
VARIABLE _DSM-SA
VARIABLE _DSM-SAVED-U
VARIABLE _DSM-A
VARIABLE _DSM-U
VARIABLE _DSM-COL
VARIABLE _DSM-PIN-INDEX
VARIABLE _DSM-ENTRY
VARIABLE _DSM-FLAGS
VARIABLE _DSM-ROW
VARIABLE _DSM-WIDTH
\ The column the taskbar's entries end before: the status field's room is
\ kept first, so a full row still shows it.
VARIABLE _DSM-LIMIT

: _DESK-SHELL-MODEL ( -- model|0 ) _DESK-HOST AHOST-SHELL-MODEL@ ;

: _DSM-APPEND ( -- flag )
    _DSM-M @ SHM.USED @ _DSM-SAVED-U !
    _DSM-M @ SHM-APPEND DUP _DSM-E ! 0<>
    DUP 0= IF FALSE _DSM-OK ! THEN ;
: _DSM-CANCEL ( -- )
    FALSE _DSM-OK !
    _DSM-SAVED-U @ _DSM-M @ SHM-UNAPPEND ;
: _DSM-LABEL! ( a u -- ok? )
    DUP _DSM-E @ SHME.LABEL-U !
    _DSM-M @ SHM-COPY$ SWAP _DSM-E @ SHME.LABEL-OFF ! ;
: _DSM-TITLE! ( a u -- ok? )
    DUP _DSM-E @ SHME.TITLE-U !
    _DSM-M @ SHM-COPY$ SWAP _DSM-E @ SHME.TITLE-OFF ! ;
: _DSM-ACTION! ( a u -- ok? )
    DUP _DSM-E @ SHME.ACTION-U !
    _DSM-M @ SHM-COPY$ SWAP _DSM-E @ SHME.ACTION-OFF ! ;
: _DSM-SLOT-TITLE ( -- a u )
    _DSM-SA @ _SL-DESC @ ?DUP IF
        DUP APP.TITLE-A @ SWAP APP.TITLE-U @
    ELSE S" App" THEN ;
: _DSM-SLOT-IDENTITY ( -- )
    _DSM-SA @ _SL-ID @ DUP _DSM-E @ SHME.IDENTITY !
    DUP _DSM-E @ SHME.KEY ! _DSM-E @ SHME.ACTION !
    _DSM-SA @ _SL-INST @ DUP CINST.ID @ _DSM-E @ SHME.OWNER-ID !
    CINST.GENERATION @ _DSM-E @ SHME.OWNER-GEN !
    _DSM-SA @ _SL-STATE @ _ST-FOCUSED = IF SHM-F-SELECTED ELSE 0 THEN
    _DSM-SA @ _SL-STATE @ _ST-MINIMIZED = IF SHM-F-MINIMIZED OR THEN
    _DSM-E @ SHME.FLAGS ! ;

: _DSM-RECT-MATCH?  ( r c h w -- flag )
    _DSM-E @ SHME.CONTENT-W @ = >R
    _DSM-E @ SHME.CONTENT-H @ = >R
    _DSM-E @ SHME.CONTENT-COL @ = >R
    _DSM-E @ SHME.CONTENT-ROW @ =
    R> AND R> AND R> AND ;

: _DSM-PANE-OUTER!  ( r c h w -- )
    _DSM-E @ SHME.WIDTH !  _DSM-E @ SHME.HEIGHT !
    _DSM-E @ SHME.COL !    _DSM-E @ SHME.ROW ! ;

: _DSM-PANE ( slot -- )
    _DSM-SA ! _DSM-APPEND 0= IF EXIT THEN
    SHM-K-PANE _DSM-E @ SHME.KIND !
    _DSM-SLOT-IDENTITY
    _DSM-SA @ AHS-OVERLAY? IF
        SHM-F-OVERLAY _DSM-E @ SHME.FLAGS +!
        _DSM-SA @ _SL-ID @ NEGATE _DSM-E @ SHME.KEY !
    THEN
    _DSM-SA @ _SL-RGN @ DUP RGN-ROW
        DUP _DSM-E @ SHME.ROW ! _DSM-E @ SHME.CONTENT-ROW !
    DUP RGN-COL DUP _DSM-E @ SHME.COL ! _DSM-E @ SHME.CONTENT-COL !
    DUP RGN-H DUP _DSM-E @ SHME.HEIGHT ! _DSM-E @ SHME.CONTENT-H !
    RGN-W DUP _DSM-E @ SHME.WIDTH ! _DSM-E @ SHME.CONTENT-W !
    _DSM-SA @ AHS-OVERLAY? 0= IF
        _DESK-FULLFRAME-ACTIVE? IF
            0 0 _DL-H @ _DL-W @ _DESK-INSET-RECT _DSM-RECT-MATCH? IF
                0 0 _DL-H @ _DL-W @ _DSM-PANE-OUTER!
            THEN
        ELSE
            _DSM-ROW @ _DESK-TILE-RECT
            2OVER 2OVER _DESK-INSET-RECT _DSM-RECT-MATCH? IF
                _DSM-PANE-OUTER!
            ELSE
                2DROP 2DROP
            THEN
            1 _DSM-ROW +!
            SCR-PANE-GAP-COLS 1 =
            _DSM-E @ SHME.COL @ _DSM-E @ SHME.WIDTH @ + SCR-W < AND IF
                1 _DSM-E @ SHME.WIDTH +!
            THEN
            SCR-PANE-GAP-ROWS 1 =
            _DSM-E @ SHME.ROW @ _DSM-E @ SHME.HEIGHT @ + _DESK-TB-ROW < AND IF
                1 _DSM-E @ SHME.HEIGHT +!
            THEN
        THEN
    THEN
    _DSM-SLOT-TITLE _DSM-TITLE! 0= IF _DSM-CANCEL THEN ;

\ Give the names the space left after the status, separators, task
\ numbers and state marks. Use full names whenever the whole row fits.
\ On smaller screens divide the remaining space among the entries.
VARIABLE _DTB-NAMES
VARIABLE _DTB-CELLS
VARIABLE _DTB-ROOM
: _DTB-PIN-TITLE ( entry -- a u )
    DUP ACE-TITLE$ DUP IF ROT DROP ELSE 2DROP ACE-ID$ THEN ;
: _DTB-COUNT-NAME ( a u -- )
    GR-SWIDTH _DTB-CELLS +! 1 _DTB-NAMES +! ;
: _DTB-MEASURE ( available -- )
    _DTB-ROOM ! 0 _DTB-CELLS ! 0 _DTB-NAMES !
    _DESK-HEAD @ BEGIN ?DUP WHILE
        DUP AHS-OVERLAY? 0= OVER AHS-CALLABLE? AND IF
            DUP _DTB-TITLE$ _DTB-COUNT-NAME
            DUP _SL-ID @ NUM>STR NIP 4 +    \ brackets, colon, gap
            OVER _SL-STATE @ DUP _ST-FOCUSED = SWAP _ST-MINIMIZED = OR IF 1+ THEN
            NEGATE _DTB-ROOM +!
        THEN _SL-NEXT @
    REPEAT
    _DESK-HOTBAR-N @ IF
        -2 _DTB-ROOM +!                    \ divider and gap
        _DESK-HOTBAR-N @ 0 ?DO
            I CELLS _DESK-HOTBAR-ROWS + @ _DESK-CATALOG @ ACAT-NTH
            _DTB-PIN-TITLE _DTB-COUNT-NAME -3 _DTB-ROOM +!
        LOOP
    THEN
    _DTB-ROOM @ 1+ 0 MAX DUP _DTB-CELLS @ < IF
        _DTB-NAMES @ 1 MAX /
    THEN 1 MAX _DTB-CELLS ! ;

: _DSM-TASK ( slot -- )
    _DSM-SA !
    _DSM-SA @ _DTB-CELLS @ _DESK-TASKBAR-LABEL
    DUP 0= IF 2DROP FALSE _DSM-OK ! EXIT THEN
    2DUP GR-SWIDTH _DSM-WIDTH !
    _DSM-U ! _DSM-A !
    _DSM-WIDTH @ _DSM-LIMIT @ _DSM-COL @ - > IF _DSM-LIMIT @ _DSM-COL ! EXIT THEN
    _DSM-APPEND 0= IF EXIT THEN
    SHM-K-TASK _DSM-E @ SHME.KIND ! _DSM-SLOT-IDENTITY
    _DESK-TB-ROW _DSM-E @ SHME.ROW !
    _DSM-COL @ _DSM-E @ SHME.COL !
    _DESK-TB-H _DSM-E @ SHME.HEIGHT ! _DSM-WIDTH @ _DSM-E @ SHME.WIDTH !
    _DSM-A @ _DSM-U @ _DSM-LABEL! 0= IF _DSM-CANCEL EXIT THEN
    _DSM-SLOT-TITLE _DSM-TITLE! 0= IF _DSM-CANCEL EXIT THEN
    _DSM-WIDTH @ 1+ _DSM-COL +! ;

\ A pinned entry's label: its share of its title or id, between
\ marks that say how it stands.  False when memory cannot hold it.
: _DSM-PIN-LABEL ( -- ok? )
    0 _DESK-TB-POS !
    _DSM-ENTRY @ _DTB-PIN-TITLE
    2DUP DUP _DTB-CELLS @ SHM-TEXT-PREFIX DROP NIP
    DUP 2 + _DTB-FIT 0= IF 2DROP FALSE EXIT THEN
    _DSM-ENTRY @ ACE-QUARANTINED?
    _DSM-ENTRY @ ACE.STATE @ ACAT-R-FAILED = OR IF
        SHM-F-ERROR
        _DSM-ENTRY @ ACE-QUARANTINED? _DSM-ENTRY @ ACE-ENABLED? 0= OR IF
            SHM-F-DISABLED OR
        THEN _DSM-FLAGS ! 33 _DHBC-CLOSE ! 33
    ELSE _DSM-ENTRY @ ACE-ENABLED? 0= IF
        SHM-F-DISABLED _DSM-FLAGS ! 41 _DHBC-CLOSE ! 40
    ELSE _DSM-ENTRY @ ACE.SLOT @ IF
        SHM-F-RUNNING _DSM-FLAGS ! 93 _DHBC-CLOSE ! 91
    ELSE
        0 _DSM-FLAGS ! 62 _DHBC-CLOSE ! 60
    THEN THEN THEN _DTB-CH
    _DTB-STR
    _DHBC-CLOSE @ _DTB-CH TRUE ;

: _DSM-PIN ( catalog-index -- )
    DUP _DSM-PIN-INDEX ! _DESK-CATALOG @ ACAT-NTH _DSM-ENTRY !
    _DSM-PIN-LABEL 0= IF FALSE _DSM-OK ! EXIT THEN
    _DESK-TB-A @ _DESK-TB-POS @ GR-SWIDTH _DSM-WIDTH !
    _DSM-WIDTH @ _DSM-LIMIT @ _DSM-COL @ - > IF _DSM-LIMIT @ _DSM-COL ! EXIT THEN
    _DSM-APPEND 0= IF EXIT THEN
    SHM-K-LAUNCHER _DSM-E @ SHME.KIND !
    _DSM-FLAGS @ _DSM-E @ SHME.FLAGS !
    _DSM-PIN-INDEX @ 1+ DUP _DSM-E @ SHME.KEY ! _DSM-E @ SHME.ACTION !
    _DSM-M @ SHM.OWNER-ID @ _DSM-E @ SHME.OWNER-ID !
    _DSM-M @ SHM.OWNER-GEN @ _DSM-E @ SHME.OWNER-GEN !
    _DESK-CATALOG @ ACAT.GENERATION @ _DSM-E @ SHME.IDENTITY !
    _DESK-TB-ROW _DSM-E @ SHME.ROW ! _DSM-COL @ _DSM-E @ SHME.COL !
    _DESK-TB-H _DSM-E @ SHME.HEIGHT ! _DSM-WIDTH @ _DSM-E @ SHME.WIDTH !
    _DESK-TB-A @ _DESK-TB-POS @ _DSM-LABEL! 0= IF _DSM-CANCEL EXIT THEN
    _DSM-ENTRY @ ACE-TITLE$ _DSM-TITLE! 0= IF _DSM-CANCEL EXIT THEN
    _DSM-ENTRY @ ACE-ID$ _DSM-ACTION! 0= IF _DSM-CANCEL EXIT THEN
    _DSM-WIDTH @ 1+ _DSM-COL +! ;

\ Build the model into the bank _DSM-M names.  _DSM-OK says whether it
\ fit: every refusal is a bank without room for an entry or its text, or
\ memory without room for a label (_DTB-FIT).
\ Desk's own prompt, while open on the hidden taskbar row, goes in the model
\ as its field, so a renderer can show it as one.  A bank without
\ room for it grows like one out of room for anything else; a prompt that
\ cannot be captured stays the cells it paints.
: _DESK-SHELL-PROMPT ( -- )
    _DESK-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN
    _DESK-TB-ROW 0 _DESK-TB-H SCR-W 4 PICK PRM-SET-BOUNDS >R
    _DSM-M @ SHM-PROMPT-ROOM 0= IF 2DROP R> DROP FALSE _DSM-OK ! EXIT THEN
    R> PRM-FIELD-CAPTURE
    DUP UFLD-S-CAPACITY = IF 2DROP FALSE _DSM-OK ! EXIT THEN
    UFLD-S-OK <> IF DROP EXIT THEN
    _DSM-M @ SHM-PROMPT-TAKE 0= IF FALSE _DSM-OK ! THEN ;

\ The app shell's notice, while this paint shows one apart from every pane,
\ goes in the model as its UDLG notice, so a renderer can show it as one.
\ A bank without room for it grows; a notice that cannot be captured stays
\ the cells it paints.
: _DESK-SHELL-NOTICE ( -- )
    ASHELL-NOTICE-SHOWN? 0= IF EXIT THEN
    ASHELL-NOTICE-ROOT _DSM-M @ SHM-APART-FROM-PANES? 0= IF EXIT THEN
    _DSM-M @ SHM-NOTICE-ROOM 0= IF 2DROP FALSE _DSM-OK ! EXIT THEN
    ASHELL-NOTICE-CAPTURE
    DUP UDLG-S-CAPACITY = IF 2DROP FALSE _DSM-OK ! EXIT THEN
    UDLG-S-OK <> IF DROP EXIT THEN
    >R ASHELL-NOTICE-ROOT 2DROP R> _DSM-M @ SHM-NOTICE-TAKE
        0= IF FALSE _DSM-OK ! THEN ;

\ Desk's status field, while this paint shows it apart from every pane,
\ goes in the model as a status field, so a renderer can show it as one:
\ its label's slot is the cells CELL gives "[label: ".  A bank without room
\ for it grows; a field that cannot be captured stays the cells it paints.
: _DESK-SHELL-STATUS ( -- )
    _DSF-VISIBLE? 0= IF EXIT THEN
    _DSM-M @ SHM.FLAGS @ SHM-F-TASKBAR-HIDDEN AND IF EXIT THEN
    _DSF-COL @ _DSM-M @ SHM.END-COL @ <= IF EXIT THEN
    _DESK-TB-ROW _DSF-COL @ _DESK-TB-H _DSF-W @ _DSM-M @ SHM-APART-FROM-PANES? 0= IF EXIT THEN
    _DSM-M @ SHM-STATUS-ROOM 0= IF 2DROP FALSE _DSM-OK ! EXIT THEN
    >R >R 1 _DSF-W @ _DSF-LABEL-W @ _DSF-SEVERITY @ _DSF-FLAGS @
    _DSF-LA @ _DSF-LU @ _DSF-VA @ _DSF-VU @ R> R> USF-INIT
    DUP USF-S-CAPACITY = IF 2DROP FALSE _DSM-OK ! EXIT THEN
    USF-S-OK <> IF DROP EXIT THEN
    >R _DESK-TB-ROW _DSF-COL @ R> _DSM-M @ SHM-STATUS-TAKE
        0= IF FALSE _DSM-OK ! THEN ;

: _DESK-SHELL-BUILD ( -- )
    TRUE _DSM-OK !
    _DSM-M @ SHM-BEGIN 0= IF FALSE _DSM-OK ! EXIT THEN
    SCR-W _DSM-M @ SHM.WIDTH ! SCR-H _DSM-M @ SHM.HEIGHT !
    _DESK-HOST AHOST.CONTEXT @ DUP CINST.ID @ _DSM-M @ SHM.OWNER-ID !
    CINST.GENERATION @ _DSM-M @ SHM.OWNER-GEN !
    1 _DESK-SHELL-EPOCH +! _DESK-SHELL-EPOCH @ _DSM-M @ SHM.EPOCH !
    0 _DSM-ROW !
    _DESK-HEAD @ BEGIN ?DUP WHILE
        DUP _DESK-FULLFRAME-ACTIVE? _DESK-HOST AHOST-PRESENTED? IF
            DUP _DSM-PANE
        THEN _SL-NEXT @
    REPEAT
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF
        SHM-F-INPUT-BLOCKED _DSM-M @ SHM.FLAGS !
    THEN
    _DESK-PROMPT @ ?DUP IF PRM-ACTIVE? IF
        SHM-F-TASKBAR-HIDDEN SHM-F-INPUT-BLOCKED OR _DSM-M @ SHM.FLAGS !
    THEN THEN
    0 _DSM-COL !
    \ The status field's room comes first, one cell clear of the entries.
    _DESK-STATUS-FIELD
    _DSF-VISIBLE? IF _DSF-COL @ 1- ELSE SCR-W THEN 0 MAX _DSM-LIMIT !
    _DSM-M @ SHM.FLAGS @ SHM-F-TASKBAR-HIDDEN AND 0= IF
        _DESK-HOTBAR-COLLECT
        _DSM-LIMIT @ _DTB-MEASURE
        _DESK-HEAD @ BEGIN ?DUP WHILE
            DUP AHS-OVERLAY? 0= OVER AHS-CALLABLE? AND IF DUP _DSM-TASK THEN
            _SL-NEXT @
        REPEAT
        _DESK-HOTBAR-N @ IF
            _DSM-COL @ 4 + _DSM-LIMIT @ <= IF
                _DSM-COL @ _DSM-M @ SHM.DIVIDER-COL ! 2 _DSM-COL +!
                _DESK-HOTBAR-N @ 0 ?DO
                    I CELLS _DESK-HOTBAR-ROWS + @ _DSM-PIN
                LOOP
            THEN
        THEN
    THEN
    _DSM-COL @ _DSM-LIMIT @ MIN _DSM-M @ SHM.END-COL !
    _DSM-OK @ IF _DESK-SHELL-PROMPT THEN
    _DSM-OK @ IF _DESK-SHELL-NOTICE THEN
    _DSM-OK @ IF _DESK-SHELL-STATUS THEN
    _DSM-OK @ IF _DSM-M @ SHM-SEAL THEN ;

VARIABLE _DSG-CELL
VARIABLE _DSG-N

\ Replace the bank in the cell _DSG-CELL names, which nothing publishes,
\ with an empty one for ENTRIES entries and TEXT bytes of text.
: _DESK-SHELL-REPLACE ( entries text -- ok? )
    OVER _DSG-N !
    SWAP SHM-ENTRY-SIZE * SHM-HEADER-SIZE + +
    DUP ALLOCATE IF 2DROP FALSE EXIT THEN
    SWAP OVER _DSG-N @ SWAP SHM-INIT 0= IF FREE FALSE EXIT THEN
    _DSG-CELL @ @ ?DUP IF FREE THEN
    _DSG-CELL @ ! TRUE ;

\ The text bytes a bank has room for, and those its model used.
: _DSM-TEXT-ROOM ( model -- bytes )
    DUP SHM.CAPACITY @ SHM-HEADER-SIZE - SWAP SHM.ENTRY-LIMIT @ SHM-ENTRY-SIZE * - ;
: _DSM-TEXT-USED ( model -- bytes )
    DUP SHM.USED @ SHM-HEADER-SIZE - SWAP SHM.ENTRY-LIMIT @ SHM-ENTRY-SIZE * - ;
\ ( need first -- size ) FIRST doubled until it holds NEED.
: _DSM-STEP ( need first -- size ) BEGIN 2DUP > WHILE 2* REPEAT NIP ;

\ A bank out of room: twice its entries and twice its text.
: _DESK-SHELL-GROWN ( -- entries text )
    _DSM-M @ DUP SHM-VALID? IF
        DUP SHM.ENTRY-LIMIT @ 2* SWAP _DSM-TEXT-ROOM 2*
    ELSE DROP _DESK-SHELL-FIRST-ENTRIES _DESK-SHELL-FIRST-TEXT THEN ;
\ The smallest bank, in the steps growth takes, that holds the model built.
: _DESK-SHELL-FITTED ( -- entries text )
    _DSM-M @ SHM.COUNT @ _DESK-SHELL-FIRST-ENTRIES _DSM-STEP
    _DSM-M @ _DSM-TEXT-USED _DESK-SHELL-FIRST-TEXT _DSM-STEP ;
\ A bank holds four times more entries or text than its model needs.
: _DESK-SHELL-OVERSIZED? ( entries text -- flag )
    4 * _DSM-M @ _DSM-TEXT-ROOM <
    SWAP 4 * _DSM-M @ SHM.ENTRY-LIMIT @ < OR ;

\ Build into the bank the published model does not use.  A bank out of
\ room is replaced by one twice as large until the model fits; with no
\ memory left for it, there is no model.  A bank four times larger than
\ its model needs, after a large one, is replaced by the smallest that
\ fits, so Desk does not keep a spike's memory.
: _DESK-SHELL-BEGIN ( -- )
    _DESK-SHELL-ACTIVE @ DUP 0<> SWAP _DESK-SHELL-A @ = AND IF
        _DESK-SHELL-B ELSE _DESK-SHELL-A THEN _DSG-CELL !
    BEGIN
        _DSG-CELL @ @ _DSM-M ! _DESK-SHELL-BUILD
        _DSM-OK @ IF
            _DESK-SHELL-FITTED 2DUP _DESK-SHELL-OVERSIZED? 0= IF 2DROP EXIT THEN
        ELSE _DESK-SHELL-GROWN THEN
        _DESK-SHELL-REPLACE 0=
    UNTIL ;

\ Give back both banks once nothing publishes or reads them.
: _DESK-SHELL-FREE ( -- )
    _DESK-SHELL-B @ ?DUP IF FREE THEN
    _DESK-SHELL-A @ ?DUP IF FREE THEN
    0 _DESK-SHELL-A ! 0 _DESK-SHELL-B ! ;

: _DESK-SHELL-DIVIDERS ( -- )
    _DSM-OK @ 0= IF EXIT THEN
    DRW-STYLE-SAVE _DTH-DIV-FG @ _DTH-DIV-BG @ 0 DRW-STYLE!
    _DSM-M @ SHM.COUNT @ 0 ?DO
        I _DSM-M @ SHM-ENTRY _DSM-E !
        _DSM-E @ SHME.KIND @ SHM-K-PANE = IF
            SCR-PANE-GAP-COLS 1 = SCR-PANE-INSET-R 0= AND IF
                _DSM-E @ SHME.COL @ _DSM-E @ SHME.WIDTH @ +
                _DSM-E @ SHME.CONTENT-COL @ _DSM-E @ SHME.CONTENT-W @ + > IF
                    9474 _DSM-E @ SHME.ROW @
                    _DSM-E @ SHME.COL @ _DSM-E @ SHME.WIDTH @ + 1-
                    _DSM-E @ SHME.HEIGHT @ DRW-VLINE
                THEN
            THEN
            SCR-PANE-GAP-ROWS 1 = SCR-PANE-INSET-B 0= AND IF
                _DSM-E @ SHME.ROW @ _DSM-E @ SHME.HEIGHT @ +
                _DSM-E @ SHME.CONTENT-ROW @ _DSM-E @ SHME.CONTENT-H @ + > IF
                    9472 _DSM-E @ SHME.ROW @ _DSM-E @ SHME.HEIGHT @ + 1-
                    _DSM-E @ SHME.COL @ _DSM-E @ SHME.WIDTH @ DRW-HLINE
                THEN
            THEN
        THEN
    LOOP DRW-STYLE-RESTORE ;

: _DESK-SHELL-ENTRY-STYLE ( entry -- )
    SHME.FLAGS @
    DUP SHM-F-ERROR AND IF DROP 15 124 1 DRW-STYLE! EXIT THEN
    DUP SHM-F-SELECTED AND IF DROP
        _DTH-ACT-FG @ _DTH-ACT-BG @ _DTH-ACT-ATTR @ DRW-STYLE! EXIT THEN
    DUP SHM-F-MINIMIZED SHM-F-DISABLED OR AND IF DROP
        _DTH-MIN-FG @ _DTH-MIN-BG @ 0 DRW-STYLE! EXIT THEN
    DROP _DSM-E @ SHME.KIND @ SHM-K-LAUNCHER =
    _DSM-E @ SHME.FLAGS @ SHM-F-RUNNING AND 0= AND IF
        _DTH-PIN-FG @ _DTH-PIN-BG @ 0 DRW-STYLE!
    ELSE _DTH-TBAR-FG @ _DTH-TBAR-BG @ _DTH-TBAR-ATTR @ DRW-STYLE! THEN ;

: _DESK-PAINT-TASKBAR ( -- )
    DRW-STYLE-SAVE
    _DTH-TBAR-FG @ _DTH-TBAR-BG @ _DTH-TBAR-ATTR @ DRW-STYLE!
    _DESK-TB-ROW _DTB-ROW !
    32 _DTB-ROW @ 0 _DESK-TB-H SCR-W DRW-FILL-RECT
    \ With no memory left for the model, the taskbar row stays blank.
    _DSM-OK @ 0= IF DRW-STYLE-RESTORE EXIT THEN
    _DSM-M @ SHM.FLAGS @ SHM-F-TASKBAR-HIDDEN AND 0= IF
        _DSM-M @ SHM.COUNT @ 0 ?DO
            I _DSM-M @ SHM-ENTRY _DSM-E !
            _DSM-E @ SHME.KIND @ SHM-K-PANE <> IF
                _DSM-E @ _DESK-SHELL-ENTRY-STYLE
                _DSM-E @ _DSM-M @ SHME-LABEL$
                _DSM-E @ SHME.ROW @ _DSM-E @ SHME.COL @ DRW-TEXT
            THEN
        LOOP
        _DSM-M @ SHM.DIVIDER-COL @ DUP 0>= IF
            _DTH-DIV-FG @ _DTH-DIV-BG @ 0 DRW-STYLE!
            124 _DTB-ROW @ ROT _DESK-TB-H DRW-VLINE
        ELSE DROP THEN
        _DSM-M @ SHM.END-COL @ _DTB-COL ! _DESK-PAINT-STATUS
    THEN DRW-STYLE-RESTORE ;

\ Resolve the immutable identity against the live host immediately before
\ dispatch. Closing/relaunching, minimizing and catalog replacement never
\ reinterpret an old frame's position as another action.
: _DESK-SHELL-TASK-SLOT ( entry -- slot|0 )
    DUP SHME.ACTION @ _DESK-FIND-ID ?DUP 0= IF DROP 0 EXIT THEN
    DUP AHS-CALLABLE? 0= IF 2DROP 0 EXIT THEN
    DUP _SL-INST @ CINST.ID @ 2 PICK SHME.OWNER-ID @ =
    OVER _SL-INST @ CINST.GENERATION @ 3 PICK SHME.OWNER-GEN @ = AND IF
        NIP
    ELSE 2DROP 0 THEN ;

\ =====================================================================
\  §10 — APP-DESC Callbacks
\ =====================================================================
\
\  The DESK is a normal APP-DESC app.  The shell calls these
\  callbacks — no private event loop, no APP-INIT/APP-SHUTDOWN.

\ --- Init ---
\ An input anywhere on the Desk that refuses text says why: its fixed
\ buffer is full, or memory cannot hold the text of one that grows.
: _DESK-INPUT-REFUSED  ( widget reason -- )
    NIP INP-R-MEMORY = IF
        S" Not enough memory for that text" 2400 ASHELL-TOAST-WARNING
    ELSE
        S" This field is full" 1800 ASHELL-TOAST-WARNING
    THEN ;

: DESK-INIT-CB  ( instance -- )
    DUP _DINI-INST ! _DESK-USE-STATE
    ['] _DESK-INPUT-REFUSED INP-REFUSE-XT !
    _DESK-PENDING-HOST-INIT-XT @ _DESK-HOST-INIT-XT !
    _DESK-PENDING-HOST-FINI-XT @ _DESK-HOST-FINI-XT !
    _DESK-PENDING-HOST-LIFECYCLE-CTX @
        _DESK-HOST-LIFECYCLE-CTX !
    0 _DESK-HOST-LIFECYCLE-PHASE !
    _DESK-PENDING-SBOX-POLICY @ _DESK-SBOX-POLICY !
    _DESK-PENDING-SBOX-CAPACITY @ _DESK-SBOX-CAPACITY !
    _DESK-PENDING-SBOX-SLICE @ _DESK-SBOX-SLICE !
    _DESK-PENDING-SBOX-ALLOWANCE @ _DESK-SBOX-ALLOWANCE !
    _DESK-PENDING-SBOX-WORKERS @ _DESK-SBOX-WORKERS !
    _DESK-PENDING-SBOX-CLEAR
    _DESK-HOST AHOST-INIT
    0 _DESK-SHELL-ACTIVE ! 0 _DESK-SHELL-EPOCH !
    \ Both banks start at the first size; paints grow them as models need.
    \ Without memory for them, the first paint tries again.
    0 _DESK-SHELL-A ! 0 _DESK-SHELL-B !
    _DESK-SHELL-A _DSG-CELL !
    _DESK-SHELL-FIRST-ENTRIES _DESK-SHELL-FIRST-TEXT _DESK-SHELL-REPLACE DROP
    _DESK-SHELL-B _DSG-CELL !
    _DESK-SHELL-FIRST-ENTRIES _DESK-SHELL-FIRST-TEXT _DESK-SHELL-REPLACE DROP
    \ So does the taskbar label's block; a label that needs more grows it.
    0 _DESK-TB-POS ! _DESK-TB-FIRST _DTB-FIT DROP
    _DINI-INST @ _DESK-HOST AHOST-CONTEXT!
    ['] _DESK-HOST-RELAYOUT _DESK-HOST AHOST-RELAYOUT!
    ['] _DESK-HOST-RELEASE _DESK-HOST AHOST-RELEASE!
    ['] _DESK-HOST-CLOSED _DESK-HOST AHOST-CLOSED!
    0 _DESK-VH !
    0 _DESK-FULLFRAME !
    0 _DESK-CATALOG !
    0 _DESK-LAUNCHER-ID !
    0 _DESK-SCREEN-ID !
    0 _DESK-SHUTDOWN-ARMED !
    0 _DESK-LAUNCHER-STATUS !
    0 _DESK-LAUNCHER-OPEN-REQ !
    0 _DESK-LAUNCHER-LIST !
    0 _DESK-LAUNCHER-LIST-RGN !
    0 _DESK-LAUNCHER-E-ENTRIES !
    0 _DESK-LAUNCHER-E-STATUS !
    0 _DESK-RREG !
    -1 _DESK-BG-DIRTY !
    SCR-W _DESK-LAST-W !
    SCR-H _DESK-LAST-H !
    SCR-LAYOUT-GEN@ _DESK-LAST-LGEN !
    0 ASHELL-CTX-SWITCH
    _DESK-THEME-DEFAULTS
    \ Load config if a buffer was supplied before DESK-RUN
    _DESK-CFG-A @ ?DUP IF _DESK-CFG-L @ DESK-LOAD-CONFIG THEN
    _DESK-PRACTICE-ACTIVATION PACT-INIT
    PLACES-DEFAULT DUP 0= ABORT" desk: composition declared no places"
    _DESK-PRACTICE-ACTIVATION PACT-ACTIVATE
    DUP PACT-S-OK <> SWAP PACT-S-RECOVERY <> AND
    ABORT" desk: Practice activation failed"
    _DESK-POLICY-LOAD
    _DESK-MANIFEST-LOAD
    _DESK-BINDINGS-LOAD
    _DESK-SAY-BINDINGS
    \ In recovery the activation has narrowed every place to read-only.
    \ Desk composes its stores and applets over them as ever, and each
    \ store that cannot write says why; the residents that need a Practice
    \ and the sandbox stay off.
    _DINI-INST @ _DESK-INTEROP-INIT
    \ The residents open before any lens, so a lens finds its own ready.
    _DESK-RESIDENTS-OPEN
    _DESK-REGISTRY @ _DESK-HOST AHOST-REGISTRY!
    _DESK-ENDPOINT _DESK-HOST AHOST-ENDPOINT!
    _DESK-HOST-COMPOSE
    \ The entry lenses open last, in the order the Practice's manifest
    \ names them, each through its catalog row.
    _DESK-LENSES-OPEN ;

\ --- Shortcuts ---
CREATE _DESK-EV  24 ALLOT

: _DESK-EV-TYPE  ( ev -- type )  @ ;
: _DESK-EV-CODE  ( ev -- code )  8 + @ ;
: _DESK-EV-MODS  ( ev -- mods )  16 + @ ;

: _DESK-ALT?  ( ev ch -- flag )
    OVER _DESK-EV-MODS KEY-MOD-ALT AND IF
        SWAP _DESK-EV-CODE =
    ELSE
        2DROP 0
    THEN ;

: _DESK-CYCLE-FOCUS  ( -- )
    _DESK-FOCUS-SA @ 0= IF EXIT THEN
    _DESK-FOCUS-SA @ _SL-NEXT @
    BEGIN ?DUP WHILE
        DUP _SL-LAYOUT? IF
            _SL-ID @ DESK-FOCUS-ID EXIT
        THEN
        _SL-NEXT @
    REPEAT
    _DESK-HEAD @
    BEGIN ?DUP WHILE
        DUP _SL-LAYOUT? IF
            _SL-ID @ DESK-FOCUS-ID EXIT
        THEN
        _SL-NEXT @
    REPEAT ;

\ ---------------------------------------------------------------------
\ Catalog launcher.  The launcher is a small UIDL document that Desk opens
\ in an overlay slot of its applet host: a title, the catalog as a
\ canonical list of names and statuses, a status line, and a key hint.
\ Being an ordinary document with a canonical list, it lowers to a rich item
\ view like any applet's list, and item events select and open entries.  It
\ is modal: while it is open Desk sends it every key, Esc closes it, and
\ pointer input outside it is ignored.  The list only records an open
\ request, which Desk carries out after the host's dispatch returns, so no
\ slot is launched or closed from inside the launcher's own callbacks.  Its
\ state lives in Desk's, since only Desk opens it.

\ An applet's launch that memory cannot finish throws ANS -59, ALLOCATE.
: _DESK-CATALOG-STATUS$  ( status -- a u )
    DUP ALOAD-E-UNSUPPORTED = IF
        DROP S" this system cannot run machine-code applets" EXIT
    THEN
    DUP -59 = IF DROP S" not enough memory" EXIT THEN
    DUP 0< IF DROP S" launch failed" EXIT THEN
    CASE
        ACAT-S-OK OF S" ready" ENDOF
        ACAT-S-MISSING OF S" catalog missing" ENDOF
        ACAT-S-INVALID OF S" invalid catalog" ENDOF
        ACAT-S-IO OF S" storage error" ENDOF
        ACAT-S-FULL OF S" catalog full" ENDOF
        ACAT-S-DUPLICATE OF S" duplicate ID" ENDOF
        ACAT-S-NOT-FOUND OF S" not found" ENDOF
        ACAT-S-READONLY OF S" read-only" ENDOF
        ACAT-S-NO-RESOLVER OF S" loader unavailable" ENDOF
        ACAT-S-RESOLVE OF S" load failed" ENDOF
        ACAT-S-INCOMPATIBLE OF S" incompatible" ENDOF
        ACAT-S-QUARANTINED OF S" quarantined" ENDOF
        ACAT-S-DISABLED OF S" disabled" ENDOF
        ACAT-S-RECOVERY OF S" recovery mode" ENDOF
        ACAT-S-BUSY OF S" applet is open" ENDOF
        S" unknown error" ROT
    ENDCASE ;

: _DESK-CATALOG-ENTRY-STATUS$  ( entry -- a u )
    DUP ACE-QUARANTINED? IF DROP S" quarantined" EXIT THEN
    DUP ACE-ENABLED? 0= IF DROP S" disabled" EXIT THEN
    DUP ACE.SLOT @ IF DROP S" running" EXIT THEN
    DUP ACE.STATE @ ACAT-R-FAILED = IF DROP S" load failed" EXIT THEN
    DUP ACE-BUILTIN? OVER ACE.STATE @ ACAT-R-UNBOUND = AND IF
        DROP S" unavailable" EXIT
    THEN
    DROP S" ready" ;

: _DESK-LAUNCHER-COUNT  ( -- n )
    _DESK-CATALOG @ ?DUP IF ACAT-COUNT ELSE 0 THEN ;

: _DESK-LAUNCHER-UIDL  ( -- a u )
    S" <uidl arrange=stack><dialog id=screen title=Applets><label id=status/><label id=hint/><region id=entries/></dialog></uidl>" ;

: _DESK-LAUNCHER-HINT$  ( -- a u )
    S" Up/Down PgUp/PgDn Home/End  Enter open  Esc close" ;

: _DESK-LAUNCHER-STATUS$  ( -- a u )
    _DESK-LAUNCHER-STATUS @ ?DUP IF _DESK-CATALOG-STATUS$ EXIT THEN
    _DESK-CATALOG @ ?DUP IF ACAT-RECOVERY? ELSE 0 THEN IF
        S" catalog recovery: read-only" EXIT
    THEN
    _DESK-CATALOG @ ?DUP IF ACAT-READONLY? ELSE 0 THEN IF
        S" catalog read-only" EXIT
    THEN
    S" select an applet" ;

: _DESK-LAUNCHER-ENTRY  ( index -- entry | 0 )
    _DESK-CATALOG @ ?DUP IF ACAT-NTH ELSE DROP 0 THEN ;

\ A row's key is a 64-bit FNV-1a hash of its entry's ID, which is unique in
\ the catalog and does not move when other entries do.
: _DESK-LAUNCHER-KEY  ( index widget -- key )
    DROP DUP _DESK-LAUNCHER-ENTRY ?DUP 0= IF 1+ EXIT THEN
    NIP ACE-ID$ 0xCBF29CE484222325 ROT ROT
    0 ?DO
        DUP I + C@ ROT XOR 0x100000001B3 * SWAP
    LOOP DROP
    ?DUP 0= IF 1 THEN ;

\ The name column shows the title, or the ID when there is none.
: _DESK-LAUNCHER-FIELD  ( index column widget -- addr len )
    DROP SWAP _DESK-LAUNCHER-ENTRY DUP 0= IF 2DROP 0 0 EXIT THEN
    SWAP IF _DESK-CATALOG-ENTRY-STATUS$ EXIT THEN
    DUP ACE-TITLE$ DUP IF ROT DROP EXIT THEN
    2DROP ACE-ID$ ;

12 CONSTANT _DESK-LAUNCHER-STATUS-W
CREATE _DESK-LAUNCHER-COLUMNS  2 LST-COLUMN-SIZE * ALLOT

: _DESK-LAUNCHER-COLUMNS-INIT  ( -- )
    _DESK-LAUNCHER-COLUMNS 2 LST-COLUMN-SIZE * 0 FILL
    LST-TEXT-COLUMN _DESK-LAUNCHER-COLUMNS LST-COLUMN-KIND + !
    _DESK-LAUNCHER-COLUMNS LST-COLUMN-SIZE +
        LST-TEXT-COLUMN OVER LST-COLUMN-KIND + !
        _DESK-LAUNCHER-STATUS-W SWAP LST-COLUMN-WIDTH + ! ;

: _DESK-LAUNCHER-SELECTED  ( index widget -- )
    2DROP 0 _DESK-LAUNCHER-STATUS ! ;

: _DESK-LAUNCHER-OPENED  ( index widget -- )
    DROP 1+ _DESK-LAUNCHER-OPEN-REQ ! ;

: _DESK-LAUNCHER-STYLE  ( elem -- )
    ?DUP 0= IF EXIT THEN
    _DTH-TBAR-FG @ _DTH-TBAR-BG @ ROT
    _UTUI-SIDECAR >R 0 _UTUI-PACK-STYLE R> _UTUI-SC-STYLE! ;

\ Activation runs with the launcher's UIDL context current, before each of
\ its events, ticks, and paints.  It keeps the theme (relayout resolves
\ styles afresh), the number of rows (the catalog may gain or lose entries
\ while it is open), and the status line current.
: _DESK-LAUNCHER-ACTIVATE  ( instance -- )
    DROP
    ['] _DESK-LAUNCHER-STYLE UTUI-EACH-ELEM
    _DESK-LAUNCHER-LIST @ ?DUP IF
        _DESK-LAUNCHER-COUNT OVER LST-COUNT <> IF
            _DESK-LAUNCHER-COUNT SWAP LST-ROWS!
        ELSE
            DROP
        THEN
    THEN
    _DESK-LAUNCHER-STATUS @ _DESK-LAUNCHER-SHOWN @ <> IF
        _DESK-LAUNCHER-STATUS @ _DESK-LAUNCHER-SHOWN !
        _DESK-LAUNCHER-E-STATUS @ ?DUP IF
            S" text" _DESK-LAUNCHER-STATUS$ UTUI-SET-ATTR
        THEN
    THEN ;

: _DESK-LAUNCHER-INIT  ( instance -- )
    DROP
    S" entries" UTUI-BY-ID _DESK-LAUNCHER-E-ENTRIES !
    S" status" UTUI-BY-ID _DESK-LAUNCHER-E-STATUS !
    S" hint" UTUI-BY-ID ?DUP IF S" text" _DESK-LAUNCHER-HINT$ UTUI-SET-ATTR THEN
    -1 _DESK-LAUNCHER-SHOWN !
    _DESK-LAUNCHER-E-ENTRIES @ ?DUP 0= IF EXIT THEN
    UTUI-ELEM-RGN RGN-NEW DUP _DESK-LAUNCHER-LIST-RGN !
    ['] _DESK-LAUNCHER-KEY ['] _DESK-LAUNCHER-FIELD LST-NEW
    DUP _DESK-LAUNCHER-LIST !
    _DESK-LAUNCHER-COLUMNS 2 ROT LST-COLUMNS!
    ['] _DESK-LAUNCHER-SELECTED _DESK-LAUNCHER-LIST @ LST-ON-SELECT
    ['] _DESK-LAUNCHER-OPENED _DESK-LAUNCHER-LIST @ LST-ON-OPEN
    _DESK-LAUNCHER-COUNT _DESK-LAUNCHER-LIST @ LST-ROWS!
    _DESK-LAUNCHER-LIST @ _DESK-LAUNCHER-E-ENTRIES @ UTUI-WIDGET-SET
    _DESK-LAUNCHER-E-ENTRIES @ UTUI-FOCUS!
    0 _DESK-LAUNCHER-ACTIVATE ;

: _DESK-LAUNCHER-SHUTDOWN  ( instance -- )
    DROP
    _DESK-LAUNCHER-E-ENTRIES @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _DESK-LAUNCHER-LIST @ ?DUP IF LST-FREE THEN
    _DESK-LAUNCHER-LIST-RGN @ ?DUP IF RGN-FREE THEN
    0 _DESK-LAUNCHER-LIST ! 0 _DESK-LAUNCHER-LIST-RGN !
    0 _DESK-LAUNCHER-E-ENTRIES ! 0 _DESK-LAUNCHER-E-STATUS ! ;

CREATE _DESK-LAUNCHER-COMP-DESC COMP-DESC ALLOT

: _DESK-LAUNCHER-DESC-SETUP  ( -- )
    _DESK-LAUNCHER-COLUMNS-INIT
    _DESK-LAUNCHER-COMP-DESC COMP-DESC-INIT
    S" org.akashic.desk.launcher"
    _DESK-LAUNCHER-COMP-DESC COMP.ID-U ! _DESK-LAUNCHER-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    _DESK-LAUNCHER-COMP-DESC COMP.VERSION-U !
    _DESK-LAUNCHER-COMP-DESC COMP.VERSION-A !
    1 CELLS _DESK-LAUNCHER-COMP-DESC COMP.STATE-SIZE !
    DESK-LAUNCHER-DESC APP-DESC-INIT
    _DESK-LAUNCHER-COMP-DESC DESK-LAUNCHER-DESC APP.COMP-DESC !
    ['] _DESK-LAUNCHER-INIT DESK-LAUNCHER-DESC APP.INIT-XT !
    ['] _DESK-LAUNCHER-SHUTDOWN DESK-LAUNCHER-DESC APP.SHUTDOWN-XT !
    ['] _DESK-LAUNCHER-ACTIVATE DESK-LAUNCHER-DESC APP.ACTIVATE-XT !
    _DESK-LAUNCHER-UIDL
    DESK-LAUNCHER-DESC APP.UIDL-U ! DESK-LAUNCHER-DESC APP.UIDL-A !
    S" Applets"
    DESK-LAUNCHER-DESC APP.TITLE-U ! DESK-LAUNCHER-DESC APP.TITLE-A ! ;

_DESK-LAUNCHER-DESC-SETUP

: _DESK-LAUNCHER-SLOT  ( -- slot | 0 )
    _DESK-LAUNCHER-ID @ ?DUP IF _DESK-FIND-ID ELSE 0 THEN ;

: _DESK-SHOW-LAUNCHER  ( -- )
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    0 _DESK-LAUNCHER-STATUS !
    0 _DESK-LAUNCHER-OPEN-REQ !
    DESK-LAUNCHER-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY
    IF DROP EXIT THEN
    _DESK-LAUNCHER-ID !
    ASHELL-DIRTY! ;

: _DESK-LAUNCHER-CLOSE  ( -- )
    _DESK-LAUNCHER-ID @ ?DUP 0= IF EXIT THEN
    APP-CLOSE-R-WINDOW _DESK-HOST AHOST-REQUEST-CLOSE-ID DROP ;

\ Carry out an open the list requested.  Opening an entry closes the
\ launcher and gives the opened applet focus; a failure stays in the status
\ line.
: _DESK-LAUNCHER-OPEN  ( index -- )
    _DESK-LAUNCHER-ENTRY ?DUP 0= IF
        ACAT-S-NOT-FOUND _DESK-LAUNCHER-STATUS ! ASHELL-DIRTY! EXIT
    THEN
    _DESK-OPEN-CATALOG-ENTRY ?DUP IF
        _DESK-LAUNCHER-STATUS ! ASHELL-DIRTY! EXIT
    THEN
    _DESK-LAUNCHER-CLOSE
    _DCO-SLOT @ DESK-FOCUS-ID ;

: _DESK-LAUNCHER-SERVICE  ( -- )
    _DESK-LAUNCHER-OPEN-REQ @ ?DUP IF
        0 _DESK-LAUNCHER-OPEN-REQ !
        1- _DESK-LAUNCHER-OPEN
    THEN ;

\ A press, wheel step, or item event outside the launcher does nothing.
\ Drags and releases follow the host's capture of the press that began them.
: _DESK-LAUNCHER-POINTER  ( ev -- )
    DUP ASHELL-MOUSE-BTN KEY-MOUSE-BUTTON
    DUP KEY-MOUSE-DRAG = SWAP KEY-MOUSE-RELEASE = OR 0= IF
        DUP ASHELL-MOUSE-ROW OVER ASHELL-MOUSE-COL _DESK-HOST AHOST-TILE-AT
        _DESK-LAUNCHER-SLOT <> IF DROP EXIT THEN
    THEN
    _DESK-HOST AHOST-DISPATCH-MOUSE DROP ;

: _DESK-LAUNCHER-EVENT  ( ev -- consumed? )
    DUP ASHELL-MOUSE? IF _DESK-LAUNCHER-POINTER -1 EXIT THEN
    DUP _DESK-EV-TYPE KEY-T-SPECIAL = IF
        DUP _DESK-EV-CODE KEY-ESC = IF DROP _DESK-LAUNCHER-CLOSE -1 EXIT THEN
    THEN
    _DESK-LAUNCHER-ID @ _DESK-HOST AHOST-DISPATCH-KEY-ID DROP -1 ;

\ ---------------------------------------------------------------------
\ Desk's screens.  Desk opens its own screens in an overlay box above
\ the tiles, one at a time: the shared sandbox's access prompt and its
\ module inspector (sandbox-surface.f), and the approval of a scheduled
\ run and the run permissions (schedule-surface.f).  A tick opens the
\ access prompt when a component asks to use a module, or an approval
\ when a source of scheduled work asks for one, while the user has no
\ other overlay open and is not typing in the prompt; Alt+S opens the
\ inspector and Alt+P the permissions.  Like the launcher, an open screen
\ gets every key, a press outside it does nothing, and what the user
\ chose is carried out after the host's dispatch returns.

: _DESK-SCREEN-SLOT  ( -- slot|0 )
    _DESK-SCREEN-ID @ ?DUP IF _DESK-FIND-ID ELSE 0 THEN ;

: _DESK-SCREEN-CLOSE  ( -- )
    _DESK-SCREEN-ID @ ?DUP 0= IF EXIT THEN
    APP-CLOSE-R-WINDOW _DESK-HOST AHOST-REQUEST-CLOSE-ID DROP ;

\ Carries out what the user chose on the open screen, through its own
\ surface, and closes the screen when the surface says so.  A schedule's
\ screen is given the wall clock, for a permission granted.
\ What the keyring's screen chose, kept for Desk's tick to carry out once
\ the screen has closed.
: _DESK-KEYRING-SCREEN-SERVICE  ( instance -- )
    DUP KRS-SERVICE 0= IF DROP EXIT THEN
    KRS-CHOSEN _DESK-KEYRING-CHOSEN !
    _DESK-SCREEN-CLOSE ;

\ Carries out the person's answer to the review on screen, or the
\ withdrawal of the request it shows, and closes the screen then.
: _DESK-REVIEW-SCREEN-SERVICE  ( instance -- )
    _DESK-REVIEW-N 0= IF DROP _DESK-SCREEN-CLOSE EXIT THEN
    0 _DESK-REVIEW _DRV-REQ + @ CBR-CANCEL-REQUESTED? IF
        DROP CBUS-S-CANCELLED 0 _DESK-REVIEW-END _DESK-SCREEN-CLOSE EXIT
    THEN
    RVS-CHOICE ?DUP 0= IF EXIT THEN
    RVS-C-SEND = IF _DESK-REVIEW-SEND ELSE CBUS-S-DENIED 0 _DESK-REVIEW-END THEN
    _DESK-SCREEN-CLOSE ;

: _DESK-SCREEN-SERVICE  ( -- )
    _DESK-SCREEN-SLOT ?DUP 0= IF EXIT THEN
    DUP _SL-INST @ ?DUP 0= IF DROP EXIT THEN
    OVER _SL-DESC @ KRS-OVERLAY? IF NIP _DESK-KEYRING-SCREEN-SERVICE EXIT THEN
    OVER _SL-DESC @ _DESK-ACCOUNT-SHEET? IF
        NIP DACP-SERVICE _DESK-ACCOUNT-CALL EXIT
    THEN
    OVER _SL-DESC @ KIS-OVERLAY? IF
        NIP KIS-SERVICE IF _DESK-SCREEN-CLOSE THEN EXIT
    THEN
    OVER _SL-DESC @ RVS-OVERLAY? IF NIP _DESK-REVIEW-SCREEN-SERVICE EXIT THEN
    OVER _SL-DESC @ SCRS-OVERLAY? IF
        NIP SCRS-SERVICE IF _DESK-SCREEN-CLOSE THEN EXIT
    THEN
    SWAP _SL-DESC @ SBXS-OVERLAY? IF
        SBXS-SERVICE
    ELSE
        SBRK-NOW SWAP SCHS-SERVICE
    THEN
    IF _DESK-SCREEN-CLOSE THEN ;

: _DESK-SCREEN-POINTER  ( ev -- )
    DUP ASHELL-MOUSE-BTN KEY-MOUSE-BUTTON
    DUP KEY-MOUSE-DRAG = SWAP KEY-MOUSE-RELEASE = OR 0= IF
        DUP ASHELL-MOUSE-ROW OVER ASHELL-MOUSE-COL _DESK-HOST AHOST-TILE-AT
        _DESK-SCREEN-ID @ _DESK-FIND-ID <> IF DROP EXIT THEN
    THEN
    _DESK-HOST AHOST-DISPATCH-MOUSE DROP ;

: _DESK-SCREEN-EVENT  ( ev -- consumed? )
    DUP ASHELL-MOUSE? IF
        _DESK-SCREEN-POINTER
    ELSE
        _DESK-SCREEN-ID @ _DESK-HOST AHOST-DISPATCH-KEY-ID DROP
    THEN
    _DESK-SCREEN-SERVICE -1 ;

\ Opens the access prompt for ASK, a request waiting for the user.
: _DESK-SHOW-SBOX-ACCESS  ( ask -- )
    SBXS-ACCESS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF 2DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF DROP EXIT THEN _SL-INST @ >R
    DUP SBOX-CAPABILITY-ASK-ID@ _DESK-SANDBOX @ ['] _DESK-LAUNCHER-STYLE
    R> SBXS-ACCESS-BIND
    ASHELL-DIRTY! ;

: _DESK-SHOW-SBOX-MODULES  ( -- )
    _DESK-SBOX-READY? 0= IF S" The sandbox is off" 1600 ASHELL-TOAST-WARNING EXIT THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    SBXS-INSPECT-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    _DESK-SANDBOX @ ['] _DESK-LAUNCHER-STYLE R> SBXS-INSPECT-BIND
    ASHELL-DIRTY! ;

\ What the schedule screens call the Practice's agent principal: the
\ title of the trusted built-in of the component the policy names, which
\ the screens borrow, or nothing when the policy names none or the image
\ has no built-in of it.
: _DESK-PRINCIPAL-TITLE$  ( -- a u )
    DESK-PRACTICE-POLICY ?DUP 0= IF 0 0 EXIT THEN
    PPOL-PRINCIPAL$ DUP 0= IF 2DROP 0 0 EXIT THEN
    _DESK-TRUSTED-COMP ?DUP 0= IF 0 0 EXIT THEN
    _DESK-BUILTIN-COUNT 0 ?DO
        I _DESK-BUILTIN-ENTRY @ DUP APP.COMP-DESC @ 2 PICK = IF
            NIP DUP APP.TITLE-A @ SWAP APP.TITLE-U @
            OVER 0= IF 2DROP 0 0 THEN UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 0 0 ;

\ Opens the approval ID, the broker's oldest awaiting the user's answer.
: _DESK-SHOW-SCHEDULE-APPROVAL  ( id -- )
    SCHS-APPROVE-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF 2DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF DROP EXIT THEN _SL-INST @ >R
    _DESK-BROKER _DESK-PRINCIPAL-TITLE$ ['] _DESK-LAUNCHER-STYLE R>
    SCHS-APPROVE-BIND
    ASHELL-DIRTY! ;

\ Opens the run permissions, each named by its schedule's title or its
\ script's label, as the source it belongs to gives it through the
\ broker's client (SBRK-LABEL).
: _DESK-SHOW-SCHEDULE-PERMISSIONS  ( -- )
    _DESK-BROKER SBRK-VALID? 0= IF
        S" Scheduled runs are unavailable" 1600 ASHELL-TOAST-WARNING EXIT
    THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    SCHS-PERMS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    _DESK-BROKER ['] SBRK-LABEL _DESK-BROKER ['] _DESK-LAUNCHER-STYLE
    R> SCHS-PERMS-BIND
    ASHELL-DIRTY! ;

\ Opens the screen of the Practice's scripts, through the runner's view.
: _DESK-SHOW-SCRIPTS  ( -- )
    _DESK-SCRIPTS-VIEW 0= IF
        S" No Practice scripts run here" 1600 ASHELL-TOAST-WARNING EXIT
    THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    SCRS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    _DESK-SCRIPTS-VIEW ['] _DESK-LAUNCHER-STYLE R> SCRS-BIND
    ASHELL-DIRTY! ;

\ The user chose to shut down: the next close goes ahead, and Desk asks
\ for it now.
: _DESK-SHUTDOWN-CONFIRMED  ( -- ) -1 _DESK-SHUTDOWN-ARMED ! ASHELL-QUIT ;

\ Asks whether to shut down while a scheduled run is in flight or
\ waiting, in place of any overlay open.
: _DESK-SHOW-SHUTDOWN-QUESTION  ( -- )
    _DESK-SCREEN-SLOT ?DUP IF _SL-DESC @ SCHS-SHUTDOWN-DESC = IF EXIT THEN THEN
    _DESK-LAUNCHER-ID @ IF _DESK-LAUNCHER-CLOSE THEN
    _DESK-SCREEN-CLOSE
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    SCHS-SHUTDOWN-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    ['] _DESK-SHUTDOWN-CONFIRMED _DESK-BROKER _DESK-PRINCIPAL-TITLE$
    ['] _DESK-LAUNCHER-STYLE R> SCHS-SHUTDOWN-BIND
    ASHELL-DIRTY! ;

\ --- The keyring ---
\
\  Desk keeps the machine's passphrase keyring (security/passphrase-
\  keyring.f) in its own home, the file /keyring.bin, with its screen
\  (keyring-surface.f) and its prompts.  Alt+K opens the screen, which
\  offers what the keyring's state allows.  When something asks the
\  locked keyring for its key, Desk asks for the passphrase once the user
\  has no other screen or prompt open.  A derivation runs in Desk's ticks,
\  a share at a time, and a notice tells how far it has come.

\ The iterations one tick derives: about 66 ms of MegaPad's time at 100
\ MHz, so Desk goes on answering keys while a key is derived.
1000 CONSTANT _DESK-KEYRING-BUDGET

\ Opens the keyring's screen; without a keyring, a notice says so.  A
\ damaged keyring file has its own state, which the screen shows.
: _DESK-SHOW-KEYRING  ( -- )
    _DESK-KEYRING @ 0= IF
        S" The keyring is unavailable" 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-HIDE THEN
    KRS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    _DESK-KEYRING @ ['] _DESK-LAUNCHER-STYLE R> KRS-BIND
    ASHELL-DIRTY! ;

: _DESK-KEYRING-CARRY-OUT  ( action -- )
    CASE
        KRS-SETUP OF _DESK-PM-SETUP _DESK-KEYRING-ASK ENDOF
        KRS-UNLOCK OF _DESK-PM-UNLOCK _DESK-KEYRING-ASK ENDOF
        KRS-CHANGE OF _DESK-PM-CHANGE _DESK-KEYRING-ASK ENDOF
        KRS-START-OVER OF _DESK-PM-START-OVER _DESK-KEYRING-ASK ENDOF
        KRS-LOCK OF
            _DESK-KEYRING @ KEYRING-LOCK
            S" Keyring locked" 1400 ASHELL-TOAST
        ENDOF
        KRS-CANCEL OF
            _DESK-KEYRING-OP @ IF
                _DESK-KEYRING @ KEYRING-CANCEL  0 _DESK-KEYRING-OP !
                S" Stopped; the keyring is as it was" 1600 ASHELL-TOAST
            THEN
        ENDOF
    ENDCASE ;

\ The notice of how far a derivation has come: what it does, then its
\ share done, built here; the shell keeps its own copy.
: _DESK-KEYRING-DAMAGED$  ( -- a u )
    S" The keyring file is damaged: Alt+K can start over" ;
: _DESK-KEYRING-UNLOCKING$  ( -- a u ) S" Unlocking the keyring: " ;
: _DESK-KEYRING-SETTING-UP$  ( -- a u ) S" Setting up the keyring: " ;
: _DESK-KEYRING-CHANGING$  ( -- a u ) S" Changing the passphrase: " ;
: _DESK-KEYRING-STARTING-OVER$  ( -- a u ) S" Starting the keyring over: " ;
_DESK-KEYRING-UNLOCKING$ NIP _DESK-KEYRING-SETTING-UP$ NIP MAX
_DESK-KEYRING-CHANGING$ NIP MAX _DESK-KEYRING-STARTING-OVER$ NIP MAX 4 +
    CONSTANT _DESK-KEYRING-NOTE-MAX
CREATE _DESK-KEYRING-NOTE _DESK-KEYRING-NOTE-MAX ALLOT
VARIABLE _DESK-KEYRING-NOTE-U

: _DESK-KEYRING-NOTE+  ( a u -- )
    _DESK-KEYRING-NOTE-MAX _DESK-KEYRING-NOTE-U @ - MIN 0 MAX
    DUP >R _DESK-KEYRING-NOTE _DESK-KEYRING-NOTE-U @ + SWAP MOVE
    R> _DESK-KEYRING-NOTE-U +! ;

: _DESK-KEYRING-DOING$  ( -- a u )
    _DESK-KEYRING-OP @ CASE
        KRS-UNLOCK OF _DESK-KEYRING-UNLOCKING$ ENDOF
        KRS-SETUP OF _DESK-KEYRING-SETTING-UP$ ENDOF
        KRS-START-OVER OF _DESK-KEYRING-STARTING-OVER$ ENDOF
        >R _DESK-KEYRING-CHANGING$ R>
    ENDCASE ;

\ Tells how far the derivation has come, at its start and each tenth.
: _DESK-KEYRING-PROGRESS  ( -- )
    _DESK-KEYRING @ KEYRING-PROGRESS ?DUP 0= IF DROP EXIT THEN
    >R 10 * R> /
    DUP _DESK-KEYRING-TOLD @ > 0= IF DROP EXIT THEN
    DUP _DESK-KEYRING-TOLD !
    0 _DESK-KEYRING-NOTE-U !
    _DESK-KEYRING-DOING$ _DESK-KEYRING-NOTE+
    10 * NUM>STR _DESK-KEYRING-NOTE+  S" %" _DESK-KEYRING-NOTE+
    _DESK-KEYRING-NOTE _DESK-KEYRING-NOTE-U @ 4000 ASHELL-TOAST ;

\ What a derivation's end says.  A wrong passphrase is asked for again.
: _DESK-KEYRING-ENDED  ( status -- )
    _DESK-KEYRING-OP @  0 _DESK-KEYRING-OP !  SWAP
    CASE
        KEYRING-S-OK OF
            CASE
                KRS-UNLOCK OF S" Keyring unlocked" ENDOF
                KRS-SETUP OF S" Keyring set up and unlocked" ENDOF
                KRS-START-OVER OF S" New keyring set up and unlocked" ENDOF
                >R S" Passphrase changed" R>
            ENDCASE
            1600 ASHELL-TOAST
        ENDOF
        KEYRING-S-WRONG OF
            DROP S" Wrong passphrase" 1800 ASHELL-TOAST-WARNING
            _DESK-PM-UNLOCK _DESK-KEYRING-ASK
        ENDOF
        KEYRING-S-CORRUPT OF
            DROP _DESK-KEYRING-DAMAGED$ 2400 ASHELL-TOAST-ERROR
        ENDOF
        KEYRING-S-IO OF
            DROP S" The keyring file could not be read or written" 2400
            ASHELL-TOAST-ERROR
        ENDOF
        >R DROP S" The keyring failed" 2400 ASHELL-TOAST-ERROR R>
    ENDCASE ;

\ Ends a keyring prompt hidden without an answer, wiping what was typed;
\ carries out what the keyring's screen chose once the screen has closed;
\ runs the keyring's derivation a share each tick; and asks for the
\ passphrase when something asked the locked keyring for its key, or for
\ a new one when something asked before any was set up, while the user
\ has no other screen or prompt open.
: _DESK-KEYRING-TICK  ( -- )
    _DESK-KEYRING @ 0= IF EXIT THEN
    _DESK-KEYRING-PROMPT? IF
        _DESK-PROMPT @ ?DUP IF
            DUP PRM-ACTIVE? IF DROP ELSE _DESK-KEYRING-PROMPT-END THEN
        THEN
    THEN
    _DESK-KEYRING-CHOSEN @ ?DUP IF
        _DESK-SCREEN-ID @ IF
            DROP
        ELSE
            0 _DESK-KEYRING-CHOSEN !  _DESK-KEYRING-CARRY-OUT ASHELL-DIRTY! EXIT
        THEN
    THEN
    _DESK-KEYRING-OP @ IF
        _DESK-KEYRING-BUDGET _DESK-KEYRING @ KEYRING-STEP
        DUP KEYRING-S-PENDING = IF DROP _DESK-KEYRING-PROGRESS EXIT THEN
        _DESK-KEYRING-ENDED ASHELL-DIRTY! EXIT
    THEN
    _DESK-KEYRING @ KEYRING-WANTED? 0= IF EXIT THEN
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-ACTIVE? IF EXIT THEN THEN
    _DESK-KEYRING @ KEYRING-STATE@ CASE
        KEYRING-LOCKED OF _DESK-PM-UNLOCK _DESK-KEYRING-ASK ENDOF
        KEYRING-ABSENT OF
            S" Saving a secret needs a keyring: choose its passphrase" 2600
            ASHELL-TOAST
            _DESK-PM-SETUP _DESK-KEYRING-ASK
        ENDOF
        KEYRING-DAMAGED OF
            _DESK-KEYRING @ KEYRING-WANT-CLEAR
            _DESK-KEYRING-DAMAGED$ 2600 ASHELL-TOAST-ERROR
        ENDOF
    ENDCASE ;

\ --- The Bluesky account ---

\ Whether no other screen or prompt is open.
: _DESK-ACCOUNT-FREE?  ( -- flag )
    _DESK-LAUNCHER-ID @ _DESK-SCREEN-ID @ OR IF 0 EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-ACTIVE? 0= ELSE -1 THEN ;

\ Opens the sheet asked for, loading the part first: the tick after the
\ notice was given, so that it is painted before the load.
: _DESK-ACCOUNT-SHOW  ( -- )
    _DESK-ACCOUNT-PART @ 0= IF
        _DESK-ACCOUNT-WANTED @ 1 = IF 2 _DESK-ACCOUNT-WANTED ! EXIT THEN
        _DESK-ACCOUNT-LOAD
        _DESK-ACCOUNT-PART @ 0= IF
            0 _DESK-ACCOUNT-WANTED !
            S" Bluesky sign-in could not be loaded" 2000 ASHELL-TOAST-ERROR
            EXIT
        THEN
    THEN
    0 _DESK-ACCOUNT-WANTED !
    DACP-OPEN _DESK-ACCOUNT-CALL ;

: _DESK-ACCOUNT-TICK  ( -- )
    _DESK-ACCOUNT-WANTED @ IF
        _DESK-ACCOUNT-FREE? IF _DESK-ACCOUNT-SHOW THEN
    THEN
    _DESK-ACCOUNT-PART @ IF DACP-TICK _DESK-ACCOUNT-CALL THEN ;

\ Opens the question before an install, which the applet builder holds
\ until it is answered (install-surface.f).
: _DESK-SHOW-INSTALL-QUESTION  ( -- )
    KIS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    ['] _DESK-LAUNCHER-STYLE R> KIS-BIND
    ASHELL-DIRTY! ;

\ Opens the review of the first request held for it (review-surface.f).
: _DESK-SHOW-REVIEW  ( -- )
    RVS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF EXIT THEN _SL-INST @ >R
    0 _DESK-REVIEW
    DUP _DRV-TITLE-A + @ OVER _DRV-TITLE-U + @
    2 PICK _DRV-ACTION-A + @ 3 PICK _DRV-ACTION-U + @
    4 PICK _DRV-TEXT-A + @ 5 PICK _DRV-TEXT-U + @
    6 ROLL DROP
    ['] _DESK-LAUNCHER-STYLE R> RVS-BIND
    ASHELL-DIRTY! ;

\ Services the open screen, or opens one something asks for: the question
\ before an install first, then the review of a request held for it, then
\ the sandbox's access prompt, then a schedule's approval.  Held requests
\ their askers cancelled go back first, but for one a review shows, which
\ the review's service gives back.
: _DESK-SCREENS-TICK  ( -- )
    _DESK-SCREEN-ID @ IF 1 ELSE 0 THEN _DESK-REVIEWS-SWEEP
    _DESK-SCREEN-ID @ IF _DESK-SCREEN-SERVICE EXIT THEN
    _DESK-LAUNCHER-ID @ IF EXIT THEN
    _DESK-PROMPT @ ?DUP IF PRM-ACTIVE? IF EXIT THEN THEN
    ABUILD-QUESTION@ ABUILD-Q-ASKING = IF _DESK-SHOW-INSTALL-QUESTION EXIT THEN
    _DESK-REVIEW-N IF _DESK-SHOW-REVIEW EXIT THEN
    _DESK-SBOX-READY? IF
        _DESK-SANDBOX @ SBOX-CAPABILITY-ASK ?DUP IF _DESK-SHOW-SBOX-ACCESS EXIT THEN
    THEN
    _DESK-BROKER SBRK-VALID? IF
        _DESK-BROKER SBRK-ASKING DROP ?DUP IF _DESK-SHOW-SCHEDULE-APPROVAL THEN
    THEN ;

\ Launch the first unlaunched hotbar entry.
\ file field = .m64 binary path, desc field = entry word name.
: _DESK-HOTBAR-LAUNCH-NEXT  ( -- )
    _DESK-SHOW-LAUNCHER ;

: _DESK-SHORTCUT?  ( ev -- flag )
    DUP _DESK-EV-TYPE KEY-T-CHAR <> IF DROP 0 EXIT THEN
    DUP _DESK-EV-CODE 32 =
    OVER _DESK-EV-MODS KEY-MOD-CTRL AND 0<> AND IF
        DROP _DESK-SHOW-PROMPT -1 EXIT
    THEN
    DUP _DESK-EV-MODS KEY-MOD-ALT AND IF
        DUP _DESK-EV-CODE DUP 49 >= SWAP 57 <= AND IF
            DUP _DESK-EV-CODE 48 - DESK-FOCUS-ID
            DROP -1 EXIT
        THEN
    THEN
    DUP 9 _DESK-ALT? IF DROP _DESK-CYCLE-FOCUS -1 EXIT THEN
    DUP 109 _DESK-ALT? IF
        DROP _DESK-FOCUS-SA @ ?DUP IF
            _SL-ID @ DESK-MINIMIZE-ID
        THEN -1 EXIT THEN
    DUP 114 _DESK-ALT? IF DROP DESK-RESTORE -1 EXIT THEN
    DUP 102 _DESK-ALT? IF
        DROP _DESK-FULLFRAME @ 0= DESK-FULLFRAME!
        -1 EXIT THEN
    DUP 108 _DESK-ALT? IF DROP DESK-TOGGLE-VH -1 EXIT THEN
    DUP 119 _DESK-ALT? IF
        DROP _DESK-FOCUS-SA @ ?DUP IF
            _SL-ID @ DESK-CLOSE-ID
        THEN -1 EXIT THEN
    DUP 104 _DESK-ALT? IF
        DROP _DESK-SHOW-LAUNCHER -1 EXIT THEN
    DUP 115 _DESK-ALT? IF
        DROP _DESK-SHOW-SBOX-MODULES -1 EXIT THEN
    DUP 112 _DESK-ALT? IF
        DROP _DESK-SHOW-SCHEDULE-PERMISSIONS -1 EXIT THEN
    DUP 116 _DESK-ALT? IF
        DROP _DESK-SHOW-SCRIPTS -1 EXIT THEN
    DUP 107 _DESK-ALT? IF
        DROP _DESK-SHOW-KEYRING -1 EXIT THEN
    DUP 98 _DESK-ALT? IF
        DROP _DESK-ACCOUNT-ASK -1 EXIT THEN
    \ Alt+Q shuts Desk down, which asks first while a scheduled run is in
    \ flight or waiting.
    DUP 113 _DESK-ALT? IF DROP ASHELL-QUIT -1 EXIT THEN
    DUP 97 _DESK-ALT? IF
        DROP _DESK-SHOW-PROMPT -1 EXIT THEN
    DROP 0 ;

\ _DESK-TILE-AT ( row col -- slot | 0 )
\   Compatibility view of the generic host hit test.
: _DESK-TILE-AT  ( row col -- slot | 0 )
    _DESK-HOST AHOST-TILE-AT ;

: _DESK-SHELL-LAUNCH ( entry model -- handled? )
    _DESK-CATALOG @ 0= IF 2DROP FALSE EXIT THEN
    OVER SHME.IDENTITY @ _DESK-CATALOG @ ACAT.GENERATION @ <> IF
        2DROP FALSE EXIT
    THEN
    SHME-ACTION$ _DESK-CATALOG @ ACAT-FIND-ID ?DUP IF
        DUP ACE-ENABLED? OVER ACE-QUARANTINED? 0= AND IF
            _DESK-OPEN-CATALOG-ENTRY DROP ASHELL-DIRTY! TRUE
        ELSE DROP FALSE THEN
    ELSE FALSE THEN ;

\ A press resolves against the taskbar the last paint drew: the shell model
\ that paint built.  A relayout, close or focus change withdraws that model
\ from rich publication, but the screen still shows it until the next
\ paint, so presses keep resolving against it.  Every entry's identity is
\ rechecked against the live host, so a stale entry can never trigger a
\ different action.
VARIABLE _DDT-M
: _DESK-DISPATCH-TASKBAR  ( ev -- handled? )
    DUP ASHELL-MOUSE-BTN KEY-MOUSE-BUTTON KEY-MOUSE-LEFT <> IF DROP 0 EXIT THEN
    _DESK-SHELL-ACTIVE @ DUP _DDT-M ! 0= IF DROP FALSE EXIT THEN
    DUP ASHELL-MOUSE-ROW SWAP ASHELL-MOUSE-COL _DDT-M @ SHM-HIT ?DUP IF
        DUP SHME.KIND @ SHM-K-TASK = IF
            _DESK-SHELL-TASK-SLOT ?DUP IF _SL-ID @ DESK-FOCUS-ID TRUE ELSE FALSE THEN
        ELSE _DDT-M @ _DESK-SHELL-LAUNCH THEN
    ELSE FALSE THEN ;

: _DESK-DISPATCH-MOUSE  ( ev -- handled? )
    DUP _DESK-DISPATCH-TASKBAR IF DROP -1 EXIT THEN
    _DESK-HOST AHOST-DISPATCH-MOUSE ;

\ --- Quiet input ---
\ Once input has been quiet for DESK-SETTLE-QUIET-MS, Desk settles the
\ volumes once (places.f, PLACES-SETTLE): each makes its completed changes
\ durable and writes its journal home, so a power cut while the user is
\ away loses nothing and the next mount has nothing to replay.  The next
\ input makes the following quiet period settle again.  What a settle
\ answers is set aside: a refusal leaves the changes for the next settle
\ or sync, and a failure once a commit or a checkpoint has started faults
\ the volume, which answers the fault to the applet making the next
\ change.
VARIABLE DESK-SETTLE-QUIET-MS
2000 DESK-SETTLE-QUIET-MS !
VARIABLE _DESK-LAST-INPUT
0 _DESK-LAST-INPUT !
VARIABLE _DESK-SETTLED
0 _DESK-SETTLED !

: _DESK-INPUT-NOTE  ( -- )  MS@ _DESK-LAST-INPUT !  0 _DESK-SETTLED ! ;

\ A volume's driver may hold it in safe mode for the rest of the session
\ once a check that only a bug or a dishonest device can fail has found
\ corruption (places.f, PLACES-SAFE-WHY).  After each settle Desk looks,
\ and says it once, beside its own safe mode: the volume's name and the
\ driver's reason.  The notice is built in a heap block sized to its
\ parts, which goes back once it is said, since the toast keeps its own
\ copy; when memory cannot hold the block, a fixed notice says the same
\ without the parts.
10000 CONSTANT _DESK-VOLUME-NOTICE-MS
VARIABLE _DESK-VOLUME-SAID
0 _DESK-VOLUME-SAID !
VARIABLE _DVN-A
VARIABLE _DVN-U
VARIABLE _DVN-WHY-A
VARIABLE _DVN-WHY-U
VARIABLE _DVN-VOL

: _DESK-VOLUME-LEAD$  ( -- a u )  S" Volume " ;
: _DESK-VOLUME-IS$  ( -- a u )  S"  is in safe mode: " ;
: _DESK-VOLUME-TAIL$  ( -- a u )
    S" . Each change now reaches the drive before it returns, and every check runs." ;
: _DESK-VOLUME-SHORT$  ( -- a u )
    S" A volume is in safe mode after a check failed: each change now reaches the drive before it returns." ;
: _DVN+  ( a u -- )  _DVN-A @ _DVN-U @ + SWAP DUP _DVN-U +! MOVE ;

: _DESK-SAY-VOLUME-SAFE  ( -- )
    _DESK-VOLUME-SAID @ IF EXIT THEN
    PLACES-SAFE-WHY DUP 0= IF DROP 2DROP EXIT THEN
    _DVN-VOL ! _DVN-WHY-U ! _DVN-WHY-A !
    -1 _DESK-VOLUME-SAID !
    _DESK-VOLUME-LEAD$ NIP _DVN-VOL @ PVOL-NAME NIP +
    _DESK-VOLUME-IS$ NIP + _DVN-WHY-U @ + _DESK-VOLUME-TAIL$ NIP +
    DUP ALLOCATE IF
        2DROP _DESK-VOLUME-SHORT$ _DESK-VOLUME-NOTICE-MS ASHELL-TOAST-WARNING
        EXIT
    THEN
    _DVN-A ! DROP 0 _DVN-U !
    _DESK-VOLUME-LEAD$ _DVN+  _DVN-VOL @ PVOL-NAME _DVN+
    _DESK-VOLUME-IS$ _DVN+  _DVN-WHY-A @ _DVN-WHY-U @ _DVN+
    _DESK-VOLUME-TAIL$ _DVN+
    _DVN-A @ _DVN-U @ _DESK-VOLUME-NOTICE-MS ASHELL-TOAST-WARNING
    _DVN-A @ FREE ;

: _DESK-SETTLE-TICK  ( -- )
    _DESK-SETTLED @ IF EXIT THEN
    MS@ _DESK-LAST-INPUT @ - DESK-SETTLE-QUIET-MS @ < IF EXIT THEN
    -1 _DESK-SETTLED !  PLACES-SETTLE DROP
    _DESK-SAY-VOLUME-SAFE ;

\ --- Event ---
\
\  Routes events to the focused sub-app.  If the sub-app calls
\  ASHELL-QUIT, we intercept it via ASHELL-QUIT-PENDING? /
\  ASHELL-CANCEL-QUIT, and close that tile instead of shutting
\  down the whole shell.
: DESK-EVENT-CB  ( ev instance -- flag )
    _DESK-USE-STATE
    _DESK-INPUT-NOTE
    _DESK-LAUNCHER-ID @ IF _DESK-LAUNCHER-EVENT _DESK-LAUNCHER-SERVICE EXIT THEN
    _DESK-SCREEN-ID @ IF _DESK-SCREEN-EVENT EXIT THEN
    _DESK-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    DUP ASHELL-MOUSE? IF
        _DESK-DISPATCH-MOUSE EXIT
    THEN
    DUP _DESK-SHORTCUT? IF DROP -1 EXIT THEN
    _DESK-HOST AHOST-DISPATCH-KEY ;

\ --- Tick ---
\ The web listener steps while its connections move, up to eight times a
\ tick, as the request bus pumps up to eight requests.
: _DESK-WEB-PUMP  ( -- )
    8 0 DO _DESK-WEB DWEB-STEP 0= IF LEAVE THEN LOOP ;

: DESK-TICK-CB  ( instance -- )
    _DESK-USE-STATE
    \ Residents tick in the manifest's order, and the broker after them, so
    \ it starts the next run waiting once a handler took the last one's
    \ end.  A resident whose tick changed what Desk shows has it repainted.
    _DESK-RESIDENTS-TICK IF _DESK-MARK-ALL-CHILDREN ASHELL-DIRTY! THEN
    _DESK-BROKER SBRK-TICK
    _DESK-BUS @ ?DUP IF 8 SWAP CBUS-PUMP DROP THEN
    _DESK-XIO-READY? IF _DESK-EXTERNAL-IO XIO-TICK THEN
    _DESK-WEB-PUMP
    _DESK-SBOX-READY? IF _DESK-SANDBOX @ SBOX-CAPABILITY-TICK DROP THEN
    CHIPLET-OBJ-POLL DROP
    CHIPLET-TILE-POLL
    _DESK-KEYRING-TICK
    _DESK-ACCOUNT-TICK
    _DESK-SCREENS-TICK
    _DESK-HOST AHOST-TICK
    _DESK-SETTLE-TICK ;

\ --- Service ---
\ Work due between ticks: the requests applets queued, so that one an
\ input queued reaches its handler before this pass paints, as when one
\ applet hands another a document; pictures the applets are
\ still decoding; and sandbox jobs a worker core finished.  The tick pumps
\ the bus as well, for the requests its own work queues.
: DESK-SERVICE-CB  ( instance -- worked? )
    _DESK-USE-STATE
    _DESK-BUS @ ?DUP IF 8 SWAP CBUS-PUMP 0<> ELSE 0 THEN
    _DESK-HOST AHOST-SERVICE OR
    _DESK-SBOX-READY? IF _DESK-SANDBOX @ SBOX-CAPABILITY-POLL OR THEN
    CHIPLET-TILE-POLL
    CHIPLET-OBJ-POLL OR ;

\ --- Paint ---
\
\  Iterates visible sub-apps, context-switches to each, and calls
\  their UTUI-PAINT + PAINT-XT within their tile region.  Then
\  draws dividers and the taskbar.
VARIABLE _DPC-PAINT-ALL

: DESK-PAINT-CB  ( instance -- )
    _DESK-USE-STATE
    _DESK-SYNC-GEOMETRY
    _DESK-SHELL-BEGIN
    RGN-ROOT
    \ Layer 0: fill tile area with desk background colour.
    _DESK-BG-DIRTY @ DUP _DPC-PAINT-ALL ! IF
        0 _DESK-BG-DIRTY !
        DRW-STYLE-SAVE
        0 _DTH-DESK-BG @ 0 DRW-STYLE!
        32 0 0 _DESK-TB-ROW SCR-W DRW-FILL-RECT
        DRW-STYLE-RESTORE
    THEN
    \ Dividers lie between tiles and under the launcher overlay, which the
    \ host paints last; it repaints over them every frame.
    _DESK-SHELL-DIVIDERS
    _DESK-LAUNCHER-SLOT ?DUP IF -1 SWAP _SL-DIRTY ! THEN
    _DPC-PAINT-ALL @ _DESK-FULLFRAME-ACTIVE?
        _DESK-HOST AHOST-PAINT
    RGN-ROOT
    _DESK-PAINT-TASKBAR
    _DESK-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF
            _DESK-TB-ROW 0 _DESK-TB-H SCR-W 4 PICK PRM-SET-BOUNDS
            WDG-DRAW
        ELSE DROP THEN
    THEN
    _DSM-OK @ IF
        _DSM-M @ DUP _DESK-SHELL-ACTIVE ! _DESK-HOST AHOST-SHELL-MODEL!
    ELSE
        \ The blank taskbar on screen has nothing to press.
        0 _DESK-HOST AHOST-SHELL-MODEL! 0 _DESK-SHELL-ACTIVE !
    THEN
    _DESK-HOST AHOST-SHELL-DRAW-COMPLETE DROP ;

\ --- Close negotiation and shutdown ---
\ A close while a scheduled run is in flight or waiting asks first: Desk
\ defers and asks whether to shut down anyway.  Shut down arms the next
\ close, once, and quits again; Desk's teardown then cancels the runs.  A
\ shutdown that waited on its applications' questions has passed that
\ question already, and the host quits again to go on with it.
: DESK-REQUEST-CLOSE-CB  ( reason instance -- decision )
    SWAP DROP _DESK-USE-STATE
    _DESK-SHUTDOWN-ARMED @ 0 _DESK-SHUTDOWN-ARMED ! 0=
    _DESK-HOST AHOST-SHUTDOWN-PENDING? 0= AND IF
        _DESK-BROKER SBRK-ACTIVE? IF
            _DESK-SHOW-SHUTDOWN-QUESTION APP-CLOSE-D-DEFER EXIT
        THEN
    THEN
    APP-CLOSE-R-HOST-SHUTDOWN _DESK-HOST AHOST-REQUEST-CLOSE-ALL ;

: DESK-QUIESCE-CB  ( instance -- ior )
    _DESK-USE-STATE
    0 _DESK-HOST AHOST-SHELL-MODEL!
    0 _DESK-SHELL-ACTIVE !
    _DESK-HOST AHOST-SHELL-DRAW-COMPLETE DROP
    _DESK-HOST AHOST-QUIESCE-ALL ;

VARIABLE _DSD-IOR

: _DSD-REMEMBER  ( ior -- )
    ?DUP IF
        _DSD-IOR @ 0= IF _DSD-IOR ! ELSE DROP THEN
    THEN ;

: _DSD-INTEROP-FINI  ( -- )
    _DESK-INTEROP-FINI ;

: _DSD-PRACTICE-FINI  ( -- )
    _DESK-PRACTICE-ACTIVATION PACT-UNBIND
    _DESK-PRACTICE-POLICY PRECVFS-CLOSE
    _DESK-PRACTICE-MANIFEST PRECVFS-CLOSE
    _DESK-PRACTICE-BINDINGS PRECVFS-CLOSE
    _DESK-PRACTICE-ACTIVATION PACT-DEACTIVATE ;

: _DSD-HOST-FINI  ( -- )
    _DESK-HOST-DECOMPOSE ;

: DESK-SHUTDOWN-CB  ( instance -- )
    _DESK-USE-STATE
    0 INP-REFUSE-XT !
    0 _DESK-HOST AHOST-SHELL-MODEL!
    0 _DESK-SHELL-ACTIVE !
    _DESK-HOST AHOST-SHELL-DRAW-COMPLETE DROP
    _DESK-SHELL-FREE
    0 _DSD-IOR !
    _DESK-HOST AHOST-DRAIN ?DUP IF THROW THEN
    ['] _DSD-HOST-FINI CATCH DUP _DSD-REMEMBER
    0= IF
        ['] _DSD-INTEROP-FINI CATCH DUP _DSD-REMEMBER
        0= IF
            ['] _DSD-PRACTICE-FINI CATCH _DSD-REMEMBER
        THEN
    THEN
    _DTB-FREE
    _DSD-IOR @ ?DUP IF THROW THEN ;

\ =====================================================================
\  §11 — DESK Descriptor & Entry Point
\ =====================================================================

: _DESK-FILL-COMP-DESC  ( -- )
    DESK-COMP-DESC COMP-DESC-INIT
    S" org.akashic.desk"
    DESK-COMP-DESC COMP.ID-U ! DESK-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    DESK-COMP-DESC COMP.VERSION-U ! DESK-COMP-DESC COMP.VERSION-A !
    _DESK-STATE-SIZE DESK-COMP-DESC COMP.STATE-SIZE ! ;

: _DESK-FILL-DESC  ( -- )
    _DESK-FILL-COMP-DESC
    DESK-DESC APP-DESC-INIT
    DESK-COMP-DESC       DESK-DESC APP.COMP-DESC !
    ['] DESK-INIT-CB     DESK-DESC APP.INIT-XT !
    ['] DESK-EVENT-CB    DESK-DESC APP.EVENT-XT !
    ['] DESK-TICK-CB     DESK-DESC APP.TICK-XT !
    ['] DESK-SERVICE-CB  DESK-DESC APP.SERVICE-XT !
    ['] DESK-PAINT-CB    DESK-DESC APP.PAINT-XT !
    ['] DESK-SHUTDOWN-CB DESK-DESC APP.SHUTDOWN-XT !
    ['] DESK-QUIESCE-CB  DESK-DESC APP.QUIESCE-XT !
    ['] _DESK-USE-STATE  DESK-DESC APP.ACTIVATE-XT !
    ['] DESK-REQUEST-CLOSE-CB DESK-DESC APP.REQUEST-CLOSE-XT !
    0                    DESK-DESC APP.UIDL-A !
    0                    DESK-DESC APP.UIDL-U !
    0                    DESK-DESC APP.WIDTH !
    0                    DESK-DESC APP.HEIGHT !
    S" DESK"  DESK-DESC APP.TITLE-U !
              DESK-DESC APP.TITLE-A ! ;

\ DESK-QUEUE-BUILTIN ( desc flags -- )
\   Installs DESC as one of the image's built-ins before DESK-RUN, with
\   FLAGS as the catalog's flags for a row new to it.  The Practice's
\   manifest decides whether it opens or is offered.  A descriptor queued
\   again keeps its first row; a queue memory cannot hold throws ANS -59
\   (ALLOCATE).
: DESK-QUEUE-BUILTIN  ( desc flags -- )
    _DESK-QUEUE-BUILTIN-RAW ;

\ DESK-QUEUE-COMPONENT ( comp-desc -- )
\   Installs COMP-DESC, the descriptor of a component the image holds that
\   opens no lens, such as the runner of a Practice's scripts, before
\   DESK-RUN.  Desk trusts it as a built-in: the Practice's manifest may
\   run its resident, and its policy may lend it services and name it for
\   scheduled work.  A descriptor queued again is kept once; a queue
\   memory cannot hold throws ANS -59 (ALLOCATE).
: DESK-QUEUE-COMPONENT  ( comp-desc -- )
    _DESK-COMPONENT-COUNT 0 ?DO
        I _DESK-COMPONENT OVER = IF DROP UNLOOP EXIT THEN
    LOOP
    _DESK-COMPONENTS 8 RTAB-RESERVE IF -59 THROW THEN
    _DESK-COMPONENT-COUNT _DESK-COMPONENTS 8 RTAB-INSERT ! ;

\ The caller supplies the whole sandbox policy: a bounded limit record,
\ the number of runs at once, the length of one run slice, the
\ milliseconds each tick may spend running, and the mask of other full
\ cores that run jobs instead (zero runs them on Desk's core).  Desk
\ borrows POLICY until DESK-RUN binds the shared sandbox capability, which
\ copies it.  A zero policy and capacity leave the sandbox off.
: DESK-SANDBOX-CONFIGURE
  ( policy|0 capacity slice-steps allowance-ms workers -- status )
    _DESK-CURRENT-STATE @ IF 2DROP 2DROP DROP SBOX-JOB-S-STATE EXIT THEN
    4 PICK 0= IF
        2DROP DROP NIP IF SBOX-JOB-S-INVALID EXIT THEN
        _DESK-PENDING-SBOX-CLEAR SBOX-JOB-S-OK EXIT
    THEN
    3 PICK SBOX-JOB-SERVICE-MEASURE ?DUP IF
        NIP >R 2DROP 2DROP DROP R> EXIT
    THEN
    DROP
    4 PICK SBOX-LIMITS-BOUNDED? 0= IF
        2DROP 2DROP DROP SBOX-JOB-S-LIMITS EXIT
    THEN
    OVER 0> 0= 3 PICK 0> 0= OR IF
        2DROP 2DROP DROP SBOX-JOB-S-INVALID EXIT
    THEN
    DUP SBOX-JOB-WORKERS-VALID? 0= IF
        2DROP 2DROP DROP SBOX-JOB-S-INVALID EXIT
    THEN
    _DESK-PENDING-SBOX-WORKERS !
    _DESK-PENDING-SBOX-ALLOWANCE ! _DESK-PENDING-SBOX-SLICE !
    _DESK-PENDING-SBOX-CAPACITY ! _DESK-PENDING-SBOX-POLICY !
    SBOX-JOB-S-OK ;

: _DESK-RUN-BODY  ( -- )
    _DESK-FILL-DESC
    DESK-DESC ASHELL-RUN ;

VARIABLE _DRUN-IOR

: DESK-RUN  ( -- )
    ['] _DESK-RUN-BODY CATCH _DRUN-IOR !
    _DESK-PENDING-SBOX-CLEAR
    0 _DSBI-INST !
    0 _DINI-CONTEXT !
    0 _DINI-INST !
    0 _DESK-CURRENT-STATE !
    _DRUN-IOR @ ?DUP IF THROW THEN ;

\ =====================================================================
\  §12 — Guard (Concurrency Safety)
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../../concurrency/guard.f
GUARD _desk-guard

' DESK-LAUNCH       CONSTANT _desk-launch-xt
' DESK-TRY-LAUNCH   CONSTANT _desk-trylaunch-xt
' DESK-CLOSE-ID     CONSTANT _desk-closeid-xt
' DESK-REQUEST-CLOSE-ID CONSTANT _desk-request-closeid-xt
' DESK-FOCUS-ID     CONSTANT _desk-focusid-xt
' DESK-MINIMIZE-ID  CONSTANT _desk-minimizeid-xt
' DESK-RESTORE      CONSTANT _desk-restore-xt
' DESK-FULLFRAME!   CONSTANT _desk-fullframe-xt
' DESK-TOGGLE-VH    CONSTANT _desk-togglevh-xt
' DESK-RELAYOUT     CONSTANT _desk-relayout-xt
' DESK-SLOT-COUNT   CONSTANT _desk-slotcount-xt
' DESK-VCOUNT       CONSTANT _desk-vcount-xt
' DESK-SANDBOX-CONFIGURE CONSTANT _desk-sandbox-configure-xt
' DESK-PRACTICE     CONSTANT _desk-practice-xt
' DESK-CONTEXT      CONSTANT _desk-context-xt
' DESK-RECOVERY?    CONSTANT _desk-recovery-xt
' DESK-PRACTICE-POLICY CONSTANT _desk-ppolicy-xt
' DESK-PRACTICE-MANIFEST CONSTANT _desk-pmanifest-xt
' DESK-CATALOG      CONSTANT _desk-catalog-xt
' DESK-QUEUE-BUILTIN CONSTANT _desk-queuebuiltin-xt
' DESK-PACKAGE-RESOLVER! CONSTANT _desk-package-resolver-xt
' DESK-PACKAGE-RELEASER! CONSTANT _desk-package-releaser-xt
' DESK-HOST-LIFECYCLE! CONSTANT _desk-host-lifecycle-xt
' DESK-RUN          CONSTANT _desk-run-xt

\ Launch and close can invoke arbitrary app code.  These are owner-core
\ lifecycle entries, not metadata critical sections; cross-core producers
\ must post requests to Desk's owner.
: DESK-LAUNCH       _desk-launch-xt EXECUTE ;
: DESK-TRY-LAUNCH   _desk-trylaunch-xt EXECUTE ;
: DESK-CLOSE-ID     _desk-closeid-xt EXECUTE ;
: DESK-REQUEST-CLOSE-ID _desk-request-closeid-xt EXECUTE ;
: DESK-FOCUS-ID     _desk-focusid-xt      _desk-guard WITH-GUARD ;
: DESK-MINIMIZE-ID  _desk-minimizeid-xt   _desk-guard WITH-GUARD ;
: DESK-RESTORE      _desk-restore-xt      _desk-guard WITH-GUARD ;
: DESK-FULLFRAME!   _desk-fullframe-xt    _desk-guard WITH-GUARD ;
: DESK-TOGGLE-VH    _desk-togglevh-xt     _desk-guard WITH-GUARD ;
: DESK-RELAYOUT     _desk-relayout-xt     _desk-guard WITH-GUARD ;
: DESK-SLOT-COUNT   _desk-slotcount-xt    _desk-guard WITH-GUARD ;
: DESK-VCOUNT       _desk-vcount-xt       _desk-guard WITH-GUARD ;
: DESK-SANDBOX-CONFIGURE
    _desk-sandbox-configure-xt _desk-guard WITH-GUARD ;
: DESK-PRACTICE     _desk-practice-xt     _desk-guard WITH-GUARD ;
: DESK-CONTEXT      _desk-context-xt      _desk-guard WITH-GUARD ;
: DESK-RECOVERY?    _desk-recovery-xt     _desk-guard WITH-GUARD ;
: DESK-PRACTICE-POLICY _desk-ppolicy-xt _desk-guard WITH-GUARD ;
: DESK-PRACTICE-MANIFEST _desk-pmanifest-xt _desk-guard WITH-GUARD ;
: DESK-CATALOG      _desk-catalog-xt      _desk-guard WITH-GUARD ;
: DESK-QUEUE-BUILTIN _desk-queuebuiltin-xt _desk-guard WITH-GUARD ;
: DESK-PACKAGE-RESOLVER! _desk-package-resolver-xt _desk-guard WITH-GUARD ;
: DESK-PACKAGE-RELEASER! _desk-package-releaser-xt _desk-guard WITH-GUARD ;
: DESK-HOST-LIFECYCLE!
    _desk-host-lifecycle-xt _desk-guard WITH-GUARD ;
\ Like ASHELL-RUN, DESK-RUN is the owner-core yielding lifecycle driver.
\ Task-aware CATCH may span the loop; a lifetime metadata guard may not,
\ because it would exclude bounded control operations while this task yields.
: DESK-RUN          _desk-run-xt EXECUTE ;
[THEN] [THEN]
