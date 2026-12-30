\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  pad.f -- IDE-class Text Editor Applet (UIDL)
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: PAD- / _PAD-
\  Depends on: akashic-tui-explorer, akashic-tui-tabs,
\              akashic-tui-textarea,
\              akashic-tui-input, akashic-tui-dialog,
\              akashic-tui-app-shell, akashic-tui-app-desc,
\              akashic-tui-uidl-tui, akashic-vfs, akashic-clipboard
\
\  UIDL-based IDE.  UI is declared in pad.uidl and loaded by
\  app-shell.f automatically.  The applet provides:
\    INIT-XT      -- "document ready": find elements, create widgets,
\                    mount explorer+panel, register actions
\    EVENT-XT     -- return 0 (all routing via UIDL + panel widget)
\    SHUTDOWN-XT  -- free all buffers, explorer, textarea
\    PAINT-XT     -- 0 (UTUI-PAINT handles everything)
\
\  Features:
\   - Multi-buffer editing (up to 16 open files)
\   - Canonical tab bar nested in the mounted editor panel
\   - File explorer sidebar (EXPL-* widget on <region id=sidebar>)
\   - Line numbers (gutter callback)
\   - Undo / redo per buffer (TXTA-BIND-UNDO / TXTA-BIND-GB)
\   - Clipboard (copy / cut / paste via clipboard.f)
\   - File I/O: new, open, save, save-as via VFS
\   - Trusted-local applet Build & Install via a project manifest
\   - Toggle sidebar / output panels (split ratio manipulation)
\   - Current/open-buffer find, F3 navigation, replace, and go-to commands
\   - Retained checked-build diagnostics with F4 source navigation
\   - TOML theme colours, including a colour for each meaning of text
\   - Forth and Markdown highlighting chosen by file name
\   - Ctrl and a click on a Markdown link opens the file it names
\   - Status bar: filename+dirty, Ln/Col, encoding, tab count
\   - pad.document.create: a new file in a writable place, written once,
\     never over a file, and opened, a reviewed operation a Practice may
\     grant (S24)
\
\  Entry:  PAD-ENTRY ( desc -- )   for desk/app-loader launch
\          PAD-RUN   ( -- )        standalone execution
\ =================================================================

PROVIDED akashic-tui-pad

\ =====================================================================
\  S1 -- Dependencies
\ =====================================================================

REQUIRE ../../widgets/explorer.f
REQUIRE ../../widgets/tabs.f
REQUIRE ../../widgets/textarea.f
REQUIRE ../../widgets/input.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../app-builder.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widget.f
REQUIRE ../../../utils/fs/vfs.f
REQUIRE ../../../utils/fs/vfs-replace.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/fs/vfs-publish-new.f
REQUIRE ../../../utils/fs/link-path.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/clipboard.f
REQUIRE ../../../utils/toml.f
REQUIRE ../../color.f
REQUIRE ../../style-palette.f
REQUIRE ../../../text/gap-buf.f
REQUIRE ../../../text/syntax.f
REQUIRE ../../../text/undo.f
REQUIRE ../../../text/search.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../utils/fs/held-files.f
REQUIRE ../../../interop/lens-binding.f
REQUIRE ../../../interop/resource-session.f
REQUIRE ../../../interop/resource-owners.f
REQUIRE ../../../interop/exact-version.f
REQUIRE ../../../text/grapheme.f

\ =====================================================================
\  S2 -- Constants
\ =====================================================================

\ A buffer's first room; its gap buffer grows on the heap with its text,
\ so only memory bounds a document.
4096 CONSTANT _PAD-BUF-ROOM
\ A document's path in its place, as long as the resource form carries.
IRES-VFS-PATH-MAX CONSTANT _PAD-FNAME-CAP  \ path capacity per slot
_PAD-FNAME-CAP 1+ CONSTANT _PAD-TAB-LABEL-CAP \ filename + dirty marker
  128 CONSTANT _PAD-STATUS-CAP    \ status scratch
   16 CONSTANT _PAD-MAX-BUFS      \ max open buffers
    4 CONSTANT _PAD-GUTTER-W      \ compact line-number gutter
    4 CONSTANT _PAD-TAB-W         \ editor indentation columns
   64 CONSTANT _PAD-DUMMY-CAP     \ minimal buffer for TXTA-NEW

0 CONSTANT _PAD-PRM-NONE
1 CONSTANT _PAD-PRM-OPEN
2 CONSTANT _PAD-PRM-SAVE-AS
3 CONSTANT _PAD-PRM-FIND
4 CONSTANT _PAD-PRM-GOTO-LINE
5 CONSTANT _PAD-PRM-REPLACE-FIND
6 CONSTANT _PAD-PRM-REPLACE-WITH
7 CONSTANT _PAD-PRM-FIND-OPEN

0 CONSTANT _PAD-SEARCH-CURRENT
1 CONSTANT _PAD-SEARCH-OPEN

-8  CONSTANT _PAD-E-SHARED-UNAVAILABLE
-9  CONSTANT _PAD-E-STALE
-10 CONSTANT _PAD-E-SHARED-FAILED
-11 CONSTANT _PAD-E-HELD             \ the file keeps a document its owner writes
-12 CONSTANT _PAD-E-READ-ONLY-PLACE
-13 CONSTANT _PAD-E-NO-PLACE        \ a bare path, and no documents place
-14 CONSTANT _PAD-E-NOMEM           \ memory cannot hold what the save needs
-15 CONSTANT _PAD-E-OWNER-UNAVAILABLE \ no owner of the document answers
-16 CONSTANT _PAD-E-DOCUMENT-FAILED  \ its owner refused or failed the call

\ Buffer entry struct offsets (11 cells = 88 bytes)
 0 CONSTANT _PBE-FLAGS      \ 0=free, -1=in-use
 8 CONSTANT _PBE-GB         \ gap-buffer handle
16 CONSTANT _PBE-UNDO       \ undo handle
24 CONSTANT _PBE-FNAME-A    \ -> filename buffer (pre-allocated)
32 CONSTANT _PBE-FNAME-L    \ filename length
40 CONSTANT _PBE-DIRTY      \ per-buffer dirty flag
48 CONSTANT _PBE-CURSOR     \ saved cursor byte-offset
56 CONSTANT _PBE-SCROLL-Y   \ saved scroll-y
64 CONSTANT _PBE-SEL-ANC    \ saved selection anchor
72 CONSTANT _PBE-INODE      \ VFS inode (0 = untitled)
80 CONSTANT _PBE-RESERVED
88 CONSTANT _PBE-PLACE      \ the document's place (0 = untitled or shared)
96 CONSTANT _PBE-DOC        \ a document another owner keeps: its block, or 0
104 CONSTANT _PAD-BUF-ENTRY-SIZE

\ ---------------------------------------------------------------------
\ A document another owner keeps, in a tab: the tab's block
\ ---------------------------------------------------------------------
\ The block, on the heap while the tab is open, holds the owner's
\ acquisition and Pad's client of the document, the exact version the
\ tab's text was read at or last saved as, and, for a tab opened for a
\ destination, the destination's profile, the counts against it and how
\ a post of the document goes (section S11c).

: _PDS-FIELD  ( offset size "name" -- offset' )
    OVER CONSTANT + ;
0
RACQ-RESULT-SIZE _PDS-FIELD _PDS-ACQ
LBIND-SIZE       _PDS-FIELD _PDS-BIND
RCLI-SIZE        _PDS-FIELD _PDS-CLIENT
QLOC-SIZE        _PDS-FIELD _PDS-LOC       \ the exact version the text is at
QLOC-SIZE        _PDS-FIELD _PDS-DEST      \ the destination's locator
QLOC-SIZE        _PDS-FIELD _PDS-DELIVERY  \ the post's delivery, as its owner names it
8 _PDS-FIELD _PDS-ATTACHED   \ the acquisition holds the document
8 _PDS-FIELD _PDS-REQ        \ the request for the owner's calls
8 _PDS-FIELD _PDS-STALE      \ the document's text changed elsewhere
8 _PDS-FIELD _PDS-PROFILE    \ the tab was opened for a destination
8 _PDS-FIELD _PDS-LABEL-A    \ the destination's label, a copy
8 _PDS-FIELD _PDS-LABEL-U
8 _PDS-FIELD _PDS-GMAX       \ the characters the destination takes
8 _PDS-FIELD _PDS-BMAX       \ and its bytes
8 _PDS-FIELD _PDS-COUNT      \ the text's characters
8 _PDS-FIELD _PDS-BYTES      \ and bytes
8 _PDS-FIELD _PDS-LIMIT-AT   \ where the text passes a limit, or -1
8 _PDS-FIELD _PDS-PHASE      \ how a post goes
8 _PDS-FIELD _PDS-SEND-REQ   \ the post's request in flight, or 0
8 _PDS-FIELD _PDS-DONE       \ that request has completed
8 _PDS-FIELD _PDS-POLL-AT    \ when to ask after the delivery next
8 _PDS-FIELD _PDS-NOTE-A     \ what the tab says of its post
8 _PDS-FIELD _PDS-NOTE-U
8 _PDS-FIELD _PDS-KEPT-A     \ a note made of the owner's words, on the heap
8 _PDS-FIELD _PDS-KEPT-U
8 _PDS-FIELD _PDS-NEXT       \ the next block whose release is due, its tab closed
CONSTANT _PDS-SIZE

\ How a post goes: none asked; asked, which Desk reviews with the person
\ before the destination's owner takes it; following the delivery the
\ owner took.
0 CONSTANT _PDS-P-NONE
1 CONSTANT _PDS-P-SENDING
2 CONSTANT _PDS-P-FOLLOW

: _PDS.ACQ       ( block -- a ) _PDS-ACQ + ;
: _PDS.BIND      ( block -- a ) _PDS-BIND + ;
: _PDS.CLIENT    ( block -- a ) _PDS-CLIENT + ;
: _PDS.LOC       ( block -- a ) _PDS-LOC + ;
: _PDS.DEST      ( block -- a ) _PDS-DEST + ;
: _PDS.DELIVERY  ( block -- a ) _PDS-DELIVERY + ;
: _PDS.ATTACHED  ( block -- a ) _PDS-ATTACHED + ;
: _PDS.REQ       ( block -- a ) _PDS-REQ + ;
: _PDS.STALE     ( block -- a ) _PDS-STALE + ;
: _PDS.PROFILE   ( block -- a ) _PDS-PROFILE + ;
: _PDS.LABEL-A   ( block -- a ) _PDS-LABEL-A + ;
: _PDS.LABEL-U   ( block -- a ) _PDS-LABEL-U + ;
: _PDS.GMAX      ( block -- a ) _PDS-GMAX + ;
: _PDS.BMAX      ( block -- a ) _PDS-BMAX + ;
: _PDS.COUNT     ( block -- a ) _PDS-COUNT + ;
: _PDS.BYTES     ( block -- a ) _PDS-BYTES + ;
: _PDS.LIMIT-AT  ( block -- a ) _PDS-LIMIT-AT + ;
: _PDS.PHASE     ( block -- a ) _PDS-PHASE + ;
: _PDS.SEND-REQ  ( block -- a ) _PDS-SEND-REQ + ;
: _PDS.DONE      ( block -- a ) _PDS-DONE + ;
: _PDS.POLL-AT   ( block -- a ) _PDS-POLL-AT + ;
: _PDS.NOTE-A    ( block -- a ) _PDS-NOTE-A + ;
: _PDS.NOTE-U    ( block -- a ) _PDS-NOTE-U + ;
: _PDS.KEPT-A    ( block -- a ) _PDS-KEPT-A + ;
: _PDS.KEPT-U    ( block -- a ) _PDS-KEPT-U + ;
: _PDS.NEXT      ( block -- a ) _PDS-NEXT + ;
: _PDS-LABEL$  ( block -- a u ) DUP _PDS.LABEL-A @ SWAP _PDS.LABEL-U @ ;
: _PDS-NOTE$   ( block -- a u ) DUP _PDS.NOTE-A @ SWAP _PDS.NOTE-U @ ;
\ The note the tab made of the owner's words, wiped and freed.
: _PDS-NOTE-UNKEEP  ( block -- )
    DUP _PDS.KEPT-A @ ?DUP IF
        DUP 2 PICK _PDS.KEPT-U @ 0 FILL FREE
    THEN
    0 OVER _PDS.KEPT-A ! 0 SWAP _PDS.KEPT-U ! ;
\ What the tab says of its post: a string constant.
: _PDS-NOTE!   ( a u block -- )
    DUP _PDS-NOTE-UNKEEP TUCK _PDS.NOTE-U ! _PDS.NOTE-A ! ;
VARIABLE _PDN-PA
VARIABLE _PDN-PU
VARIABLE _PDN-TA
VARIABLE _PDN-TU
\ Or PREFIX then TEXT, words of the destination's owner, which the tab
\ keeps on the heap: false, the note as it was, when memory cannot.
: _PDS-NOTE-KEEP  ( prefix-a prefix-u text-a text-u block -- ok? )
    >R _PDN-TU ! _PDN-TA ! _PDN-PU ! _PDN-PA !
    _PDN-PU @ _PDN-TU @ + DUP 1 MAX ALLOCATE IF 2DROP R> DROP 0 EXIT THEN
    _PDN-PA @ OVER _PDN-PU @ MOVE
    _PDN-TA @ OVER _PDN-PU @ + _PDN-TU @ MOVE
    R@ _PDS-NOTE-UNKEEP
    DUP R@ _PDS.KEPT-A ! OVER R@ _PDS.KEPT-U !
    R@ _PDS.NOTE-A ! R> _PDS.NOTE-U ! -1 ;

\ Defined with the tab's section below.
DEFER _PAD-DOC-RELEASE  ( block -- )
DEFER _PAD-DOC-RECOUNT  ( -- )

\ =====================================================================
\  S3 -- UIDL File Path
\ =====================================================================
\
\  The UI layout lives in pad.uidl alongside this file on the VFS.
\  PAD-ENTRY sets APP.UIDL-FILE-A/U in the descriptor.
\
\  Layout (see pad.uidl):
\    uidl (stack)
\      menubar#mbar
\      split#main-split (ratio=25)
\        scroll#sidebar-scroll > region#sidebar       (EXPL widget)
\        split#eo-split (ratio=100 until there is output)
\          region#editor-area                          (panel widget)
\          scroll#output-scroll > textarea#output
\      status#sbar > label * 4

\ =====================================================================
\  S4 -- Module State
\ =====================================================================

VARIABLE _PAD-CURRENT-STATE
VARIABLE _PAD-CURRENT-INSTANCE
0 _PAD-CURRENT-STATE !
0 _PAD-CURRENT-INSTANCE !
CMP-LAYOUT-BEGIN

\ ---- UIDL element handles ----
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-MBAR
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-MAIN-SPLIT
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SIDEBAR-SCROLL
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SIDEBAR
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-EO-SPLIT
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-EDITOR-AREA
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-EDITOR-TABS
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-EDITOR-TEXT
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-OUTPUT-SCROLL
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-OUTPUT
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR-FILE
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR-POS
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR-ENC
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR-TABS
_PAD-CURRENT-STATE CMP-CELL: _PAD-E-SBAR-COUNT

\ ---- Widget handles ----
_PAD-CURRENT-STATE CMP-CELL: _PAD-EXPL
_PAD-CURRENT-STATE CMP-CELL: _PAD-TABS
_PAD-CURRENT-STATE CMP-CELL: _PAD-TXTA
_PAD-CURRENT-STATE CMP-CELL: _PAD-OUT-TXTA
\ The output panel's text, in a gap buffer of Pad's own that the panel's
\ text area shows, and whether an append was refused for want of memory.
_PAD-CURRENT-STATE CMP-CELL: _PAD-OUT-GB
_PAD-CURRENT-STATE CMP-CELL: _PAD-OUTPUT-SHORT
_PAD-CURRENT-STATE CMP-CELL: _PAD-PROMPT
_PAD-CURRENT-STATE CMP-CELL: _PAD-PROMPT-RGN
_PAD-CURRENT-STATE CMP-CELL: _PAD-PROMPT-MODE
\ The text to replace, kept on the heap while the replacement is asked.
_PAD-CURRENT-STATE CMP-CELL: _PAD-REPLACE-FIND-A
_PAD-CURRENT-STATE CMP-CELL: _PAD-REPLACE-FIND-U

\ ---- Persistent search/navigation state ----
\ The text searched for, kept on the heap as long as it is.
_PAD-CURRENT-STATE CMP-CELL: _PAD-SEARCH-QUERY-A
_PAD-CURRENT-STATE CMP-CELL: _PAD-SEARCH-QUERY-U
_PAD-CURRENT-STATE CMP-CELL: _PAD-SEARCH-SCOPE
_PAD-CURRENT-STATE CMP-CELL: _PAD-SEARCH-BUF
_PAD-CURRENT-STATE CMP-CELL: _PAD-SEARCH-POS

\ ---- Most recent build diagnostic ----
_PAD-CURRENT-STATE _PAD-FNAME-CAP CMP-FIELD: _PAD-DIAG-PATH
_PAD-CURRENT-STATE CMP-CELL: _PAD-DIAG-PATH-U
_PAD-CURRENT-STATE CMP-CELL: _PAD-DIAG-LINE
_PAD-CURRENT-STATE CMP-CELL: _PAD-DIAG-COLUMN
_PAD-CURRENT-STATE CMP-CELL: _PAD-DIAG-VALID

\ ---- Buffer table ----
_PAD-CURRENT-STATE _PAD-MAX-BUFS _PAD-BUF-ENTRY-SIZE * CMP-FIELD: _PAD-BUFS
_PAD-CURRENT-STATE _PAD-MAX-BUFS _PAD-FNAME-CAP * CMP-FIELD: _PAD-FNAMES
_PAD-CURRENT-STATE _PAD-MAX-BUFS CELLS CMP-FIELD: _PAD-TAB-SLOTS
_PAD-CURRENT-STATE _PAD-MAX-BUFS _PAD-TAB-LABEL-CAP *
    CMP-FIELD: _PAD-TAB-LABELS

_PAD-CURRENT-STATE CMP-CELL: _PAD-ACTIVE
_PAD-CURRENT-STATE CMP-CELL: _PAD-BUF-CNT
\ Set when the user agreed to discard unsaved changes and close, so the
\ close Pad then asks for goes ahead.
_PAD-CURRENT-STATE CMP-CELL: _PAD-DISCARD-ARMED
\ A Build & Install this instance asked the applet builder to allow: the
\ project's path, a copy, and its place, until the answer comes.
_PAD-CURRENT-STATE CMP-CELL: _PAD-BUILD-ASKED
_PAD-CURRENT-STATE CMP-CELL: _PAD-BUILD-PLACE
_PAD-CURRENT-STATE CMP-CELL: _PAD-BUILD-PATH-U
_PAD-CURRENT-STATE MFT-PATH-MAX CMP-FIELD: _PAD-BUILD-PATH

\ ---- Textarea allocation buffer (GB is always bound, so minimal) ----
_PAD-CURRENT-STATE _PAD-DUMMY-CAP CMP-FIELD: _PAD-DUMMY-BUF

\ ---- VFS ----
\ A document is a place of this instance's set and a path in it.  The
\ replacement descriptor works on one volume at a time: it is pointed at
\ a document's volume, with the document's path there, each time one is
\ read or written (_PAD-DERIVE).
_PAD-CURRENT-STATE CMP-CELL: _PAD-SET        \ the place set
_PAD-CURRENT-STATE CMP-CELL: _PAD-IO-PLACE   \ place of the path in hand
_PAD-CURRENT-STATE CMP-CELL: _PAD-PATH-PLACE \ place the next path names
_PAD-CURRENT-STATE CMP-CELL: _PAD-TYPED-PATH \ the next path is one a person typed
_PAD-CURRENT-STATE VREPL-SIZE CMP-FIELD: _PAD-REPL

\ ---- Activation-local shared Daybook session ----
\ Service pointers and capability descriptors are borrowed from Desk.  Stable
\ identity and revision state are copied into the Pad instance allocation.
_PAD-CURRENT-STATE RSES-SIZE CMP-FIELD: _PAD-RESOURCE-SESSION
_PAD-CURRENT-STATE CMP-CELL: _PAD-SHARED-SNAPSHOT-A
_PAD-CURRENT-STATE CMP-CELL: _PAD-SHARED-SNAPSHOT-U
_PAD-CURRENT-STATE CMP-CELL: _PAD-SHARED-STALE

\ ---- Toggle state ----
_PAD-CURRENT-STATE CMP-CELL: _PAD-SIDEBAR-VIS
_PAD-CURRENT-STATE CMP-CELL: _PAD-OUTPUT-VIS
_PAD-CURRENT-STATE CMP-CELL: _PAD-SHOW-HIDDEN

\ ---- Status bar scratch ----
_PAD-CURRENT-STATE _PAD-STATUS-CAP CMP-FIELD: _PAD-STXT
_PAD-CURRENT-STATE CMP-CELL: _PAD-STXT-L

\ ---- Path scratch for inode-to-path ----
_PAD-CURRENT-STATE IRES-VFS-PATH-MAX CMP-FIELD: _PAD-PATH-BUF

\ ---- The path a followed link names ----
_PAD-CURRENT-STATE IRES-VFS-PATH-MAX CMP-FIELD: _PAD-LINK-BUF

\ =====================================================================
\  S4b -- Theme
\ =====================================================================

_PAD-CURRENT-STATE CMP-CELL: _PTH-EDITOR-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-EDITOR-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-MENU-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-MENU-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-STATUS-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-STATUS-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-SCROLL-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-SCROLL-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-SIDEBAR-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-SIDEBAR-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-TABS-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-TABS-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-OUTPUT-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-OUTPUT-BG
_PAD-CURRENT-STATE CMP-CELL: _PTH-GUTTER-FG
_PAD-CURRENT-STATE CMP-CELL: _PTH-GUTTER-BG
\ How the editor draws each meaning of text in CELL.
_PAD-CURRENT-STATE SPAL-SIZE CMP-FIELD: _PAD-PALETTE

: _PAD-THEME-DEFAULTS  ( -- )
    253 _PTH-EDITOR-FG !   234 _PTH-EDITOR-BG !
    255 _PTH-MENU-FG   !    60 _PTH-MENU-BG   !
     15 _PTH-STATUS-FG !    24 _PTH-STATUS-BG !
     68 _PTH-SCROLL-FG !   234 _PTH-SCROLL-BG !
    251 _PTH-SIDEBAR-FG !  236 _PTH-SIDEBAR-BG !
    255 _PTH-TABS-FG    !   60 _PTH-TABS-BG    !
    248 _PTH-OUTPUT-FG  !  233 _PTH-OUTPUT-BG  !
    243 _PTH-GUTTER-FG  !  235 _PTH-GUTTER-BG  !
    _PAD-PALETTE SPAL-INIT ;
: _PTH-TRY  ( tbl-a tbl-l key-a key-l var -- )
    >R TOML-KEY?
    IF   TOML-GET-INT R> !
    ELSE 2DROP R> DROP
    THEN ;

\ _PTH-SYN ( tbl-a tbl-l key-a key-l meaning -- )
\   A theme colour for one meaning of text; its attributes stay.
: _PTH-SYN  ( tbl-a tbl-l key-a key-l meaning -- )
    >R TOML-KEY? IF
        TOML-GET-INT R@ _PAD-PALETTE SPAL-ATTRS@ R> _PAD-PALETTE SPAL-SET
    ELSE 2DROP R> DROP THEN ;

: _PAD-LOAD-THEME  ( toml-a toml-l -- )
    S" pad.theme" TOML-FIND-TABLE?
    0= IF 2DROP EXIT THEN
    2DUP S" editor-fg"     _PTH-EDITOR-FG   _PTH-TRY
    2DUP S" editor-bg"     _PTH-EDITOR-BG   _PTH-TRY
    2DUP S" menubar-fg"    _PTH-MENU-FG     _PTH-TRY
    2DUP S" menubar-bg"    _PTH-MENU-BG     _PTH-TRY
    2DUP S" status-fg"     _PTH-STATUS-FG   _PTH-TRY
    2DUP S" status-bg"     _PTH-STATUS-BG   _PTH-TRY
    2DUP S" scroll-fg"     _PTH-SCROLL-FG   _PTH-TRY
    2DUP S" scroll-bg"     _PTH-SCROLL-BG   _PTH-TRY
    2DUP S" sidebar-fg"    _PTH-SIDEBAR-FG  _PTH-TRY
    2DUP S" sidebar-bg"    _PTH-SIDEBAR-BG  _PTH-TRY
    2DUP S" tabs-fg"       _PTH-TABS-FG     _PTH-TRY
    2DUP S" tabs-bg"       _PTH-TABS-BG     _PTH-TRY
    2DUP S" output-fg"     _PTH-OUTPUT-FG   _PTH-TRY
    2DUP S" output-bg"     _PTH-OUTPUT-BG   _PTH-TRY
    2DUP S" gutter-fg"     _PTH-GUTTER-FG   _PTH-TRY
    2DUP S" gutter-bg"     _PTH-GUTTER-BG   _PTH-TRY
    2DUP S" keyword-fg"    TSTY-KEYWORD     _PTH-SYN
    2DUP S" comment-fg"    TSTY-COMMENT     _PTH-SYN
    2DUP S" string-fg"     TSTY-STRING      _PTH-SYN
    2DUP S" number-fg"     TSTY-NUMBER      _PTH-SYN
    2DUP S" heading-fg"    TSTY-HEADING     _PTH-SYN
    2DUP S" emphasis-fg"   TSTY-EMPHASIS    _PTH-SYN
    2DUP S" strong-fg"     TSTY-STRONG      _PTH-SYN
    2DUP S" code-fg"       TSTY-CODE        _PTH-SYN
    2DUP S" link-fg"       TSTY-LINK        _PTH-SYN
         S" error-fg"      TSTY-ERROR       _PTH-SYN ;

_PAD-CURRENT-STATE CMP-CELL: _PAD-CFG-A
_PAD-CURRENT-STATE CMP-CELL: _PAD-CFG-L
_PAD-CURRENT-STATE CMP-CELL: _PAD-CFG-FD

CMP-LAYOUT-SIZE CONSTANT _PAD-STATE-SIZE

\ Private compatibility accessors leave Pad's editor-specific paths legible;
\ RSES owns the retained service, exact-binding, candidate, and request plumbing.
: _PAD-RESOURCE-MODE          ( -- a ) _PAD-RESOURCE-SESSION RSES.MODE ;
: _PAD-SHARED-REF             ( -- ref ) _PAD-RESOURCE-SESSION RSES.REF ;
: _PAD-SHARED-BIND            ( -- bind ) _PAD-RESOURCE-SESSION RSES.BIND ;
: _PAD-SHARED-CANDIDATE-REF   ( -- ref ) _PAD-RESOURCE-SESSION RSES.CANDIDATE-REF ;
: _PAD-SHARED-CANDIDATE-BIND  ( -- bind ) _PAD-RESOURCE-SESSION RSES.CANDIDATE-BIND ;
: _PAD-SHARED-REQUEST         ( -- a ) _PAD-RESOURCE-SESSION RSES.REQUEST ;

VARIABLE _PAD-SHARED-ADVANCE-XT
' LBIND-ADVANCE _PAD-SHARED-ADVANCE-XT !
VARIABLE _PAD-SHARED-COMMIT-XT
' RSES-CANDIDATE-COMMIT _PAD-SHARED-COMMIT-XT !

: _PAD-SHARED-ADVANCE  ( request context binding -- status )
    _PAD-SHARED-ADVANCE-XT @ EXECUTE ;

: _PAD-SHARED-COMMIT  ( -- status )
    _PAD-RESOURCE-SESSION _PAD-SHARED-COMMIT-XT @ EXECUTE ;

: _PAD-ACTIVATE  ( instance -- )
    DUP _PAD-CURRENT-INSTANCE !
    CINST-STATE _PAD-CURRENT-STATE ! ;

\ The service that lends the shared document Pad's session edits.
: _PAD-SHARED-SERVICE$  ( -- a u )  S" org.akashic.resource.daybook" ;

: _PAD-SHARED-INIT  ( -- )
    0 _PAD-SHARED-SNAPSHOT-A !
    0 _PAD-SHARED-SNAPSHOT-U ! 0 _PAD-SHARED-STALE !
    _PAD-SHARED-CANDIDATE-REF RREF-INIT
    _PAD-SHARED-CANDIDATE-BIND LBIND-INIT
    _PAD-SHARED-SERVICE$ _PAD-CURRENT-INSTANCE @
        _PAD-RESOURCE-SESSION RSES-INIT DROP
    ['] _PAD-SHARED-ADVANCE _PAD-RESOURCE-SESSION RSES.ADVANCE-XT ! ;

: _PAD-SHARED-DETACH-BUFFER  ( -- )
    _PAD-SHARED-BIND LBIND-CLEAR
    _PAD-SHARED-REF RREF-INIT
    RSES-M-STALE _PAD-RESOURCE-MODE !
    0 _PAD-SHARED-STALE ! ;

: _PAD-SHARED-FINI  ( -- )
    _PAD-SHARED-CANDIDATE-BIND LBIND-CLEAR
    _PAD-SHARED-CANDIDATE-REF RREF-INIT
    0 _PAD-SHARED-SNAPSHOT-A ! 0 _PAD-SHARED-SNAPSHOT-U !
    0 _PAD-SHARED-STALE !
    \ Desk frees applet component state after this callback returns, so a
    \ retryable pool release must complete while the embedded token is live.
    BEGIN
        _PAD-RESOURCE-SESSION RSES-FINI
        DUP RSES-S-RELEASE =
    WHILE
        DROP YIELD?
    REPEAT
    RSES-S-OK <> IF RSES-S-INVALID THROW THEN ;

: _PAD-LOAD-CONFIG  ( -- )
    \ pad.toml is a shipped file, read from the set's origin whole into a
    \ block of its size, which is freed once the theme is read from it.
    S" tui/applets/pad/pad.toml" VFS-FF-READ
        _PAD-SET @ PLSET-ORIGIN PLACE-OPEN
    IF DROP EXIT THEN
    _PAD-CFG-FD !
    _PAD-CFG-FD @ VFS-SIZE DUP _PAD-CFG-L !
    0= IF _PAD-CFG-FD @ VFS-CLOSE EXIT THEN
    \ A launch memory cannot finish throws ANS -59 (ALLOCATE), which the
    \ host's launch rolls back and Desk reports.
    _PAD-CFG-L @ ALLOCATE IF
        DROP _PAD-CFG-FD @ VFS-CLOSE -59 THROW
    THEN _PAD-CFG-A !
    _PAD-CFG-A @ _PAD-CFG-L @ _PAD-CFG-FD @ VFS-READ-EXACT 0= IF
        _PAD-CFG-A @ _PAD-CFG-L @ _PAD-LOAD-THEME
    THEN
    _PAD-CFG-FD @ VFS-CLOSE
    _PAD-CFG-A @ FREE  0 _PAD-CFG-A !  0 _PAD-CFG-L ! ;

: _PAD-THEME-ELEM  ( fg bg elem -- )
    _UTUI-SIDECAR >R
    0 _UTUI-PACK-STYLE R> _UTUI-SC-STYLE! ;

: _PAD-APPLY-THEME  ( -- )
    _PTH-MENU-FG    @ _PTH-MENU-BG    @ _PAD-E-MBAR           @ _PAD-THEME-ELEM
    _PTH-STATUS-FG  @ _PTH-STATUS-BG  @ _PAD-E-SBAR            @ _PAD-THEME-ELEM
    _PTH-SCROLL-FG  @ _PTH-SCROLL-BG  @ _PAD-E-SIDEBAR-SCROLL  @ _PAD-THEME-ELEM
    _PTH-SIDEBAR-FG @ _PTH-SIDEBAR-BG @ _PAD-E-SIDEBAR         @ _PAD-THEME-ELEM
    _PTH-SCROLL-FG  @ _PTH-SCROLL-BG  @ _PAD-E-OUTPUT-SCROLL   @ _PAD-THEME-ELEM
    _PTH-OUTPUT-FG  @ _PTH-OUTPUT-BG  @ _PAD-E-OUTPUT           @ _PAD-THEME-ELEM
    _PTH-EDITOR-FG  @ _PTH-EDITOR-BG  @ _PAD-E-EDITOR-AREA     @ _PAD-THEME-ELEM
    _PTH-TABS-FG    @ _PTH-TABS-BG    @ _PAD-E-EDITOR-TABS     @ _PAD-THEME-ELEM
    _PTH-EDITOR-FG  @ _PTH-EDITOR-BG  @ _PAD-E-EDITOR-TEXT     @ _PAD-THEME-ELEM ;

\ =====================================================================
\  S5 -- Buffer Table Helpers
\ =====================================================================

: _PAD-BUF-ENTRY  ( index -- addr )
    _PAD-BUF-ENTRY-SIZE * _PAD-BUFS + ;

\ The active tab's document another owner keeps: its block, or 0.
: _PAD-ACTIVE-DOC  ( -- block | 0 )
    _PAD-ACTIVE @ DUP 0< IF DROP 0 EXIT THEN
    _PAD-BUF-ENTRY _PBE-DOC + @ ;

\ _PAD-UNKEEP ( a-cell u-cell -- )
\   Wipe and free the text A-CELL and U-CELL keep, if any; both become 0.
: _PAD-UNKEEP  ( a-cell u-cell -- )
    OVER @ ?DUP IF DUP 2 PICK @ 0 FILL FREE THEN
    0 SWAP !  0 SWAP ! ;

: _PAD-BUF-FNAME  ( index -- c-addr )
    _PAD-FNAME-CAP * _PAD-FNAMES + ;

: _PAD-TAB-SLOT!  ( slot ordinal -- )
    CELLS _PAD-TAB-SLOTS + ! ;

: _PAD-TAB-SLOT@  ( ordinal -- slot )
    CELLS _PAD-TAB-SLOTS + @ ;

: _PAD-TAB-LABEL  ( slot -- c-addr )
    _PAD-TAB-LABEL-CAP * _PAD-TAB-LABELS + ;

: _PAD-INIT-BUF-TABLE  ( -- )
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PAD-BUF-ENTRY-SIZE 0 FILL
        I _PAD-BUF-FNAME I _PAD-BUF-ENTRY _PBE-FNAME-A + !
        -1 I _PAD-TAB-SLOT!
    LOOP
    -1 _PAD-ACTIVE !
    0 _PAD-BUF-CNT ! ;

: _PAD-ALLOC-SLOT  ( -- index | -1 )
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-FLAGS + @ 0= IF
            I UNLOOP EXIT
        THEN
    LOOP -1 ;

\ Label for buffer tab: basename or "Untitled", with dirty indicator
: _PAD-BUF-LABEL  ( index -- c-addr u )
    _PAD-BUF-ENTRY DUP _PBE-FNAME-L + @
    DUP 0= IF
        2DROP S" Untitled"
    ELSE
        SWAP _PBE-FNAME-A + @ SWAP
    THEN ;

\ The canonical TAB widget stores borrowed label spans.  Pad therefore owns
\ one stable backing span per real buffer slot; a shared scratch span is used
\ only to compare the desired label before mutating that backing storage.
CREATE _PDT-WANTED _PAD-TAB-LABEL-CAP ALLOT
VARIABLE _PDT-SLOT
VARIABLE _PDT-ORD
VARIABLE _PDT-A
VARIABLE _PDT-U
VARIABLE _PDT-RGN

: _PAD-TAB-ORDINAL  ( slot -- ordinal | -1 )
    _PDT-SLOT !
    _PAD-TABS @ ?DUP 0= IF -1 EXIT THEN
    TAB-COUNT 0 ?DO
        I _PAD-TAB-SLOT@ _PDT-SLOT @ = IF I UNLOOP EXIT THEN
    LOOP
    -1 ;

: _PAD-TAB-WANTED  ( slot -- c-addr u )
    DUP _PDT-SLOT ! _PAD-BUF-LABEL
    DUP _PDT-U !
    SWAP _PDT-WANTED _PDT-U @ CMOVE DROP
    _PDT-SLOT @ _PAD-BUF-ENTRY _PBE-DIRTY + @ IF
        [CHAR] * _PDT-WANTED _PDT-U @ + C!
        1 _PDT-U +!
    THEN
    _PDT-WANTED _PDT-U @ ;

: _PAD-TAB-LABEL-SYNC  ( slot -- )
    _PAD-TABS @ 0= IF DROP EXIT THEN
    DUP _PAD-TAB-ORDINAL DUP 0< IF 2DROP EXIT THEN
    _PDT-ORD !
    _PAD-TAB-WANTED _PDT-U ! _PDT-A !
    _PDT-ORD @ _PAD-TABS @ TAB-LABEL@
    DUP _PDT-U @ = IF
        _PDT-A @ _PDT-U @ COMPARE 0= IF EXIT THEN
    ELSE
        2DROP
    THEN
    _PDT-A @ _PDT-SLOT @ _PAD-TAB-LABEL _PDT-U @ CMOVE
    _PDT-SLOT @ _PAD-TAB-LABEL _PDT-U @
        _PDT-ORD @ _PAD-TABS @ TAB-LABEL! ;

: _PAD-TAB-LABELS-SYNC  ( -- )
    _PAD-TABS @ ?DUP 0= IF EXIT THEN
    TAB-COUNT 0 ?DO
        I _PAD-TAB-SLOT@ _PAD-TAB-LABEL-SYNC
    LOOP ;

: _PAD-TAB-ADD-SLOT  ( slot -- )
    _PDT-SLOT !
    _PAD-TABS @ 0= IF EXIT THEN
    _PAD-TABS @ TAB-COUNT _PDT-ORD !
    _PDT-SLOT @ _PAD-TAB-WANTED _PDT-U ! _PDT-A !
    _PDT-A @ _PDT-SLOT @ _PAD-TAB-LABEL _PDT-U @ CMOVE
    _PDT-SLOT @ _PAD-TAB-LABEL _PDT-U @ _PAD-TABS @ TAB-ADD
    DUP 0= ABORT" pad: tab capacity invariant" DROP
    _PDT-SLOT @ _PDT-ORD @ _PAD-TAB-SLOT! ;

: _PAD-TAB-SELECT-SLOT  ( slot -- )
    _PAD-TABS @ 0= IF DROP EXIT THEN
    _PAD-TAB-ORDINAL DUP 0< IF DROP EXIT THEN
    DUP _PAD-TABS @ TAB-ACTIVE = IF DROP EXIT THEN
    _PAD-TABS @ TAB-SELECT ;

: _PAD-TAB-REMOVE-SLOT  ( slot -- )
    _PAD-TABS @ 0= IF DROP EXIT THEN
    _PAD-TAB-ORDINAL DUP 0< IF DROP EXIT THEN
    DUP _PDT-ORD !
    DUP _PAD-TABS @ TAB-CONTENT _PDT-RGN !
    _PAD-TABS @ TAB-REMOVE
    _PAD-TABS @ TAB-COUNT _PDT-ORD @ ?DO
        I 1+ _PAD-TAB-SLOT@ I _PAD-TAB-SLOT!
    LOOP
    -1 _PAD-TABS @ TAB-COUNT _PAD-TAB-SLOT!
    _PDT-RGN @ ?DUP IF RGN-FREE THEN ;

: _PAD-TABS-FREE  ( -- )
    _PAD-TABS @ ?DUP 0= IF EXIT THEN
    DUP TAB-COUNT 0 ?DO
        I OVER TAB-CONTENT ?DUP IF RGN-FREE THEN
    LOOP
    DUP WDG-REGION >R TAB-FREE R> RGN-FREE
    0 _PAD-TABS ! ;

\ =====================================================================
\  S6 -- Editor
\ =====================================================================
\
\  The editor is two canonical widgets, each mounted on its own region of
\  <region id=editor-area>: the tab strip on editor-tabs, its header and
\  underline rows, and one shared text area, swapped from buffer to
\  buffer, on editor-text below it.  UIDL lays them out, gives the text
\  area focus and its keys and pointer events, and paints each widget as
\  it changes.  The strip takes no focus, so a click on a tab leaves the
\  keys with the text.
\
\  The status bar's Ln/Col follows the caret.  An edit refreshes it through
\  the change callback, and a caret or selection move, which edits
\  nothing, through the caret callback, so the readout changes in the
\  same frame as the caret.

\ _PAD-UPDATE-POS ( -- )   Show the caret's "Ln N, Col M".
: _PAD-UPDATE-POS  ( -- )
    _PAD-TXTA @ ?DUP IF
        DUP TXTA-CURSOR-LINE 1+            ( w line1 )
        SWAP TXTA-CURSOR-COL 1+            ( line1 col1 )
        \ Build "Ln N, Col M" in _PAD-STXT
        SWAP NUM>STR                        ( col1 ln-a ln-u )
        S" Ln " _PAD-STXT SWAP CMOVE       ( col1 ln-a ln-u )
        _PAD-STXT 3 + SWAP DUP >R CMOVE    ( col1   R: ln-u )
        R> 3 +                              ( col1 off )
        S" , Col " _PAD-STXT 3 PICK + SWAP CMOVE
        6 +                                 ( col1 off' )
        SWAP NUM>STR                        ( off' col-a col-u )
        _PAD-STXT 3 PICK + SWAP DUP >R CMOVE
        R> +                                ( off'' )
        _PAD-E-SBAR-POS @ ?DUP IF
            S" text" _PAD-STXT 4 PICK UTUI-SET-ATTR
        THEN
        DROP
    THEN ;

: _PAD-ON-CARET  ( widget -- )  DROP _PAD-UPDATE-POS ;

\ =====================================================================
\  S7 -- Gutter (Line Numbers)
\ =====================================================================
\
\  Callback signature: ( line# row gutter-width widget -- )
\  Called by textarea for each visible row.  Draws right-aligned
\  1-based line number in gutter colours.

: _PAD-GUTTER-DRAW  ( line# row gutter-width widget -- )
    DROP                               ( line# row gw )
    >R                                 ( line# row    R: gw )
    _PTH-GUTTER-FG @ DRW-FG!
    _PTH-GUTTER-BG @ DRW-BG!
    SWAP 1+  NUM>STR                   ( row addr len )
    ROT  0  R> 1- 0 MAX  DRW-TEXT-RIGHT
    0 DRW-ATTR! ;

\ =====================================================================
\  S8 -- Status Bar Update
\ =====================================================================

\ _PAD-STXT+ ( a u -- )
\   Append A U to the status scratch, as much as it holds.
: _PAD-STXT+  ( a u -- )
    _PAD-STATUS-CAP _PAD-STXT-L @ - MIN 0 MAX
    DUP >R _PAD-STXT _PAD-STXT-L @ + SWAP CMOVE
    R> _PAD-STXT-L +! ;

: _PAD-STXT-N+  ( n -- ) NUM>STR _PAD-STXT+ ;

\ _PAD-UPDATE-COUNT ( -- )
\   A tab opened for a destination shows its label and the text's
\   characters against what the destination takes, its bytes too when
\   they pass the destination's, and what came of a post; any other tab
\   shows nothing there.
: _PAD-UPDATE-COUNT  ( -- )
    _PAD-E-SBAR-COUNT @ ?DUP 0= IF EXIT THEN
    0 _PAD-STXT-L !
    _PAD-ACTIVE-DOC ?DUP IF
        DUP _PDS.PROFILE @ IF
            DUP _PDS-LABEL$ _PAD-STXT+
            DUP _PDS.GMAX @ 0> IF
                S"  " _PAD-STXT+
                DUP _PDS.COUNT @ _PAD-STXT-N+ S" /" _PAD-STXT+
                DUP _PDS.GMAX @ _PAD-STXT-N+
                DUP _PDS.BMAX @ 0> IF
                    DUP _PDS.BYTES @ OVER _PDS.BMAX @ > IF
                        S" , " _PAD-STXT+ DUP _PDS.BYTES @ _PAD-STXT-N+
                        S" /" _PAD-STXT+ DUP _PDS.BMAX @ _PAD-STXT-N+
                        S"  bytes" _PAD-STXT+
                    THEN
                THEN
            ELSE
                DUP _PDS.BMAX @ 0> IF
                    S"  " _PAD-STXT+ DUP _PDS.BYTES @ _PAD-STXT-N+
                    S" /" _PAD-STXT+ DUP _PDS.BMAX @ _PAD-STXT-N+
                    S"  bytes" _PAD-STXT+
                THEN
            THEN
        THEN
        DUP _PDS.NOTE-U @ IF
            _PAD-STXT-L @ IF S" : " _PAD-STXT+ THEN
            DUP _PDS-NOTE$ _PAD-STXT+
        THEN
        DROP
    THEN
    S" text" _PAD-STXT _PAD-STXT-L @ UTUI-SET-ATTR ;

: _PAD-UPDATE-STATUS  ( -- )
    \ Keep every tab's label in step with its buffer, since a bulk action
    \ such as Save All changes inactive buffers too.  A label that already
    \ matches is left alone, so an unchanged tick moves no revision.
    _PAD-TAB-LABELS-SYNC
    \ ---- sbar-file: filename + dirty ----
    _PAD-ACTIVE @ 0< IF
        _PAD-E-SBAR-FILE @ ?DUP IF
            S" text" S" Ready" UTUI-SET-ATTR
        THEN
    ELSE
        _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-RESERVED + @
        _PAD-SHARED-STALE @ AND
        _PAD-ACTIVE-DOC ?DUP IF _PDS.STALE @ OR THEN IF
            S" changed elsewhere; reload before saving"
            _PAD-STXT SWAP DUP _PAD-STXT-L ! CMOVE
        ELSE
            \ Build label in scratch: "filename" or "filename *"
            _PAD-ACTIVE @ _PAD-BUF-LABEL          ( fa fu )
            _PAD-STXT SWAP DUP >R CMOVE           ( -- , R: fu )
            _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + @ IF
                S"  *" _PAD-STXT R@ + SWAP CMOVE
                R> 2 + _PAD-STXT-L !
            ELSE
                R> _PAD-STXT-L !
            THEN
        THEN
        _PAD-E-SBAR-FILE @ ?DUP IF
            S" text" _PAD-STXT _PAD-STXT-L @ UTUI-SET-ATTR
        THEN
    THEN
    \ ---- sbar-count: a destination's counts, and its post ----
    _PAD-UPDATE-COUNT
    \ ---- sbar-pos: Ln N, Col M ----
    _PAD-UPDATE-POS
    \ ---- sbar-tabs: N tabs ----
    _PAD-BUF-CNT @ NUM>STR                  ( addr len )
    _PAD-STXT SWAP DUP >R CMOVE
    _PAD-BUF-CNT @ 1 = IF S"  tab" ELSE S"  tabs" THEN
    TUCK _PAD-STXT R@ + SWAP CMOVE
    R> +                                     ( total-len )
    _PAD-E-SBAR-TABS @ ?DUP IF
        S" text" _PAD-STXT 4 PICK UTUI-SET-ATTR
    THEN
    DROP ;

\ =====================================================================
\  S9 -- Change Callback
\ =====================================================================

\ The text area refused an edit for want of memory.
: _PAD-ON-REFUSE  ( widget -- )
    DROP S" Not enough memory for that edit" 2500 ASHELL-TOAST-WARNING ;

: _PAD-ON-CHANGE  ( widget -- )
    DROP
    _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + @ 0= IF
        -1 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    THEN
    _PAD-ACTIVE-DOC IF _PAD-DOC-RECOUNT THEN
    _PAD-UPDATE-STATUS ;

\ =====================================================================
\  S10 -- Buffer Management
\ =====================================================================

\ Save textarea state into the currently active buffer slot.
: _PAD-SAVE-STATE  ( -- )
    _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-TXTA @ ?DUP 0= IF EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY >R
    TXTA-VIEW@                      ( cursor scroll-y anchor )
    R@ _PBE-SEL-ANC + !  R@ _PBE-SCROLL-Y + !  R> _PBE-CURSOR + ! ;

\ Restore textarea state from a buffer slot.
: _PAD-RESTORE-STATE  ( index -- )
    _PAD-BUF-ENTRY >R
    _PAD-TXTA @ ?DUP 0= IF R> DROP EXIT THEN
    R@ _PBE-CURSOR + @  R@ _PBE-SCROLL-Y + @  R> _PBE-SEL-ANC + @
    3 PICK TXTA-VIEW! DROP ;

\ Unbind GB + undo from the textarea.
: _PAD-UNBIND  ( -- )
    _PAD-TXTA @ ?DUP IF
        DUP TXTA-UNBIND-UNDO
            TXTA-UNBIND-GB
    THEN ;

\ _PAD-SYNC-STYLE ( -- )
\   Highlight the editor by the active buffer's file name: Forth or
\   Markdown by its extension, and anything else as plain text.  A
\   document another owner keeps is named by its title, which is no file
\   name, and reads as plain text; the text past its destination's limit
\   is marked as wrong.
: _PAD-SYNC-STYLE  ( -- )
    _PAD-TXTA @ 0= IF EXIT THEN
    _PAD-ACTIVE @ DUP 0< IF
        DROP 0
    ELSE
        _PAD-BUF-ENTRY DUP _PBE-DOC + @ IF
            DROP 0
        ELSE
            DUP _PBE-FNAME-A + @ SWAP _PBE-FNAME-L + @ SYN-FOR-FILE
        THEN
    THEN
    _PAD-TXTA @ TXTA-STYLE!
    _PAD-ACTIVE-DOC ?DUP IF _PDS.LIMIT-AT @ ELSE -1 THEN
    TSTY-ERROR _PAD-TXTA @ TXTA-MARK-FROM! ;

\ Bind a buffer slot's GB + undo to the textarea.
: _PAD-BIND  ( index -- )
    _PAD-BUF-ENTRY >R
    R@ _PBE-GB + @   _PAD-TXTA @ TXTA-BIND-GB
    R> _PBE-UNDO + @ _PAD-TXTA @ TXTA-BIND-UNDO
    _PAD-SYNC-STYLE ;

\ Open a new buffer.  Returns the buffer index, or Pad's open status:
\ -2 when every slot is in use, -4 when memory cannot hold the buffer.
: _PAD-BUF-OPEN  ( -- index | ior )
    _PAD-ALLOC-SLOT DUP 0< IF DROP -2 EXIT THEN
    >R
    \ A slot keeps its undo state, cleared, for reuse.  Each open buffer has a gap
    \ buffer of its own on the heap, which its close gives back; a buffer
    \ memory cannot hold leaves the slot free.
    R@ _PAD-BUF-ENTRY _PBE-UNDO + @ ?DUP IF
        UNDO-CLEAR
    ELSE
        UNDO-NEW IF DROP R> DROP -4 EXIT THEN
        R@ _PAD-BUF-ENTRY _PBE-UNDO + !
    THEN
    _PAD-BUF-ROOM GB-NEW IF DROP R> DROP -4 EXIT THEN
    R@ _PAD-BUF-ENTRY _PBE-GB + !
    -1                     R@ _PAD-BUF-ENTRY _PBE-FLAGS + !
    0                      R@ _PAD-BUF-ENTRY _PBE-FNAME-L + !
    0                      R@ _PAD-BUF-ENTRY _PBE-DIRTY + !
    0                      R@ _PAD-BUF-ENTRY _PBE-CURSOR + !
    0                      R@ _PAD-BUF-ENTRY _PBE-SCROLL-Y + !
    -1                     R@ _PAD-BUF-ENTRY _PBE-SEL-ANC + !
    0                      R@ _PAD-BUF-ENTRY _PBE-INODE + !
    0                      R@ _PAD-BUF-ENTRY _PBE-RESERVED + !
    0                      R@ _PAD-BUF-ENTRY _PBE-PLACE + !
    0                      R@ _PAD-BUF-ENTRY _PBE-DOC + !
    1 _PAD-BUF-CNT +!
    R@ _PAD-TAB-ADD-SLOT
    \ Switch to the new buffer
    _PAD-SAVE-STATE
    _PAD-UNBIND
    R@ _PAD-ACTIVE !
    R@ _PAD-TAB-SELECT-SLOT
    R@ _PAD-BIND
    R@ _PAD-RESTORE-STATE
    _PAD-UPDATE-STATUS
    R> ;

\ After TAB-REMOVE, the canonical widget already owns the surviving visual
\ selection.  Map that dense ordinal back to Pad's sparse buffer slot.  Only
\ headless contract fixtures, which intentionally have no mounted TAB, retain
\ the historical lowest-slot fallback.
: _PAD-POST-CLOSE-ACTIVE  ( -- slot | -1 )
    _PAD-TABS @ ?DUP IF
        DUP TAB-COUNT DUP 0= IF 2DROP -1 EXIT THEN
        DROP TAB-ACTIVE _PAD-TAB-SLOT@ EXIT
    THEN
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-FLAGS + @ IF I UNLOOP EXIT THEN
    LOOP
    -1 ;

\ Close the buffer at index.  Does NOT check for dirty.
: _PAD-BUF-CLOSE  ( index -- )
    DUP _PAD-TAB-REMOVE-SLOT
    DUP _PAD-BUF-ENTRY >R
    R@ _PBE-RESERVED + @ IF _PAD-SHARED-DETACH-BUFFER THEN
    R@ _PBE-DOC + @ ?DUP IF _PAD-DOC-RELEASE THEN
    0 R@ _PBE-DOC + !
    \ If this is the active buffer, unbind first
    DUP _PAD-ACTIVE @ = IF
        _PAD-UNBIND
    THEN
    \ Give the text back, wiped, and reset the history; the slot's undo
    \ state is kept for reuse.
    R@ _PBE-GB + @ ?DUP IF GB-FREE THEN
    0 R@ _PBE-GB + !
    R@ _PBE-UNDO + @ ?DUP IF UNDO-CLEAR THEN
    0 R@ _PBE-FLAGS + !
    0 R@ _PBE-FNAME-L + !
    0 R@ _PBE-DIRTY + !
    0 R@ _PBE-CURSOR + !
    0 R@ _PBE-SCROLL-Y + !
    -1 R@ _PBE-SEL-ANC + !
    0 R@ _PBE-INODE + !
    0 R@ _PBE-RESERVED + !
    0 R@ _PBE-PLACE + !
    R> DROP
    -1 _PAD-BUF-CNT +!
    \ If we closed the active buffer, switch to another
    _PAD-ACTIVE @ = IF
        _PAD-POST-CLOSE-ACTIVE DUP _PAD-ACTIVE !
        DUP 0>= IF
            DUP _PAD-BIND
            _PAD-RESTORE-STATE
        ELSE
            DROP
        THEN
    THEN
    _PAD-ACTIVE @ DUP 0>= IF _PAD-TAB-SELECT-SLOT ELSE DROP THEN
    _PAD-UPDATE-STATUS ;

\ Switch to buffer at index.
: _PAD-BUF-SWITCH  ( index -- )
    DUP _PAD-ACTIVE @ = IF DROP EXIT THEN
    DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ 0= IF DROP EXIT THEN
    _PAD-SAVE-STATE
    _PAD-UNBIND
    DUP _PAD-ACTIVE !
    DUP _PAD-TAB-SELECT-SLOT
    DUP _PAD-BIND
    _PAD-RESTORE-STATE
    _PAD-UPDATE-STATUS ;

\ Canonical TAB selection is the header-mouse authority.  Pad maps the
\ widget's dense visual ordinal back to the independently managed buffer
\ slot, then reuses the same editor binding transition as menus and search.
: _PAD-ON-TAB-SWITCH  ( ordinal widget -- )
    DROP _PAD-TAB-SLOT@
    DUP 0< IF DROP EXIT THEN
    _PAD-BUF-SWITCH ;

\ =====================================================================
\  S11 -- File I/O Helpers
\ =====================================================================

VARIABLE _PIO-FD
VARIABLE _PIO-NAME-A
VARIABLE _PIO-NAME-U
VARIABLE _PIO-SIZE
VARIABLE _PIO-ACT
VARIABLE _PIO-BUF
VARIABLE _PIO-STATUS
VARIABLE _PIO-THROW
VARIABLE _PIO-CLEANUP-THROW

\ Storage dependency seam used by the load transaction's ownership tests.
\ Product builds leave it bound to KDOS.  Keeping it below the public API
\ makes after-effect fault injection deterministic without redefining a
\ global VFS word.
VARIABLE _PAD-LOAD-CLOSE-XT
' VFS-CLOSE _PAD-LOAD-CLOSE-XT !

: _PAD-LOAD-CLOSE  ( fd -- )
    _PAD-LOAD-CLOSE-XT @ EXECUTE ;

\ Relinquish descriptor ownership before invoking close.  If the driver
\ closes successfully and then throws, cleanup must not close the recycled
\ descriptor a second time.
: _PAD-LOAD-CLOSE-FD  ( -- )
    _PIO-FD @ ?DUP IF 0 _PIO-FD ! _PAD-LOAD-CLOSE THEN ;

\ The active document's text, whole and in place.  Its gap buffer's gap
\ moves to the end, which takes no memory, so the text before the gap is
\ all of it; _PAD-TEXT-DONE puts the gap back at the caret, where the
\ text area keeps it.  A save or a capability's answer reads the document
\ this way rather than from a copy, which a large document would need as
\ much memory again for.
: _PAD-TEXT-WHOLE  ( -- a u )
    _PAD-TXTA @ TXTA-GB@ DUP GB-LEN OVER GB-MOVE! GB-PRE ;

: _PAD-TEXT-DONE  ( -- )
    _PAD-TXTA @ DUP TXTA-CURSOR@ SWAP TXTA-GB@ GB-MOVE! ;

: _PAD-REPLACE-WHOLE-TEXT  ( -- )
    _PAD-TEXT-WHOLE _PAD-REPL VREPL-REPLACE _PIO-ACT ! ;

VARIABLE _PCA-A
VARIABLE _PCA-U
VARIABLE _PPP-START

: _PAD-PLAIN-NAME?  ( a u -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    DUP 1 = IF DROP C@ [CHAR] . <> EXIT THEN
    DUP 2 = IF
        DROP DUP C@ [CHAR] . = SWAP 1+ C@ [CHAR] . = AND 0= EXIT
    THEN
    2DROP -1 ;

\ A document's path names plain entries only: it begins with a slash and
\ has no empty, `.` or `..` component, so one file has one name.
: _PAD-PLAIN-PATH?  ( a u -- flag )
    DUP 2 < IF 2DROP 0 EXIT THEN
    OVER C@ [CHAR] / <> IF 2DROP 0 EXIT THEN
    1 _PPP-START !
    DUP 1 DO
        OVER I + C@ [CHAR] / = IF
            OVER _PPP-START @ + I _PPP-START @ - _PAD-PLAIN-NAME? 0= IF
                2DROP 0 UNLOOP EXIT
            THEN
            I 1+ _PPP-START !
        THEN
    LOOP
    SWAP _PPP-START @ + SWAP _PPP-START @ - _PAD-PLAIN-NAME? ;

\ _PAD-PLACES! ( set -- )   The place set Pad works in.
: _PAD-PLACES!  ( set -- )
    _PAD-SET !  0 _PAD-IO-PLACE !  0 _PAD-PATH-PLACE !  0 _PAD-TYPED-PATH ! ;

\ Whether the path _PAD-CANON-PATH has in hand is one a person typed.
VARIABLE _PCA-TYPED

\ The place a path with none of its own is in.  A path a person typed
\ goes to the set's documents place, where a person's documents go.  A
\ path Pad holds or derives, as a document's own path for its saves, a
\ link in it or a build's diagnostic, stays in the active document's
\ place, and goes to the documents place when no document is active.  A
\ set that declares no documents place has none, and Pad then asks for
\ one rather than choosing another.
: _PAD-DEFAULT-PLACE  ( -- place | 0 )
    _PCA-TYPED @ 0= _PAD-ACTIVE @ 0< 0= AND IF
        _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-PLACE + @ ?DUP IF EXIT THEN
    THEN
    _PAD-SET @ DUP IF PLSET-DOCUMENTS THEN ;

\ _PAD-CANON-PATH ( path-a path-u -- canon-a canon-u ior )
\   A path as Pad keeps it, and its place in _PAD-IO-PLACE.  The place
\   is the one a caller named (_PAD-OPEN-IN), the one a full
\   vfs://<place>/<path> names in this instance's set, or the documents
\   place; a bare path in a set with none answers _PAD-E-NO-PLACE.
\   The path starts at the place's folder, so a path with no leading
\   slash is given one.  Nothing is normalized: a path with an empty,
\   `.` or `..` component is refused.
: _PAD-CANON-PATH  ( path-a path-u -- canon-a canon-u ior )
    _PCA-U ! _PCA-A !
    _PAD-TYPED-PATH @ _PCA-TYPED !  0 _PAD-TYPED-PATH !
    _PAD-PATH-PLACE @ DUP _PAD-IO-PLACE !  0 _PAD-PATH-PLACE !
    0= IF
        _PCA-A @ _PCA-U @ _PAD-SET @ IRES-PLACE-PARSE     ( a u place status )
        DUP IRES-S-OK = IF
            DROP _PAD-IO-PLACE ! _PCA-U ! _PCA-A !
        ELSE
            >R DROP 2DROP R>
            IRES-S-NO-PLACE = IF 0 0 -1 EXIT THEN
            _PAD-DEFAULT-PLACE DUP _PAD-IO-PLACE !
            0= IF 0 0 _PAD-E-NO-PLACE EXIT THEN
        THEN
    THEN
    _PAD-IO-PLACE @ 0= IF 0 0 -1 EXIT THEN
    _PCA-U @ 0= _PCA-U @ IRES-VFS-PATH-MAX > OR IF 0 0 -1 EXIT THEN
    _PCA-A @ C@ [CHAR] / = IF
        _PCA-A @ _PAD-PATH-BUF _PCA-U @ MOVE
        _PCA-U @
    ELSE
        _PCA-U @ 1+ IRES-VFS-PATH-MAX > IF 0 0 -1 EXIT THEN
        _PCA-A @ _PAD-PATH-BUF 1+ _PCA-U @ MOVE
        [CHAR] / _PAD-PATH-BUF C!
        _PCA-U @ 1+
    THEN
    _PAD-PATH-BUF OVER _PAD-PLAIN-PATH? 0= IF DROP 0 0 -1 EXIT THEN
    _PAD-PATH-BUF SWAP 0 ;

\ _PAD-DERIVE ( path-a path-u write? -- status )
\   Point the replacement descriptor at the document PATH names in
\   _PAD-IO-PLACE (PLACE-VREPL!).  A document that is to be written needs
\   a writable place.  Nonzero when the document cannot be used: -1 when
\   its folder is not there, _PAD-E-READ-ONLY-PLACE when it would be
\   written in a read-only place, -4 when memory cannot hold what the
\   binding needs, -3 otherwise.
: _PAD-DERIVE  ( path-a path-u write? -- status )
    >R _PAD-IO-PLACE @ R> _PAD-REPL PLACE-VREPL! ?DUP 0= IF 0 EXIT THEN
    VFS-IOR-REASON
    DUP VFS-R-READONLY = IF DROP _PAD-E-READ-ONLY-PLACE EXIT THEN
    DUP VFS-R-NOMEM = IF DROP -4 EXIT THEN
    DUP VFS-R-NOENT = SWAP VFS-R-NOTDIR = OR IF -1 ELSE -3 THEN ;

\ _PAD-DERIVE-OPEN ( path-a path-u -- status )
\   Point the replacement at a document Pad opens: bound for writing when
\   its place is writable, as each store binds its file, so that recovery
\   can settle a save a crash interrupted before the document is read; on
\   a read-only place it is bound for reading, and recovery only reports.
: _PAD-DERIVE-OPEN  ( path-a path-u -- status )
    _PAD-IO-PLACE @ PLACE-WRITABLE? _PAD-DERIVE ;

: _PAD-VREPL-USABLE?  ( status -- flag )
    DUP VREPL-S-OK =
    OVER VREPL-S-ROLLED-BACK = OR
    SWAP VREPL-S-COMMITTED-CLEANUP = OR ;

VARIABLE _PFN-A
VARIABLE _PFN-U
VARIABLE _PFN-N
VARIABLE _PFN-I

: _PAD-FILENAME!  ( fname-a fname-u index -- )
    _PFN-I ! _PFN-U ! _PFN-A !
    _PFN-U @ DUP _PAD-FNAME-CAP > ABORT" pad: filename too long"
    DUP _PFN-N !
    _PFN-I @ _PAD-BUF-ENTRY _PBE-FNAME-L + !
    _PFN-A @
    _PFN-I @ _PAD-BUF-ENTRY _PBE-FNAME-A + @
    _PFN-N @ CMOVE
    \ A new name can mean a new kind of text.
    _PFN-I @ _PAD-ACTIVE @ = IF _PAD-SYNC-STYLE THEN ;

\ The document just read or written, as the active tab keeps it: its
\ path in its place.
: _PAD-NAME-ACTIVE!  ( -- )
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-ACTIVE @ _PAD-FILENAME!
    _PAD-IO-PLACE @ _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-PLACE + ! ;

VARIABLE _PFB-A
VARIABLE _PFB-U

\ The open document with this path in the place in hand (_PAD-IO-PLACE).
: _PAD-FIND-BUFFER  ( fname-a fname-u -- index | -1 )
    _PFB-U ! _PFB-A !
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-FLAGS + @
        I _PAD-BUF-ENTRY _PBE-PLACE + @ _PAD-IO-PLACE @ = AND IF
            _PFB-A @ _PFB-U @
            I _PAD-BUF-ENTRY DUP _PBE-FNAME-A + @
            SWAP _PBE-FNAME-L + @
            STR-STR= IF I UNLOOP EXIT THEN
        THEN
    LOOP
    -1 ;

: _PAD-FIND-SHARED-BUFFER  ( -- index | -1 )
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY DUP _PBE-FLAGS + @
        SWAP _PBE-RESERVED + @ AND IF I UNLOOP EXIT THEN
    LOOP
    -1 ;

\ The files that keep the documents Desk hosts (utils/fs/held-files.f),
\ which Desk lends under org.akashic.fs.held; 0 outside Desk.
: _PAD-HELD  ( -- table | 0 )
    _PAD-CURRENT-INSTANCE @ ?DUP 0= IF 0 EXIT THEN
    DUP CINST.ENDPOINT @ 0= IF DROP 0 EXIT THEN
    >R S" org.akashic.fs.held" R> CINST-SERVICE ;

\ _PAD-HELD-BY ( path-a path-u -- svc-a svc-u | 0 0 )
\   The service whose document the file at PATH in _PAD-IO-PLACE keeps.
: _PAD-HELD-BY  ( path-a path-u -- svc-a svc-u | 0 0 )
    _PAD-HELD ?DUP 0= IF 2DROP 0 0 EXIT THEN
    >R _PAD-IO-PLACE @ R> HELD-HOLDER ;

\ _PAD-SHARED-PATH? ( path-a path-u -- flag )
\   Whether the file at PATH in _PAD-IO-PLACE keeps the shared document
\   Pad's session edits, which Pad then reaches through that session.
: _PAD-SHARED-PATH?  ( path-a path-u -- flag )
    _PAD-HELD-BY DUP 0= IF 2DROP 0 EXIT THEN
    _PAD-SHARED-SERVICE$ STR-STR= ;

\ _PAD-HELD-ELSEWHERE? ( path-a path-u -- flag )
\   Whether the file keeps a document Pad has no session for, which only
\   its owner may write.
: _PAD-HELD-ELSEWHERE?  ( path-a path-u -- flag )
    _PAD-HELD-BY DUP 0= IF 2DROP 0 EXIT THEN
    _PAD-SHARED-SERVICE$ STR-STR= 0= ;

VARIABLE _PSRQ-BIND
VARIABLE _PSRQ-CAP

: _PAD-RSES-IOR  ( session-status -- ior )
    DUP RSES-S-OK = IF DROP 0 EXIT THEN
    DUP RSES-S-STALE = OVER RSES-S-COMMITTED-STALE = OR IF
        DROP _PAD-E-STALE EXIT
    THEN
    DUP RSES-S-BLOCKED = IF DROP _PAD-E-SHARED-UNAVAILABLE EXIT THEN
    DROP _PAD-E-SHARED-FAILED ;

: _PAD-SHARED-USABLE?  ( -- flag )
    _PAD-RESOURCE-MODE @ DUP RSES-M-ACTIVE =
        SWAP RSES-M-STALE = OR ;

: _PAD-SHARED-REQUEST!  ( binding capability -- ior )
    _PSRQ-CAP ! _PSRQ-BIND !
    _PSRQ-BIND @ _PAD-SHARED-CANDIDATE-BIND = IF
        _PSRQ-CAP @ CPRINC-USER _PAD-RESOURCE-SESSION RSES-CANDIDATE-PREPARE
    ELSE
        _PSRQ-BIND @ _PAD-SHARED-BIND <> IF
            _PAD-E-SHARED-FAILED EXIT
        THEN
        _PSRQ-CAP @ CPRINC-USER _PAD-RESOURCE-SESSION RSES-PREPARE
    THEN
    _PAD-RSES-IOR ;

: _PAD-SHARED-SNAPSHOT-CANDIDATE  ( -- ior )
    0 _PAD-SHARED-SNAPSHOT-A ! 0 _PAD-SHARED-SNAPSHOT-U !
    _PAD-SHARED-CANDIDATE-BIND _PAD-RESOURCE-SESSION RSES.SNAPSHOT @
        _PAD-SHARED-REQUEST! DUP IF EXIT THEN DROP
    _PAD-SHARED-REQUEST @ CBR.ARGS CV-NULL!
    _PAD-RESOURCE-SESSION RSES-DISPATCH
    DUP CBUS-S-STALE-REVISION = IF DROP _PAD-E-STALE EXIT THEN
    DUP IF DROP _PAD-E-SHARED-FAILED EXIT THEN DROP
    _PAD-SHARED-REQUEST @ CBR.RESULT
    DUP CV-TYPE@ CV-T-STRING <> IF
        DROP _PAD-E-SHARED-FAILED EXIT
    THEN
    DUP CV-LEN@ DUP 0< IF
        2DROP _PAD-E-SHARED-FAILED EXIT
    THEN
    _PAD-SHARED-SNAPSHOT-U !
    CV-DATA@ DUP _PAD-SHARED-SNAPSHOT-A !
    _PAD-SHARED-SNAPSHOT-U @ 0> SWAP 0= AND IF
        _PAD-E-SHARED-FAILED EXIT
    THEN
    _PAD-SHARED-SNAPSHOT-A @ _PAD-SHARED-SNAPSHOT-U @ UTF8-VALID? 0= IF
        _PAD-E-SHARED-FAILED EXIT
    THEN
    0 ;

VARIABLE _PSHO-IDX
VARIABLE _PSHO-ORIG
VARIABLE _PSHO-NEW

: _PAD-SHARED-OPEN-ROLLBACK  ( -- )
    _PSHO-NEW @ IF _PSHO-IDX @ _PAD-BUF-CLOSE THEN
    _PSHO-ORIG @ DUP 0>= IF _PAD-BUF-SWITCH ELSE DROP THEN ;

\ _PAD-SHARED-NAME! ( index -- )
\   Name the shared document's buffer by the file its owner keeps it in,
\   as Desk's held-files table records it, and give the buffer that
\   file's place in this instance's set, so a save of the buffer resolves
\   to the document again.
: _PAD-SHARED-NAME!  ( index -- )
    >R _PAD-SHARED-SERVICE$ _PAD-HELD ?DUP 0= IF 2DROP R> DROP EXIT THEN
    HELD-FILE 2SWAP                          ( name-a name-u path-a path-u )
    _PAD-SET @ ?DUP IF PLSET-FIND-PATH ELSE 2SWAP 2DROP 0 THEN
                                             ( path-a path-u place|0 )
    R@ _PAD-BUF-ENTRY _PBE-PLACE + !
    R> _PAD-FILENAME! ;

: _PAD-SHARED-OPEN-CANDIDATE  ( -- ior )
    _PAD-SHARED-USABLE? 0= IF
        _PAD-E-SHARED-UNAVAILABLE EXIT
    THEN
    _PAD-SHARED-CANDIDATE-REF RREF-VALID? 0= IF
        _PAD-E-SHARED-FAILED EXIT
    THEN
    _PAD-SHARED-CANDIDATE-REF RREF.ID
        _PAD-RESOURCE-SESSION RSES.RID RID= 0= IF
        -1 EXIT
    THEN
    _PAD-SHARED-CANDIDATE-REF _PAD-RESOURCE-SESSION RSES-CANDIDATE-ATTACH
        _PAD-RSES-IOR DUP IF EXIT THEN DROP

    _PAD-FIND-SHARED-BUFFER DUP _PSHO-IDX ! 0>= IF
        _PAD-SHARED-REF RREF-VALID? IF
            _PAD-SHARED-REF _PAD-SHARED-CANDIDATE-REF RREF= IF
                _PAD-SHARED-COMMIT
                    _PAD-RSES-IOR DUP IF EXIT THEN DROP
                _PSHO-IDX @ _PAD-BUF-SWITCH 0 EXIT
            THEN
        THEN
        _PSHO-IDX @ _PAD-BUF-ENTRY _PBE-DIRTY + @ IF
            -1 _PAD-SHARED-STALE !
            _PSHO-IDX @ _PAD-BUF-SWITCH
            _PAD-UPDATE-STATUS
            _PAD-E-STALE EXIT
        THEN
    THEN

    _PAD-SHARED-SNAPSHOT-CANDIDATE DUP IF
        DUP _PAD-E-STALE = _PSHO-IDX @ 0>= AND IF
            -1 _PAD-SHARED-STALE !
            _PSHO-IDX @ _PAD-BUF-SWITCH
            _PAD-UPDATE-STATUS
        THEN
        EXIT
    THEN DROP

    _PAD-ACTIVE @ _PSHO-ORIG !
    0 _PSHO-NEW !
    _PSHO-IDX @ 0< IF
        _PAD-BUF-OPEN DUP 0< IF EXIT THEN _PSHO-IDX !
        -1 _PSHO-NEW !
    ELSE
        _PSHO-IDX @ _PAD-BUF-SWITCH
    THEN
    \ The buffer takes the snapshot's room before the commit, so a
    \ document memory cannot hold is refused while nothing has moved.
    _PAD-SHARED-SNAPSHOT-A @ _PAD-SHARED-SNAPSHOT-U @
        _PSHO-IDX @ _PAD-BUF-ENTRY _PBE-GB + @ GB-ROOM 0= IF
        _PAD-SHARED-OPEN-ROLLBACK -4 EXIT
    THEN
    _PAD-SHARED-COMMIT _PAD-RSES-IOR DUP IF
        _PAD-SHARED-OPEN-ROLLBACK EXIT
    THEN DROP
    _PAD-SHARED-SNAPSHOT-A @ _PAD-SHARED-SNAPSHOT-U @
        _PAD-TXTA @ TXTA-SET-TEXT
    _PSHO-IDX @ _PAD-BUF-ENTRY >R
    R@ _PBE-UNDO + @ ?DUP IF UNDO-CLEAR THEN
    _PSHO-IDX @ _PAD-SHARED-NAME!
    0 R@ _PBE-INODE + !
    0 R@ _PBE-DIRTY + !
    0 R@ _PBE-CURSOR + !
    0 R@ _PBE-SCROLL-Y + !
    -1 R@ _PBE-SEL-ANC + !
    -1 R> _PBE-RESERVED + !
    0 _PAD-SHARED-STALE !
    _PAD-UPDATE-STATUS
    0 ;

: _PAD-OPEN-RREF  ( reference -- ior )
    _PAD-SHARED-USABLE? 0= IF
        DROP _PAD-E-SHARED-UNAVAILABLE EXIT
    THEN
    _PAD-SHARED-CANDIDATE-REF RREF-COPY DUP IF
        DROP _PAD-E-SHARED-FAILED EXIT
    THEN DROP
    _PAD-SHARED-OPEN-CANDIDATE ;

: _PAD-OPEN-SHARED-LATEST  ( -- ior )
    _PAD-RESOURCE-MODE @ RSES-M-BLOCKED = IF
        _PAD-E-SHARED-UNAVAILABLE EXIT
    THEN
    _PAD-SHARED-USABLE? 0= IF
        _PAD-E-SHARED-FAILED EXIT
    THEN
    3 0 DO
        _PAD-RESOURCE-SESSION RSES.RID
            _PAD-RESOURCE-SESSION RSES.CONTEXT @
            _PAD-SHARED-CANDIDATE-REF
            _PAD-RESOURCE-SESSION RSES.RREG @ RREG-REF DUP IF
            DROP _PAD-E-SHARED-FAILED UNLOOP EXIT
        THEN DROP
        _PAD-SHARED-OPEN-CANDIDATE
        DUP _PAD-E-STALE <> IF UNLOOP EXIT THEN DROP
    LOOP
    _PAD-E-STALE ;

: _PAD-SHARED-SAVE  ( -- ior )
    _PAD-SHARED-STALE @ IF _PAD-E-STALE EXIT THEN
    _PAD-SHARED-BIND _PAD-RESOURCE-SESSION RSES.REPLACE @
        _PAD-SHARED-REQUEST!
    DUP IF EXIT THEN DROP
    \ The request carries its own copy of the text.
    _PAD-TEXT-WHOLE _PAD-SHARED-REQUEST @ CBR.ARGS CV-STRING!
    _PAD-TEXT-DONE
    ?DUP IF
        CV-E-NOMEM = IF _PAD-E-NOMEM ELSE _PAD-E-SHARED-FAILED THEN EXIT
    THEN
    _PAD-RESOURCE-SESSION RSES-DISPATCH
    DUP CBUS-S-STALE-REVISION = IF
        DROP -1 _PAD-SHARED-STALE !
        _PAD-UPDATE-STATUS
        _PAD-E-STALE EXIT
    THEN
    DUP IF DROP _PAD-E-SHARED-FAILED EXIT THEN DROP
    _PAD-SHARED-REQUEST @ CBR.RESULT
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP _PAD-E-SHARED-FAILED EXIT THEN
    CV-DATA@ 0= IF _PAD-E-SHARED-FAILED EXIT THEN
    _PAD-RESOURCE-SESSION RSES-ADVANCE DUP IF
        \ The owner commit is already authoritative.  Never present this as
        \ retryable unsaved work: invalidate the session, clear dirty, and require
        \ a fresh exact snapshot before any later write.
        DROP
        -1 _PAD-SHARED-STALE !
        0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
        _PAD-UPDATE-STATUS
        0 EXIT
    THEN DROP
    0 _PAD-SHARED-STALE !
    0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    _PAD-UPDATE-STATUS
    0 ;

\ =====================================================================
\  S11c -- A document another owner keeps
\ =====================================================================
\
\  A tab may hold a document another component keeps, such as a Library
\  document, named by its qualified locator and reached through Desk's
\  owner directory, which the Practice lends Pad.  Pad reads the exact
\  version the owner describes as current whole into the tab and keeps
\  the version beside the text.  Each read and save attaches that
\  version through its owner and lets it go after, so the tab holds
\  nothing of the owner's between them, and other work on the owner
\  leaves the tab's next call current.  A save replaces the document
\  through its owner, naming the version.  When the owner holds a newer
\  one, the save is refused as changed elsewhere, unless only the
\  document's facts moved and its text is still the one the tab read:
\  the tab then takes the newer version and saves.
\
\  A tab opened for a destination (pad.document.edit with a profile)
\  counts the text's characters, as UAX #29 clusters, and its bytes
\  against what the destination takes, shows them in the status row, and
\  marks the text past either limit with the error meaning, which CELL
\  and the rich path draw alike.  Post saves the text, then asks for
\  resource.send with the destination, the exact version and its text;
\  Desk reviews the send with the person before the destination's owner
\  takes it.  The tab then follows the delivery the owner names, through
\  delivery.read, until it is delivered, uncertain or failed, and says
\  which, with the owner's reason for a failure when it gives one.  On
\  the way, a state other than queued or sending the tab says in the
\  owner's words; a delivery the owner does not hold was never sent.

1000 CONSTANT _PAD-FOLLOW-MS     \ how often a tab asks after its delivery

: _PAD-SERVICE  ( id-a id-u -- service | 0 )
    _PAD-CURRENT-INSTANCE @ ?DUP 0= IF 2DROP 0 EXIT THEN
    DUP CINST.ENDPOINT @ 0= IF DROP 2DROP 0 EXIT THEN
    CINST-SERVICE ;

\ Asks the host to run Pad's service on every pass, or stops asking.  A
\ host ticks a child only while it has something to draw, so the work a
\ tab leaves pending, a request in flight, a delivery followed or a
\ release left due, asks for service until _PAD-DOC-STEP has done it.
: _PAD-DOC-SERVICE!  ( flag -- )
    _PAD-CURRENT-INSTANCE @ ?DUP IF CINST-SERVICE! ELSE DROP THEN ;

: _PAD-OWNERS  ( -- directory | 0 )
    S" org.akashic.runtime.resource-owners" _PAD-SERVICE ;

\ The current exact state of the document LOCATOR names, into RESULT, as
\ its owner describes it: 0, or the directory's status.
: _PAD-DOC-DESCRIBE  ( locator result -- status )
    _PAD-OWNERS ?DUP 0= IF 2DROP ROWN-S-NOT-FOUND EXIT THEN
    ROWN-DESCRIBE ;

\ Sets the tab's version: REVISION, and DIGEST, its text's.
: _PDS-VERSION!  ( revision digest block -- )
    _PDS.LOC TUCK QLOC.STATE-DIGEST SHA3-256-LEN MOVE
    QLOC.DOMAIN-REVISION ! ;

CREATE _PDS-NOW QLOC-SIZE ALLOT

\ Brings the tab's version up to the owner's current one when that one
\ still has the text the tab read, as when only the document's facts
\ moved: 0.  _PAD-E-STALE when its text changed; another status when the
\ owner cannot say.
: _PDS-CURRENT  ( block -- ior )
    DUP _PDS.LOC _PDS-NOW _PAD-DOC-DESCRIBE ?DUP IF
        NIP ROWN-S-NOT-FOUND = IF _PAD-E-OWNER-UNAVAILABLE ELSE -1 THEN EXIT
    THEN
    _PDS-NOW QLOC.STATE-DIGEST OVER _PDS.LOC QLOC.STATE-DIGEST
        SHA3-256-COMPARE 0= IF DROP _PAD-E-STALE EXIT THEN
    _PDS-NOW QLOC.DOMAIN-REVISION @ SWAP _PDS.LOC QLOC.DOMAIN-REVISION !
    0 ;

\ ---- Attaching and releasing ----

VARIABLE _PDA-B
VARIABLE _PDA-OWNERS
VARIABLE _PDA-CONTEXT
VARIABLE _PDA-RREG
VARIABLE _PDA-BUS

: _PAD-DOC-ATTACH-STATUS  ( racq-status -- ior )
    DUP RACQ-S-UNAVAILABLE = IF DROP _PAD-E-OWNER-UNAVAILABLE EXIT THEN
    DUP RACQ-S-REVISION-MISMATCH = OVER RACQ-S-DIGEST-MISMATCH = OR IF
        DROP _PAD-E-STALE EXIT
    THEN
    DUP RACQ-S-NOT-FOUND = OVER RACQ-S-GONE = OR IF DROP -1 EXIT THEN
    DROP _PAD-E-DOCUMENT-FAILED ;

\ Lets the tab's attachment go.  An owner busy with the document holds
\ the release back until it is done, as Pad's shared session does.  No
\ owner lets an attachment go while the request bus dispatches, so a
\ release that a handler of Pad's makes is left due, and Pad's service
\ or tick makes it once the dispatch has ended (_PAD-DOC-RELEASES).
: _PDS-DETACH  ( block -- )
    DUP _PDS.ATTACHED @ 0= IF DROP EXIT THEN
    CBUS-DISPATCHING? IF DROP TRUE _PAD-DOC-SERVICE! EXIT THEN
    >R
    BEGIN
        R@ _PDS.BIND R@ _PDS.ACQ RACQ-DETACH
        DUP RACQ-S-RELEASE-FAILED =
    WHILE
        DROP YIELD?
    REPEAT
    DROP
    R@ _PDS.CLIENT RCLI-CLEAR
    0 R> _PDS.ATTACHED ! ;

\ Attaches the version the tab holds through its owner, with a client
\ and a request for the owner's calls: 0, or Pad's status.  _PDS-DETACH
\ lets it go.
: _PDS-ATTACH  ( block -- ior )
    DUP _PDS-DETACH
    DUP _PDS.ATTACHED @ IF DROP _PAD-E-DOCUMENT-FAILED EXIT THEN
    _PDA-B !
    _PAD-OWNERS _PDA-OWNERS !
    S" org.akashic.runtime.context" _PAD-SERVICE _PDA-CONTEXT !
    S" org.akashic.runtime.resource-registry" _PAD-SERVICE _PDA-RREG !
    S" org.akashic.interop.request-bus" _PAD-SERVICE _PDA-BUS !
    _PDA-OWNERS @ 0= _PDA-CONTEXT @ 0= OR _PDA-RREG @ 0= OR _PDA-BUS @ 0= OR
    IF _PAD-E-OWNER-UNAVAILABLE EXIT THEN
    _PDA-B @ _PDS.REQ @ 0= IF
        CBR-NEW IF DROP -4 EXIT THEN _PDA-B @ _PDS.REQ !
    THEN
    _PDA-B @ _PDS.LOC _PDA-CONTEXT @ _PDA-RREG @ _PDA-B @ _PDS.BIND
        _PDA-B @ _PDS.ACQ _PDA-OWNERS @ ROWN-ATTACH
    ?DUP IF _PAD-DOC-ATTACH-STATUS EXIT THEN
    -1 _PDA-B @ _PDS.ATTACHED !
    _PDA-B @ _PDS.ACQ _PDA-B @ _PDS.BIND _PDA-CONTEXT @ _PDA-BUS @
        _PDA-B @ _PDS.CLIENT RCLI-INIT
    IF _PAD-E-DOCUMENT-FAILED EXIT THEN
    0 ;


\ A tab's request is in flight until it completes; Pad's service, or its
\ tick, reads it then.  Only that is noted here, for the callback runs
\ within whichever dispatch completes it.
: _PAD-DOC-COMPLETE  ( request -- )
    CBR.COMPLETE-DATA @ ?DUP IF -1 SWAP _PDS.DONE ! THEN ;

\ Gives the tab's request in flight back.  One that has not completed
\ still belongs to whatever router or owner holds it: it is told to
\ cancel and frees itself when it completes.
: _PDS-REQ-FREE  ( block -- )
    DUP _PDS.SEND-REQ @ ?DUP IF
        OVER _PDS.DONE @ IF
            CBR-FREE
        ELSE
            ['] CBR-FREE OVER CBR.COMPLETE-XT !
            0 OVER CBR.COMPLETE-DATA !
            CBR-CANCEL
        THEN
    THEN
    0 OVER _PDS.SEND-REQ ! 0 SWAP _PDS.DONE ! ;

\ Frees a block that holds no attachment.
: _PDS-FREE  ( block -- )
    DUP _PDS.REQ @ ?DUP IF CBR-FREE THEN
    DUP _PDS.LABEL-A OVER _PDS.LABEL-U _PAD-UNKEEP
    DUP _PDS-NOTE-UNKEEP
    FREE ;

\ Blocks whose tab closed while their release was due, which Pad's
\ service or tick lets go and frees.
VARIABLE _PAD-DOC-RETIRING

\ Gives back what the tab holds and frees its block; a block whose
\ release is due waits for the service or the tick.
:NONAME  ( block -- )
    DUP _PDS-REQ-FREE
    DUP _PDS-DETACH
    DUP _PDS.ATTACHED @ IF
        _PAD-DOC-RETIRING @ OVER _PDS.NEXT ! _PAD-DOC-RETIRING ! EXIT
    THEN
    _PDS-FREE ;
IS _PAD-DOC-RELEASE

\ The releases due once a dispatch has ended: those of open tabs, and
\ those of blocks whose tab has closed, which are then freed.
: _PAD-DOC-RELEASES  ( -- )
    CBUS-DISPATCHING? IF EXIT THEN
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-DOC + @ ?DUP IF _PDS-DETACH THEN
    LOOP
    _PAD-DOC-RETIRING @ 0 _PAD-DOC-RETIRING !
    BEGIN ?DUP WHILE
        DUP _PDS.NEXT @ SWAP DUP _PDS-DETACH _PDS-FREE
    REPEAT ;

\ A new block, cleared: 0 when memory cannot hold one.
: _PDS-NEW  ( -- block | 0 )
    _PDS-SIZE ALLOCATE IF DROP 0 EXIT THEN
    DUP _PDS-SIZE 0 FILL
    DUP _PDS.BIND LBIND-INIT
    DUP _PDS.CLIENT RCLI-CLEAR
    DUP _PDS.LOC QLOC-INIT
    DUP _PDS.DEST QLOC-INIT
    DUP _PDS.DELIVERY QLOC-INIT
    -1 OVER _PDS.LIMIT-AT ! ;

\ ---- Counting against a destination ----

VARIABLE _PDW-A
VARIABLE _PDW-U
VARIABLE _PDW-I
VARIABLE _PDW-N
VARIABLE _PDW-AT
VARIABLE _PDW-G
VARIABLE _PDW-B
CREATE _PDW-CURSOR GR-CURSOR-SIZE ALLOT

\ The length of the character at _PDW-I, as text is counted.
: _PDW-LEN  ( -- bytes )
    _PDW-A @ _PDW-U @ _PDW-I @ _PDW-CURSOR GR-TEXT-LEN ;

\ _PAD-DOC-WALK ( a u gmax bmax -- count limit-at )
\   The characters of the text A U, and where the first character lies
\   that passes GMAX characters (when GMAX > 0) or ends past BMAX bytes
\   (when BMAX > 0), or -1.
: _PAD-DOC-WALK  ( a u gmax bmax -- count limit-at )
    _PDW-B ! _PDW-G ! _PDW-U ! _PDW-A !
    0 _PDW-I ! 0 _PDW-N ! -1 _PDW-AT !
    BEGIN _PDW-I @ _PDW-U @ < WHILE
        _PDW-LEN
        _PDW-AT @ 0< IF
            _PDW-G @ 0> IF _PDW-N @ _PDW-G @ < 0= ELSE 0 THEN
            _PDW-B @ 0> IF _PDW-I @ 2 PICK + _PDW-B @ > ELSE 0 THEN
            OR IF _PDW-I @ _PDW-AT ! THEN
        THEN
        _PDW-I +! 1 _PDW-N +!
    REPEAT
    _PDW-N @ _PDW-AT @ ;

\ Counts the active tab's text against its destination, and marks what
\ passes a limit.
:NONAME  ( -- )
    _PAD-TXTA @ 0= IF EXIT THEN
    _PAD-ACTIVE-DOC ?DUP 0= IF EXIT THEN
    DUP _PDS.PROFILE @ 0= IF DROP EXIT THEN
    >R
    _PAD-TEXT-WHOLE DUP R@ _PDS.BYTES !
    R@ _PDS.GMAX @ R@ _PDS.BMAX @ _PAD-DOC-WALK
    R@ _PDS.LIMIT-AT ! R@ _PDS.COUNT !
    _PAD-TEXT-DONE
    R> _PDS.LIMIT-AT @ TSTY-ERROR _PAD-TXTA @ TXTA-MARK-FROM! ;
IS _PAD-DOC-RECOUNT

\ ---- Opening ----

\ The open tab of the document LOCATOR names, whatever its version, or
\ -1.
: _PAD-FIND-DOC  ( locator -- index | -1 )
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-DOC + @ ?DUP IF
            _PDS.LOC QLOC.REF RREF.ID OVER QLOC.REF RREF.ID RID= IF
                DROP I UNLOOP EXIT
            THEN
        THEN
    LOOP
    DROP -1 ;

\ Takes PROFILE, a destination's profile as pad.document.edit gives it,
\ into BLOCK: its label, the destination's locator and what it takes.
: _PDS-PROFILE!  ( profile block -- ior )
    >R
    S" destination" 2 PICK CV-MAP-FIND ?DUP 0= IF DROP R> DROP -3 EXIT THEN
    R@ _PDS.DEST QLOC-VALUE@ IF DROP R> DROP -3 EXIT THEN
    S" graphemes" 2 PICK CV-MAP-FIND ?DUP 0= IF DROP R> DROP -3 EXIT THEN
    CV-DATA@ R@ _PDS.GMAX !
    S" bytes" 2 PICK CV-MAP-FIND ?DUP 0= IF DROP R> DROP -3 EXIT THEN
    CV-DATA@ R@ _PDS.BMAX !
    S" label" ROT CV-MAP-FIND ?DUP 0= IF R> DROP -3 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@
    R@ _PDS.LABEL-A R@ _PDS.LABEL-U _PAD-UNKEEP
    DUP IF
        DUP ALLOCATE IF DROP 2DROP R> DROP -4 EXIT THEN
        ( a u copy ) SWAP >R TUCK R@ CMOVE R>
        R@ _PDS.LABEL-U ! R@ _PDS.LABEL-A !
    ELSE
        2DROP
    THEN
    -1 R> _PDS.PROFILE !
    0 ;

VARIABLE _PDO-LOC
VARIABLE _PDO-PROFILE
VARIABLE _PDO-B
VARIABLE _PDO-IDX
VARIABLE _PDO-CA
VARIABLE _PDO-CU

\ The document's title, as its owner describes it, names the tab.
: _PDO-NAME!  ( -- )
    S" title" _PDO-B @ _PDS.REQ @ CBR.RESULT CV-MAP-FIND ?DUP 0= IF EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ _PAD-FNAME-CAP MIN
    DUP 0= IF 2DROP EXIT THEN
    _PDO-IDX @ _PAD-FILENAME! ;

\ An open that fails gives back what it took: the tab, whose close
\ releases the block, or else the block.
: _PDO-FAIL  ( ior -- ior )
    _PDO-IDX @ 0< 0= IF
        _PDO-IDX @ _PAD-BUF-CLOSE
    ELSE
        _PDO-B @ ?DUP IF _PAD-DOC-RELEASE THEN
    THEN ;

\ Reads the attached version into a new tab, named by its title.
: _PAD-DOC-READ-INTO  ( -- ior )
    CPRINC-USER _PDO-B @ _PDS.REQ @ _PDO-B @ _PDS.CLIENT RCLI-DESCRIBE
    IF _PAD-E-DOCUMENT-FAILED EXIT THEN
    _PAD-BUF-OPEN DUP 0< IF EXIT THEN _PDO-IDX !
    _PDO-B @ _PDO-IDX @ _PAD-BUF-ENTRY _PBE-DOC + !
    _PDO-NAME!
    _PDO-B @ _PDS.LOC CPRINC-USER _PDO-B @ _PDS.REQ @ _PDO-B @ _PDS.CLIENT
        RCLI-SNAPSHOT-CALL
    DUP CBUS-S-STALE-REVISION = IF DROP _PAD-E-STALE EXIT THEN
    IF _PAD-E-DOCUMENT-FAILED EXIT THEN
    XVER-CONTENT$ _PDO-B @ _PDS.REQ @ CBR.RESULT CV-MAP-FIND
    ?DUP 0= IF _PAD-E-DOCUMENT-FAILED EXIT THEN
    DUP CV-DATA@ _PDO-CA ! CV-LEN@ _PDO-CU !
    \ The buffer takes the text's room first, so a document memory cannot
    \ hold leaves nothing half done.
    _PDO-CA @ _PDO-CU @ _PDO-IDX @ _PAD-BUF-ENTRY _PBE-GB + @ GB-ROOM 0= IF
        -4 EXIT
    THEN
    _PDO-CA @ _PDO-CU @ _PAD-TXTA @ TXTA-SET-TEXT
    _PDO-IDX @ _PAD-BUF-ENTRY _PBE-UNDO + @ ?DUP IF UNDO-CLEAR THEN
    0 _PDO-IDX @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    0 ;

\ _PAD-DOC-OPEN ( locator profile|0 -- ior )
\   Opens the document LOCATOR names in a tab of its own, or brings its
\   open tab forward, for a destination when PROFILE is one.  A tab whose
\   text changed elsewhere and has no unsaved changes is read again.
: _PAD-DOC-OPEN  ( locator profile|0 -- ior )
    _PDO-PROFILE ! _PDO-LOC !
    0 _PDO-B ! -1 _PDO-IDX !
    _PDO-LOC @ _PAD-FIND-DOC DUP 0< 0= IF
        DUP _PAD-BUF-ENTRY DUP _PBE-DOC + @ _PDS.STALE @
        SWAP _PBE-DIRTY + @ 0= AND IF
            _PAD-BUF-CLOSE
        ELSE
            DUP _PAD-BUF-SWITCH
            _PDO-PROFILE @ IF
                _PDO-PROFILE @ SWAP _PAD-BUF-ENTRY _PBE-DOC + @ _PDS-PROFILE!
                ?DUP IF EXIT THEN
                _PAD-DOC-RECOUNT
            ELSE
                DROP
            THEN
            _PAD-UPDATE-STATUS 0 EXIT
        THEN
    ELSE
        DROP
    THEN
    _PDS-NEW DUP _PDO-B ! 0= IF -4 EXIT THEN
    _PDO-LOC @ _PDO-B @ _PDS.LOC _PAD-DOC-DESCRIBE ?DUP IF
        ROWN-S-NOT-FOUND = IF _PAD-E-OWNER-UNAVAILABLE ELSE -1 THEN
        _PDO-FAIL EXIT
    THEN
    _PDO-PROFILE @ IF
        _PDO-PROFILE @ _PDO-B @ _PDS-PROFILE! ?DUP IF _PDO-FAIL EXIT THEN
    THEN
    _PDO-B @ _PDS-ATTACH ?DUP IF _PDO-FAIL EXIT THEN
    _PAD-DOC-READ-INTO _PDO-B @ _PDS-DETACH
    ?DUP IF _PDO-FAIL EXIT THEN
    _PAD-SYNC-STYLE
    _PAD-DOC-RECOUNT
    _PAD-UPDATE-STATUS
    0 ;

\ ---- Saving ----

CREATE _PDS-DIGEST SHA3-256-LEN ALLOT

\ Replaces the document with the active tab's text, naming the tab's
\ version: the owner's status.
: _PDS-REPLACE  ( block -- status )
    >R
    _PAD-TEXT-WHOLE 2DUP _PDS-DIGEST SHA3-256-HASH
    R@ _PDS.LOC -ROT _PDS-DIGEST CPRINC-USER R@ _PDS.REQ @ R@ _PDS.CLIENT
        RCLI-REPLACE-CALL
    _PAD-TEXT-DONE
    R> DROP ;

: _PAD-DOC-SAVE-STATUS  ( status block -- ior )
    SWAP
    DUP CBUS-S-STALE-REVISION = IF
        DROP -1 SWAP _PDS.STALE ! _PAD-E-STALE EXIT
    THEN
    NIP
    CBUS-S-NOMEM = IF _PAD-E-NOMEM ELSE _PAD-E-DOCUMENT-FAILED THEN ;

\ _PAD-DOC-SAVE ( block -- ior )
\   Saves the active tab, BLOCK's, through the document's owner.
: _PAD-DOC-SAVE  ( block -- ior )
    DUP _PDS.STALE @ IF DROP _PAD-E-STALE EXIT THEN
    DUP _PDS-CURRENT ?DUP IF
        DUP _PAD-E-STALE = IF -1 ROT _PDS.STALE ! ELSE NIP THEN EXIT
    THEN
    DUP _PDS-ATTACH ?DUP IF SWAP _PDS-DETACH EXIT THEN
    DUP _PDS-REPLACE OVER _PDS-DETACH
    \ The owner committed the text even when the client's binding fell
    \ behind it; the binding is let go either way.
    DUP RCLI-S-STALE = IF DROP 0 THEN
    ?DUP IF SWAP _PAD-DOC-SAVE-STATUS EXIT THEN
    \ The owner's answer names the version the text is now.
    XVER-REVISION$ 2 PICK _PDS.REQ @ CBR.RESULT CV-MAP-FIND ?DUP IF
        CV-DATA@ _PDS-DIGEST ROT _PDS-VERSION!
    ELSE
        -1 SWAP _PDS.STALE !
    THEN
    0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    0 ;

\ ---- Posting ----

VARIABLE _PSN-B
VARIABLE _PSN-V
CREATE _PSN-HEX SHA3-256-HEX-LEN ALLOT

: _PSN-SLOT  ( key-a key-u index -- child | 0 )
    _PSN-V @ CV-MAP-SLOT! IF DROP 0 THEN ;

\ The arguments of resource.send, into VALUE: the destination, the exact
\ version the tab holds, by its resource, domain revision and content
\ digest, and its text.  0, or Pad's status.
: _PSN-ARGS!  ( value block -- ior )
    _PSN-B ! _PSN-V !
    5 _PSN-V @ CV-MAP! IF -4 EXIT THEN
    S" destination" 0 _PSN-SLOT ?DUP 0= IF -4 EXIT THEN
    _PSN-B @ _PDS.DEST SWAP QLOC-VALUE! IF -4 EXIT THEN
    XVER-RESOURCE$ 1 _PSN-SLOT ?DUP 0= IF -4 EXIT THEN
    _PSN-B @ _PDS.LOC QLOC.REF SWAP IRES-RREF! IF -4 EXIT THEN
    XVER-REVISION$ 2 _PSN-SLOT ?DUP 0= IF -4 EXIT THEN
    _PSN-B @ _PDS.LOC QLOC.DOMAIN-REVISION @ SWAP CV-INT!
    XVER-DIGEST$ 3 _PSN-SLOT ?DUP 0= IF -4 EXIT THEN
    _PSN-B @ _PDS.LOC QLOC.STATE-DIGEST _PSN-HEX SHA3-256->HEX
    _PSN-HEX SWAP ROT CV-STRING! IF -4 EXIT THEN
    XVER-CONTENT$ 4 _PSN-SLOT ?DUP 0= IF -4 EXIT THEN
    >R _PAD-TEXT-WHOLE R> CV-STRING! _PAD-TEXT-DONE IF -4 EXIT THEN
    0 ;

\ Posts a request of the tab's, which its tick follows: 0, or the
\ router's status, when the request is given back.
: _PDS-ASK  ( id-a id-u request block -- status )
    >R
    ['] _PAD-DOC-COMPLETE OVER CBR.COMPLETE-XT !
    R@ OVER CBR.COMPLETE-DATA !
    0 R@ _PDS.DONE !
    DUP R@ _PDS.SEND-REQ !
    _PAD-CURRENT-INSTANCE @ CINST-POST-INTENT
    DUP IF
        R@ _PDS.SEND-REQ @ CBR-FREE 0 R@ _PDS.SEND-REQ !
    ELSE
        TRUE _PAD-DOC-SERVICE!
    THEN
    R> DROP ;

: _PAD-DOC-SEND  ( block -- )
    _PSN-B !
    CBR-NEW IF
        DROP S" Not enough memory to post" 2400 ASHELL-TOAST-ERROR EXIT
    THEN
    CPRINC-USER OVER CBR.PRINCIPAL !
    DUP CBR.ARGS _PSN-B @ _PSN-ARGS! IF
        CBR-FREE S" Not enough memory to post" 2400 ASHELL-TOAST-ERROR EXIT
    THEN
    S" resource.send" ROT _PSN-B @ _PDS-ASK ?DUP IF
        CBUS-S-NO-HANDLER = IF
            S" Nothing takes posts for this destination"
        ELSE
            S" The destination refused the post"
        THEN
        2600 ASHELL-TOAST-WARNING EXIT
    THEN
    _PDS-P-SENDING _PSN-B @ _PDS.PHASE !
    S" in review" _PSN-B @ _PDS-NOTE!
    _PAD-UPDATE-STATUS ;

\ ---- Following a post ----

\ The post's request completed: the destination's owner took it, and
\ names its delivery, or it was refused or failed.
: _PDS-SENT  ( request block -- )
    >R
    DUP CBR.STATUS @ CASE
        CBUS-S-OK OF
            S" delivery" 2 PICK CBR.RESULT CV-MAP-FIND ?DUP IF
                R@ _PDS.DELIVERY QLOC-VALUE@ 0=
            ELSE
                0
            THEN
            IF
                _PDS-P-FOLLOW R@ _PDS.PHASE !
                MS@ R@ _PDS.POLL-AT !
                S" sending" R@ _PDS-NOTE!
            ELSE
                _PDS-P-NONE R@ _PDS.PHASE !
                S" sent" R@ _PDS-NOTE!
            THEN
        ENDOF
        CBUS-S-DENIED OF
            _PDS-P-NONE R@ _PDS.PHASE ! S" not sent" R@ _PDS-NOTE!
        ENDOF
        CBUS-S-CANCELLED OF
            _PDS-P-NONE R@ _PDS.PHASE ! S" not sent" R@ _PDS-NOTE!
        ENDOF
        _PDS-P-NONE R@ _PDS.PHASE ! S" could not send" R@ _PDS-NOTE!
    ENDCASE
    DROP R> _PDS-REQ-FREE ;

\ Asks the destination's owner after the post's delivery.
: _PDS-POLL  ( block -- )
    >R
    CBR-NEW IF DROP R> DROP EXIT THEN
    CPRINC-USER OVER CBR.PRINCIPAL !
    R@ _PDS.DELIVERY OVER CBR.ARGS QLOC-VALUE! IF CBR-FREE R> DROP EXIT THEN
    S" delivery.read" ROT R@ _PDS-ASK IF
        _PDS-P-NONE R@ _PDS.PHASE ! S" sent" R@ _PDS-NOTE!
    THEN
    R> DROP ;

\ The owner says why the post failed: "not posted: " and its reason.
: _PDS-FAILED  ( result block -- )
    >R _PDS-P-NONE R@ _PDS.PHASE !
    S" reason" ROT CV-MAP-FIND ?DUP IF
        S" not posted: " ROT DUP CV-DATA@ SWAP CV-LEN@ R@ _PDS-NOTE-KEEP
        IF R> DROP EXIT THEN
    THEN
    S" not posted; retry it from the destination" R> _PDS-NOTE! ;

\ What the destination's owner says of the delivery.  A post the owner
\ does not hold never went out; one still on its way that is neither
\ queued nor sending, the tab says as the owner does, as it follows on.
: _PDS-FOLLOWED  ( request block -- )
    >R
    DUP CBR.STATUS @ ?DUP IF
        CBUS-S-NOT-FOUND = IF S" not sent" ELSE S" sent" THEN
        R@ _PDS-NOTE! _PDS-P-NONE R@ _PDS.PHASE !
        DROP R> _PDS-REQ-FREE EXIT
    THEN
    DUP CBR.RESULT S" state" ROT CV-MAP-FIND ?DUP 0= IF
        DROP _PDS-P-NONE R@ _PDS.PHASE ! S" sent" R@ _PDS-NOTE!
        R> _PDS-REQ-FREE EXIT
    THEN
    DUP CV-DATA@ SWAP CV-LEN@
    2DUP S" delivered" STR-STR= IF
        2DROP DROP _PDS-P-NONE R@ _PDS.PHASE ! S" posted" R@ _PDS-NOTE!
    ELSE 2DUP S" uncertain" STR-STR= IF
        2DROP DROP _PDS-P-NONE R@ _PDS.PHASE !
        S" sent; whether it arrived is not known" R@ _PDS-NOTE!
    ELSE 2DUP S" failed" STR-STR= IF
        2DROP CBR.RESULT R@ _PDS-FAILED
    ELSE
        2DUP S" queued" STR-STR= >R 2DUP S" sending" STR-STR= R> OR IF
            2DROP
        ELSE
            0 0 2SWAP R@ _PDS-NOTE-KEEP DROP
        THEN
        DROP MS@ _PAD-FOLLOW-MS + R@ _PDS.POLL-AT !
    THEN THEN THEN
    R> _PDS-REQ-FREE ;

\ Whether a tab's work is pending: a request in flight, a delivery
\ followed, or a release left due, of an open tab or a closed one.
: _PAD-DOC-PENDING?  ( -- flag )
    _PAD-DOC-RETIRING @ IF -1 EXIT THEN
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-DOC + @ ?DUP IF
            DUP _PDS.SEND-REQ @ OVER _PDS.ATTACHED @ OR
            SWAP _PDS.PHASE @ _PDS-P-FOLLOW = OR IF UNLOOP -1 EXIT THEN
        THEN
    LOOP 0 ;

\ Each tab's post moves on: the releases a dispatch left due are made, a
\ completed request is read, and a delivery being followed is asked after
\ when it is time.  Pad's tick runs it, and its service while any of that
\ is pending, which it asks for again only while some still is.  True
\ when it read a request or asked after a delivery, which the status row
\ shows.
: _PAD-DOC-STEP  ( -- worked? )
    _PAD-DOC-RELEASES
    0 _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-DOC + @ ?DUP IF
            DUP _PDS.SEND-REQ @ IF
                DUP _PDS.DONE @ IF
                    NIP -1 SWAP
                    DUP _PDS.SEND-REQ @ OVER
                    DUP _PDS.PHASE @ _PDS-P-SENDING = IF
                        _PDS-SENT
                    ELSE
                        _PDS-FOLLOWED
                    THEN
                THEN
            THEN
            DUP _PDS.PHASE @ _PDS-P-FOLLOW =
            OVER _PDS.SEND-REQ @ 0= AND
            OVER _PDS.POLL-AT @ MS@ - 0> 0= AND IF
                NIP -1 SWAP DUP _PDS-POLL
            THEN
            DROP
        THEN
    LOOP
    _PAD-DOC-PENDING? _PAD-DOC-SERVICE! ;

: _PAD-DOC-TICK  ( -- )  _PAD-DOC-STEP DROP ;

\ The path is one _PAD-CANON-PATH gave, with its place in hand.  The
\ text is written from the gap buffer in place (_PAD-TEXT-WHOLE).
: _PAD-DO-SAVE-TO  ( fname-a fname-u -- ior )
    _PIO-NAME-U ! _PIO-NAME-A !
    _PIO-NAME-A @ _PIO-NAME-U @ -1 _PAD-DERIVE ?DUP IF
        DUP -4 = IF DROP _PAD-E-NOMEM THEN EXIT
    THEN
    ['] _PAD-REPLACE-WHOLE-TEXT CATCH
    _PAD-TEXT-DONE
    IF -4 EXIT THEN
    _PIO-ACT @ DUP VREPL-S-OK = SWAP VREPL-S-COMMITTED-CLEANUP = OR
    IF 0 EXIT THEN
    _PIO-ACT @ VREPL-S-NOMEM = IF _PAD-E-NOMEM EXIT THEN
    -2 ;

: _PAD-SAVE-CURRENT-AS  ( fname-a fname-u -- ior )
    _PAD-ACTIVE @ 0< IF 2DROP -1 EXIT THEN
    \ A document another owner keeps saves through its owner, under its
    \ own name.
    _PAD-ACTIVE-DOC ?DUP IF
        NIP NIP _PAD-DOC-SAVE DUP 0= IF _PAD-UPDATE-STATUS THEN EXIT
    THEN
    _PAD-CANON-PATH ?DUP IF
        NIP NIP DUP _PAD-E-NO-PLACE <> IF DROP -1 THEN EXIT
    THEN
    _PIO-NAME-U ! _PIO-NAME-A !
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-RESERVED + @ IF
        _PIO-NAME-A @ _PIO-NAME-U @ _PAD-SHARED-PATH? IF
            _PAD-SHARED-SAVE EXIT
        THEN
        \ Saving a shared buffer elsewhere is an explicit export.  Only after
        \ the VFS commit succeeds does it become an ordinary Pad buffer.
        _PIO-NAME-A @ _PIO-NAME-U @ _PAD-HELD-ELSEWHERE? IF _PAD-E-HELD EXIT THEN
        _PIO-NAME-A @ _PIO-NAME-U @ _PAD-DO-SAVE-TO ?DUP IF EXIT THEN
        _PAD-NAME-ACTIVE!
        0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-RESERVED + !
        _PAD-SHARED-DETACH-BUFFER
    ELSE
        _PIO-NAME-A @ _PIO-NAME-U @ _PAD-SHARED-PATH? IF
            _PAD-RESOURCE-MODE @ DUP RSES-M-BLOCKED =
                SWAP RSES-M-STALE = OR IF
                _PAD-E-SHARED-UNAVAILABLE EXIT
            THEN
            _PAD-RESOURCE-MODE @ RSES-M-ACTIVE = IF
                _PAD-E-HELD EXIT
            THEN
        THEN
        _PIO-NAME-A @ _PIO-NAME-U @ _PAD-DO-SAVE-TO ?DUP IF EXIT THEN
        _PAD-NAME-ACTIVE!
    THEN
    0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    _PAD-EXPL @ ?DUP IF EXPL-REFRESH THEN
    _PAD-UPDATE-STATUS
    0 ;

\ Unexpected THROWs at the applet/storage boundary are normalized to -7.
\ Cleanup still runs for every owned fd and buffer; an ordinary short or
\ zero transfer remains the more specific -5.
: _PAD-LOAD-FILE-BODY  ( -- ior )
    _PAD-REPL VREPL-TARGET$ _PAD-REPL VREPL.VFS @ VFS-OPEN
    DUP 0= IF
        DROP -1 EXIT
    THEN
    _PIO-FD !
    _PAD-ACTIVE @ 0< IF -2 EXIT THEN
    _PIO-FD @ VFS-SIZE DUP 0< IF DROP -5 EXIT THEN _PIO-SIZE !
    _PIO-SIZE @ 1 MAX ALLOCATE IF
        DROP -4 EXIT
    THEN
    _PIO-BUF !
    _PIO-BUF @ _PIO-SIZE @ _PIO-FD @ VFS-READ-EXACT IF
        -5 EXIT
    THEN
    _PIO-FD @ FD.INODE @ _PIO-ACT !
    _PAD-LOAD-CLOSE-FD
    _PIO-BUF @ _PIO-SIZE @ _PAD-TXTA @ TXTA-SET-TEXT
    _PAD-TXTA @ TXTA-REFUSED? IF -4 EXIT THEN
    _PAD-NAME-ACTIVE!
    _PIO-ACT @ _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-INODE + !
    0 _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + !
    _PAD-UPDATE-STATUS
    0 ;

: _PAD-LOAD-FREE-BUF  ( -- )
    _PIO-BUF @ ?DUP IF 0 _PIO-BUF ! FREE THEN ;

: _PAD-LOAD-RECORD-CLEANUP-THROW  ( ior -- )
    ?DUP IF
        _PIO-CLEANUP-THROW @ 0= IF _PIO-CLEANUP-THROW ! ELSE DROP THEN
    THEN ;

: _PAD-LOAD-CLEANUP  ( -- )
    0 _PIO-CLEANUP-THROW !
    ['] _PAD-LOAD-CLOSE-FD CATCH _PAD-LOAD-RECORD-CLEANUP-THROW
    ['] _PAD-LOAD-FREE-BUF CATCH _PAD-LOAD-RECORD-CLEANUP-THROW ;

: _PAD-LOAD-FILE-TRANSACTION  ( -- ior )
    0 _PIO-FD ! 0 _PIO-BUF ! 0 _PIO-THROW !
    ['] _PAD-LOAD-FILE-BODY CATCH ?DUP IF
        _PIO-THROW ! -7 _PIO-STATUS !
    ELSE
        _PIO-STATUS !
    THEN
    _PAD-LOAD-CLEANUP
    \ Status precedence is deliberate: a specific primary transfer result
    \ survives later cleanup faults.  Cleanup-only failure after an otherwise
    \ successful load is normalized to -7.  All owned resources have already
    \ passed through independent cleanup stages.
    _PIO-STATUS @ 0= _PIO-CLEANUP-THROW @ 0<> AND IF
        -7
    ELSE
        _PIO-STATUS @
    THEN ;

\ Load a file from path into the active buffer.
: _PAD-LOAD-FILE  ( fname-a fname-u -- ior )
    _PIO-NAME-U ! _PIO-NAME-A !
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-DERIVE-OPEN
    DUP IF EXIT THEN DROP
    _PAD-REPL VREPL-RECOVER DUP _PAD-VREPL-USABLE? 0= IF
        DROP -6 EXIT
    THEN DROP
    ['] _PAD-LOAD-FILE-TRANSACTION VFS-TRANSACTION ;

VARIABLE _POP-IDX
VARIABLE _POP-ORIG

: _PAD-OPEN-PATH  ( fname-a fname-u -- ior )
    _PAD-CANON-PATH ?DUP IF
        NIP NIP DUP _PAD-E-NO-PLACE <> IF DROP -3 THEN EXIT
    THEN
    _PIO-NAME-U ! _PIO-NAME-A !
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-SHARED-PATH? IF
        _PAD-RESOURCE-MODE @ RSES-M-DIRECT <> IF
            _PAD-OPEN-SHARED-LATEST EXIT
        THEN
    THEN
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-HELD-ELSEWHERE? IF _PAD-E-HELD EXIT THEN
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-DERIVE-OPEN ?DUP IF EXIT THEN
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-FIND-BUFFER DUP 0>= IF
        _PAD-BUF-SWITCH 0 EXIT
    THEN
    DROP
    \ Recovery must precede the existence probe.  A crash may leave only a
    \ valid backup plus intent state, in which case the target is supposed
    \ to be missing until VREPL restores it.
    _PAD-REPL VREPL-RECOVER DUP _PAD-VREPL-USABLE? 0= IF
        DROP -6 EXIT
    THEN DROP
    \ Do not preflight with a second open: the checked load transaction owns
    \ open/read/close and can distinguish an absent target from a contained
    \ THROW without duplicating selector and descriptor lifetime.
    _PAD-ACTIVE @ _POP-ORIG !
    _PAD-BUF-OPEN DUP 0< IF EXIT THEN
    _POP-IDX !
    _PIO-NAME-A @ _PIO-NAME-U @ _PAD-LOAD-FILE DUP IF
        _POP-IDX @ _PAD-BUF-CLOSE
        _POP-ORIG @ DUP 0>= IF
            DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ IF _PAD-BUF-SWITCH
            ELSE DROP THEN
        ELSE DROP THEN
    THEN ;

\ _PAD-OPEN-IN ( fname-a fname-u place -- ior )
\   Open the document at a path of a place of this instance's set.
: _PAD-OPEN-IN  ( fname-a fname-u place -- ior )
    _PAD-PATH-PLACE ! _PAD-OPEN-PATH ;

: _PAD-REPORT-OPEN-RESULT  ( ior -- )
    DUP 0= IF DROP EXIT THEN
    DUP _PAD-E-NO-PLACE = IF
        DROP S" No documents place: name one, vfs://<place>/<path>"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-HELD = IF
        DROP S" A shared document lives in this file; open it from its owner"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP -1 = IF DROP S" File not found" 2000 ASHELL-TOAST-WARNING EXIT THEN
    DUP -2 = IF DROP S" Max buffers reached" 2000 ASHELL-TOAST-WARNING EXIT THEN
    DUP -3 = IF
        DROP S" Invalid or unsupported path" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP -4 = IF
        DROP S" Not enough memory for this document" 2500
        ASHELL-TOAST-WARNING EXIT
    THEN
    DUP -5 = IF
        DROP S" File read failed; document was not changed"
        2500 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP -6 = IF
        DROP S" File recovery is required before opening"
        2500 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP -7 = IF
        DROP S" File open failed safely after an internal storage fault"
        2800 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _PAD-E-SHARED-UNAVAILABLE = IF
        DROP S" Shared Daybook resource is unavailable"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-STALE = IF
        DROP S" changed elsewhere; reload before saving"
        2600 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-OWNER-UNAVAILABLE = IF
        DROP S" The document's owner is not running" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-DOCUMENT-FAILED = IF
        DROP S" The document could not be read" 2400 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP S" Shared Daybook open failed" 2400 ASHELL-TOAST-ERROR ;

\ =====================================================================
\  S11b -- Following links
\ =====================================================================
\
\  Ctrl and a click on a Markdown link opens the file it names, as
\  utils/fs/link-path.f resolves it from the folder of the file that holds
\  the link.  A target with a scheme, such as https:, is not a file, and
\  Pad opens nothing for it.

\ _PAD-FOLLOW ( line-a line-u pos widget -- )
\   The editor's follow word.  The target becomes a path in the link
\   buffer before anything that could reuse the textarea's copy of the
\   line.
: _PAD-FOLLOW  ( line-a line-u pos widget -- )
    DROP SYN-MD-LINK-AT 0= IF 2DROP EXIT THEN
    _PAD-ACTIVE @ 0< IF 0 0 ELSE
        _PAD-ACTIVE @ _PAD-BUF-ENTRY DUP _PBE-FNAME-A + @
        SWAP _PBE-FNAME-L + @
    THEN
    _PAD-LINK-BUF IRES-VFS-PATH-MAX LPATH-RESOLVE
    CASE
        LPATH-S-OK OF
            _PAD-LINK-BUF SWAP _PAD-OPEN-PATH _PAD-REPORT-OPEN-RESULT
        ENDOF
        LPATH-S-EMPTY OF DROP ENDOF
        LPATH-S-SCHEME OF
            DROP S" Pad opens only links to files" 2200 ASHELL-TOAST-WARNING
        ENDOF
        >R DROP -3 _PAD-REPORT-OPEN-RESULT R>
    ENDCASE ;

: _PAD-REPORT-SAVE-ERROR  ( ior -- )
    DUP _PAD-E-STALE = IF
        DROP S" changed elsewhere; reload before saving"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-SHARED-UNAVAILABLE = IF
        DROP S" Shared Daybook resource is unavailable"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-READ-ONLY-PLACE = IF
        DROP S" This place is read-only" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-NO-PLACE = IF
        DROP S" No documents place: name one, vfs://<place>/<path>"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-HELD = IF
        DROP S" A shared document lives in this file; its owner saves it"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PAD-E-NOMEM = IF
        DROP S" Not enough memory to save this document"
        2500 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _PAD-E-OWNER-UNAVAILABLE = IF
        DROP S" The document's owner is not running" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DROP S" Save failed" 2000 ASHELL-TOAST-ERROR ;

\ =====================================================================
\  S12 -- Explorer Callback
\ =====================================================================

: _PAD-ON-EXPL-OPEN  ( inode place explorer -- )
    DROP
    OVER 0= IF 2DROP EXIT THEN
    OVER IN.TYPE @ VFS-T-FILE <> IF 2DROP EXIT THEN
    DUP >R _PAD-PATH-BUF IRES-VFS-PATH-MAX PLACE-PATH IF
        DROP R> DROP
        S" Path exceeds Pad's safe path limit" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-PATH-BUF SWAP R> _PAD-OPEN-IN
    _PAD-REPORT-OPEN-RESULT ;

\ =====================================================================
\  S13 -- Actions: File Menu
\ =====================================================================

: _PAD-DO-NEW  ( elem -- )
    DROP
    _PAD-BUF-OPEN DUP 0< IF _PAD-REPORT-OPEN-RESULT EXIT THEN DROP
    _PAD-TXTA @ ?DUP IF TXTA-CLEAR THEN
    _PAD-UPDATE-STATUS ;

VARIABLE _PPS-MODE
VARIABLE _PPS-LA
VARIABLE _PPS-LU
VARIABLE _PPS-IA
VARIABLE _PPS-IU

: _PAD-SHOW-PROMPT  ( mode label-a label-u initial-a initial-u -- )
    _PPS-IU ! _PPS-IA ! _PPS-LU ! _PPS-LA ! _PPS-MODE !
    _PAD-PROMPT @ 0= IF EXIT THEN
    _PPS-MODE @ _PAD-PROMPT-MODE !
    _PPS-LA @ _PPS-LU @ _PPS-IA @ _PPS-IU @
        _PAD-PROMPT @ PRM-SHOW ;

: _PAD-SHOW-SAVE-AS  ( -- )
    _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-ACTIVE-DOC IF
        S" This document is kept by its owner; Save keeps it there"
        2600 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-PRM-SAVE-AS S" Save as:"
    _PAD-ACTIVE @ _PAD-BUF-ENTRY
    DUP _PBE-FNAME-A + @ SWAP _PBE-FNAME-L + @
    _PAD-SHOW-PROMPT ;

: _PAD-DO-OPEN  ( elem -- )
    DROP
    _PAD-PRM-OPEN S" Open:" 0 0 _PAD-SHOW-PROMPT ;

: _PAD-DO-SAVE  ( elem -- )
    DROP
    _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-FNAME-L + @ 0=
    _PAD-ACTIVE-DOC 0= AND IF
        _PAD-SHOW-SAVE-AS EXIT
    THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY DUP _PBE-FNAME-A + @ SWAP _PBE-FNAME-L + @
    _PAD-SAVE-CURRENT-AS
    DUP IF _PAD-REPORT-SAVE-ERROR EXIT THEN DROP
    S" Saved" 1500 ASHELL-TOAST
    _PAD-UPDATE-STATUS ;

: _PAD-DO-SAVE-AS  ( elem -- )
    DROP _PAD-SHOW-SAVE-AS ;

\ Hand off a saved file by its place-relative locator. Only the recipient
\ can resolve that locator in its own grants. Desk chooses the inspector.
: _PAD-INSPECT-DONE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF
        S" The inspector could not read this file" 2400 ASHELL-TOAST-WARNING
    THEN CBR-FREE ;

: _PAD-DO-INSPECT-FILE  ( elem -- )
    DROP _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY
    DUP _PBE-RESERVED + @ _PAD-ACTIVE-DOC OR IF
        DROP S" Inspection needs a saved file" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PBE-DIRTY + @ OVER _PBE-FNAME-L + @ 0= OR IF
        DROP S" Save this file before inspecting it" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    CBR-NEW IF 2DROP S" Cannot allocate request" 2200 ASHELL-TOAST-ERROR EXIT THEN
    >R DUP _PBE-FNAME-A + @ OVER _PBE-FNAME-L + @ ROT _PBE-PLACE + @
    R@ CBR.ARGS IRES-PLACE! IF
        R> CBR-FREE S" Cannot share this path" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    CPRINC-COMPONENT R@ CBR.PRINCIPAL !
    ['] _PAD-INSPECT-DONE R@ CBR.COMPLETE-XT !
    S" resource.inspect" R@ _PAD-CURRENT-INSTANCE @ CINST-POST-INTENT IF
        R> CBR-FREE S" No file inspector available" 2200 ASHELL-TOAST-WARNING EXIT
    THEN R> DROP ;

\ Post: the active tab's text goes to its destination, saved first, once
\ the person confirms it in Desk's review.
: _PAD-DO-POST  ( elem -- )
    DROP
    _PAD-ACTIVE-DOC DUP IF DUP _PDS.PROFILE @ 0= IF DROP 0 THEN THEN
    ?DUP 0= IF
        S" Post needs a document opened for a destination"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _PDS.PHASE @ IF
        DROP S" This document's post is under way" 2000 ASHELL-TOAST EXIT
    THEN
    DUP _PDS.COUNT @ 0= IF DROP S" Nothing to post" 2000 ASHELL-TOAST EXIT THEN
    DUP _PDS.LIMIT-AT @ 0< 0= IF
        DROP S" The text passes what the destination takes"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + @ IF
        DUP _PAD-DOC-SAVE ?DUP IF NIP _PAD-REPORT-SAVE-ERROR EXIT THEN
        _PAD-UPDATE-STATUS
    THEN
    _PAD-DOC-SEND ;


VARIABLE _PSA-ORIG
VARIABLE _PSA-SAVED
VARIABLE _PSA-SKIPPED
VARIABLE _PSA-FAILED
VARIABLE _PSA-STALE

: _PAD-DO-SAVE-ALL  ( elem -- )
    DROP
    _PAD-ACTIVE @ _PSA-ORIG !
    0 _PSA-SAVED ! 0 _PSA-SKIPPED ! 0 _PSA-FAILED ! 0 _PSA-STALE !
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY DUP _PBE-FLAGS + @ IF
            DUP _PBE-DIRTY + @ IF
                DUP _PBE-FNAME-L + @ 0= OVER _PBE-DOC + @ 0= AND IF
                    DROP 1 _PSA-SKIPPED +!
                ELSE
                    DROP I _PAD-BUF-SWITCH
                    I _PAD-BUF-ENTRY DUP _PBE-FNAME-A + @
                    SWAP _PBE-FNAME-L + @ _PAD-SAVE-CURRENT-AS
                    DUP IF
                        _PAD-E-STALE = IF -1 _PSA-STALE ! THEN
                        1 _PSA-FAILED +!
                    ELSE
                        DROP
                        1 _PSA-SAVED +!
                    THEN
                THEN
            ELSE
                DROP
            THEN
        ELSE
            DROP
        THEN
    LOOP
    _PSA-ORIG @ DUP 0>= IF
        DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ IF
            _PAD-BUF-SWITCH
        ELSE DROP THEN
    ELSE DROP THEN
    _PAD-EXPL @ ?DUP IF EXPL-REFRESH THEN
    _PAD-UPDATE-STATUS
    _PSA-STALE @ IF
        S" changed elsewhere; reload before saving"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    _PSA-FAILED @ IF
        S" Some buffers failed to save" 2500 ASHELL-TOAST-ERROR EXIT
    THEN
    _PSA-SKIPPED @ IF
        S" Saved named buffers; untitled buffers remain" 2500 ASHELL-TOAST-WARNING EXIT
    THEN
    _PSA-SAVED @ IF
        S" All modified buffers saved" 1800 ASHELL-TOAST
    ELSE
        S" Nothing to save" 1200 ASHELL-TOAST
    THEN ;

: _PAD-HAS-DIRTY?  ( -- flag )
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY DUP _PBE-FLAGS + @ IF
            _PBE-DIRTY + @ IF TRUE UNLOOP EXIT THEN
        ELSE DROP THEN
    LOOP
    FALSE ;

\ =====================================================================
\  S13b -- Trusted-local Build & Install
\ =====================================================================

VARIABLE _PBUILD-ENTRY
VARIABLE _PBUILD-STATUS
VARIABLE _PBUILD-DIAG-A
VARIABLE _PBUILD-DIAG-U

\ The output panel's text lies in a gap buffer of Pad's own, which grows
\ with what is said and which the panel's text area shows.  It begins
\ empty, with the room its first appends take.
: _PAD-OUTPUT-INIT  ( -- )
    0 _PAD-OUTPUT-SHORT !
    0 GB-NEW IF DROP -59 THROW THEN _PAD-OUT-GB !
    _PAD-E-OUTPUT @ ?DUP IF
        UTUI-WIDGET@ DUP _PAD-OUT-TXTA !
        ?DUP IF _PAD-OUT-GB @ SWAP TXTA-BIND-GB THEN
    THEN ;

\ The panel's text area gives the gap buffer back before UIDL frees it.
: _PAD-OUTPUT-FINI  ( -- )
    _PAD-OUT-TXTA @ ?DUP IF TXTA-UNBIND-GB THEN
    _PAD-OUT-GB @ GB-FREE  0 _PAD-OUT-GB ! ;

: _PAD-OUTPUT-RESET  ( -- )
    0 _PAD-OUTPUT-SHORT !
    _PAD-OUT-TXTA @ ?DUP IF TXTA-CLEAR EXIT THEN
    _PAD-OUT-GB @ GB-CLEAR ;

\ Each append goes at the end.  One memory cannot hold is refused, and
\ every one after it until the next reset, so the output keeps the text
\ up to there and _PAD-OUTPUT-SHOW says that memory ran short.
: _PAD-OUTPUT-APPEND  ( addr len -- )
    _PAD-OUTPUT-SHORT @ IF 2DROP EXIT THEN
    _PAD-OUT-GB @ DUP GB-LEN OVER GB-MOVE! GB-INS
    GB-REFUSED? IF -1 _PAD-OUTPUT-SHORT ! THEN ;

CREATE _PAD-OUT-BYTE 1 ALLOT
: _PAD-OUTPUT-CHAR  ( c -- )
    _PAD-OUT-BYTE C!  _PAD-OUT-BYTE 1 _PAD-OUTPUT-APPEND ;

: _PAD-OUTPUT-NL  ( -- ) 10 _PAD-OUTPUT-CHAR ;

: _PAD-OUTPUT-NUM  ( n -- ) NUM>STR _PAD-OUTPUT-APPEND ;

\ The View menu checks the sidebar and the output panel while they show,
\ and Show Hidden Files while hidden files show.
: _PAD-VIEW-CHECKS  ( -- )
    _PAD-SIDEBAR-VIS @ S" view-sidebar" UTUI-BY-ID UTUI-CHECKED!
    _PAD-OUTPUT-VIS @ S" view-output" UTUI-BY-ID UTUI-CHECKED!
    _PAD-SHOW-HIDDEN @ S" view-hidden" UTUI-BY-ID UTUI-CHECKED! ;

\ The panel shows the output with its caret after the last line, in
\ view.  Output cut short for want of memory is told.
: _PAD-OUTPUT-SHOW  ( -- )
    -1 _PAD-OUTPUT-VIS !
    _PAD-E-EO-SPLIT @ ?DUP IF S" ratio" S" 80" UTUI-SET-ATTR THEN
    _PAD-OUT-TXTA @ ?DUP IF
        >R _PAD-OUT-GB @ GB-LEN 0 -1 R> TXTA-VIEW!
    THEN
    _PAD-VIEW-CHECKS
    _PAD-OUTPUT-SHORT @ IF
        S" Not enough memory for all of the output" 2600 ASHELL-TOAST-ERROR
    THEN ;

: _PAD-DIAG-RESET  ( -- )
    0 _PAD-DIAG-PATH-U !
    0 _PAD-DIAG-LINE !
    0 _PAD-DIAG-COLUMN !
    0 _PAD-DIAG-VALID ! ;

: _PAD-DIAG-CAPTURE  ( -- )
    ABUILD-SOURCE-PATH _PBUILD-DIAG-U ! _PBUILD-DIAG-A !
    _PBUILD-DIAG-U @ 0= IF EXIT THEN
    _PBUILD-DIAG-U @ _PAD-FNAME-CAP MIN DUP _PAD-DIAG-PATH-U !
    _PBUILD-DIAG-A @ _PAD-DIAG-PATH ROT CMOVE
    ABUILD-EVAL-LINE _PAD-DIAG-LINE !
    \ MegaPad reports a zero-based evaluator byte column; Pad presents and
    \ navigates one-based coordinates.
    ABUILD-EVAL-COLUMN 1+ _PAD-DIAG-COLUMN !
    _PAD-DIAG-LINE @ 0> _PAD-DIAG-VALID ! ;

: _PAD-BUILD-DIAG-LOCATION  ( -- )
    _PAD-DIAG-VALID @ 0= IF EXIT THEN
    _PAD-DIAG-PATH _PAD-DIAG-PATH-U @ _PAD-OUTPUT-APPEND
    S" :" _PAD-OUTPUT-APPEND
    _PAD-DIAG-LINE @ _PAD-OUTPUT-NUM
    S" :" _PAD-OUTPUT-APPEND
    _PAD-DIAG-COLUMN @ _PAD-OUTPUT-NUM _PAD-OUTPUT-NL ;

: _PAD-BUILD-COMPILE-ERROR  ( -- )
    _PAD-BUILD-DIAG-LOCATION
    ABUILD-EVAL-STATUS EVAL-S-THROW = IF
        S" Source evaluation threw " _PAD-OUTPUT-APPEND
        ABUILD-EVAL-THROW _PAD-OUTPUT-NUM
        S"  at line " _PAD-OUTPUT-APPEND
        ABUILD-EVAL-LINE _PAD-OUTPUT-NUM _PAD-OUTPUT-NL
        S" Nothing was installed; the build dictionary was discarded."
            _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
        _PAD-DIAG-VALID @ IF
            S" F4 opens this diagnostic." _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
        THEN
        EXIT
    THEN
    S" Checked compilation failed at line " _PAD-OUTPUT-APPEND
    ABUILD-EVAL-LINE _PAD-OUTPUT-NUM
    S" , column " _PAD-OUTPUT-APPEND
    ABUILD-EVAL-COLUMN 1+ _PAD-OUTPUT-NUM _PAD-OUTPUT-NL
    ABUILD-EVAL-TOKEN DUP IF
        S" Token: " _PAD-OUTPUT-APPEND _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
    ELSE
        2DROP
    THEN
    S" Nothing was installed; the build dictionary was discarded."
        _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
    _PAD-DIAG-VALID @ IF
        S" F4 opens this diagnostic." _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
    THEN ;

: _PAD-BUILD-GENERIC-ERROR  ( status -- )
    DUP ABUILD-E-UNSUPPORTED = IF
        DROP S" Nothing was built: applets are machine code, and this system compiles none."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-SETUP = IF
        DROP S" Build service is not connected to Desk's catalog."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-MANIFEST = IF
        DROP S" Project or generated installed manifest is invalid."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-ENTRY = IF
        DROP S" The declared entry was not defined as a named image export."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-CATALOG = IF
        DROP ABUILD-LAST-DETAIL ACAT-S-BUSY = IF
            S" Close the running applet before rebuilding this stable ID."
        ELSE
            S" Image and manifest are safe, but the catalog commit failed."
        THEN
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-COLLISION = IF
        DROP S" A content-address collision was detected; no file was replaced."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DUP ABUILD-E-UNCONFIRMED = IF
        DROP S" Nothing was built: the install was not allowed."
        _PAD-OUTPUT-APPEND EXIT
    THEN
    DROP S" Build failed safely before the catalog commit."
    _PAD-OUTPUT-APPEND ;

\ An install builds native code that runs with the machine's full
\ authority, so Pad asks the applet builder first and builds only once the
\ user allows it in Desk's question (_PAD-BUILD-TICK).  Pad keeps a copy
\ of the project's path while the question waits.
: _PAD-BUILD-ASK  ( path-a path-u place -- )
    2 PICK 2 PICK 2 PICK ABUILD-ASK ?DUP IF
        >R DROP 2DROP
        R> ABUILD-E-BUSY = IF
            S" Another install is waiting for its answer"
        ELSE
            S" This project cannot be installed"
        THEN
        2DUP _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL _PAD-OUTPUT-SHOW
        2600 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-BUILD-PLACE !
    MFT-PATH-MAX MIN DUP _PAD-BUILD-PATH-U !  _PAD-BUILD-PATH SWAP MOVE
    -1 _PAD-BUILD-ASKED !
    S" Waiting for the install to be allowed in Desk's question"
        _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
    _PAD-OUTPUT-SHOW ;

: _PAD-DO-BUILD-INSTALL  ( elem -- )
    DROP
    _PAD-ACTIVE @ 0< IF
        S" Open a project manifest before building" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-FNAME-L + @ 0= IF
        S" Save the project manifest before building" 2600 ASHELL-TOAST-WARNING EXIT
    THEN
    _PAD-HAS-DIRTY? IF
        0 _PAD-DO-SAVE-ALL
        _PSA-FAILED @ IF
            S" Build stopped because a modified file could not be saved"
                3000 ASHELL-TOAST-ERROR EXIT
        THEN
    THEN
    _PAD-OUTPUT-RESET _PAD-DIAG-RESET
    S" Build & Install" _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
    _PAD-ACTIVE @ _PAD-BUF-ENTRY
    DUP _PBE-FNAME-A + @ OVER _PBE-FNAME-L + @ ROT _PBE-PLACE + @
    _PAD-BUILD-ASK ;

\ The answer came, and the user allowed it: build and install the project
\ asked about.
: _PAD-BUILD-RUN  ( -- )
    _PAD-BUILD-PATH _PAD-BUILD-PATH-U @ _PAD-BUILD-PLACE @
    ABUILD-INSTALL _PBUILD-STATUS ! _PBUILD-ENTRY !
    _PBUILD-STATUS @ 0= IF
        S" Installed: " _PAD-OUTPUT-APPEND
        _PBUILD-ENTRY @ ACE-ID$ _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
        S" Manifest: " _PAD-OUTPUT-APPEND
        ABUILD-INSTALLED-PATH _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
        S" Launch or focus it from Desk with Alt+H."
            _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL
        _PAD-EXPL @ ?DUP IF EXPL-REFRESH THEN
        S" Applet installed" 1800 ASHELL-TOAST
    ELSE
        _PBUILD-STATUS @ ABUILD-E-COMPILE = IF
            _PAD-DIAG-CAPTURE
            _PAD-BUILD-COMPILE-ERROR
        ELSE
            _PBUILD-STATUS @ _PAD-BUILD-GENERIC-ERROR _PAD-OUTPUT-NL
        THEN
        S" Build & Install failed" 2600 ASHELL-TOAST-ERROR
    THEN
    _PAD-OUTPUT-SHOW ;

: _PAD-BUILD-FORGET  ( -- )
    0 _PAD-BUILD-ASKED !  0 _PAD-BUILD-PLACE !
    _PAD-BUILD-PATH MFT-PATH-MAX 0 FILL  0 _PAD-BUILD-PATH-U ! ;

\ Follows the question this instance asked: allowed, it builds; refused,
\ it says so; withdrawn, it forgets it.
: _PAD-BUILD-TICK  ( -- )
    _PAD-BUILD-ASKED @ 0= IF EXIT THEN
    ABUILD-QUESTION@ CASE
        ABUILD-Q-ALLOWED OF _PAD-BUILD-RUN _PAD-BUILD-FORGET ENDOF
        ABUILD-Q-REFUSED OF
            ABUILD-WITHDRAW _PAD-BUILD-FORGET
            S" Not installed: the install was cancelled"
                _PAD-OUTPUT-APPEND _PAD-OUTPUT-NL _PAD-OUTPUT-SHOW
            S" Install cancelled" 1600 ASHELL-TOAST
        ENDOF
        ABUILD-Q-NONE OF _PAD-BUILD-FORGET ENDOF
    ENDCASE ;

\ A close question names its buffer; it closes only while still open.
: _PAD-CLOSE-TAB-CONFIRMED  ( confirmed? index -- )
    SWAP 0= IF DROP EXIT THEN
    DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ IF _PAD-BUF-CLOSE ELSE DROP THEN ;

: _PAD-DO-CLOSE-TAB  ( elem -- )
    DROP
    _PAD-ACTIVE @ 0< IF EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + @ 0= IF
        _PAD-ACTIVE @ _PAD-BUF-CLOSE EXIT
    THEN
    S" Discard unsaved changes?" S" Discard"
        ['] _PAD-CLOSE-TAB-CONFIRMED _PAD-ACTIVE @ DLG-CONFIRM DROP ;

: _PAD-CLOSE-ALL-NOW  ( -- )
    BEGIN _PAD-BUF-CNT @ 0> WHILE
        _PAD-ACTIVE @ 0< IF
            _PAD-MAX-BUFS 0 DO
                I _PAD-BUF-ENTRY _PBE-FLAGS + @ IF
                    I _PAD-ACTIVE ! LEAVE
                THEN
            LOOP
        THEN
        _PAD-ACTIVE @ 0< IF EXIT THEN
        _PAD-ACTIVE @ _PAD-BUF-CLOSE
    REPEAT ;

: _PAD-CLOSE-ALL-CONFIRMED  ( confirmed? context -- )
    DROP IF _PAD-CLOSE-ALL-NOW THEN ;

: _PAD-DO-CLOSE-ALL  ( elem -- )
    DROP
    _PAD-HAS-DIRTY? 0= IF _PAD-CLOSE-ALL-NOW EXIT THEN
    S" Close all and discard unsaved changes?" S" Discard"
        ['] _PAD-CLOSE-ALL-CONFIRMED 0 DLG-CONFIRM DROP ;

: _PAD-DO-QUIT  ( elem -- )
    DROP ASHELL-QUIT ;

\ =====================================================================
\  S14 -- Actions: Clipboard
\ =====================================================================

\ _PAD-CLIP-SEL ( txta -- flag )
\   Copy the selection to the clipboard.  False when there is none, or
\   when memory cannot hold the copy, which a warning reports; a cut then
\   deletes nothing.
: _PAD-CLIP-SEL  ( txta -- flag )
    DUP TXTA-SELECTION? 0= IF DROP 0 EXIT THEN
    TXTA-GET-SEL DUP 0= IF 2DROP -1 ELSE CLIP-COPY THEN IF
        S" Not enough memory to copy the selection" 2500
        ASHELL-TOAST-WARNING 0 EXIT
    THEN -1 ;

: _PAD-DO-COPY  ( elem -- )
    DROP
    _PAD-TXTA @ DUP 0= IF DROP EXIT THEN
    _PAD-CLIP-SEL 0= IF EXIT THEN
    S" Copied" 1000 ASHELL-TOAST ;

: _PAD-DO-CUT  ( elem -- )
    DROP
    _PAD-TXTA @ DUP 0= IF DROP EXIT THEN
    DUP _PAD-CLIP-SEL 0= IF DROP EXIT THEN
    TXTA-DEL-SEL DROP ;

: _PAD-DO-PASTE  ( elem -- )
    DROP
    CLIP-PASTE
    DUP 0= IF 2DROP EXIT THEN
    _PAD-TXTA @ DUP 0= IF DROP 2DROP EXIT THEN
    TXTA-INS-STR ;

: _PAD-DO-SELECT-ALL  ( elem -- )
    DROP
    _PAD-TXTA @ ?DUP IF TXTA-SELECT-ALL _PAD-UPDATE-POS THEN ;

VARIABLE _PSR-START
VARIABLE _PSR-END

: _PAD-SELECT-RANGE  ( start end -- )
    _PSR-END ! _PSR-START !
    _PAD-TXTA @ 0= IF EXIT THEN
    _PSR-START @ _PSR-END @ _PAD-TXTA @ TXTA-SELECT
    _PAD-UPDATE-POS ;

VARIABLE _PLR-GB
VARIABLE _PLR-LINE
VARIABLE _PLR-START
VARIABLE _PLR-END

: _PAD-CURRENT-LINE-RANGE  ( -- start end )
    _PAD-TXTA @ TXTA-GB@ _PLR-GB !
    _PLR-GB @ GB-CURSOR-LINE _PLR-LINE !
    _PLR-LINE @ _PLR-GB @ GB-LINE-OFF DUP _PLR-START !
    _PLR-LINE @ _PLR-GB @ GB-LINE-LEN + _PLR-END !
    _PLR-LINE @ 1+ _PLR-GB @ GB-LINES < IF
        1 _PLR-END +!
    ELSE
        _PLR-START @ 0> IF -1 _PLR-START +! THEN
    THEN
    _PLR-START @ _PLR-END @ ;

: _PAD-DO-DELETE-LINE  ( elem -- )
    DROP
    _PAD-TXTA @ 0= IF EXIT THEN
    _PAD-CURRENT-LINE-RANGE 2DUP = IF 2DROP EXIT THEN
    _PAD-SELECT-RANGE
    _PAD-TXTA @ TXTA-DEL-SEL DROP ;

\ =====================================================================
\  S15 -- Actions: Undo / Redo
\ =====================================================================
\
\  The menu's Undo and Redo do what Ctrl+Z and Ctrl+Y do in the editor;
\  the text area fires its change callback when an edit is undone.

: _PAD-DO-UNDO  ( elem -- )
    DROP
    _PAD-TXTA @ ?DUP 0= IF EXIT THEN
    TXTA-UNDO ;

: _PAD-DO-REDO  ( elem -- )
    DROP
    _PAD-TXTA @ ?DUP 0= IF EXIT THEN
    TXTA-REDO ;

\ =====================================================================
\  S16 -- Actions: Find / Replace / Goto
\ =====================================================================

VARIABLE _PFT-A
VARIABLE _PFT-U
VARIABLE _PFT-GB
VARIABLE _PFT-START
VARIABLE _PFT-MATCH

VARIABLE _PSQ-A
VARIABLE _PSQ-U
VARIABLE _PSQ-SCOPE
VARIABLE _PSN-BUF
VARIABLE _PSN-POS
VARIABLE _PSN-GB
VARIABLE _PSN-MATCH
VARIABLE _PSLC-POS
VARIABLE _PSLC-GB
VARIABLE _PSLC-LINE
VARIABLE _PSLC-COLUMN
VARIABLE _PSRP-BUF
VARIABLE _PSRP-GB
VARIABLE _PSRP-POS
VARIABLE _PSRP-MATCH
VARIABLE _PSRP-LINE
VARIABLE _PSRP-COLUMN
VARIABLE _PSRP-TOTAL
VARIABLE _PSOL-GB
VARIABLE _PSOL-START

VARIABLE _PKC-A
VARIABLE _PKC-U
VARIABLE _PKC-AT
VARIABLE _PKC-UAT

\ _PAD-KEEP ( a u a-cell u-cell -- ok? )
\   Keep a copy of the U bytes at A, a text to search for, in a block of
\   the heap sized to them, which replaces the one A-CELL held, wiped;
\   U goes in U-CELL.  False, with the old copy kept and a warning shown,
\   when memory cannot hold the new one.
: _PAD-KEEP  ( a u a-cell u-cell -- ok? )
    _PKC-UAT ! _PKC-AT ! _PKC-U ! _PKC-A !
    _PKC-U @ 1 MAX ALLOCATE IF
        DROP S" Not enough memory to search for that text" 2400 ASHELL-TOAST-WARNING
        0 EXIT
    THEN
    _PKC-A @ OVER _PKC-U @ CMOVE
    _PKC-AT @ _PKC-UAT @ _PAD-UNKEEP
    _PKC-AT @ !  _PKC-U @ _PKC-UAT @ ! -1 ;

\ The text searched for, whole.
: _PAD-SEARCH-QUERY$  ( -- a u )
    _PAD-SEARCH-QUERY-A @ _PAD-SEARCH-QUERY-U @ ;

\ A search for the text at ADDR, kept whole, in SCOPE.  False, searching
\ for nothing new, when memory cannot keep the text (_PAD-KEEP).
: _PAD-SEARCH-SET  ( addr len scope -- ok? )
    _PSQ-SCOPE ! _PSQ-U ! _PSQ-A !
    _PSQ-A @ _PSQ-U @ _PAD-SEARCH-QUERY-A _PAD-SEARCH-QUERY-U _PAD-KEEP
    0= IF 0 EXIT THEN
    _PSQ-SCOPE @ _PAD-SEARCH-SCOPE !
    _PAD-ACTIVE @ _PAD-SEARCH-BUF !
    _PSQ-SCOPE @ _PAD-SEARCH-CURRENT = _PAD-TXTA @ 0<> AND IF
        _PAD-TXTA @ TXTA-CURSOR@
    ELSE
        0
    THEN _PAD-SEARCH-POS ! -1 ;

: _PAD-SEARCH-CURRENT!  ( addr len -- ok? )
    _PAD-SEARCH-CURRENT _PAD-SEARCH-SET ;

: _PAD-SEARCH-OPEN!  ( addr len -- ok? )
    _PAD-SEARCH-OPEN _PAD-SEARCH-SET ;

\ Convert a byte offset to one-based line and byte-column coordinates.
: _PAD-POS-LINE-COLUMN  ( pos gb -- line column )
    _PSLC-GB !
    0 MAX _PSLC-GB @ GB-LEN MIN _PSLC-POS !
    1 _PSLC-LINE ! 1 _PSLC-COLUMN !
    _PSLC-POS @ 0 ?DO
        I _PSLC-GB @ GB-BYTE@ 10 = IF
            1 _PSLC-LINE +! 1 _PSLC-COLUMN !
        ELSE
            1 _PSLC-COLUMN +!
        THEN
    LOOP
    _PSLC-LINE @ _PSLC-COLUMN @ ;

: _PAD-OUTPUT-BUF-LABEL  ( index -- )
    DUP _PSRP-BUF ! _PAD-BUF-ENTRY
    DUP _PBE-FNAME-L + @ DUP IF
        >R _PBE-FNAME-A + @ R> _PAD-OUTPUT-APPEND
    ELSE
        2DROP S" Untitled#" _PAD-OUTPUT-APPEND
        _PSRP-BUF @ 1+ _PAD-OUTPUT-NUM
    THEN ;

\ The matching line, whole: the panel scrolls across a long one.  A tab
\ shows as a space and another control byte as "?".
: _PAD-OUTPUT-SEARCH-LINE  ( line# gb -- )
    _PSOL-GB !
    DUP _PSOL-GB @ GB-LINE-OFF _PSOL-START !
    _PSOL-GB @ GB-LINE-LEN 0 ?DO
        _PSOL-START @ I + _PSOL-GB @ GB-BYTE@
        DUP 9 = IF DROP 32 ELSE DUP 32 < IF DROP [CHAR] ? THEN THEN
        _PAD-OUTPUT-CHAR
    LOOP ;

: _PAD-SEARCH-COUNT-OPEN  ( -- count )
    0
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY DUP _PBE-FLAGS + @ IF
            _PBE-GB + @ >R
            _PAD-SEARCH-QUERY$ R>
            SRCH-COUNT +
        ELSE
            DROP
        THEN
    LOOP ;

: _PAD-SEARCH-REPORT-ENTRY  ( -- )
    _PSRP-BUF @ _PAD-OUTPUT-BUF-LABEL
    S" :" _PAD-OUTPUT-APPEND
    _PSRP-MATCH @ _PSRP-GB @ _PAD-POS-LINE-COLUMN
    _PSRP-COLUMN ! _PSRP-LINE !
    _PSRP-LINE @ _PAD-OUTPUT-NUM S" :" _PAD-OUTPUT-APPEND
    _PSRP-COLUMN @ _PAD-OUTPUT-NUM S" : " _PAD-OUTPUT-APPEND
    _PSRP-LINE @ 1- _PSRP-GB @ _PAD-OUTPUT-SEARCH-LINE
    _PAD-OUTPUT-NL ;

\ Every match of the buffer, until memory cannot hold more output.
: _PAD-SEARCH-REPORT-BUFFER  ( index -- )
    _PAD-OUTPUT-SHORT @ IF DROP EXIT THEN
    DUP _PSRP-BUF ! _PAD-BUF-ENTRY DUP _PBE-FLAGS + @ 0= IF
        DROP EXIT
    THEN
    _PBE-GB + @ _PSRP-GB ! 0 _PSRP-POS !
    BEGIN
        _PSRP-POS @ _PAD-SEARCH-QUERY$
            _PSRP-GB @ SRCH-FIND DUP 0>=
    WHILE
        _PSRP-MATCH !
        _PAD-SEARCH-REPORT-ENTRY
        _PAD-OUTPUT-SHORT @ IF EXIT THEN
        _PSRP-MATCH @ _PAD-SEARCH-QUERY-U @ + _PSRP-POS !
    REPEAT
    DROP ;

: _PAD-SEARCH-REPORT  ( -- count )
    _PAD-SEARCH-COUNT-OPEN _PSRP-TOTAL !
    _PAD-OUTPUT-RESET
    S" Find in Open Buffers: " _PAD-OUTPUT-APPEND
    _PSRP-TOTAL @ _PAD-OUTPUT-NUM S"  match" _PAD-OUTPUT-APPEND
    _PSRP-TOTAL @ 1 <> IF S" es" _PAD-OUTPUT-APPEND THEN
    S"  for " _PAD-OUTPUT-APPEND [CHAR] " _PAD-OUTPUT-CHAR
    _PAD-SEARCH-QUERY$ _PAD-OUTPUT-APPEND
    [CHAR] " _PAD-OUTPUT-CHAR _PAD-OUTPUT-NL
    _PAD-MAX-BUFS 0 DO I _PAD-SEARCH-REPORT-BUFFER LOOP
    _PAD-OUTPUT-SHOW
    _PSRP-TOTAL @ ;

: _PAD-FIND-MATCH  ( find-a find-u -- flag )
    _PFT-U ! _PFT-A !
    _PFT-U @ 0= IF 0 EXIT THEN
    _PAD-TXTA @ 0= IF 0 EXIT THEN
    _PAD-TXTA @ TXTA-GB@ DUP 0= IF DROP 0 EXIT THEN _PFT-GB !
    _PAD-TXTA @ TXTA-CURSOR@ _PFT-START !
    _PFT-START @ _PFT-A @ _PFT-U @ _PFT-GB @ SRCH-FIND
    DUP 0< IF
        DROP 0 _PFT-A @ _PFT-U @ _PFT-GB @ SRCH-FIND
    THEN
    DUP 0< IF DROP 0 EXIT THEN
    DUP _PFT-MATCH !
    _PFT-U @ +
    _PFT-MATCH @ SWAP _PAD-SELECT-RANGE
    -1 ;

: _PAD-SEARCH-NEXT-OPEN  ( -- flag )
    _PAD-SEARCH-QUERY-U @ 0= IF 0 EXIT THEN
    _PAD-SEARCH-BUF @ DUP 0< OVER _PAD-MAX-BUFS >= OR IF
        DROP _PAD-ACTIVE @
    THEN _PSN-BUF !
    _PSN-BUF @ 0< IF 0 EXIT THEN
    _PAD-SEARCH-POS @ _PSN-POS !
    \ The extra pass revisits the starting buffer at offset zero, providing
    \ wraparound without losing matches before the original cursor.
    _PAD-MAX-BUFS 1+ 0 DO
        _PSN-BUF @ _PAD-BUF-ENTRY DUP _PBE-FLAGS + @ IF
            _PBE-GB + @ _PSN-GB !
            _PSN-POS @ _PAD-SEARCH-QUERY$
                _PSN-GB @ SRCH-FIND DUP 0>= IF
                _PSN-MATCH !
                _PSN-BUF @ _PAD-BUF-SWITCH
                _PSN-BUF @ _PAD-SEARCH-BUF !
                _PSN-MATCH @ _PAD-SEARCH-QUERY-U @ +
                    DUP _PAD-SEARCH-POS !
                _PSN-MATCH @ SWAP _PAD-SELECT-RANGE
                _PAD-TXTA @ ?DUP IF TXTA-ADJUST-SCROLL THEN
                -1 UNLOOP EXIT
            THEN
            DROP
        ELSE
            DROP
        THEN
        _PSN-BUF @ 1+ _PAD-MAX-BUFS MOD _PSN-BUF !
        0 _PSN-POS !
    LOOP
    0 ;

: _PAD-SEARCH-NEXT  ( -- flag )
    _PAD-SEARCH-QUERY-U @ 0= IF 0 EXIT THEN
    _PAD-SEARCH-SCOPE @ _PAD-SEARCH-OPEN = IF
        _PAD-SEARCH-NEXT-OPEN
    ELSE
        _PAD-SEARCH-QUERY$ _PAD-FIND-MATCH
    THEN ;

: _PAD-CURSOR!  ( pos -- )
    _PAD-TXTA @ 0= IF DROP EXIT THEN
    _PAD-TXTA @ TXTA-CURSOR!
    _PAD-UPDATE-POS ;

VARIABLE _PGLC-LINE
VARIABLE _PGLC-COLUMN
VARIABLE _PGLC-GB
VARIABLE _PGLC-OFF

: _PAD-GOTO-LINE-COLUMN  ( line column -- flag )
    _PGLC-COLUMN ! _PGLC-LINE !
    _PAD-TXTA @ 0= IF 0 EXIT THEN
    _PAD-TXTA @ TXTA-GB@ DUP 0= IF DROP 0 EXIT THEN _PGLC-GB !
    _PGLC-LINE @ 1 < _PGLC-LINE @ _PGLC-GB @ GB-LINES > OR IF
        0 EXIT
    THEN
    _PGLC-LINE @ 1- _PGLC-GB @ GB-LINE-OFF _PGLC-OFF !
    _PGLC-LINE @ 1- _PGLC-GB @ GB-LINE-LEN
    _PGLC-COLUMN @ 1- 0 MAX MIN _PGLC-OFF @ + _PAD-CURSOR!
    _PAD-TXTA @ ?DUP IF TXTA-ADJUST-SCROLL THEN
    -1 ;

: _PAD-GOTO-LINE-TEXT  ( addr len -- )
    STR>NUM 0= IF
        DROP S" Invalid line number" 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP 1 < IF DROP S" Line numbers start at 1" 1800 ASHELL-TOAST-WARNING EXIT THEN
    1 _PAD-GOTO-LINE-COLUMN 0= IF
        S" Line is outside the document" 1800 ASHELL-TOAST-WARNING
    THEN ;

: _PAD-DO-FIND  ( elem -- )
    DROP _PAD-PRM-FIND S" Find:"
    _PAD-SEARCH-QUERY$ _PAD-SHOW-PROMPT ;

: _PAD-DO-FIND-OPEN  ( elem -- )
    DROP _PAD-PRM-FIND-OPEN S" Find in open buffers:"
    _PAD-SEARCH-QUERY$ _PAD-SHOW-PROMPT ;

: _PAD-DO-FIND-NEXT  ( elem -- )
    DROP _PAD-SEARCH-NEXT 0= IF
        S" No further match" 1600 ASHELL-TOAST
    THEN ;

: _PAD-DO-GOTO-BUILD-ERROR  ( elem -- )
    DROP
    _PAD-DIAG-VALID @ 0= IF
        S" No build diagnostic is available" 1800 ASHELL-TOAST EXIT
    THEN
    _PAD-DIAG-PATH _PAD-DIAG-PATH-U @ _PAD-OPEN-PATH
    DUP IF _PAD-REPORT-OPEN-RESULT EXIT THEN DROP
    _PAD-DIAG-LINE @ _PAD-DIAG-COLUMN @ _PAD-GOTO-LINE-COLUMN 0= IF
        S" Build diagnostic is outside the current source" 2200 ASHELL-TOAST-WARNING
        EXIT
    THEN
    S" Opened build diagnostic" 1400 ASHELL-TOAST ;

: _PAD-DO-REPLACE  ( elem -- )
    DROP _PAD-PRM-REPLACE-FIND S" Replace:" 0 0 _PAD-SHOW-PROMPT ;

: _PAD-DO-GOTO-LINE  ( elem -- )
    DROP _PAD-PRM-GOTO-LINE S" Go to line:" 0 0 _PAD-SHOW-PROMPT ;

: _PAD-DO-GOTO-FILE  ( elem -- )
    DROP _PAD-PRM-OPEN S" Open:" 0 0 _PAD-SHOW-PROMPT ;

VARIABLE _PPSUB-A
VARIABLE _PPSUB-U
VARIABLE _PPSUB-MODE

: _PAD-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT _PPSUB-U ! _PPSUB-A !
    _PAD-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _PAD-PROMPT-MODE @ _PPSUB-MODE !
    _PAD-PRM-NONE _PAD-PROMPT-MODE !
    _PPSUB-U @ 0= _PPSUB-MODE @ _PAD-PRM-REPLACE-WITH <> AND IF EXIT THEN
    _PPSUB-MODE @ CASE
        _PAD-PRM-OPEN OF
            -1 _PAD-TYPED-PATH !
            _PPSUB-A @ _PPSUB-U @ _PAD-OPEN-PATH
            0 _PAD-TYPED-PATH !
            _PAD-REPORT-OPEN-RESULT
        ENDOF
        _PAD-PRM-SAVE-AS OF
            -1 _PAD-TYPED-PATH !
            _PPSUB-A @ _PPSUB-U @ _PAD-SAVE-CURRENT-AS
            0 _PAD-TYPED-PATH !
            DUP IF _PAD-REPORT-SAVE-ERROR
            ELSE DROP S" Saved" 1500 ASHELL-TOAST THEN
        ENDOF
        _PAD-PRM-FIND OF
            _PPSUB-A @ _PPSUB-U @ _PAD-SEARCH-CURRENT! IF
                _PAD-SEARCH-NEXT 0= IF
                    S" Text not found" 1800 ASHELL-TOAST
                THEN
            THEN
        ENDOF
        _PAD-PRM-FIND-OPEN OF
            _PPSUB-A @ _PPSUB-U @ _PAD-SEARCH-OPEN! IF
                _PAD-SEARCH-REPORT IF
                    _PAD-SEARCH-NEXT DROP
                ELSE
                    S" Text not found in open buffers" 1800 ASHELL-TOAST
                THEN
            THEN
        ENDOF
        _PAD-PRM-GOTO-LINE OF
            _PPSUB-A @ _PPSUB-U @ _PAD-GOTO-LINE-TEXT
        ENDOF
        _PAD-PRM-REPLACE-FIND OF
            _PPSUB-A @ _PPSUB-U @ _PAD-REPLACE-FIND-A _PAD-REPLACE-FIND-U
            _PAD-KEEP IF
                _PAD-PRM-REPLACE-WITH S" Replace with:" 0 0 _PAD-SHOW-PROMPT
            THEN
        ENDOF
        _PAD-PRM-REPLACE-WITH OF
            _PAD-REPLACE-FIND-A @ _PAD-REPLACE-FIND-U @
            _PAD-FIND-MATCH IF
                \ The match is replaced as one edit, or not at all when
                \ memory refuses it, which the text area reports.
                _PPSUB-A @ _PPSUB-U @ _PAD-TXTA @ TXTA-INS-STR
                _PAD-TXTA @ TXTA-REFUSED? 0= IF
                    S" Replaced" 1200 ASHELL-TOAST
                THEN
            ELSE
                S" Text not found" 1800 ASHELL-TOAST
            THEN
        ENDOF
    ENDCASE ;

: _PAD-PROMPT-CANCEL  ( prompt -- )
    DROP _PAD-PRM-NONE _PAD-PROMPT-MODE !
    _PAD-E-SBAR @ ?DUP IF UIDL-MARK! THEN ;

\ =====================================================================
\  S17 -- Actions: Toggle Sidebar / Output
\ =====================================================================

: _PAD-DO-TOGGLE-SIDEBAR  ( elem -- )
    DROP
    _PAD-SIDEBAR-VIS @ IF
        0 _PAD-SIDEBAR-VIS !
        _PAD-E-MAIN-SPLIT @ S" ratio" S" 0" UTUI-SET-ATTR
    ELSE
        -1 _PAD-SIDEBAR-VIS !
        _PAD-E-MAIN-SPLIT @ S" ratio" S" 25" UTUI-SET-ATTR
    THEN
    _PAD-VIEW-CHECKS ;

: _PAD-DO-TOGGLE-OUTPUT  ( elem -- )
    DROP
    _PAD-OUTPUT-VIS @ IF
        0 _PAD-OUTPUT-VIS !
        _PAD-E-EO-SPLIT @ S" ratio" S" 100" UTUI-SET-ATTR
    ELSE
        -1 _PAD-OUTPUT-VIS !
        _PAD-E-EO-SPLIT @ S" ratio" S" 80" UTUI-SET-ATTR
    THEN
    _PAD-VIEW-CHECKS ;

: _PAD-DO-TOGGLE-HIDDEN  ( elem -- )
    DROP
    _PAD-SHOW-HIDDEN @ INVERT _PAD-SHOW-HIDDEN !
    _PAD-EXPL @ ?DUP IF
        _PAD-SHOW-HIDDEN @ SWAP EXPL-SHOW-HIDDEN!
        _PAD-EXPL @ EXPL-REFRESH
    THEN
    _PAD-VIEW-CHECKS ;

\ =====================================================================
\  S18 -- Actions: Tab Navigation
\ =====================================================================

\ Find the next visual tab after current (wrapping).  Headless contract
\ fixtures that deliberately omit the mounted TAB retain the slot fallback.
: _PAD-NEXT-ACTIVE  ( -- index | -1 )
    _PAD-TABS @ ?DUP IF
        DUP TAB-COUNT DUP 0= IF 2DROP -1 EXIT THEN
        _PDT-U ! TAB-ACTIVE 1+ _PDT-U @ MOD _PAD-TAB-SLOT@ EXIT
    THEN
    _PAD-ACTIVE @ 1+
    _PAD-MAX-BUFS 0 DO
        DUP _PAD-MAX-BUFS MOD
        DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ IF
            NIP UNLOOP EXIT
        THEN DROP
        1+
    LOOP
    DROP -1 ;

\ Find the previous visual tab before current (wrapping).
: _PAD-PREV-ACTIVE  ( -- index | -1 )
    _PAD-TABS @ ?DUP IF
        DUP TAB-COUNT DUP 0= IF 2DROP -1 EXIT THEN
        _PDT-U ! TAB-ACTIVE _PDT-U @ + 1- _PDT-U @ MOD
        _PAD-TAB-SLOT@ EXIT
    THEN
    _PAD-ACTIVE @ _PAD-MAX-BUFS + 1-
    _PAD-MAX-BUFS 0 DO
        DUP _PAD-MAX-BUFS MOD
        DUP _PAD-BUF-ENTRY _PBE-FLAGS + @ IF
            NIP UNLOOP EXIT
        THEN DROP
        1-
    LOOP
    DROP -1 ;

: _PAD-DO-NEXT-TAB  ( elem -- )
    DROP
    _PAD-NEXT-ACTIVE DUP 0< IF DROP EXIT THEN
    _PAD-BUF-SWITCH ;

: _PAD-DO-PREV-TAB  ( elem -- )
    DROP
    _PAD-PREV-ACTIVE DUP 0< IF DROP EXIT THEN
    _PAD-BUF-SWITCH ;

\ =====================================================================
\  S19 -- Actions: Misc
\ =====================================================================

: _PAD-DO-ABOUT  ( elem -- )
    DROP
    S" Akashic Pad -- IDE-class editor" 3000 ASHELL-TOAST ;

: _PAD-DO-SHORTCUTS  ( elem -- )
    DROP
    S" Ctrl+Shift+B Build  F4 Diagnostic  Ctrl+Shift+F Open Search  F3 Next"
        4000 ASHELL-TOAST ;

VARIABLE _PSW-GB
VARIABLE _PSW-LEN
VARIABLE _PSW-POS
VARIABLE _PSW-START
VARIABLE _PSW-END
VARIABLE _PSW-BYTE

: _PAD-WORD-BYTE?  ( c -- flag )
    _PSW-BYTE !
    _PSW-BYTE @ [CHAR] 0 >= _PSW-BYTE @ [CHAR] 9 <= AND
    _PSW-BYTE @ [CHAR] A >= _PSW-BYTE @ [CHAR] Z <= AND OR
    _PSW-BYTE @ [CHAR] a >= _PSW-BYTE @ [CHAR] z <= AND OR
    _PSW-BYTE @ [CHAR] _ = OR
    _PSW-BYTE @ 128 >= OR ;

: _PAD-DO-SELECT-WORD  ( elem -- )
    DROP
    _PAD-TXTA @ 0= IF EXIT THEN
    _PAD-TXTA @ TXTA-GB@ DUP 0= IF DROP EXIT THEN _PSW-GB !
    _PSW-GB @ GB-LEN DUP 0= IF DROP EXIT THEN _PSW-LEN !
    _PAD-TXTA @ TXTA-CURSOR@ _PSW-POS !
    _PSW-POS @ _PSW-LEN @ >= IF _PSW-LEN @ 1- _PSW-POS ! THEN
    _PSW-POS @ _PSW-GB @ GB-BYTE@ _PAD-WORD-BYTE? 0= IF
        _PSW-POS @ 0= IF EXIT THEN
        _PSW-POS @ 1- DUP _PSW-GB @ GB-BYTE@ _PAD-WORD-BYTE? 0= IF
            DROP EXIT
        THEN
        _PSW-POS !
    THEN
    _PSW-POS @ _PSW-START !
    BEGIN
        _PSW-START @ 0> IF
            _PSW-START @ 1- _PSW-GB @ GB-BYTE@ _PAD-WORD-BYTE?
        ELSE FALSE THEN
    WHILE
        -1 _PSW-START +!
    REPEAT
    _PSW-POS @ 1+ _PSW-END !
    BEGIN
        _PSW-END @ _PSW-LEN @ < IF
            _PSW-END @ _PSW-GB @ GB-BYTE@ _PAD-WORD-BYTE?
        ELSE FALSE THEN
    WHILE
        1 _PSW-END +!
    REPEAT
    _PSW-START @ _PSW-END @ _PAD-SELECT-RANGE ;

: _PAD-DO-SELECT-LINE  ( elem -- )
    DROP
    _PAD-TXTA @ 0= IF EXIT THEN
    _PAD-CURRENT-LINE-RANGE _PAD-SELECT-RANGE ;

\ =====================================================================
\  S20 -- INIT Callback
\ =====================================================================

: PAD-INIT-CB  ( instance -- )
    _PAD-ACTIVATE
    \ Launch rollback may call shutdown after any later step throws.
    _PAD-RESOURCE-SESSION RSES-CLEAR
    \ ---- Initialize state ----
    _PAD-INIT-BUF-TABLE
    -1 _PAD-SIDEBAR-VIS !
    0 _PAD-OUTPUT-VIS !
    0 _PAD-SHOW-HIDDEN !
    0 _PAD-EXPL !
    0 _PAD-TABS !
    0 _PAD-TXTA !
    0 _PAD-OUT-TXTA !
    0 _PAD-OUT-GB !
    0 _PAD-PROMPT !
    0 _PAD-PROMPT-RGN !
    _PAD-PRM-NONE _PAD-PROMPT-MODE !
    0 _PAD-REPLACE-FIND-A !  0 _PAD-REPLACE-FIND-U !
    0 _PAD-SEARCH-QUERY-A !  0 _PAD-SEARCH-QUERY-U !
    _PAD-SEARCH-CURRENT _PAD-SEARCH-SCOPE !
    -1 _PAD-SEARCH-BUF !
    0 _PAD-SEARCH-POS !
    _PAD-DIAG-RESET

    \ ---- Places ----
    _PAD-CURRENT-INSTANCE @ CINST-PLACES
    DUP 0= ABORT" pad: no places available"
    _PAD-PLACES!
    _PAD-SHARED-INIT
    \ ---- Find UIDL elements by ID ----
    S" mbar"           UTUI-BY-ID _PAD-E-MBAR !
    S" main-split"     UTUI-BY-ID _PAD-E-MAIN-SPLIT !
    S" sidebar-scroll" UTUI-BY-ID _PAD-E-SIDEBAR-SCROLL !
    S" sidebar"        UTUI-BY-ID _PAD-E-SIDEBAR !
    S" eo-split"       UTUI-BY-ID _PAD-E-EO-SPLIT !
    S" editor-area"    UTUI-BY-ID _PAD-E-EDITOR-AREA !
    S" editor-tabs"    UTUI-BY-ID _PAD-E-EDITOR-TABS !
    S" editor-text"    UTUI-BY-ID _PAD-E-EDITOR-TEXT !
    S" output-scroll"  UTUI-BY-ID _PAD-E-OUTPUT-SCROLL !
    S" output"         UTUI-BY-ID _PAD-E-OUTPUT !
    S" sbar"           UTUI-BY-ID _PAD-E-SBAR !
    S" sbar-file"      UTUI-BY-ID _PAD-E-SBAR-FILE !
    S" sbar-pos"       UTUI-BY-ID _PAD-E-SBAR-POS !
    S" sbar-enc"       UTUI-BY-ID _PAD-E-SBAR-ENC !
    S" sbar-tabs"      UTUI-BY-ID _PAD-E-SBAR-TABS !
    S" sbar-count"     UTUI-BY-ID _PAD-E-SBAR-COUNT !

    \ ---- Theme ----
    _PAD-THEME-DEFAULTS
    _PAD-LOAD-CONFIG
    _PAD-APPLY-THEME

    \ ---- Status-row command bar ----
    _PAD-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW
        DUP _PAD-PROMPT-RGN !
        \ The command bar's input grows with what is typed in it.
        0 0 PRM-NEW
        DUP _PAD-PROMPT !
        DUP PRM-GROWS!
        ['] _PAD-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _PAD-PROMPT-CANCEL OVER PRM-ON-CANCEL
        _PTH-STATUS-FG @ _PTH-STATUS-BG @ ROT PRM-COLORS!
    THEN

    \ ---- The output panel's text, on its textarea UIDL made ----
    _PAD-OUTPUT-INIT

    \ ---- Create explorer on sidebar ----
    _PAD-E-SIDEBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW
        _PAD-SET @
        EXPL-NEW _PAD-EXPL !
        _PAD-SET @ PLSET-DOCUMENTS ?DUP IF
            _PAD-EXPL @ EXPL-TREE SWAP TREE-SELECT
        THEN
        ['] _PAD-ON-EXPL-OPEN _PAD-EXPL @ EXPL-ON-OPEN
        _PAD-EXPL @ _PAD-E-SIDEBAR @ UTUI-WIDGET-SET
    THEN

    \ ---- The editor: the tab strip over the shared text area ----
    _PAD-E-EDITOR-TABS @ ?DUP IF
        \ The capacity is exactly Pad's buffer-domain capacity.  Canonical
        \ TAB remains a generic caller-bounded widget and owns visual order,
        \ selection, header drawing, and header mouse hit testing.
        DUP UTUI-ELEM-RGN RGN-NEW _PAD-MAX-BUFS TAB-NEW-CAP _PAD-TABS !
        ['] _PAD-ON-TAB-SWITCH _PAD-TABS @ TAB-ON-SWITCH
        _PAD-TABS @ SWAP UTUI-WIDGET-SET
    THEN
    _PAD-E-EDITOR-TEXT @ ?DUP IF
        DUP UTUI-ELEM-RGN RGN-NEW
        _PAD-DUMMY-BUF _PAD-DUMMY-CAP TXTA-NEW _PAD-TXTA !

        \ Line number gutter
        ['] _PAD-GUTTER-DRAW _PAD-GUTTER-W _PAD-TXTA @ TXTA-LINE-NUMBERS!

        \ Edits and caret moves keep the status bar current
        ['] _PAD-ON-CHANGE _PAD-TXTA @ TXTA-ON-CHANGE
        ['] _PAD-ON-REFUSE _PAD-TXTA @ TXTA-ON-REFUSE
        ['] _PAD-ON-CARET _PAD-TXTA @ TXTA-ON-CARET!

        \ Highlighting colours, and links followed with Ctrl and a click
        _PAD-PALETTE _PAD-TXTA @ TXTA-PALETTE!
        ['] _PAD-FOLLOW _PAD-TXTA @ TXTA-ON-FOLLOW!

        _PAD-TXTA @ SWAP UTUI-WIDGET-SET
    THEN

    \ ---- Open initial untitled buffer ----
    _PAD-BUF-OPEN 0< IF -59 THROW THEN

    \ ---- Register all named actions ----
    S" quit"            ['] _PAD-DO-QUIT           UTUI-DO!
    S" new"             ['] _PAD-DO-NEW            UTUI-DO!
    S" open"            ['] _PAD-DO-OPEN           UTUI-DO!
    S" save"            ['] _PAD-DO-SAVE           UTUI-DO!
    S" save-as"         ['] _PAD-DO-SAVE-AS        UTUI-DO!
    S" inspect-file"    ['] _PAD-DO-INSPECT-FILE   UTUI-DO!
    S" save-all"        ['] _PAD-DO-SAVE-ALL       UTUI-DO!
    S" post"            ['] _PAD-DO-POST           UTUI-DO!
    S" build-install"   ['] _PAD-DO-BUILD-INSTALL  UTUI-DO!
    S" goto-build-error" ['] _PAD-DO-GOTO-BUILD-ERROR UTUI-DO!
    S" close-tab"       ['] _PAD-DO-CLOSE-TAB      UTUI-DO!
    S" close-all"       ['] _PAD-DO-CLOSE-ALL      UTUI-DO!
    S" undo"            ['] _PAD-DO-UNDO           UTUI-DO!
    S" redo"            ['] _PAD-DO-REDO           UTUI-DO!
    S" cut"             ['] _PAD-DO-CUT            UTUI-DO!
    S" copy"            ['] _PAD-DO-COPY           UTUI-DO!
    S" paste"           ['] _PAD-DO-PASTE          UTUI-DO!
    S" select-all"      ['] _PAD-DO-SELECT-ALL     UTUI-DO!
    S" delete-line"     ['] _PAD-DO-DELETE-LINE    UTUI-DO!
    S" find"            ['] _PAD-DO-FIND           UTUI-DO!
    S" find-open"       ['] _PAD-DO-FIND-OPEN      UTUI-DO!
    S" find-next"       ['] _PAD-DO-FIND-NEXT      UTUI-DO!
    S" replace"         ['] _PAD-DO-REPLACE        UTUI-DO!
    S" goto-line"       ['] _PAD-DO-GOTO-LINE      UTUI-DO!
    S" goto-file"       ['] _PAD-DO-GOTO-FILE      UTUI-DO!
    S" toggle-sidebar"  ['] _PAD-DO-TOGGLE-SIDEBAR UTUI-DO!
    S" toggle-output"   ['] _PAD-DO-TOGGLE-OUTPUT  UTUI-DO!
    S" toggle-hidden"   ['] _PAD-DO-TOGGLE-HIDDEN  UTUI-DO!
    S" next-tab"        ['] _PAD-DO-NEXT-TAB       UTUI-DO!
    S" prev-tab"        ['] _PAD-DO-PREV-TAB       UTUI-DO!
    S" about"           ['] _PAD-DO-ABOUT          UTUI-DO!
    S" shortcuts"       ['] _PAD-DO-SHORTCUTS      UTUI-DO!
    S" select-word"     ['] _PAD-DO-SELECT-WORD    UTUI-DO!
    S" select-line"     ['] _PAD-DO-SELECT-LINE    UTUI-DO!

    \ ---- Focus the editor's text ----
    _PAD-E-EDITOR-TEXT @ ?DUP IF UTUI-FOCUS! THEN

    \ ---- Initial status ----
    _PAD-VIEW-CHECKS
    _PAD-UPDATE-STATUS ;

\ =====================================================================
\  S21 -- EVENT Callback
\ =====================================================================

: _PAD-INSERT-TAB  ( -- )
    _PAD-TXTA @ ?DUP IF
        DUP TXTA-CURSOR-CELL _PAD-TAB-W MOD
        _PAD-TAB-W SWAP -
        S"     " DROP SWAP ROT TXTA-INS-STR
    THEN ;

: PAD-EVENT-CB  ( ev instance -- flag )
    _PAD-ACTIVATE
    _PAD-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN
        DROP
    THEN
    \ The editor takes its keys through UIDL.  Tab, which UIDL spends on
    \ moving focus, indents instead while the editor's text has focus.
    UTUI-FOCUS _PAD-E-EDITOR-TEXT @ <> IF DROP 0 EXIT THEN
    DUP @ KEY-T-SPECIAL <> IF DROP 0 EXIT THEN
    DUP 8 + @ KEY-TAB <> IF DROP 0 EXIT THEN
    16 + @ KEY-MOD-SHIFT KEY-MOD-CTRL OR KEY-MOD-ALT OR AND IF 0 EXIT THEN
    _PAD-INSERT-TAB -1 ;

\ Paint the command bar after UIDL so it overlays the status row.
: PAD-PAINT-CB  ( instance -- )
    _PAD-ACTIVATE
    _PAD-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN
    DROP
    _PAD-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN _PAD-PROMPT @ PRM-SET-BOUNDS
    THEN
    _PAD-PROMPT @ WDG-DRAW ;

\ =====================================================================
\  S22 -- TICK Callback
\ =====================================================================

: PAD-TICK-CB  ( instance -- )
    _PAD-ACTIVATE
    _PAD-BUILD-TICK
    _PAD-DOC-TICK
    _PAD-UPDATE-STATUS ;

\ =====================================================================
\  S22b -- SERVICE Callback
\ =====================================================================

\ A host runs it on every pass while Pad's instance asks for service
\ (_PAD-DOC-SERVICE!), and ticks a child only while it has something to
\ draw: so a reply is read, a delivery asked after and a release made
\ while Pad has nothing else to do.  The status row shows what a reply
\ said.  An instance that asks for nothing is left alone.
: PAD-SERVICE-CB  ( instance -- worked? )
    DUP CINST-SERVICE? 0= IF DROP 0 EXIT THEN
    _PAD-ACTIVATE
    _PAD-DOC-STEP DUP IF _PAD-UPDATE-STATUS THEN ;

\ =====================================================================
\  S23 -- SHUTDOWN Callback
\ =====================================================================

: _PAD-CLOSE-CONFIRMED  ( confirmed? context -- )
    DROP IF -1 _PAD-DISCARD-ARMED ! ASHELL-QUIT THEN ;

\ Unsaved changes defer the close to a question; agreeing to discard them
\ asks to close again, and that close goes ahead.
: PAD-REQUEST-CLOSE-CB  ( reason instance -- decision )
    _PAD-ACTIVATE DROP
    _PAD-HAS-DIRTY? 0= IF APP-CLOSE-D-ALLOW EXIT THEN
    _PAD-DISCARD-ARMED @ IF
        0 _PAD-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    S" Close Pad and discard all unsaved changes?" S" Discard"
        ['] _PAD-CLOSE-CONFIRMED 0 DLG-CONFIRM
    IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN ;

: PAD-SHUTDOWN-CB  ( instance -- )
    _PAD-ACTIVATE
    \ A question this instance asked goes with it.
    _PAD-BUILD-ASKED @ IF ABUILD-WITHDRAW _PAD-BUILD-FORGET THEN
    \ Unbind from textarea
    _PAD-UNBIND

    \ Release only Pad-owned semantic state.  Context, registry, bus, owner,
    \ and capability descriptors are activation-local borrowed services.
    _PAD-SHARED-FINI
    \ Each document another owner keeps goes back to its owner.
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-DOC + @ ?DUP IF _PAD-DOC-RELEASE THEN
        0 I _PAD-BUF-ENTRY _PBE-DOC + !
    LOOP

    \ Free each open slot's text, wiped, and every slot's undo history,
    \ which a closed slot keeps for reuse.
    _PAD-MAX-BUFS 0 DO
        I _PAD-BUF-ENTRY _PBE-GB + @ ?DUP IF GB-FREE THEN
        I _PAD-BUF-ENTRY _PBE-UNDO + @ ?DUP IF UNDO-FREE THEN
        0 I _PAD-BUF-ENTRY _PBE-GB + !
        0 I _PAD-BUF-ENTRY _PBE-UNDO + !
    LOOP

    \ Free the text area and the tab strip, each with the region Pad gave
    \ it, and every content-region descriptor TAB-ADD allocated.
    _PAD-TXTA @ ?DUP IF DUP WDG-REGION >R TXTA-FREE R> RGN-FREE THEN
    _PAD-TABS-FREE

    \ Free the explorer widget and its region
    _PAD-EXPL @ ?DUP IF DUP WDG-REGION >R EXPL-FREE R> RGN-FREE THEN

    \ Free command-bar allocations (outer region is caller-owned)
    _PAD-PROMPT @ ?DUP IF PRM-FREE THEN
    _PAD-PROMPT-RGN @ ?DUP IF RGN-FREE THEN

    \ The output's text, and the texts kept for searching and replacing.
    _PAD-OUTPUT-FINI
    _PAD-SEARCH-QUERY-A _PAD-SEARCH-QUERY-U _PAD-UNKEEP
    _PAD-REPLACE-FIND-A _PAD-REPLACE-FIND-U _PAD-UNKEEP

    \ Give back the paths the replacement descriptor holds.
    _PAD-REPL VREPL-FINI DROP

    \ Zero handles
    0 _PAD-TXTA !
    0 _PAD-TABS !
    0 _PAD-EXPL !
    0 _PAD-OUT-TXTA !
    0 _PAD-PROMPT !
    0 _PAD-PROMPT-RGN !
    -1 _PAD-ACTIVE !
    0 _PAD-BUF-CNT ! ;

\ =====================================================================
\  S24 -- Entry Point & Standalone Runner
\ =====================================================================

CREATE _PAD-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _PAD-ACTIVE-SCHEMA CS-SIZE ALLOT
CREATE _PAD-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _PAD-CONTENT-SCHEMA CS-SIZE ALLOT
CREATE _PAD-CREATE-SCHEMA CS-SIZE ALLOT
CREATE _PAD-CREATE-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE _PAD-NULL-SCHEMA CS-SIZE ALLOT
CREATE _PAD-LABEL-SCHEMA CS-SIZE ALLOT
CREATE _PAD-LIMIT-SCHEMA CS-SIZE ALLOT
CREATE _PAD-PROFILE-SCHEMA CS-SIZE ALLOT
CREATE _PAD-PROFILE-FIELDS 4 CS-FIELD-SIZE * ALLOT
CREATE _PAD-EDIT-SCHEMA CS-SIZE ALLOT
CREATE _PAD-EDIT-FIELDS 2 CS-FIELD-SIZE * ALLOT
5 CONSTANT _PAD-CAP-COUNT
CREATE PAD-CAPS _PAD-CAP-COUNT CAP-DESC * ALLOT
: PAD-CAP-OPEN    ( -- cap ) PAD-CAPS ;
: PAD-CAP-ACTIVE  ( -- cap ) PAD-CAPS CAP-DESC + ;
: PAD-CAP-TEXT    ( -- cap ) PAD-CAPS CAP-DESC 2 * + ;
: PAD-CAP-CREATE  ( -- cap ) PAD-CAPS CAP-DESC 3 * + ;
: PAD-CAP-EDIT    ( -- cap ) PAD-CAPS CAP-DESC 4 * + ;

2 CONSTANT _PAD-INTENT-COUNT
CREATE PAD-INTENTS _PAD-INTENT-COUNT CINT-DESC-SIZE * ALLOT

VARIABLE _PCH-A
VARIABLE _PCH-U
VARIABLE _PCH-PLACE
VARIABLE _PCH-REQ
VARIABLE _PAR-V
VARIABLE _PCT-REQ

: _PAD-ACTIVE-RESOURCE!  ( value -- status )
    _PAR-V !
    _PAD-ACTIVE @ 0< IF IRES-S-INVALID EXIT THEN
    \ A document another owner keeps: its semantic reference.
    _PAD-ACTIVE-DOC ?DUP IF _PDS.LOC QLOC.REF _PAR-V @ IRES-RREF! EXIT THEN
    _PAD-ACTIVE @ _PAD-BUF-ENTRY
    DUP _PBE-RESERVED + @ IF
        DROP
        _PAD-SHARED-BIND _PAD-SHARED-REF LBIND-REF DUP IF
            DROP IRES-S-INVALID EXIT
        THEN DROP
        _PAD-SHARED-REF _PAR-V @ IRES-RREF!
        EXIT
    THEN
    \ An untitled document has no place yet; it would be saved in the
    \ documents place.
    DUP _PBE-FNAME-L + @ DUP 0= IF
        2DROP _PAD-SET @ DUP IF PLSET-DOCUMENTS THEN
        ?DUP 0= IF IRES-S-NO-PLACE EXIT THEN
        >R S" /untitled" R> _PAR-V @ IRES-PLACE!
    ELSE
        >R DUP _PBE-FNAME-A + @ R> ROT _PBE-PLACE + @ _PAR-V @ IRES-PLACE!
    THEN ;

: _PAD-CAP-OPEN-STATUS  ( pad-status -- bus-status )
    DUP 0= IF DROP CBUS-S-OK EXIT THEN
    DUP _PAD-E-STALE = IF DROP CBUS-S-STALE-REVISION EXIT THEN
    DUP _PAD-E-OWNER-UNAVAILABLE = IF DROP CBUS-S-NOT-FOUND EXIT THEN
    DUP -4 = IF DROP CBUS-S-NOMEM EXIT THEN
    DUP -1 = IF DROP CBUS-S-NOT-FOUND EXIT THEN
    DUP -2 = IF DROP CBUS-S-BUSY EXIT THEN
    DUP -3 = IF DROP CBUS-S-INVALID EXIT THEN
    DUP _PAD-E-NO-PLACE = IF DROP CBUS-S-INVALID EXIT THEN
    DROP CBUS-S-FAILED ;

: _PAD-CAP-OPEN-HANDLER  ( request instance -- status )
    _PAD-ACTIVATE
    DUP _PCH-REQ ! DROP
    \ Semantic identity wins over the backing locator.  The candidate
    \ parse storage is distinct from the retained live binding so a stale or
    \ foreign request cannot disturb the document already open in Pad.
    _PCH-REQ @ CBR.ARGS _PAD-SHARED-CANDIDATE-REF IRES-RREF@
    DUP IRES-S-OK = IF
        DROP
        _PAD-SHARED-OPEN-CANDIDATE DUP IF
            _PAD-CAP-OPEN-STATUS EXIT
        THEN DROP
        _PCH-REQ @ CBR.RESULT _PAD-ACTIVE-RESOURCE! IF
            CBUS-S-FAILED EXIT
        THEN
        CBUS-S-OK EXIT
    THEN DROP
    \ The locator names a place of this instance's own set.
    _PCH-REQ @ CBR.ARGS _PAD-SET @ IRES-PLACE@ IF
        DROP 2DROP CBUS-S-INVALID EXIT
    THEN
    _PCH-PLACE ! _PCH-U ! _PCH-A !
    _PCH-A @ _PCH-U @ _PCH-PLACE @ _PAD-OPEN-IN
    DUP 0= IF
        DROP
        _PCH-REQ @ CBR.RESULT _PAD-ACTIVE-RESOURCE! IF
            CBUS-S-FAILED EXIT
        THEN
        CBUS-S-OK EXIT
    THEN
    _PAD-CAP-OPEN-STATUS ;

: _PAD-CAP-ACTIVE-HANDLER  ( request instance -- status )
    _PAD-ACTIVATE
    _PAD-ACTIVE @ 0< IF
        DUP CBR.RESULT CV-NULL! DROP CBUS-S-OK EXIT
    THEN
    DUP CBR.RESULT _PAD-ACTIVE-RESOURCE!
    IF DROP CBUS-S-FAILED ELSE DROP CBUS-S-OK THEN ;

\ The active document's unsaved text, whole, when it is valid UTF-8.  The
\ result is the answer's own copy; one memory cannot hold is NOMEM.
: _PAD-CAP-TEXT-HANDLER  ( request instance -- status )
    _PAD-ACTIVATE _PCT-REQ !
    _PAD-ACTIVE @ 0< IF
        _PCT-REQ @ CBR.RESULT CV-NULL!
        CBUS-S-OK EXIT
    THEN
    _PAD-TEXT-WHOLE 2DUP UTF8-VALID? 0= IF
        2DROP _PAD-TEXT-DONE CBUS-S-FAILED EXIT
    THEN
    _PCT-REQ @ CBR.RESULT CV-STRING!
    _PAD-TEXT-DONE
    ?DUP 0= IF CBUS-S-OK EXIT THEN
    CV-E-NOMEM = IF CBUS-S-NOMEM ELSE CBUS-S-FAILED THEN ;

\ ---------------------------------------------------------------------
\  pad.document.edit: a document another owner keeps, in a tab
\ ---------------------------------------------------------------------
\  The request names the document by its qualified locator, { resource,
\  profile }, and, under profile, a destination it is written for, or
\  null: the destination's label and locator, and the characters and
\  bytes it takes.  Pad opens the current version in a tab of its own,
\  or brings the document's open tab forward, and answers null.  The
\  owner refuses what it does not keep; a Pad no owner directory is lent
\  to answers NOT-FOUND.

VARIABLE _PCE-REQ
CREATE _PCE-LOC QLOC-SIZE ALLOT

: _PAD-CAP-EDIT-HANDLER  ( request instance -- status )
    _PAD-ACTIVATE _PCE-REQ !
    XVER-RESOURCE$ _PCE-REQ @ CBR.ARGS CV-MAP-FIND ?DUP 0= IF
        CBUS-S-INVALID EXIT
    THEN
    _PCE-LOC QLOC-VALUE@ IF CBUS-S-INVALID EXIT THEN
    S" profile" _PCE-REQ @ CBR.ARGS CV-MAP-FIND
    DUP IF DUP CV-TYPE@ CV-T-NULL = IF DROP 0 THEN THEN
    _PCE-LOC SWAP _PAD-DOC-OPEN
    ?DUP IF DUP _PAD-REPORT-OPEN-RESULT _PAD-CAP-OPEN-STATUS EXIT THEN
    _PCE-REQ @ CBR.RESULT CV-NULL!
    CBUS-S-OK ;

\ ---------------------------------------------------------------------
\  pad.document.create: a new file, written once and opened
\ ---------------------------------------------------------------------
\  The request names a file that does not exist yet, { resource, content }:
\  its locator in a writable place of this instance's set, and its text,
\  valid UTF-8 and no longer than a string value holds.  Pad writes the
\  text to a stage beside the file and renames the stage into place with
\  a rename that refuses to replace (vfs-publish-new.f), so the create
\  never writes over a file, not even one that appears while it writes.
\  Then it opens the file.  The answer is the file's locator, also when
\  Pad could not open it, since the file is written.  A file already
\  there is STALE-REVISION: the state the request expects is no file.  A
\  folder that does not exist, or a place of no set of Pad's, is
\  NOT-FOUND; a place Pad may only read is DENIED; text that is not UTF-8
\  is INVALID.  Each refusal says why.  A Practice grants the operation
\  scoped to the places it binds; the person reviews the name and the
\  text before anything is written.

VARIABLE _PCC-REQ
VARIABLE _PCC-A        \ the file's path in its place
VARIABLE _PCC-U
VARIABLE _PCC-PLACE
VARIABLE _PCC-TA       \ its text
VARIABLE _PCC-TU
VARIABLE _PCC-VFS
VARIABLE _PCC-VU       \ its path in its volume, in _PCC-VPATH
CREATE _PCC-VPATH VFS-PATH-MAX ALLOT

: _PCC-REFUSE  ( a u status -- status )  DUP >R _PCC-REQ @ CBR-ERROR! R> ;

\ Writes the text into the stage (VFS-PUBLISH-NEW's producer).
: _PCC-PRODUCE  ( fd context -- ior )
    DROP _PCC-TA @ _PCC-TU @ ROT VFS-WRITE-EXACT ;

\ What a VFS refusal means for the request.
: _PCC-STATUS  ( ior -- status )
    VFS-IOR-REASON CASE
        VFS-R-EXISTS OF
            S" A file is already there, and a create writes only a new file"
            CBUS-S-STALE-REVISION _PCC-REFUSE
        ENDOF
        VFS-R-NOENT OF
            S" The file's folder does not exist" CBUS-S-NOT-FOUND _PCC-REFUSE
        ENDOF
        VFS-R-NOTDIR OF
            S" The file's folder does not exist" CBUS-S-NOT-FOUND _PCC-REFUSE
        ENDOF
        VFS-R-READONLY OF
            S" Pad may only read that place" CBUS-S-DENIED _PCC-REFUSE
        ENDOF
        VFS-R-NOSPC OF
            S" The place has no room for the file" CBUS-S-FAILED _PCC-REFUSE
        ENDOF
        VFS-R-NAMETOOLONG OF
            S" The file's name is too long for its place" CBUS-S-INVALID _PCC-REFUSE
        ENDOF
        VFS-R-NOMEM OF CBUS-S-NOMEM ENDOF
        >R S" The file cannot be written" CBUS-S-FAILED _PCC-REFUSE R>
    ENDCASE ;

\ The create, for the request in _PCC-REQ, in the current instance.
: _PCC-RUN  ( -- status )
    S" resource" _PCC-REQ @ CBR.ARGS CV-MAP-FIND _PAD-SET @ IRES-PLACE@ ?DUP IF
        >R DROP 2DROP R> IRES-S-NO-PLACE = IF
            S" No place of Pad's holds the file" CBUS-S-NOT-FOUND
        ELSE
            S" The request names no file" CBUS-S-INVALID
        THEN _PCC-REFUSE EXIT
    THEN
    _PCC-PLACE ! _PCC-U ! _PCC-A !
    S" content" _PCC-REQ @ CBR.ARGS CV-MAP-FIND
    DUP 0= IF DROP S" The request holds no text" CBUS-S-INVALID _PCC-REFUSE EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF
        DROP S" The request's text is not a string" CBUS-S-INVALID _PCC-REFUSE EXIT
    THEN
    DUP CV-DATA@ SWAP CV-LEN@ _PCC-TU ! _PCC-TA !
    _PCC-TA @ _PCC-TU @ UTF8-VALID? 0= IF
        S" The text is not valid UTF-8" CBUS-S-INVALID _PCC-REFUSE EXIT
    THEN
    _PCC-A @ _PCC-U @ _PCC-PLACE @ _PCC-VPATH VFS-PATH-MAX PLACE-BIND-WRITE
    ?DUP IF NIP NIP _PCC-STATUS EXIT THEN
    _PCC-VU ! _PCC-VFS !
    _PCC-VPATH _PCC-VU @ _PCC-VFS @ ['] _PCC-PRODUCE 0 VFS-PUBLISH-NEW
    ?DUP IF _PCC-STATUS EXIT THEN
    _PCC-A @ _PCC-U @ _PCC-PLACE @ _PAD-OPEN-IN DROP
    _PCC-A @ _PCC-U @ _PCC-PLACE @ _PCC-REQ @ CBR.RESULT IRES-PLACE!
    IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

: _PAD-CAP-CREATE-HANDLER  ( request instance -- status )
    _PAD-ACTIVATE _PCC-REQ !  _PCC-RUN ;

\ A field of a closed map, which a request must give.
: _PAD-REQUIRED!  ( key-a key-u schema field -- )
    >R R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;

: _PAD-CAP-SETUP  ( -- )
    _PAD-RESOURCE-SCHEMA CS-INIT
    CV-T-RESOURCE _PAD-RESOURCE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _PAD-RESOURCE-SCHEMA CS-MAX-LEN!
    _PAD-ACTIVE-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-RESOURCE CS-TYPE-BIT OR
    _PAD-ACTIVE-SCHEMA CS-ALLOW-MASK!
    IRES-VFS-URI-MAX _PAD-ACTIVE-SCHEMA CS-MAX-LEN!
    _PAD-TEXT-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-STRING CS-TYPE-BIT OR
    _PAD-TEXT-SCHEMA CS-ALLOW-MASK!
    CV-MAX-STRING-LEN _PAD-TEXT-SCHEMA CS-MAX-LEN!
    \ A create's request: { resource, content }.
    _PAD-CONTENT-SCHEMA CS-INIT
    CV-T-STRING _PAD-CONTENT-SCHEMA CS-ALLOW!
    CV-MAX-STRING-LEN _PAD-CONTENT-SCHEMA CS-MAX-LEN!
    _PAD-CREATE-FIELDS 2 CS-FIELD-SIZE * 0 FILL
    S" resource" _PAD-CREATE-FIELDS CSF.KEY-U ! _PAD-CREATE-FIELDS CSF.KEY-A !
    _PAD-RESOURCE-SCHEMA _PAD-CREATE-FIELDS CSF.SCHEMA !
    CSF-F-REQUIRED _PAD-CREATE-FIELDS CSF.FLAGS !
    _PAD-CREATE-FIELDS CS-FIELD-SIZE + >R
    S" content" R@ CSF.KEY-U ! R@ CSF.KEY-A !
    _PAD-CONTENT-SCHEMA R@ CSF.SCHEMA !
    CSF-F-REQUIRED R> CSF.FLAGS !
    _PAD-CREATE-SCHEMA CS-INIT CV-T-MAP _PAD-CREATE-SCHEMA CS-ALLOW!
    2 _PAD-CREATE-SCHEMA CS-MAX-LEN!
    _PAD-CREATE-FIELDS _PAD-CREATE-SCHEMA CS.FIELDS !
    2 _PAD-CREATE-SCHEMA CS.FIELD-N !

    PAD-CAP-OPEN CAP-DESC-INIT
    CAP-K-COMMAND PAD-CAP-OPEN CAP.KIND !
    S" pad.document.open"
    PAD-CAP-OPEN CAP.ID-U ! PAD-CAP-OPEN CAP.ID-A !
    S" Open document"
    PAD-CAP-OPEN CAP.TITLE-U ! PAD-CAP-OPEN CAP.TITLE-A !
    S" Open or focus a semantic or VFS text document in this Pad instance"
    PAD-CAP-OPEN CAP.DESC-U ! PAD-CAP-OPEN CAP.DESC-A !
    _PAD-RESOURCE-SCHEMA PAD-CAP-OPEN CAP.IN-SCHEMA !
    _PAD-RESOURCE-SCHEMA PAD-CAP-OPEN CAP.OUT-SCHEMA !
    CAP-E-NAVIGATE PAD-CAP-OPEN CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR PAD-CAP-OPEN CAP.FLAGS !
    IRES-VFS-URI-MAX PAD-CAP-OPEN CAP.MAX-RESULT !
    ['] _PAD-CAP-OPEN-HANDLER PAD-CAP-OPEN CAP.HANDLER-XT !

    PAD-CAP-ACTIVE CAP-DESC-INIT
    CAP-K-RESOURCE PAD-CAP-ACTIVE CAP.KIND !
    S" pad.document.active"
    PAD-CAP-ACTIVE CAP.ID-U ! PAD-CAP-ACTIVE CAP.ID-A !
    S" Active document"
    PAD-CAP-ACTIVE CAP.TITLE-U ! PAD-CAP-ACTIVE CAP.TITLE-A !
    S" Read the active document resource"
    PAD-CAP-ACTIVE CAP.DESC-U ! PAD-CAP-ACTIVE CAP.DESC-A !
    _PAD-ACTIVE-SCHEMA PAD-CAP-ACTIVE CAP.OUT-SCHEMA !
    CAP-E-OBSERVE PAD-CAP-ACTIVE CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    PAD-CAP-ACTIVE CAP.FLAGS !
    IRES-VFS-URI-MAX PAD-CAP-ACTIVE CAP.MAX-RESULT !
    ['] _PAD-CAP-ACTIVE-HANDLER PAD-CAP-ACTIVE CAP.HANDLER-XT !

    PAD-CAP-TEXT CAP-DESC-INIT
    CAP-K-RESOURCE PAD-CAP-TEXT CAP.KIND !
    S" pad.document.text"
    PAD-CAP-TEXT CAP.ID-U ! PAD-CAP-TEXT CAP.ID-A !
    S" Active document text"
    PAD-CAP-TEXT CAP.TITLE-U ! PAD-CAP-TEXT CAP.TITLE-A !
    S" Read the whole unsaved text of the active document, as valid UTF-8"
    PAD-CAP-TEXT CAP.DESC-U ! PAD-CAP-TEXT CAP.DESC-A !
    _PAD-TEXT-SCHEMA PAD-CAP-TEXT CAP.OUT-SCHEMA !
    CAP-E-OBSERVE PAD-CAP-TEXT CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    PAD-CAP-TEXT CAP.FLAGS !
    CAP-RESULT-ANY PAD-CAP-TEXT CAP.MAX-RESULT !
    ['] _PAD-CAP-TEXT-HANDLER PAD-CAP-TEXT CAP.HANDLER-XT !

    PAD-CAP-CREATE CAP-DESC-INIT
    CAP-K-COMMAND PAD-CAP-CREATE CAP.KIND !
    S" pad.document.create"
    PAD-CAP-CREATE CAP.ID-U ! PAD-CAP-CREATE CAP.ID-A !
    S" Create document"
    PAD-CAP-CREATE CAP.TITLE-U ! PAD-CAP-CREATE CAP.TITLE-A !
    S" Write a new text file in a writable place, never over a file, and open it"
    PAD-CAP-CREATE CAP.DESC-U ! PAD-CAP-CREATE CAP.DESC-A !
    _PAD-CREATE-SCHEMA PAD-CAP-CREATE CAP.IN-SCHEMA !
    _PAD-RESOURCE-SCHEMA PAD-CAP-CREATE CAP.OUT-SCHEMA !
    CAP-E-MUTATE CAP-E-PERSIST OR PAD-CAP-CREATE CAP.EFFECTS !
    CAP-F-NEEDS-TARGET PAD-CAP-CREATE CAP.FLAGS !
    IRES-VFS-URI-MAX PAD-CAP-CREATE CAP.MAX-RESULT !
    ['] _PAD-CAP-CREATE-HANDLER PAD-CAP-CREATE CAP.HANDLER-XT !

    \ An edit's request: { resource, profile }, the profile a
    \ destination's or null.
    _PAD-NULL-SCHEMA CSC-NULL!
    CV-MAX-STRING-LEN _PAD-LABEL-SCHEMA CSC-UTF8!
    _PAD-LIMIT-SCHEMA CSC-NONNEG-INT!
    _PAD-PROFILE-FIELDS 4 CS-FIELD-SIZE * 0 FILL
    S" label" _PAD-LABEL-SCHEMA _PAD-PROFILE-FIELDS _PAD-REQUIRED!
    S" destination" QLOC-VALUE-SCHEMA
        _PAD-PROFILE-FIELDS CS-FIELD-SIZE + _PAD-REQUIRED!
    S" graphemes" _PAD-LIMIT-SCHEMA
        _PAD-PROFILE-FIELDS CS-FIELD-SIZE 2 * + _PAD-REQUIRED!
    S" bytes" _PAD-LIMIT-SCHEMA
        _PAD-PROFILE-FIELDS CS-FIELD-SIZE 3 * + _PAD-REQUIRED!
    _PAD-PROFILE-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-MAP CS-TYPE-BIT OR
        _PAD-PROFILE-SCHEMA CS-ALLOW-MASK!
    4 _PAD-PROFILE-SCHEMA CS-MAX-LEN!
    _PAD-PROFILE-FIELDS _PAD-PROFILE-SCHEMA CS.FIELDS !
    4 _PAD-PROFILE-SCHEMA CS.FIELD-N !
    _PAD-EDIT-FIELDS 2 CS-FIELD-SIZE * 0 FILL
    XVER-RESOURCE$ QLOC-VALUE-SCHEMA _PAD-EDIT-FIELDS _PAD-REQUIRED!
    S" profile" _PAD-PROFILE-SCHEMA
        _PAD-EDIT-FIELDS CS-FIELD-SIZE + _PAD-REQUIRED!
    _PAD-EDIT-SCHEMA CS-INIT CV-T-MAP _PAD-EDIT-SCHEMA CS-ALLOW!
    2 _PAD-EDIT-SCHEMA CS-MAX-LEN!
    _PAD-EDIT-FIELDS _PAD-EDIT-SCHEMA CS.FIELDS !
    2 _PAD-EDIT-SCHEMA CS.FIELD-N !

    PAD-CAP-EDIT CAP-DESC-INIT
    CAP-K-COMMAND PAD-CAP-EDIT CAP.KIND !
    S" pad.document.edit"
    PAD-CAP-EDIT CAP.ID-U ! PAD-CAP-EDIT CAP.ID-A !
    S" Edit document"
    PAD-CAP-EDIT CAP.TITLE-U ! PAD-CAP-EDIT CAP.TITLE-A !
    S" Open a document another component keeps, by its qualified locator, to edit it, for a destination when a profile names one"
    PAD-CAP-EDIT CAP.DESC-U ! PAD-CAP-EDIT CAP.DESC-A !
    _PAD-EDIT-SCHEMA PAD-CAP-EDIT CAP.IN-SCHEMA !
    _PAD-NULL-SCHEMA PAD-CAP-EDIT CAP.OUT-SCHEMA !
    CAP-E-NAVIGATE PAD-CAP-EDIT CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR PAD-CAP-EDIT CAP.FLAGS !
    \ Its answer is JSON null.
    4 PAD-CAP-EDIT CAP.MAX-RESULT !
    ['] _PAD-CAP-EDIT-HANDLER PAD-CAP-EDIT CAP.HANDLER-XT !

    PAD-INTENTS CINT-DESC-INIT
    S" resource.open"
    PAD-INTENTS CINTD.ID-U ! PAD-INTENTS CINTD.ID-A !
    PAD-CAP-OPEN PAD-INTENTS CINTD.CAP !
    100 PAD-INTENTS CINTD.PRIORITY !
    PAD-INTENTS CINT-DESC-SIZE + >R
    R@ CINT-DESC-INIT
    S" resource.edit" R@ CINTD.ID-U ! R@ CINTD.ID-A !
    PAD-CAP-EDIT R@ CINTD.CAP !
    100 R> CINTD.PRIORITY ! ;

CREATE PAD-COMP-DESC COMP-DESC ALLOT

: _PAD-COMP-SETUP  ( -- )
    _PAD-CAP-SETUP
    PAD-COMP-DESC COMP-DESC-INIT
    \ Pad writes the documents place and reads every other.
    PLACES-NEED-DOCUMENTS PLACES-NEED-LIST OR PAD-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.pad"
    PAD-COMP-DESC COMP.ID-U ! PAD-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    PAD-COMP-DESC COMP.VERSION-U ! PAD-COMP-DESC COMP.VERSION-A !
    _PAD-STATE-SIZE PAD-COMP-DESC COMP.STATE-SIZE !
    PAD-CAPS PAD-COMP-DESC COMP.CAPS-A !
    _PAD-CAP-COUNT PAD-COMP-DESC COMP.CAPS-N !
    PAD-INTENTS PAD-COMP-DESC COMP.INTENTS-A !
    _PAD-INTENT-COUNT PAD-COMP-DESC COMP.INTENTS-N ! ;

: PAD-ENTRY  ( desc -- )
    _PAD-COMP-SETUP
    DUP APP-DESC-INIT
    PAD-COMP-DESC       OVER APP.COMP-DESC !
    ['] PAD-INIT-CB     OVER APP.INIT-XT !
    ['] PAD-EVENT-CB    OVER APP.EVENT-XT !
    ['] PAD-TICK-CB     OVER APP.TICK-XT !
    ['] PAD-SERVICE-CB  OVER APP.SERVICE-XT !
    ['] PAD-PAINT-CB    OVER APP.PAINT-XT !
    ['] PAD-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _PAD-ACTIVATE   OVER APP.ACTIVATE-XT !
    ['] PAD-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/pad/pad.uidl"
                        ROT DUP >R
                        APP.UIDL-FILE-U !
                        R@ APP.UIDL-FILE-A !
    0                   R@ APP.WIDTH !
    0                   R@ APP.HEIGHT !
    S" Akashic Pad"     R@ APP.TITLE-U !
                        R> APP.TITLE-A ! ;

CREATE PAD-DESC  APP-DESC ALLOT

: PAD-RUN  ( -- )
    PAD-DESC PAD-ENTRY
    PAD-DESC ASHELL-RUN ;

\ =====================================================================
\  S25 -- Guard (Concurrency Safety)
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../../concurrency/guard.f
GUARD _pad-guard

' PAD-ENTRY   CONSTANT _pad-entry-xt
' PAD-RUN     CONSTANT _pad-run-xt

[THEN] [THEN]
