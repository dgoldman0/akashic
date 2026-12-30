\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  fexplorer.f — Full-Featured File Explorer Applet (UIDL)
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: FEXP- / _FEXP-
\  Depends on: akashic-tui-explorer, akashic-tui-list,
\              akashic-tui-textarea, akashic-tui-input,
\              akashic-tui-dialog, akashic-tui-app-shell,
\              akashic-tui-app-desc, akashic-tui-uidl-tui,
\              akashic-vfs, akashic-places, akashic-pdf-document,
\              akashic-media-document-text
\
\  Dual-pane file manager.  UI is declared as UIDL XML and loaded
\  by app-shell.f automatically.  The applet provides only:
\    INIT-XT      — "document ready": find elements, register actions,
\                   create explorer/list widgets, populate data
\    EVENT-XT     — intercept Backspace (parent dir); return 0 for rest
\    SHUTDOWN-XT  — free explorer + list widgets
\    PAINT-XT     — draw the command prompt over the status bar
\    SERVICE-XT   — step a running paste, one step a pass
\
\  Features:
\   - Tree sidebar (EXPL-* widget mounted on <region id="sidebar">):
\     the places this instance was given, each opening onto its folder
\   - Detail table (LST-* widget mounted on <region id="detail">):
\     Name, Size, and Type columns; opening a row enters a directory or
\     opens a file with its application
\   - Preview panel (UIDL <media id="preview">): a picture, a Markdown or
\     PDF document, a text file whole, or the facts of any other file; a
\     link in a document selects the file it names and previews it
\   - Menu bar via <menubar>/<menu>/<item> + do= actions
\   - Status bar via <status>/<label> elements
\   - Clipboard (copy / cut / paste across the set's places); a paste
\     runs a step a pass, shows its progress and Esc cancels it
\   - Go-to-path dialog (Ctrl+G)
\   - Sort modes (name / size / type)
\   - Properties dialog (Ctrl+I)
\   - All shortcuts registered via key= attributes
\   - Observations for the Agent: the selected resource, the selected
\     file's text, and the text of a file a locator names in a place of
\     the set (fexplorer.file.text), a PDF's page by page
\
\  Entry:  FEXP-ENTRY ( desc -- )   for desk/app-loader launch
\          FEXP-RUN   ( -- )        standalone execution
\ =================================================================

PROVIDED akashic-tui-fexplorer

\ =====================================================================
\  §1 — Dependencies
\ =====================================================================

REQUIRE ../../widgets/explorer.f
REQUIRE ../../widgets/list.f
REQUIRE ../../widgets/media.f
REQUIRE ../../../pdf/document.f
REQUIRE ../../../media/document-text.f
REQUIRE ../../../utils/fs/link-path.f
REQUIRE ../../widgets/input.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../../utils/fs/vfs.f
REQUIRE ../../../utils/fs/vfs-access.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../utils/fs/vfs-copy.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/toml.f
REQUIRE ../../color.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/resource.f

\ =====================================================================
\  §2 — Constants
\ =====================================================================

\ A path in a place is as long as the VFS takes, and the command bar takes
\ the longest full form, vfs://<place>/<path>.
VFS-PATH-MAX CONSTANT _FEXP-PATH-CAP        \ path buffer capacity
32768 CONSTANT _FEXP-SCRATCH-CAP  \ scratch: a paste's chunks, compared in halves
IRES-VFS-URI-MAX CONSTANT _FEXP-PROMPT-CAP  \ command-bar input capacity

\ Sort modes
0 CONSTANT FEXP-SORT-NAME
1 CONSTANT FEXP-SORT-SIZE
2 CONSTANT FEXP-SORT-TYPE

\ Command-bar modes
0 CONSTANT _FEXP-PRM-NONE
1 CONSTANT _FEXP-PRM-GOTO
2 CONSTANT _FEXP-PRM-NEW-FILE
3 CONSTANT _FEXP-PRM-NEW-DIR
4 CONSTANT _FEXP-PRM-RENAME

\ Clipboard operations
0 CONSTANT _FEXP-CLIP-NONE
1 CONSTANT _FEXP-CLIP-COPY
2 CONSTANT _FEXP-CLIP-CUT

\ =====================================================================
\  §3 — UIDL File Path (manifest declaration)
\ =====================================================================
\
\  The UI layout lives in fexplorer.uidl — a plain XML file shipped
\  alongside fexplorer.f on the VFS disk.  FEXP-ENTRY sets
\  APP.UIDL-FILE-A/U in the descriptor; the host (app-shell.f or
\  desk.f) opens, reads, and feeds it to UTUI-LOAD before calling
\  INIT-XT.  The applet does no I/O for its own markup.
\
\  Layout (see fexplorer.uidl):
\    uidl (root, arrange=stack → vertical)
\      menubar         — File / Edit / View / Tools menus
\      split ratio=30  — sidebar (explorer) | tabs (details + preview)
\      status          — item count + current path
\      action          — keyboard shortcuts (Ctrl+Q, Ctrl+G, …)

\ =====================================================================
\  §4 — Module State
\ =====================================================================

VARIABLE _FEXP-CURRENT-STATE
0 _FEXP-CURRENT-STATE !
VARIABLE _FEXP-CURRENT-INSTANCE
0 _FEXP-CURRENT-INSTANCE !
CMP-LAYOUT-BEGIN

\ UIDL element handles (set in INIT-XT via UTUI-BY-ID)
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-SIDEBAR    \ <region id="sidebar">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-DETAIL     \ <region id="detail">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-PREVIEW    \ <media id="preview">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-TABS       \ <tabs id="tabs">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-SBAR-L     \ <label id="sbar-left">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-SBAR-R     \ <label id="sbar-right">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-SBAR       \ <status id="sbar">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-MBAR       \ <menubar id="mbar">
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-E-SCROLLER   \ <scroll id="scroller">

\ Widget handles (native widgets mounted on UIDL regions)
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-EXPL         \ explorer widget (EXPL-NEW)
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-LIST         \ list widget (LST-NEW)
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PROMPT       \ status-row command bar
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PROMPT-RGN   \ caller-owned prompt region
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PROMPT-MODE
_FEXP-CURRENT-STATE _FEXP-PROMPT-CAP CMP-FIELD: _FEXP-PROMPT-BUF

\ Business state
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SET           \ the place set it works in
_FEXP-CURRENT-STATE VFA-SCOPE-SIZE CMP-FIELD: _FEXP-PREVIEW-SCOPE
\ A file's path on its volume, for the media widget and the preview read,
\ which open through an instance (PLACE-BIND).
_FEXP-CURRENT-STATE VFS-PATH-MAX CMP-FIELD: _FEXP-VOLPATH
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SORT          \ sort mode (0=name, 1=size, 2=type)

\ The listed directory and the selection, from either pane, are kept as
\ a place and a path in it, never as VFS entries.  Another applet may
\ replace or remove an entry at any time (a save that renames a new copy
\ over a file frees the old entry), so an entry is looked up by its path
\ when it is used.  A place's own row is the path "/" in it.
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-DIR-PLACE
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SEL-PLACE
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-DEL-PLACE
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-DIR-LEN
_FEXP-CURRENT-STATE _FEXP-PATH-CAP CMP-FIELD: _FEXP-DIR-PATH
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SEL-LEN       \ 0 when nothing is selected
_FEXP-CURRENT-STATE _FEXP-PATH-CAP CMP-FIELD: _FEXP-SEL-PATH
\ The item a delete question asks about.  The answer comes later, so the
\ delete goes ahead only while that item is still the one selected.
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-DEL-LEN
_FEXP-CURRENT-STATE _FEXP-PATH-CAP CMP-FIELD: _FEXP-DEL-PATH

\ _FEXP-SELECTED ( -- inode | 0 )
\   The selected entry as it is now, valid until the next VFS operation.
: _FEXP-SELECTED  ( -- inode | 0 )
    _FEXP-SEL-LEN @ 0= IF 0 EXIT THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @ PLACE-RESOLVE DROP ;

\ Clipboard: the file a copy or cut chose, as its place and its path
\ there, as the selection is kept.
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CLIP-PLACE
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CLIP-OP       \ clipboard operation (0/1/2)
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CLIP-PATH-LEN
_FEXP-CURRENT-STATE _FEXP-PATH-CAP CMP-FIELD: _FEXP-CLIP-PATH

\ =====================================================================
\  §4b — Theme
\ =====================================================================
\  12 colour slots — 2 per region (fg + bg).  Defaults are a
\  dark-navy palette.  _FEXP-LOAD-THEME overrides any slot that
\  appears in [fexp.theme] of a TOML config.

_FEXP-CURRENT-STATE CMP-CELL: _FTH-SIDEBAR-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-SIDEBAR-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-DETAIL-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-DETAIL-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-PREVIEW-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-PREVIEW-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-MENU-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-MENU-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-TABS-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-TABS-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-STATUS-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-STATUS-BG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-SCROLL-FG
_FEXP-CURRENT-STATE CMP-CELL: _FTH-SCROLL-BG

: _FEXP-THEME-DEFAULTS  ( -- )
    251 _FTH-SIDEBAR-FG !    17 _FTH-SIDEBAR-BG !
    253 _FTH-DETAIL-FG  !   235 _FTH-DETAIL-BG  !
    250 _FTH-PREVIEW-FG !   233 _FTH-PREVIEW-BG !
    255 _FTH-MENU-FG    !    60 _FTH-MENU-BG    !
    255 _FTH-TABS-FG    !    60 _FTH-TABS-BG    !
     15 _FTH-STATUS-FG  !    21 _FTH-STATUS-BG  !
     68 _FTH-SCROLL-FG  !   235 _FTH-SCROLL-BG  ! ;
\ Helper: try to load a colour key from a TOML table into a variable.
: _FTH-TRY  ( tbl-a tbl-l key-a key-l var -- )
    >R TOML-KEY?
    IF   TOML-GET-STRING TUI-PARSE-COLOR
         IF R> ! EXIT THEN DROP
    ELSE 2DROP
    THEN R> DROP ;

: _FEXP-LOAD-THEME  ( toml-a toml-l -- )
    S" fexp.theme" TOML-FIND-TABLE?
    0= IF 2DROP EXIT THEN
    2DUP S" sidebar-fg"   _FTH-SIDEBAR-FG  _FTH-TRY
    2DUP S" sidebar-bg"   _FTH-SIDEBAR-BG  _FTH-TRY
    2DUP S" detail-fg"    _FTH-DETAIL-FG   _FTH-TRY
    2DUP S" detail-bg"    _FTH-DETAIL-BG   _FTH-TRY
    2DUP S" preview-fg"   _FTH-PREVIEW-FG  _FTH-TRY
    2DUP S" preview-bg"   _FTH-PREVIEW-BG  _FTH-TRY
    2DUP S" menubar-fg"   _FTH-MENU-FG     _FTH-TRY
    2DUP S" menubar-bg"   _FTH-MENU-BG     _FTH-TRY
    2DUP S" tabs-fg"      _FTH-TABS-FG     _FTH-TRY
    2DUP S" tabs-bg"      _FTH-TABS-BG     _FTH-TRY
    2DUP S" status-fg"    _FTH-STATUS-FG   _FTH-TRY
    2DUP S" status-bg"    _FTH-STATUS-BG   _FTH-TRY
    2DUP S" scroll-fg"    _FTH-SCROLL-FG   _FTH-TRY
         S" scroll-bg"    _FTH-SCROLL-BG   _FTH-TRY ;

\ The settings file's text while its theme is read, and its descriptor.
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CFG-A
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CFG-L
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CFG-FD

: _FEXP-LOAD-CONFIG  ( -- )
    \ Read fexplorer.toml, a shipped file, from the set's origin whole into
    \ a block of its size, which is freed once the theme is read from it.
    S" tui/applets/fexplorer/fexplorer.toml" VFS-FF-READ
        _FEXP-SET @ PLSET-ORIGIN PLACE-OPEN
    IF DROP EXIT THEN
    _FEXP-CFG-FD !
    _FEXP-CFG-FD @ VFS-SIZE DUP _FEXP-CFG-L !
    0= IF _FEXP-CFG-FD @ VFS-CLOSE EXIT THEN
    \ A launch memory cannot finish throws ANS -59 (ALLOCATE), which the
    \ host's launch rolls back and Desk reports.
    _FEXP-CFG-L @ ALLOCATE IF
        DROP _FEXP-CFG-FD @ VFS-CLOSE -59 THROW
    THEN _FEXP-CFG-A !
    _FEXP-CFG-A @ _FEXP-CFG-L @ _FEXP-CFG-FD @ VFS-READ-EXACT 0= IF
        _FEXP-CFG-A @ _FEXP-CFG-L @ _FEXP-LOAD-THEME
    THEN
    _FEXP-CFG-FD @ VFS-CLOSE
    _FEXP-CFG-A @ FREE  0 _FEXP-CFG-A !  0 _FEXP-CFG-L ! ;

\ Apply resolved theme colours to a UIDL element's sidecar.
: _FEXP-THEME-ELEM  ( fg bg elem -- )
    _UTUI-SIDECAR >R
    0 _UTUI-PACK-STYLE R> _UTUI-SC-STYLE! ;

: _FEXP-APPLY-THEME  ( -- )
    _FTH-SIDEBAR-FG @ _FTH-SIDEBAR-BG @ _FEXP-E-SIDEBAR @ _FEXP-THEME-ELEM
    _FTH-DETAIL-FG  @ _FTH-DETAIL-BG  @ _FEXP-E-DETAIL  @ _FEXP-THEME-ELEM
    _FTH-PREVIEW-FG @ _FTH-PREVIEW-BG @ _FEXP-E-PREVIEW @ _FEXP-THEME-ELEM
    _FTH-MENU-FG    @ _FTH-MENU-BG    @ _FEXP-E-MBAR    @ _FEXP-THEME-ELEM
    _FTH-TABS-FG    @ _FTH-TABS-BG    @ _FEXP-E-TABS    @ _FEXP-THEME-ELEM
    _FTH-STATUS-FG  @ _FTH-STATUS-BG  @ S" sbar" UTUI-BY-ID _FEXP-THEME-ELEM
    _FTH-SCROLL-FG  @ _FTH-SCROLL-BG  @ _FEXP-E-SCROLLER @ _FEXP-THEME-ELEM ;

\ =====================================================================
\  §5 — Buffers
\ =====================================================================

_FEXP-CURRENT-STATE CMP-CELL: _FEXP-ROWS      \ the table's row block, or 0
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-CNT
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-DIR-KEY    \ key of the listed directory
_FEXP-CURRENT-STATE LST-COLUMN-SIZE 3 * CMP-FIELD: _FEXP-COLUMNS

\ Scratch for copying files and the properties text.  A copy uses it only
\ inside each of its steps, so the properties may use it while a paste
\ runs.
_FEXP-CURRENT-STATE _FEXP-SCRATCH-CAP CMP-FIELD: _FEXP-SCRATCH
_FEXP-CURRENT-STATE _FEXP-PATH-CAP CMP-FIELD: _FEXP-PATH-BUF
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PATH-LEN

\ A paste in progress: the copy record its steps work in (vfs-copy.f),
\ whether it runs, whether it moves, and whether it was cancelled.  The
\ service steps it while it runs, and the status bar's left label shows
\ how far it has come.
_FEXP-CURRENT-STATE VCOPY-SIZE CMP-FIELD: _FEXP-PASTE-JOB
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PASTING
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PASTE-CUT
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PASTE-CANCELLED
64 CONSTANT _FEXP-PROGRESS-CAP
_FEXP-CURRENT-STATE _FEXP-PROGRESS-CAP CMP-FIELD: _FEXP-PROGRESS
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-PROGRESS-L

\ Status bar text scratch: the item count, and the selection's place
\ label and path, in a block of the heap that grows to fit them.
_FEXP-CURRENT-STATE 128 CMP-FIELD: _FEXP-SLEFT
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SLEFT-L
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SRIGHT-A
_FEXP-CURRENT-STATE CMP-CELL: _FEXP-SRIGHT-CAP

CMP-LAYOUT-SIZE CONSTANT _FEXP-STATE-SIZE

: _FEXP-ACTIVATE  ( instance -- )
    DUP _FEXP-CURRENT-INSTANCE !
    CINST-STATE _FEXP-CURRENT-STATE ! ;

\ =====================================================================
\  §6 — Utility: paths in places
\ =====================================================================

\ Paths are kept in _FEXP-PATH-CAP buffers.  A path that does not fit is
\ refused rather than cut short.
: _FEXP-DIR-PATH!  ( path-a path-u -- flag )
    DUP _FEXP-PATH-CAP > IF 2DROP FALSE EXIT THEN
    DUP _FEXP-DIR-LEN ! _FEXP-DIR-PATH SWAP CMOVE TRUE ;

: _FEXP-SEL-PATH!  ( path-a path-u -- flag )
    DUP _FEXP-PATH-CAP > IF 2DROP FALSE EXIT THEN
    DUP _FEXP-SEL-LEN ! _FEXP-SEL-PATH SWAP CMOVE TRUE ;

: _FEXP-SELECT-NONE  ( -- )  0 _FEXP-SEL-LEN ! ;

\ _FEXP-SELECT-INODE ( inode place -- flag )
\   Select a live entry of a place by its exact path there.  Nothing is
\   selected when the entry is 0, lies outside the place, or its path
\   does not fit.
: _FEXP-SELECT-INODE  ( inode place -- flag )
    OVER 0= IF 2DROP _FEXP-SELECT-NONE FALSE EXIT THEN
    DUP >R _FEXP-PATH-BUF _FEXP-PATH-CAP PLACE-PATH IF
        DROP R> DROP _FEXP-SELECT-NONE FALSE EXIT
    THEN
    _FEXP-PATH-LEN !
    R> _FEXP-SEL-PLACE !
    _FEXP-PATH-BUF _FEXP-PATH-LEN @ _FEXP-SEL-PATH! ;

\ _FEXP-PARENT-LEN ( path-a path-u -- len )
\   The length of a path's parent, 0 for the root.
: _FEXP-PARENT-LEN  ( path-a path-u -- len )
    DUP 1 > 0= IF 2DROP 0 EXIT THEN
    1- BEGIN
        DUP 0> WHILE
        2DUP + C@ [CHAR] / = IF NIP EXIT THEN
        1-
    REPEAT
    2DROP 1 ;

\ _FEXP-BASENAME ( path-a path-u -- name-a name-u )   Empty for the root.
: _FEXP-BASENAME  ( path-a path-u -- name-a name-u )
    2DUP _FEXP-PARENT-LEN
    DUP 0= IF DROP + 0 EXIT THEN
    DUP 1 > IF 1+ THEN
    TUCK - >R + R> ;

VARIABLE _FJN-A
VARIABLE _FJN-U
VARIABLE _FJN-DST
VARIABLE _FJN-AT
VARIABLE _FJN-DA
VARIABLE _FJN-DU

\ _FEXP-JOIN-AT ( dir-a dir-u name-a name-u dst -- len flag )
\   A directory's path joined with an entry name, in dst, which is not
\   the buffer the directory's path is in.
: _FEXP-JOIN-AT  ( dir-a dir-u name-a name-u dst -- len flag )
    _FJN-DST ! _FJN-U ! _FJN-A ! _FJN-DU ! _FJN-DA !
    _FJN-DU @ DUP 1 > IF 1+ THEN _FJN-AT !
    _FJN-AT @ _FJN-U @ + DUP _FEXP-PATH-CAP > IF DROP 0 FALSE EXIT THEN
    _FJN-DA @ _FJN-DST @ _FJN-DU @ CMOVE
    _FJN-DU @ 1 > IF [CHAR] / _FJN-DST @ _FJN-DU @ + C! THEN
    _FJN-A @ _FJN-DST @ _FJN-AT @ + _FJN-U @ CMOVE
    TRUE ;

\ _FEXP-JOIN ( name-a name-u dst -- len flag )
\   The listed directory's path joined with an entry name, in dst.
: _FEXP-JOIN  ( name-a name-u dst -- len flag )
    >R _FEXP-DIR-PATH _FEXP-DIR-LEN @ 2SWAP R> _FEXP-JOIN-AT ;

\ _FEXP-TARGET-DIR ( -- path-a path-u place )
\   Where a new entry goes: the selected directory, the selected file's
\   directory, or the listed directory when nothing is selected.
: _FEXP-TARGET-DIR  ( -- path-a path-u place )
    _FEXP-SELECTED DUP 0= IF
        DROP _FEXP-DIR-PATH _FEXP-DIR-LEN @ _FEXP-DIR-PLACE @ EXIT
    THEN
    IN.TYPE @ VFS-T-DIR = IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @
    ELSE
        _FEXP-SEL-PATH DUP _FEXP-SEL-LEN @ _FEXP-PARENT-LEN
    THEN
    _FEXP-SEL-PLACE @ ;

\ =====================================================================
\  §7 — Detail List: populate / format / sort
\ =====================================================================

\ The table's rows are copies, one record per entry, made when the
\ directory is listed, so drawing and capture never touch a VFS entry.
\ One allocated block holds the records and then their names.
: _FEXP-R.NAME-A  ( row -- a ) ;
: _FEXP-R.NAME-U  ( row -- a )  8 + ;
: _FEXP-R.TYPE    ( row -- a ) 16 + ;
: _FEXP-R.BYTES   ( row -- a ) 24 + ;     \ file size
: _FEXP-R.KEY     ( row -- a ) 32 + ;
40 CONSTANT _FEXP-ROW-SIZE

: _FEXP-ROW  ( index -- row )  _FEXP-ROW-SIZE * _FEXP-ROWS @ + ;

: _FEXP-ROW-NAME  ( row -- addr len )
    DUP _FEXP-R.NAME-A @ SWAP _FEXP-R.NAME-U @ ;

: _FEXP-ROWS-CLEAR  ( -- )
    _FEXP-ROWS @ ?DUP IF FREE THEN
    0 _FEXP-ROWS ! 0 _FEXP-CNT ! ;

VARIABLE _FLD-DIR
VARIABLE _FLD-N
VARIABLE _FLD-NAMES
VARIABLE _FLD-BLOCK
VARIABLE _FLD-ROW
VARIABLE _FLD-TEXT

: _FEXP-READ-DIR-BODY  ( -- ior )
    _FEXP-DIR-PATH _FEXP-DIR-LEN @ _FEXP-DIR-PLACE @ PLACE-RESOLVE
    ?DUP IF NIP EXIT THEN
    DUP IN.TYPE @ VFS-T-DIR <> IF DROP VFS-E-NOTDIR EXIT THEN
    _FLD-DIR !
    _FLD-DIR @ _FEXP-DIR-PLACE @ PLACE-VFS _VFS-ENSURE-CHILDREN?
    ?DUP IF EXIT THEN
    0 _FLD-N ! 0 _FLD-NAMES !
    _FLD-DIR @ IN.CHILD @
    BEGIN ?DUP WHILE
        1 _FLD-N +!
        DUP IN.NAME @ _VFS-STR-GET NIP _FLD-NAMES +!
        IN.SIBLING @
    REPEAT
    0 _FLD-BLOCK !
    _FLD-N @ IF
        _FLD-N @ _FEXP-ROW-SIZE * _FLD-NAMES @ + ALLOCATE
        ?DUP IF NIP EXIT THEN _FLD-BLOCK !
    THEN
    \ The listed directory's key as the tree keys it, from its path, so a
    \ row and its tree node share a key.
    _FEXP-DIR-PATH _FEXP-DIR-LEN @ _FEXP-DIR-PLACE @ EXPL-PATH-KEY
        _FEXP-DIR-KEY !
    _FLD-BLOCK @ _FLD-ROW !
    _FLD-BLOCK @ _FLD-N @ _FEXP-ROW-SIZE * + _FLD-TEXT !
    _FLD-DIR @ IN.CHILD @
    BEGIN ?DUP WHILE
        DUP IN.NAME @ _VFS-STR-GET                   ( in a u )
        DUP _FLD-ROW @ _FEXP-R.NAME-U !
        _FLD-TEXT @ _FLD-ROW @ _FEXP-R.NAME-A !
        TUCK _FLD-TEXT @ SWAP CMOVE _FLD-TEXT +!     ( in )
        DUP IN.TYPE @ _FLD-ROW @ _FEXP-R.TYPE !
        DUP IN.SIZE-LO @ _FLD-ROW @ _FEXP-R.BYTES !
        _FEXP-DIR-KEY @ OVER EXPL-ENTRY-KEY _FLD-ROW @ _FEXP-R.KEY !
        _FEXP-ROW-SIZE _FLD-ROW +!
        IN.SIBLING @
    REPEAT
    _FEXP-ROWS-CLEAR
    _FLD-BLOCK @ _FEXP-ROWS ! _FLD-N @ _FEXP-CNT !
    0 ;

\ _FEXP-READ-DIR ( -- ior )   Copy the listed directory's entries into rows.
: _FEXP-READ-DIR  ( -- ior )
    ['] _FEXP-READ-DIR-BODY VFS-TRANSACTION ;

\ --- Sort ---

: _FEXP-NAME-CMP  ( row-a row-b -- n )
    >R _FEXP-ROW-NAME R> _FEXP-ROW-NAME STR-ICMP ;

\ Names ascend.  The size sort puts smaller files first, and the type sort
\ puts directories first with names ascending within each type.
: _FEXP-CMP  ( row-a row-b -- n )
    _FEXP-SORT @ FEXP-SORT-SIZE = IF
        _FEXP-R.BYTES @ SWAP _FEXP-R.BYTES @ SWAP - EXIT
    THEN
    _FEXP-SORT @ FEXP-SORT-TYPE = IF
        OVER _FEXP-R.TYPE @ OVER _FEXP-R.TYPE @ -
        ?DUP IF NIP NIP NEGATE EXIT THEN
    THEN
    _FEXP-NAME-CMP ;

CREATE _FEXP-ROW-TMP _FEXP-ROW-SIZE ALLOT

: _FEXP-SWAP-ROWS  ( i j -- )
    2DUP = IF 2DROP EXIT THEN
    _FEXP-ROW SWAP _FEXP-ROW                      ( row-j row-i )
    DUP _FEXP-ROW-TMP _FEXP-ROW-SIZE CMOVE
    2DUP _FEXP-ROW-SIZE CMOVE
    DROP _FEXP-ROW-TMP SWAP _FEXP-ROW-SIZE CMOVE ;

: _FEXP-SORT-LIST  ( -- )
    _FEXP-CNT @ 2 < IF EXIT THEN
    _FEXP-CNT @ 1- 0 DO
        _FEXP-CNT @ I 1+ ?DO
            J _FEXP-ROW I _FEXP-ROW _FEXP-CMP 0> IF J I _FEXP-SWAP-ROWS THEN
        LOOP
    LOOP ;

\ --- Detail table ---

\ The table may be drawn or captured while another instance is active, so
\ a row callback first activates the table's own instance.
: _FEXP-TABLE-ROW  ( index widget -- row )
    LST-CONTEXT@ _FEXP-ACTIVATE _FEXP-ROW ;

: _FEXP-LIST-KEY  ( index widget -- key )
    _FEXP-TABLE-ROW _FEXP-R.KEY @ ;

: _FEXP-LIST-FIELD  ( index column widget -- addr len )
    ROT SWAP _FEXP-TABLE-ROW SWAP              ( row column )
    DUP 0= IF DROP _FEXP-ROW-NAME EXIT THEN
    1 = IF
        DUP _FEXP-R.TYPE @ VFS-T-DIR = IF DROP 0 0 EXIT THEN
        _FEXP-R.BYTES @ SIZE-FMT EXIT
    THEN
    _FEXP-R.TYPE @ VFS-T-DIR = IF S" dir" ELSE S" file" THEN ;

: _FEXP-NAME$  S" Name" ;
: _FEXP-SIZE$  S" Size" ;
: _FEXP-TYPE$  S" Type" ;

: _FEXP-COLUMN!  ( kind label-a label-u width index -- )
    LST-COLUMN-SIZE * _FEXP-COLUMNS + >R
    R@ LST-COLUMN-WIDTH + !
    R@ LST-COLUMN-LABEL-U + ! R@ LST-COLUMN-LABEL-A + !
    R> LST-COLUMN-KIND + ! ;

: _FEXP-COLUMNS-INIT  ( -- )
    LST-TEXT-COLUMN _FEXP-NAME$ 0 0 _FEXP-COLUMN!
    LST-NUMBER-COLUMN _FEXP-SIZE$ 8 1 _FEXP-COLUMN!
    LST-TEXT-COLUMN _FEXP-TYPE$ 4 2 _FEXP-COLUMN! ;

: _FEXP-TREE-REFRESH  ( -- )
    _FEXP-EXPL @ ?DUP IF EXPL-REFRESH THEN ;

\ _FEXP-SEL-IN-DIR? ( -- flag )   Is the selection an entry of the listed
\   directory?
: _FEXP-SEL-IN-DIR?  ( -- flag )
    _FEXP-SEL-LEN @ 0= IF FALSE EXIT THEN
    _FEXP-SEL-PLACE @ _FEXP-DIR-PLACE @ <> IF FALSE EXIT THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-PARENT-LEN
    DUP _FEXP-DIR-LEN @ <> IF DROP FALSE EXIT THEN
    _FEXP-SEL-PATH SWAP _FEXP-DIR-PATH _FEXP-DIR-LEN @ COMPARE 0= ;

VARIABLE _FST-A
VARIABLE _FST-U

\ _FEXP-ROW-IS-SEL? ( index -- flag )   Is row INDEX the selected entry?
: _FEXP-ROW-IS-SEL?  ( index -- flag )
    _FEXP-SEL-IN-DIR? 0= IF DROP FALSE EXIT THEN
    _FEXP-ROW _FEXP-ROW-NAME
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-BASENAME COMPARE 0= ;

\ _FEXP-SYNC-TABLE ( -- )
\   Put the table's selection on the selected entry when it is a row of
\   the listed directory, and on no row otherwise, as when the selection
\   is the listed directory itself.  The table then never shows a row
\   selected that File Explorer has not, so a press on any row chooses it.
: _FEXP-SYNC-TABLE  ( -- )
    _FEXP-LIST @ 0= IF EXIT THEN
    _FEXP-SEL-IN-DIR? IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-BASENAME _FST-U ! _FST-A !
        _FEXP-CNT @ 0 ?DO
            I _FEXP-ROW _FEXP-ROW-NAME _FST-A @ _FST-U @ COMPARE 0= IF
                I _FEXP-LIST @ LST-SELECT UNLOOP EXIT
            THEN
        LOOP
    THEN
    _FEXP-LIST @ LST-DESELECT ;

\ _FEXP-SHOW-DIR ( -- )   List the directory at _FEXP-DIR-PATH in the
\   table, or its place's folder when that directory is gone.  A place
\   that is unavailable lists nothing.
: _FEXP-SHOW-DIR  ( -- )
    _FEXP-READ-DIR IF
        S" /" _FEXP-DIR-PATH! DROP
        _FEXP-READ-DIR IF _FEXP-ROWS-CLEAR THEN
    THEN
    _FEXP-SORT-LIST
    _FEXP-LIST @ ?DUP IF _FEXP-CNT @ SWAP LST-ROWS! THEN
    _FEXP-SYNC-TABLE ;

\ =====================================================================
\  §8 — Preview: show the selected file
\ =====================================================================

\ What a link in a previewed document does, once revealing a path is
\ defined (_FEXP-DO-LINK).
DEFER _FEXP-ON-LINK  ( path-a path-u status ctx -- )

\ _FEXP-LOAD-PREVIEW ( -- )
\   Give the selected file to the preview's media widget, which shows it
\   the way its kind is shown, a PDF as a document.  A picture decodes only
\   once the Preview tab draws it, and a document's links go to
\   _FEXP-ON-LINK.
: _FEXP-LOAD-PREVIEW  ( -- )
    _FEXP-SEL-LEN @ 0= IF EXIT THEN
    _FEXP-E-PREVIEW @ ?DUP 0= IF EXIT THEN
    DUP UTUI-WIDGET@ ?DUP IF
        PDF-DOC-READER MEDIA-K-PDF 2 PICK MEDIA-READER!
        ['] _FEXP-ON-LINK 0 2 PICK MEDIA-FOLLOW!
        >R _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @
            _FEXP-VOLPATH VFS-PATH-MAX PLACE-BIND      ( vfs len ior )
        IF
            2DROP R> MEDIA-CLEAR
        ELSE
            _FEXP-VOLPATH SWAP ROT R> MEDIA-OPEN-VFS DROP
        THEN
    THEN
    DROP ;

\ =====================================================================
\  §9 — Status bar update (via UIDL label attributes)
\ =====================================================================

\ Room for U bytes of the status text.  False when memory cannot give it.
: _FEXP-SRIGHT-ROOM  ( u -- ok? )
    DUP _FEXP-SRIGHT-CAP @ > 0= IF DROP -1 EXIT THEN
    DUP ALLOCATE IF 2DROP 0 EXIT THEN
    _FEXP-SRIGHT-A @ ?DUP IF FREE THEN
    _FEXP-SRIGHT-A ! _FEXP-SRIGHT-CAP ! -1 ;

\ _FEXP-STATUS-PATH ( -- a u )
\   The selection as a person reads it: its path, after its place's label
\   when the set has several places and the path alone would not say
\   which.  Memory too short for the two says so instead.
: _FEXP-STATUS-PATH  ( -- a u )
    _FEXP-SEL-LEN @ 0= IF S" /" EXIT THEN
    _FEXP-SET @ PLSET-FIRST ?DUP IF PLACE-NEXT 0= ELSE -1 THEN
    _FEXP-SEL-PLACE @ 0= OR IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ EXIT
    THEN
    _FEXP-SEL-PLACE @ PLACE-LABEL                         ( label-a label-u )
    DUP _FEXP-SEL-LEN @ + _FEXP-SRIGHT-ROOM 0= IF
        2DROP S" (not enough memory to show the place)" EXIT
    THEN
    TUCK _FEXP-SRIGHT-A @ SWAP CMOVE                      ( label-u )
    _FEXP-SEL-PATH OVER _FEXP-SRIGHT-A @ + _FEXP-SEL-LEN @ CMOVE
    _FEXP-SEL-LEN @ + _FEXP-SRIGHT-A @ SWAP ;

\ While a paste runs, the left label says how far it has come: what it is
\ doing, its files done of its files, or for one file a percentage of its
\ bytes, and that Esc cancels it while it still can.
: _FPG+  ( a u -- )
    _FEXP-PROGRESS-CAP _FEXP-PROGRESS-L @ - MIN
    DUP >R _FEXP-PROGRESS _FEXP-PROGRESS-L @ + SWAP CMOVE R> _FEXP-PROGRESS-L +! ;
: _FPGN  ( n -- )  NUM>STR _FPG+ ;

VARIABLE _FPG-FD  VARIABLE _FPG-F  VARIABLE _FPG-BD  VARIABLE _FPG-B

\ Its figures: nothing before anything is counted, as for a move by one
\ rename.
: _FEXP-PROGRESS-COUNT  ( -- )
    _FPG-F @ 0= IF EXIT THEN
    _FPG-F @ 1 > IF
        S"  " _FPG+ _FPG-FD @ _FPGN S"  of " _FPG+ _FPG-F @ _FPGN S"  files" _FPG+
        EXIT
    THEN
    S"  " _FPG+
    _FPG-B @ 0= IF 100 ELSE _FPG-BD @ 100 * _FPG-B @ / THEN _FPGN S" %" _FPG+ ;

: _FEXP-PROGRESS-TEXT  ( -- )
    0 _FEXP-PROGRESS-L !
    _FEXP-PASTE-JOB VCOPY-PROGRESS >R _FPG-B ! _FPG-BD ! _FPG-F ! _FPG-FD ! R>
    CASE
        VCOPY-P-COUNTING OF S" Counting files, Esc cancels" _FPG+ ENDOF
        VCOPY-P-COPYING OF
            _FEXP-PASTE-CUT @ IF S" Moving" ELSE S" Copying" THEN _FPG+
            _FEXP-PROGRESS-COUNT  S" , Esc cancels" _FPG+
        ENDOF
        VCOPY-P-CHECKING OF
            S" Checking" _FPG+ _FEXP-PROGRESS-COUNT  S" , Esc cancels" _FPG+
        ENDOF
        VCOPY-P-FINISHING OF S" Removing the source" _FPG+ ENDOF
        VCOPY-P-GIVING-UP OF S" Cancelling the paste" _FPG+ ENDOF
    ENDCASE ;

\ _FEXP-SHOW-PROGRESS ( -- )
\   Put the paste's progress on the left label when it differs from what
\   the label shows, so a step that moves no figure changes nothing drawn.
: _FEXP-SHOW-PROGRESS  ( -- )
    _FEXP-PROGRESS-TEXT
    _FEXP-PROGRESS _FEXP-PROGRESS-L @ _FEXP-SLEFT _FEXP-SLEFT-L @ COMPARE
    0= IF EXIT THEN
    _FEXP-PROGRESS _FEXP-SLEFT _FEXP-PROGRESS-L @ CMOVE
    _FEXP-PROGRESS-L @ _FEXP-SLEFT-L !
    _FEXP-E-SBAR-L @ ?DUP IF
        S" text" _FEXP-SLEFT _FEXP-SLEFT-L @ UTUI-SET-ATTR
    THEN ;

\ _FEXP-SHOW-COUNT ( -- )   The left label: "N items".
: _FEXP-SHOW-COUNT  ( -- )
    _FEXP-CNT @ NUM>STR
    _FEXP-SLEFT SWAP CMOVE
    _FEXP-CNT @ NUM>STR NIP
    S"  items" DUP >R
    ROT _FEXP-SLEFT + SWAP CMOVE
    _FEXP-CNT @ NUM>STR NIP R> +
    _FEXP-SLEFT-L !
    \ Update UIDL label element text= attribute
    _FEXP-E-SBAR-L @ ?DUP IF
        S" text" _FEXP-SLEFT _FEXP-SLEFT-L @ UTUI-SET-ATTR
    THEN ;

: _FEXP-UPDATE-STATUS  ( -- )
    \ Left: "N items", or the progress of a paste that runs
    _FEXP-PASTING @ IF _FEXP-SHOW-PROGRESS ELSE _FEXP-SHOW-COUNT THEN
    \ Right: the selection
    _FEXP-E-SBAR-R @ ?DUP IF
        S" text" _FEXP-STATUS-PATH UTUI-SET-ATTR
    THEN ;

\ =====================================================================
\  §10 — Clipboard (copy / cut / paste)
\ =====================================================================

\ The clipboard keeps the file or folder a copy or cut chose, and a paste
\ starts PLACE-COPY-INIT or PLACE-MOVE-INIT (utils/fs/vfs-copy.f) with the
\ destination, which may be a place on another volume.  The copy writes a
\ stage, a file or a whole folder, reads it back and only then renames it,
\ so a failed paste leaves nothing, and a cut removes its source only once
\ the copy stands.  The paste runs a step at a time from File Explorer's
\ service, so Desk keeps answering while it copies; Esc or Edit > Cancel
\ Paste gives it up before its commit, and the clipboard keeps the
\ paste's source until it ends, so copy, cut and paste wait for it.

: _FEXP-PASTE-BUSY?  ( -- flag )
    _FEXP-PASTING @ DUP IF
        S" A paste is running; Esc cancels it" 2000 ASHELL-TOAST-WARNING
    THEN ;

: _FEXP-CLIP-CLEAR  ( -- )
    0 _FEXP-CLIP-PATH-LEN !
    0 _FEXP-CLIP-PLACE !
    _FEXP-CLIP-NONE _FEXP-CLIP-OP ! ;

VARIABLE _FCS-OP

: _FEXP-CLIP-SET-BODY  ( -- flag )
    _FEXP-SELECTED DUP 0= IF DROP FALSE EXIT THEN
    IN.TYPE @ DUP VFS-T-FILE = SWAP VFS-T-DIR = OR 0= IF
        S" Only files and folders can be copied"
        2500 ASHELL-TOAST-WARNING FALSE EXIT
    THEN
    \ A place's own folder has no name to paste it under.
    _FEXP-SEL-LEN @ 1 = IF
        S" A place cannot be copied, only what it holds"
        2500 ASHELL-TOAST-WARNING FALSE EXIT
    THEN
    _FEXP-SEL-PATH _FEXP-CLIP-PATH _FEXP-SEL-LEN @ MOVE
    _FEXP-SEL-LEN @ _FEXP-CLIP-PATH-LEN !
    _FEXP-SEL-PLACE @ _FEXP-CLIP-PLACE !
    _FCS-OP @ _FEXP-CLIP-OP !
    TRUE ;

: _FEXP-CLIP-SET  ( operation -- flag )
    _FCS-OP !
    ['] _FEXP-CLIP-SET-BODY VFS-TRANSACTION ;

: FEXP-CLIP-COPY  ( -- )
    _FEXP-PASTE-BUSY? IF EXIT THEN
    _FEXP-CLIP-COPY _FEXP-CLIP-SET IF
        S" Copied to clipboard" 2000 ASHELL-TOAST
    THEN ;

: FEXP-CLIP-CUT  ( -- )
    _FEXP-PASTE-BUSY? IF EXIT THEN
    _FEXP-CLIP-CUT _FEXP-CLIP-SET IF
        S" Cut to clipboard" 2000 ASHELL-TOAST
    THEN ;

\ The listing, the item count and the selection's path follow a change.
: _FEXP-REFRESH-AFTER-MUTATION  ( -- )
    _FEXP-TREE-REFRESH
    _FEXP-SHOW-DIR
    _FEXP-UPDATE-STATUS ;

: _FEXP-CUT?  ( -- flag )  _FEXP-CLIP-OP @ _FEXP-CLIP-CUT = ;

VARIABLE _FPA-PLACE

\ _FEXP-PASTE-PATH ( -- len flag )
\   Where a paste puts the clipboard's file: under its own name in the
\   target directory (_FEXP-TARGET-DIR), whose place goes to _FPA-PLACE
\   and whose path, joined with the name, to _FEXP-PATH-BUF.
: _FEXP-PASTE-PATH  ( -- len flag )
    _FEXP-TARGET-DIR _FPA-PLACE !
    _FEXP-CLIP-PATH _FEXP-CLIP-PATH-LEN @ _FEXP-BASENAME
    _FEXP-PATH-BUF _FEXP-JOIN-AT ;

\ _FEXP-INTO-ITSELF? ( -- flag )
\   Whether the paste's destination lies inside the clipboard's folder:
\   the same place, and the destination's path starts with the
\   clipboard's and then "/".
: _FEXP-INTO-ITSELF?  ( -- flag )
    _FPA-PLACE @ _FEXP-CLIP-PLACE @ <> IF FALSE EXIT THEN
    _FEXP-PATH-LEN @ _FEXP-CLIP-PATH-LEN @ > 0= IF FALSE EXIT THEN
    _FEXP-PATH-BUF _FEXP-CLIP-PATH-LEN @
    _FEXP-CLIP-PATH _FEXP-CLIP-PATH-LEN @ COMPARE IF FALSE EXIT THEN
    _FEXP-PATH-BUF _FEXP-CLIP-PATH-LEN @ + C@ [CHAR] / = ;

\ _FEXP-PASTE-REFUSED ( ior -- )   Say why a paste changed nothing.
: _FEXP-PASTE-REFUSED  ( ior -- )
    VFS-IOR-REASON CASE
        VFS-R-EXISTS OF
            S" Paste refused: destination exists" ASHELL-SEVERITY-WARNING
        ENDOF
        VFS-R-READONLY OF
            _FEXP-CUT? _FEXP-CLIP-PLACE @ PLACE-WRITABLE? 0= AND IF
                S" Paste refused: the source's place is read-only"
            ELSE
                S" Paste refused: this place is read-only"
            THEN ASHELL-SEVERITY-WARNING
        ENDOF
        VFS-R-NOENT OF
            S" Paste failed: the file or its folder is gone" ASHELL-SEVERITY-ERROR
        ENDOF
        VFS-R-NOSPC OF
            S" Paste failed: not enough space" ASHELL-SEVERITY-ERROR
        ENDOF
        VFS-R-CORRUPT OF
            S" Paste failed: the copy did not match its source" ASHELL-SEVERITY-ERROR
        ENDOF
        VFS-R-INVALID OF
            _FEXP-INTO-ITSELF? IF
                S" Paste refused: a folder cannot go inside itself"
                ASHELL-SEVERITY-WARNING
            ELSE
                S" Paste failed: the destination cannot take this name"
                ASHELL-SEVERITY-ERROR
            THEN
        ENDOF
        VFS-R-NAMETOOLONG OF
            S" Paste failed: a name or path is too long for the destination"
            ASHELL-SEVERITY-ERROR
        ENDOF
        VFS-R-UNSUPPORTED OF
            S" Paste failed: the folder holds a link or a device"
            ASHELL-SEVERITY-ERROR
        ENDOF
        VFS-R-NOVOLUME OF
            S" Paste failed: a place is unavailable" ASHELL-SEVERITY-ERROR
        ENDOF
        >R S" Paste failed: storage I/O" ASHELL-SEVERITY-ERROR R>
    ENDCASE
    >R 3000 R> ASHELL-NOTICE ;

\ _FEXP-PASTED ( ior -- )
\   Show what a paste did.  An answer with VFS-IOR-F-PARTIAL means the
\   pasted file stands though a step after it failed: for a cut, removing
\   the source, or else the volume confirming the copy.
: _FEXP-PASTED  ( ior -- )
    ?DUP 0= IF
        _FEXP-CUT? IF _FEXP-CLIP-CLEAR THEN
        _FEXP-REFRESH-AFTER-MUTATION
        S" Pasted!" 1500 ASHELL-TOAST EXIT
    THEN
    DUP VFS-IOR-FLAGS VFS-IOR-F-PARTIAL AND 0= IF
        _FEXP-PASTE-REFUSED EXIT
    THEN
    DROP
    _FEXP-CUT? IF
        _FEXP-CLIP-PATH _FEXP-CLIP-PATH-LEN @ _FEXP-CLIP-PLACE @
        PLACE-RESOLVE NIP 0= IF
            S" Pasted, but the source could not be removed"
        ELSE
            S" Pasted, but the volume did not confirm it"
        THEN
        _FEXP-CLIP-CLEAR
    ELSE
        S" Pasted, but the volume did not confirm it"
    THEN
    _FEXP-REFRESH-AFTER-MUTATION
    3500 ASHELL-TOAST-WARNING ;

\ _FEXP-SERVICE! ( flag -- )   Ask the host to run the service on every
\   pass, or stop asking.
: _FEXP-SERVICE!  ( flag -- )
    _FEXP-CURRENT-INSTANCE @ ?DUP IF CINST-SERVICE! ELSE DROP THEN ;

\ _FEXP-PASTE-ENDED ( ior -- )
\   The paste's copy has ended with IOR: say so, and show the item count
\   again.  A cancelled paste whose answer is not 0 left part of its copy
\   hidden under the stage name.
: _FEXP-PASTE-ENDED  ( ior -- )
    0 _FEXP-PASTING !  FALSE _FEXP-SERVICE!
    _FEXP-UPDATE-STATUS
    _FEXP-PASTE-CANCELLED @ IF
        0 _FEXP-PASTE-CANCELLED !
        IF
            S" Paste cancelled, but part of its copy stays hidden"
            3500 ASHELL-TOAST-WARNING
        ELSE
            S" Paste cancelled" 1500 ASHELL-TOAST
        THEN EXIT
    THEN
    _FEXP-PASTED ;

\ _FEXP-PASTE-SERVICE ( -- worked? )
\   One step of the running paste, and the progress it shows.  The step
\   that ends the paste reports what it did.
: _FEXP-PASTE-SERVICE  ( -- worked? )
    _FEXP-PASTING @ 0= IF FALSE _FEXP-SERVICE! FALSE EXIT THEN
    _FEXP-PASTE-JOB VCOPY-STEP SWAP IF DROP _FEXP-SHOW-PROGRESS TRUE EXIT THEN
    _FEXP-PASTE-ENDED TRUE ;

\ _FEXP-PASTE-CANCEL ( -- )
\   Give the running paste up before its commit.  A file's copy goes at
\   once; a folder's stage goes by the steps that follow.  A move whose
\   copy stands goes on removing its source.
: _FEXP-PASTE-CANCEL  ( -- )
    _FEXP-PASTING @ 0= _FEXP-PASTE-CANCELLED @ OR IF EXIT THEN
    _FEXP-PASTE-JOB VCOPY-CANCEL
    DUP VFS-IOR-REASON VFS-R-BUSY = IF
        DROP S" Too late to cancel: the copy stands" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    -1 _FEXP-PASTE-CANCELLED !
    _FEXP-PASTE-JOB VCOPY-PROGRESS NIP NIP NIP NIP VCOPY-P-IDLE = IF
        _FEXP-PASTE-ENDED EXIT
    THEN
    DROP _FEXP-SHOW-PROGRESS ;

\ FEXP-CLIP-PASTE ( -- )
\   Copy the clipboard's file or folder, or move it after a cut, into the
\   selected directory, the selected file's directory, or the listed
\   directory, in whichever of the set's places that is.  What can be
\   refused before anything is written is refused at once; the copy then
\   runs from the service.
: FEXP-CLIP-PASTE  ( -- )
    _FEXP-PASTE-BUSY? IF EXIT THEN
    _FEXP-CLIP-OP @ _FEXP-CLIP-NONE = IF
        S" Clipboard empty" 1500 ASHELL-TOAST EXIT
    THEN
    _FEXP-CLIP-PATH-LEN @ 0= _FEXP-CLIP-PLACE @ 0= OR IF
        S" No source" 1500 ASHELL-TOAST-WARNING EXIT
    THEN
    _FEXP-PASTE-PATH 0= IF
        DROP S" The path is too long" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _FEXP-PATH-LEN !
    _FEXP-CLIP-PATH _FEXP-CLIP-PATH-LEN @ _FEXP-CLIP-PLACE @
    _FEXP-PATH-BUF _FEXP-PATH-LEN @ _FPA-PLACE @
    _FEXP-SCRATCH _FEXP-SCRATCH-CAP _FEXP-PASTE-JOB
    _FEXP-CUT? IF PLACE-MOVE-INIT ELSE PLACE-COPY-INIT THEN
    ?DUP IF _FEXP-PASTE-REFUSED EXIT THEN
    -1 _FEXP-PASTING !  0 _FEXP-PASTE-CANCELLED !  _FEXP-CUT? _FEXP-PASTE-CUT !
    TRUE _FEXP-SERVICE!
    _FEXP-SHOW-PROGRESS ;

\ FEXP-SERVICE-CB ( instance -- worked? )
\   The descriptor's service: a step of a running paste each pass.
: FEXP-SERVICE-CB  ( instance -- worked? )  _FEXP-ACTIVATE _FEXP-PASTE-SERVICE ;

\ Closing File Explorer while a paste runs gives the paste up, or lets a
\ move whose copy stands remove its source, before the record goes.
: _FEXP-PASTE-SHUTDOWN  ( -- )
    _FEXP-PASTING @ 0= IF EXIT THEN
    _FEXP-PASTE-JOB VCOPY-CANCEL DROP
    BEGIN _FEXP-PASTE-JOB VCOPY-STEP DROP 0= UNTIL
    0 _FEXP-PASTING !  FALSE _FEXP-SERVICE! ;

\ =====================================================================
\  §11 — Refresh detail list helper
\ =====================================================================

: _FEXP-REFRESH-DETAIL  ( -- )
    _FEXP-SHOW-DIR
    _FEXP-UPDATE-STATUS ;

\ =====================================================================
\  §12 — Explorer callbacks (on-select / on-open)
\ =====================================================================

\ The tree hands over a live entry and its place; it is kept only as its
\ path there.  A place's own row selects and lists the place's folder.
\ An entry of the listed directory is selected in the table as well, and
\ any other selection leaves the table with no row selected.
VARIABLE _FOS-IN
VARIABLE _FOS-PL

: _FEXP-ON-SELECT  ( inode place explorer -- )
    DROP _FOS-PL ! _FOS-IN !
    _FOS-PL @ 0= IF EXIT THEN
    _FOS-IN @ 0= IF
        S" /" _FEXP-SEL-PATH! DROP  _FOS-PL @ _FEXP-SEL-PLACE !
        S" /" _FEXP-DIR-PATH! DROP  _FOS-PL @ _FEXP-DIR-PLACE !
        _FEXP-SHOW-DIR
        _FEXP-UPDATE-STATUS EXIT
    THEN
    _FOS-IN @ IN.TYPE @ VFS-T-DIR =
    _FOS-IN @ _FOS-PL @ _FEXP-SELECT-INODE AND IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH! DROP
        _FOS-PL @ _FEXP-DIR-PLACE !
        _FEXP-SHOW-DIR
    ELSE
        _FEXP-SYNC-TABLE
    THEN
    _FEXP-UPDATE-STATUS ;

VARIABLE _FOP-REQ

: _FEXP-OPEN-COMPLETE  ( request -- )
    DUP CBR.STATUS @
    CASE
        CBUS-S-OK OF ENDOF
        CBUS-S-NO-HANDLER OF
            S" No application can open this resource" 2200 ASHELL-TOAST-WARNING
        ENDOF
        CBUS-S-STALE-INSTANCE OF
            S" The target application closed" 1800 ASHELL-TOAST-ERROR
        ENDOF
        CBUS-S-INVALID OF
            S" The application rejected this resource" 2200 ASHELL-TOAST-ERROR
        ENDOF
        CBUS-S-NOT-FOUND OF
            S" The resource could not be found" 2200 ASHELL-TOAST-ERROR
        ENDOF
        CBUS-S-DENIED OF
            S" Permission denied while opening the resource" 2200 ASHELL-TOAST-ERROR
        ENDOF
        CBUS-S-FAILED OF
            DUP CBR.ERROR-U @ ?DUP IF
                >R DUP CBR.ERROR-A @ R> 2600 ASHELL-TOAST-ERROR
            ELSE
                S" The application failed to open the resource"
                2200 ASHELL-TOAST-ERROR
            THEN
        ENDOF
        S" Could not open the resource" 1800 ASHELL-TOAST-ERROR
    ENDCASE
    CBR-FREE ;

\ _FEXP-POST-OPEN ( -- )   Ask Desk to open the selected file.
: _FEXP-POST-OPEN  ( -- )
    _FEXP-SEL-LEN @ 0= IF EXIT THEN
    CBR-NEW DUP IF
        2DROP S" Could not allocate open request" 1800 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP _FOP-REQ !
    CPRINC-COMPONENT _FOP-REQ @ CBR.PRINCIPAL !
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @
        _FOP-REQ @ CBR.ARGS IRES-PLACE! IF
        _FOP-REQ @ CBR-FREE
        S" Resource path is too large" 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    ['] _FEXP-OPEN-COMPLETE _FOP-REQ @ CBR.COMPLETE-XT !
    S" resource.open" _FOP-REQ @ _FEXP-CURRENT-INSTANCE @
    CINST-POST-INTENT
    DUP CBUS-S-OK <> IF
        DROP _FOP-REQ @ CBR-FREE
        S" Open is unavailable outside Desk" 1800 ASHELL-TOAST-WARNING
    ELSE DROP THEN ;

: _FEXP-DO-OPEN  ( elem -- )
    DROP _FEXP-SELECTED DUP 0= IF DROP EXIT THEN
    IN.TYPE @ VFS-T-FILE = IF _FEXP-POST-OPEN THEN ;

\ The explorer expands and collapses places and directories itself and
\ reports only opened files here.
: _FEXP-ON-OPEN  ( inode place explorer -- )
    DROP
    OVER 0= IF 2DROP EXIT THEN
    OVER IN.TYPE @ VFS-T-FILE <> IF 2DROP EXIT THEN
    _FEXP-SELECT-INODE IF
        _FEXP-SYNC-TABLE
        _FEXP-LOAD-PREVIEW
        _FEXP-POST-OPEN
        _FEXP-E-TABS @ ?DUP IF 1 SWAP UTUI-TAB-SELECT THEN
    THEN
    _FEXP-UPDATE-STATUS ;

\ _FEXP-SELECT-ROW ( index -- row flag )
\   Make a row the selection; FALSE when its path does not fit.
: _FEXP-SELECT-ROW  ( index -- row flag )
    _FEXP-ROW DUP _FEXP-ROW-NAME _FEXP-SEL-PATH _FEXP-JOIN   ( row len flag )
    IF
        _FEXP-SEL-LEN ! _FEXP-DIR-PLACE @ _FEXP-SEL-PLACE ! TRUE
    ELSE
        DROP _FEXP-SELECT-NONE FALSE
    THEN ;

: _FEXP-ROW-INDEX?  ( index -- flag )  DUP 0< 0= SWAP _FEXP-CNT @ < AND ;

\ Selecting a row loads a file's preview, ready in the Preview tab, and
\ keeps the table in view so the row can be opened.  The table following
\ a selection made elsewhere (_FEXP-SYNC-TABLE) changes nothing more.
: _FEXP-ON-LIST-SEL  ( index widget -- )
    DROP
    DUP _FEXP-ROW-INDEX? 0= IF DROP EXIT THEN
    DUP _FEXP-ROW-IS-SEL? IF DROP EXIT THEN
    _FEXP-SELECT-ROW IF
        _FEXP-R.TYPE @ VFS-T-FILE = IF _FEXP-LOAD-PREVIEW THEN
    ELSE
        DROP S" The path is too long" 2000 ASHELL-TOAST-WARNING
    THEN
    _FEXP-UPDATE-STATUS ;

\ Opening a row enters a directory or opens a file with its application.
: _FEXP-ON-LIST-OPEN  ( index widget -- )
    DROP
    DUP _FEXP-ROW-INDEX? 0= IF DROP EXIT THEN
    _FEXP-SELECT-ROW 0= IF
        DROP S" The path is too long" 2000 ASHELL-TOAST-WARNING
        _FEXP-UPDATE-STATUS EXIT
    THEN
    _FEXP-R.TYPE @ VFS-T-DIR = IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH! DROP
        _FEXP-SHOW-DIR
    ELSE
        _FEXP-POST-OPEN
    THEN
    _FEXP-UPDATE-STATUS ;

VARIABLE _FPS-MODE
VARIABLE _FPS-LA
VARIABLE _FPS-LU
VARIABLE _FPS-IA
VARIABLE _FPS-IU

: _FEXP-SHOW-PROMPT  ( mode label-a label-u initial-a initial-u -- )
    _FPS-IU ! _FPS-IA ! _FPS-LU ! _FPS-LA ! _FPS-MODE !
    _FEXP-PROMPT @ 0= IF EXIT THEN
    _FPS-MODE @ _FEXP-PROMPT-MODE !
    _FPS-LA @ _FPS-LU @ _FPS-IA @ _FPS-IU @
        _FEXP-PROMPT @ PRM-SHOW ;

VARIABLE _FMU-A
VARIABLE _FMU-U
VARIABLE _FMU-TYPE
VARIABLE _FMU-PLACE
VARIABLE _FMU-OK

\ The place's words create the entry, so a read-only place refuses and
\ the new entry lies in the place.
: _FEXP-CREATE-NAMED-BODY  ( -- flag )
    _FMU-U @ 0= IF FALSE EXIT THEN
    _FEXP-TARGET-DIR _FMU-PLACE !                       ( dir-a dir-u )
    _FMU-PLACE @ 0= IF 2DROP FALSE EXIT THEN
    _FMU-U @ _FMU-PLACE @ PLACE-NAME-LIMIT > IF 2DROP FALSE EXIT THEN
    _FMU-A @ _FMU-U @ _FEXP-PATH-BUF _FEXP-JOIN-AT 0= IF DROP FALSE EXIT THEN
    _FEXP-PATH-LEN !
    _FMU-TYPE @ VFS-T-DIR = IF
        _FEXP-PATH-BUF _FEXP-PATH-LEN @ _FMU-PLACE @ PLACE-MKDIR 0=
    ELSE
        _FEXP-PATH-BUF _FEXP-PATH-LEN @ _FMU-PLACE @ PLACE-CREATE NIP 0=
    THEN
    _FMU-OK !
    _FMU-OK @ IF
        _FEXP-PATH-BUF _FEXP-PATH-LEN @ _FEXP-SEL-PATH! DROP
        _FMU-PLACE @ _FEXP-SEL-PLACE !
        _FMU-PLACE @ PLACE-SYNC IF 0 _FMU-OK ! THEN
        _FEXP-TREE-REFRESH
        _FEXP-REFRESH-DETAIL
        _FMU-TYPE @ VFS-T-FILE = IF _FEXP-LOAD-PREVIEW THEN
    THEN
    _FMU-OK @ ;

: _FEXP-CREATE-NAMED  ( name-a name-u type -- flag )
    _FMU-TYPE ! _FMU-U ! _FMU-A !
    ['] _FEXP-CREATE-NAMED-BODY VFS-TRANSACTION ;

VARIABLE _FMR-IN
VARIABLE _FMR-A
VARIABLE _FMR-U
VARIABLE _FMR-LISTED

\ _FEXP-SEL-LISTED? ( -- flag )   Is the selection the listed directory?
: _FEXP-SEL-LISTED?  ( -- flag )
    _FEXP-SEL-PLACE @ _FEXP-DIR-PLACE @ =
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH _FEXP-DIR-LEN @ COMPARE 0=
    AND ;

: _FEXP-RENAME-NAMED-BODY  ( -- flag )
    _FMR-U @ 0= IF FALSE EXIT THEN
    _FMR-U @ _FEXP-SEL-PLACE @ PLACE-NAME-LIMIT > IF FALSE EXIT THEN
    _FEXP-SELECTED DUP 0= IF DROP FALSE EXIT THEN
    _FMR-IN !
    _FEXP-SEL-LISTED? _FMR-LISTED !
    _FMR-A @ _FMR-U @ _FMR-IN @ _FEXP-SEL-PLACE @ PLACE-RENAME
    IF FALSE EXIT THEN
    \ The selection, and the listing when it was the renamed directory,
    \ follow the new name.
    _FMR-IN @ _FEXP-SEL-PLACE @ _FEXP-SELECT-INODE
    _FMR-LISTED @ AND IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH! DROP
    THEN
    _FEXP-SEL-PLACE @ PLACE-SYNC IF FALSE EXIT THEN
    _FEXP-TREE-REFRESH
    _FEXP-REFRESH-DETAIL
    _FEXP-SELECTED ?DUP IF IN.TYPE @ VFS-T-FILE = IF _FEXP-LOAD-PREVIEW THEN THEN
    TRUE ;

: _FEXP-RENAME-NAMED  ( name-a name-u -- flag )
    _FMR-U ! _FMR-A !
    ['] _FEXP-RENAME-NAMED-BODY VFS-TRANSACTION ;

VARIABLE _FDEL-LISTED

\ The entry is removed by its path, looked up again in its place: other
\ applets ran during confirmation.  A place's own folder stays.
: _FEXP-DELETE-BODY  ( -- flag )
    _FEXP-SEL-LEN @ 2 < IF FALSE EXIT THEN
    _FEXP-SEL-LISTED? _FDEL-LISTED !
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @ PLACE-RM
    IF FALSE EXIT THEN
    \ The selection moves to the parent, and so does the listing when it
    \ was the deleted directory.
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-PARENT-LEN _FEXP-SEL-LEN !
    _FDEL-LISTED @ IF _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH! DROP THEN
    _FEXP-SEL-PLACE @ PLACE-SYNC IF FALSE EXIT THEN
    _FEXP-TREE-REFRESH
    _FEXP-REFRESH-DETAIL
    TRUE ;

: _FEXP-DELETE-CONFIRMED  ( confirmed? context -- )
    DROP 0= IF EXIT THEN
    _FEXP-SEL-PLACE @ _FEXP-DEL-PLACE @ <>
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DEL-PATH _FEXP-DEL-LEN @ COMPARE
    OR IF
        S" The selection changed; nothing was deleted" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    ['] _FEXP-DELETE-BODY VFS-TRANSACTION 0= IF
        S" Delete failed" 1800 ASHELL-TOAST-ERROR
    THEN ;

\ Ask before deleting the selected item.  No VFS guard or entry is held
\ while the question is open.
: _FEXP-DELETE-SELECTED  ( -- )
    _FEXP-SEL-LEN @ 0= IF EXIT THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ S" /" COMPARE 0= IF EXIT THEN
    _FEXP-SEL-PATH _FEXP-DEL-PATH _FEXP-SEL-LEN @ MOVE
    _FEXP-SEL-LEN @ _FEXP-DEL-LEN !
    _FEXP-SEL-PLACE @ _FEXP-DEL-PLACE !
    S" Delete the selected item?" S" Delete"
        ['] _FEXP-DELETE-CONFIRMED 0 DLG-CONFIRM 0= IF
        S" Nothing was deleted" 1800 ASHELL-TOAST-WARNING
    THEN ;

\ =====================================================================
\  §13 — Action handlers (registered via UTUI-DO!)
\ =====================================================================
\
\  All action handlers have signature ( elem -- ) per UTUI-DO! contract.
\  We ignore the element argument since our actions are global.

: _FEXP-DO-QUIT       ( elem -- ) DROP ASHELL-QUIT ;
: _FEXP-DO-NEW-FILE   ( elem -- )
    DROP _FEXP-PRM-NEW-FILE S" New file:" 0 0 _FEXP-SHOW-PROMPT ;
: _FEXP-DO-NEW-DIR    ( elem -- )
    DROP _FEXP-PRM-NEW-DIR S" New folder:" 0 0 _FEXP-SHOW-PROMPT ;
: _FEXP-DO-DELETE     ( elem -- )
    DROP _FEXP-DELETE-SELECTED ;
: _FEXP-DO-RENAME     ( elem -- )
    DROP
    _FEXP-SEL-LEN @ 0= IF EXIT THEN
    _FEXP-PRM-RENAME S" Rename:"
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-BASENAME _FEXP-SHOW-PROMPT ;
: _FEXP-DO-REFRESH    ( elem -- ) DROP _FEXP-TREE-REFRESH   _FEXP-REFRESH-DETAIL ;
: _FEXP-DO-COPY       ( elem -- ) DROP FEXP-CLIP-COPY ;
: _FEXP-DO-CUT        ( elem -- ) DROP FEXP-CLIP-CUT ;
: _FEXP-DO-PASTE      ( elem -- ) DROP FEXP-CLIP-PASTE ;
: _FEXP-DO-CANCEL-PASTE ( elem -- ) DROP _FEXP-PASTE-CANCEL ;

\ The View menu checks Show Hidden while hidden files show, and the sort in
\ use.
: _FEXP-VIEW-CHECKS  ( -- )
    _FEXP-EXPL @ EXPL-SHOW-HIDDEN? S" view-hidden" UTUI-BY-ID UTUI-CHECKED!
    _FEXP-SORT @ FEXP-SORT-NAME = S" view-sort-name" UTUI-BY-ID UTUI-CHECKED!
    _FEXP-SORT @ FEXP-SORT-SIZE = S" view-sort-size" UTUI-BY-ID UTUI-CHECKED!
    _FEXP-SORT @ FEXP-SORT-TYPE = S" view-sort-type" UTUI-BY-ID UTUI-CHECKED! ;

: _FEXP-DO-TOGGLE-HIDDEN  ( elem -- )
    DROP
    _FEXP-EXPL @ DUP EXPL-SHOW-HIDDEN? 0= SWAP EXPL-SHOW-HIDDEN!
    _FEXP-VIEW-CHECKS
    _FEXP-TREE-REFRESH _FEXP-REFRESH-DETAIL ;

: _FEXP-SORT-BY  ( mode -- )
    _FEXP-SORT ! _FEXP-VIEW-CHECKS _FEXP-REFRESH-DETAIL ;
: _FEXP-DO-SORT-NAME  ( elem -- ) DROP FEXP-SORT-NAME _FEXP-SORT-BY ;
: _FEXP-DO-SORT-SIZE  ( elem -- ) DROP FEXP-SORT-SIZE _FEXP-SORT-BY ;
: _FEXP-DO-SORT-TYPE  ( elem -- ) DROP FEXP-SORT-TYPE _FEXP-SORT-BY ;

: _FEXP-DO-EXPAND-ALL  ( elem -- )
    DROP _FEXP-EXPL @ EXPL-EXPAND-ALL ;
: _FEXP-DO-COLLAPSE-ALL  ( elem -- )
    DROP _FEXP-EXPL @ EXPL-COLLAPSE-ALL ;

: _FEXP-DO-DETAILS  ( elem -- )
    DROP _FEXP-E-TABS @ ?DUP IF 0 SWAP UTUI-TAB-SELECT THEN ;

: _FEXP-DO-PREVIEW  ( elem -- )
    DROP _FEXP-E-TABS @ ?DUP IF 1 SWAP UTUI-TAB-SELECT THEN ;

\ The sidebar stays rooted at the places, so moving the listing never
\ leaves the tree holding an entry another applet may remove.  The
\ listing stops at its place's folder.
: _FEXP-DO-PARENT-DIR  ( elem -- )
    DROP
    _FEXP-DIR-PATH _FEXP-DIR-LEN @ _FEXP-PARENT-LEN ?DUP IF
        _FEXP-DIR-LEN !
        _FEXP-SHOW-DIR
        _FEXP-UPDATE-STATUS
    THEN ;

VARIABLE _FGP-TYPE

\ _FEXP-REVEAL ( path-a path-u place -- flag )
\   Select the entry at a path of a place.  A directory is listed; a
\   file is previewed.
: _FEXP-REVEAL  ( path-a path-u place -- flag )
    DUP >R PLACE-RESOLVE IF DROP R> DROP 0 EXIT THEN
    DUP IN.TYPE @ _FGP-TYPE !
    R@ _FEXP-SELECT-INODE 0= IF R> DROP 0 EXIT THEN
    _FGP-TYPE @ VFS-T-DIR = IF
        _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-DIR-PATH! DROP
        R@ _FEXP-DIR-PLACE !
        _FEXP-SHOW-DIR
    ELSE
        _FEXP-SYNC-TABLE
        _FEXP-LOAD-PREVIEW
        _FEXP-E-TABS @ ?DUP IF
            1 SWAP UTUI-TAB-SELECT
        THEN
    THEN
    R> DROP
    _FEXP-UPDATE-STATUS
    -1 ;

\ _FEXP-GOTO-PATH ( path-a path-u -- flag )
\   Go to a typed path: a path in the listed directory's place, or the
\   full form vfs://<place>/<path> for a path in another of the set's
\   places.
: _FEXP-GOTO-PATH  ( path-a path-u -- flag )
    2DUP _FEXP-SET @ IRES-PLACE-PARSE 0= IF
        >R 2SWAP 2DROP R> _FEXP-REVEAL EXIT
    THEN
    DROP 2DROP
    _FEXP-DIR-PLACE @ _FEXP-REVEAL ;

VARIABLE _FSUB-A
VARIABLE _FSUB-U
VARIABLE _FSUB-MODE

: _FEXP-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT _FSUB-U ! _FSUB-A !
    _FEXP-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _FEXP-PROMPT-MODE @ _FSUB-MODE !
    _FEXP-PRM-NONE _FEXP-PROMPT-MODE !
    _FSUB-U @ 0= IF EXIT THEN
    _FSUB-MODE @ CASE
        _FEXP-PRM-GOTO OF
            _FSUB-A @ _FSUB-U @ _FEXP-GOTO-PATH 0= IF
                S" Path not found" 2000 ASHELL-TOAST-WARNING
            THEN
        ENDOF
        _FEXP-PRM-NEW-FILE OF
            _FSUB-A @ _FSUB-U @ VFS-T-FILE _FEXP-CREATE-NAMED IF
                S" File created" 1400 ASHELL-TOAST
            ELSE
                S" Could not create file" 2200 ASHELL-TOAST-ERROR
            THEN
        ENDOF
        _FEXP-PRM-NEW-DIR OF
            _FSUB-A @ _FSUB-U @ VFS-T-DIR _FEXP-CREATE-NAMED IF
                S" Folder created" 1400 ASHELL-TOAST
            ELSE
                S" Could not create folder" 2200 ASHELL-TOAST-ERROR
            THEN
        ENDOF
        _FEXP-PRM-RENAME OF
            _FSUB-A @ _FSUB-U @ _FEXP-RENAME-NAMED IF
                S" Renamed" 1400 ASHELL-TOAST
            ELSE
                S" Could not rename" 2200 ASHELL-TOAST-ERROR
            THEN
        ENDOF
    ENDCASE ;

: _FEXP-PROMPT-CANCEL  ( prompt -- )
    DROP
    _FEXP-PRM-NONE _FEXP-PROMPT-MODE !
    _FEXP-E-SBAR @ ?DUP IF UIDL-MARK! THEN ;

: _FEXP-DO-GOTO  ( elem -- )
    DROP
    _FEXP-PRM-GOTO S" Go to:" _FEXP-DIR-PATH _FEXP-DIR-LEN @
    _FEXP-SHOW-PROMPT ;

VARIABLE _FPR-LEN

\ _FPR+ ( addr len -- )   Append to the properties text.
: _FPR+  ( addr len -- )
    _FEXP-SCRATCH-CAP _FPR-LEN @ - MIN
    DUP >R _FEXP-SCRATCH _FPR-LEN @ + SWAP CMOVE R> _FPR-LEN +! ;

: _FEXP-DO-PROPS  ( elem -- )
    DROP
    _FEXP-SELECTED DUP 0= IF DROP EXIT THEN
    \ The text is built in the scratch buffer.
    0 _FPR-LEN !
    S" Path: " _FPR+
    _FEXP-STATUS-PATH _FPR+
    S"   Type: " _FPR+
    DUP IN.TYPE @ VFS-T-DIR = IF S" dir" ELSE S" file" THEN _FPR+
    S"   Size: " _FPR+
    IN.SIZE-LO @ SIZE-FMT _FPR+
    _FEXP-SCRATCH _FPR-LEN @ DLG-INFO DROP ;

\ =====================================================================
\  §14 — INIT callback ("document ready")
\ =====================================================================

: FEXP-INIT-CB  ( instance -- )
    _FEXP-ACTIVATE
    \ Initialize business state
    FEXP-SORT-NAME _FEXP-SORT !
    0 _FEXP-CNT ! 0 _FEXP-ROWS !
    _FEXP-CLIP-CLEAR
    0 _FEXP-PASTING !  0 _FEXP-PASTE-CUT !  0 _FEXP-PASTE-CANCELLED !
    0 _FEXP-PROGRESS-L !
    0 _FEXP-DEL-LEN ! 0 _FEXP-DEL-PLACE !
    0 _FEXP-PROMPT !
    0 _FEXP-PROMPT-RGN !
    _FEXP-PRM-NONE _FEXP-PROMPT-MODE !
    0 _FEXP-SRIGHT-A !  0 _FEXP-SRIGHT-CAP !

    \ The places this instance was given.  The listing and the selection
    \ start at the folder of the documents place, where a person's
    \ documents go, or of the first place when the set declares none.
    _FEXP-CURRENT-INSTANCE @ CINST-PLACES
    DUP 0= ABORT" fexplorer: no places available"
    _FEXP-SET !
    _FEXP-SET @ PLSET-DOCUMENTS ?DUP 0= IF _FEXP-SET @ PLSET-FIRST THEN
        DUP _FEXP-DIR-PLACE ! _FEXP-SEL-PLACE !
    S" /" _FEXP-DIR-PATH! DROP
    S" /" _FEXP-SEL-PATH! DROP
    _FEXP-PREVIEW-SCOPE VFA-SCOPE-SIZE 0 FILL

    \ Find UIDL elements by ID
    S" sidebar"    UTUI-BY-ID _FEXP-E-SIDEBAR !
    S" detail"     UTUI-BY-ID _FEXP-E-DETAIL !
    S" preview"    UTUI-BY-ID _FEXP-E-PREVIEW !
    S" tabs"       UTUI-BY-ID _FEXP-E-TABS !
    S" sbar-left"  UTUI-BY-ID _FEXP-E-SBAR-L !
    S" sbar-right" UTUI-BY-ID _FEXP-E-SBAR-R !
    S" sbar"       UTUI-BY-ID _FEXP-E-SBAR !
    S" mbar"       UTUI-BY-ID _FEXP-E-MBAR !
    S" scroller"   UTUI-BY-ID _FEXP-E-SCROLLER !

    \ Load TOML config and apply theme colours to UIDL sidecars
    _FEXP-THEME-DEFAULTS
    _FEXP-LOAD-CONFIG
    _FEXP-APPLY-THEME

    \ Create a command bar that overlays the status row while active.
    _FEXP-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW
        DUP _FEXP-PROMPT-RGN !
        _FEXP-PROMPT-BUF _FEXP-PROMPT-CAP PRM-NEW
        DUP _FEXP-PROMPT !
        ['] _FEXP-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _FEXP-PROMPT-CANCEL OVER PRM-ON-CANCEL
        _FTH-STATUS-FG @ _FTH-STATUS-BG @ ROT PRM-COLORS!
    THEN

    \ Create explorer widget and mount on sidebar region
    _FEXP-E-SIDEBAR @ UTUI-ELEM-RGN     ( row col h w )
    RGN-NEW                              ( rgn )
    _FEXP-SET @
    EXPL-NEW
    _FEXP-EXPL !
    \ Workshop's documents role points at Workspace. Highlight the
    \ same place the listing and path show, before installing callbacks.
    _FEXP-EXPL @ EXPL-TREE _FEXP-DIR-PLACE @ TREE-SELECT
    ['] _FEXP-ON-SELECT _FEXP-EXPL @ EXPL-ON-SELECT
    ['] _FEXP-ON-OPEN   _FEXP-EXPL @ EXPL-ON-OPEN
    _FEXP-EXPL @ _FEXP-E-SIDEBAR @ UTUI-WIDGET-SET

    \ Create the detail table and mount it on the detail region
    _FEXP-E-DETAIL @ UTUI-ELEM-RGN      ( row col h w )
    RGN-NEW                              ( rgn )
    ['] _FEXP-LIST-KEY ['] _FEXP-LIST-FIELD LST-NEW
    _FEXP-LIST !
    _FEXP-CURRENT-INSTANCE @ _FEXP-LIST @ LST-CONTEXT!
    _FEXP-COLUMNS-INIT
    _FEXP-COLUMNS 3 _FEXP-LIST @ LST-COLUMNS!
    ['] _FEXP-ON-LIST-SEL _FEXP-LIST @ LST-ON-SELECT
    ['] _FEXP-ON-LIST-OPEN _FEXP-LIST @ LST-ON-OPEN
    _FEXP-LIST @ _FEXP-E-DETAIL @ UTUI-WIDGET-SET

    \ Register all named actions
    S" quit"           ['] _FEXP-DO-QUIT           UTUI-DO!
    S" open"           ['] _FEXP-DO-OPEN           UTUI-DO!
    S" new-file"       ['] _FEXP-DO-NEW-FILE       UTUI-DO!
    S" new-dir"        ['] _FEXP-DO-NEW-DIR        UTUI-DO!
    S" delete"         ['] _FEXP-DO-DELETE          UTUI-DO!
    S" rename"         ['] _FEXP-DO-RENAME          UTUI-DO!
    S" refresh"        ['] _FEXP-DO-REFRESH         UTUI-DO!
    S" copy"           ['] _FEXP-DO-COPY            UTUI-DO!
    S" cut"            ['] _FEXP-DO-CUT             UTUI-DO!
    S" paste"          ['] _FEXP-DO-PASTE           UTUI-DO!
    S" cancel-paste"   ['] _FEXP-DO-CANCEL-PASTE    UTUI-DO!
    S" toggle-hidden"  ['] _FEXP-DO-TOGGLE-HIDDEN   UTUI-DO!
    S" sort-name"      ['] _FEXP-DO-SORT-NAME       UTUI-DO!
    S" sort-size"      ['] _FEXP-DO-SORT-SIZE       UTUI-DO!
    S" sort-type"      ['] _FEXP-DO-SORT-TYPE       UTUI-DO!
    S" expand-all"     ['] _FEXP-DO-EXPAND-ALL      UTUI-DO!
    S" collapse-all"   ['] _FEXP-DO-COLLAPSE-ALL    UTUI-DO!
    S" goto"           ['] _FEXP-DO-GOTO            UTUI-DO!
    S" props"          ['] _FEXP-DO-PROPS           UTUI-DO!
    S" parent-dir"     ['] _FEXP-DO-PARENT-DIR      UTUI-DO!
    S" show-details"   ['] _FEXP-DO-DETAILS         UTUI-DO!
    S" show-preview"   ['] _FEXP-DO-PREVIEW         UTUI-DO!

    \ Populate initial directory listing
    _FEXP-SHOW-DIR

    _FEXP-VIEW-CHECKS
    _FEXP-UPDATE-STATUS ;

\ =====================================================================
\  §15 — EVENT callback
\ =====================================================================
\
\  The app EVENT-XT gets first crack.  We handle only business logic
\  that UIDL can't express (e.g., forwarding keys to mounted widgets).
\  For everything else we return 0 and let the shell route to UIDL.

\ FEXP-EVENT-CB — app-level key handling.
\ Widget dispatch is now handled by the UIDL engine's _UTUI-H-REGION,
\ which automatically routes keys to mounted widgets on focused regions.
: FEXP-EVENT-CB  ( ev instance -- flag )
    _FEXP-ACTIVATE
    _FEXP-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN
        DROP
    THEN
    DROP 0 ;

: FEXP-PAINT-CB  ( instance -- )
    _FEXP-ACTIVATE
    _FEXP-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN
    DROP
    _FEXP-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN _FEXP-PROMPT @ PRM-SET-BOUNDS
    THEN
    _FEXP-PROMPT @ WDG-DRAW ;

\ =====================================================================
\  §16 — SHUTDOWN callback
\ =====================================================================

: FEXP-SHUTDOWN-CB  ( instance -- )
    _FEXP-ACTIVATE
    _FEXP-PASTE-SHUTDOWN
    \ Detach widgets from UIDL elements before freeing
    _FEXP-E-SIDEBAR @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _FEXP-E-DETAIL @  ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    \ Free native widgets
    _FEXP-EXPL @ ?DUP IF EXPL-FREE THEN
    _FEXP-LIST @ ?DUP IF LST-FREE THEN
    _FEXP-PROMPT @ ?DUP IF PRM-FREE THEN
    _FEXP-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _FEXP-ROWS-CLEAR
    _FEXP-SRIGHT-A @ ?DUP IF FREE THEN  0 _FEXP-SRIGHT-A !  0 _FEXP-SRIGHT-CAP !
    \ (UIDL buffer is owned and freed by the host shell/desk)
    \ Zero handles
    0 _FEXP-EXPL !  0 _FEXP-LIST !
    0 _FEXP-PROMPT ! 0 _FEXP-PROMPT-RGN !
    0 _FEXP-E-SIDEBAR !  0 _FEXP-E-DETAIL !
    0 _FEXP-E-PREVIEW !  0 _FEXP-E-TABS !
    0 _FEXP-E-SBAR-L !   0 _FEXP-E-SBAR-R !
    0 _FEXP-E-MBAR !  0 _FEXP-E-SCROLLER ! ;

\ =====================================================================
\  §17 — Entry Point & Standalone Runner
\ =====================================================================

CREATE _FEXP-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _FEXP-OPTIONAL-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _FEXP-PREVIEW-SCHEMA CS-SIZE ALLOT
CREATE _FEXP-FILE-IN-SCHEMA CS-SIZE ALLOT
CREATE _FEXP-FILE-IN-FIELDS CS-FIELD-SIZE ALLOT
CREATE _FEXP-TEXT-SCHEMA CS-SIZE ALLOT
4 CONSTANT _FEXP-CAP-COUNT
CREATE FEXP-CAPS _FEXP-CAP-COUNT CAP-DESC * ALLOT
: FEXP-CAP-REVEAL    ( -- cap ) FEXP-CAPS ;
: FEXP-CAP-SELECTED  ( -- cap ) FEXP-CAPS CAP-DESC + ;
: FEXP-CAP-PREVIEW   ( -- cap ) FEXP-CAPS CAP-DESC 2 * + ;
: FEXP-CAP-FILE-TEXT ( -- cap ) FEXP-CAPS CAP-DESC 3 * + ;

CREATE FEXP-INTENTS CINT-DESC-SIZE ALLOT

VARIABLE _FRV-TYPE

\ Listing a file's directory selects its row as well.
: _FEXP-REVEAL-PATH  ( path-a path-u place -- ior )
    DUP >R PLACE-RESOLVE IF DROP R> DROP -1 EXIT THEN
    DUP IN.TYPE @ _FRV-TYPE !
    R@ _FEXP-SELECT-INODE 0= IF R> DROP -1 EXIT THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @
    _FRV-TYPE @ VFS-T-DIR <> IF 2DUP _FEXP-PARENT-LEN NIP THEN
    _FEXP-DIR-PATH! DROP
    R> _FEXP-DIR-PLACE !
    _FEXP-SHOW-DIR
    _FRV-TYPE @ VFS-T-FILE = IF _FEXP-LOAD-PREVIEW THEN
    _FEXP-UPDATE-STATUS
    0 ;

\ _FEXP-REVEAL-LINK ( path-a path-u -- ior )
\   Reveal the file a previewed document's link names.  The path is one
\   on the volume the document was read from, since that is how the
\   preview opened it; the file must lie in the selection's place.
: _FEXP-REVEAL-LINK  ( path-a path-u -- ior )
    _FEXP-SEL-PLACE @ PLACE-VFS DUP 0= IF DROP 2DROP -1 EXIT THEN
    VFS-RESOLVE DUP 0= IF DROP -1 EXIT THEN
    _FEXP-SEL-PLACE @ _FEXP-VOLPATH VFS-PATH-MAX PLACE-PATH
    IF DROP -1 EXIT THEN
    _FEXP-VOLPATH SWAP _FEXP-SEL-PLACE @ _FEXP-REVEAL-PATH ;

\ A link in a previewed document selects the file it names, in its
\ folder, and previews it.  A link that names no file says why.
: _FEXP-DO-LINK  ( path-a path-u status ctx -- )
    DROP CASE
        LPATH-S-OK OF
            _FEXP-REVEAL-LINK IF S" Path not found" 2000 ASHELL-TOAST-WARNING THEN
        ENDOF
        LPATH-S-SCHEME OF
            2DROP S" File Explorer opens only links to files" 2200 ASHELL-TOAST-WARNING
        ENDOF
        LPATH-S-ROOM OF 2DROP S" The path is too long" 2000 ASHELL-TOAST-WARNING ENDOF
        >R 2DROP R>
    ENDCASE ;
' _FEXP-DO-LINK IS _FEXP-ON-LINK

VARIABLE _FRH-A
VARIABLE _FRH-U
VARIABLE _FRH-PLACE
VARIABLE _FRS-REQ
VARIABLE _FRP-REQ
VARIABLE _FRP-STATUS
VARIABLE _FRP-VOL-U
VARIABLE _FRP-BUF      \ the file's text, read whole, or 0
VARIABLE _FRP-ROOM     \ and the size of its block

: _FEXP-CAP-REVEAL-HANDLER  ( request instance -- status )
    _FEXP-ACTIVATE
    \ The resource names a place of this instance's own set.
    DUP CBR.ARGS _FEXP-SET @ IRES-PLACE@ IF
        DROP 2DROP DROP CBUS-S-INVALID EXIT
    THEN
    _FRH-PLACE ! _FRH-U ! _FRH-A !
    _FRH-A @ _FRH-U @ _FRH-PLACE @ _FEXP-REVEAL-PATH IF
        DROP CBUS-S-NOT-FOUND EXIT
    THEN
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@
    ROT CBR.RESULT CV-RESOURCE! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

: _FEXP-CAP-SELECTED-BODY  ( -- status )
    _FEXP-SEL-LEN @ 0= IF
        _FRS-REQ @ CBR.RESULT CV-NULL! CBUS-S-OK EXIT
    THEN
    _FEXP-SELECTED 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @
        _FRS-REQ @ CBR.RESULT IRES-PLACE!
    IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

: _FEXP-CAP-SELECTED-HANDLER  ( request instance -- status )
    _FEXP-ACTIVATE _FRS-REQ !
    ['] _FEXP-CAP-SELECTED-BODY VFS-TRANSACTION ;

: _FEXP-CAP-PREVIEW-BODY  ( -- )
    \ Keep the lookup, open, and read in one VFS exclusion region.  A
    \ rename cannot redirect the looked-up path between calls.
    _FEXP-SEL-LEN @ 0= IF
        _FRP-REQ @ CBR.RESULT CV-NULL!
        CBUS-S-OK _FRP-STATUS ! EXIT
    THEN
    _FEXP-SELECTED DUP 0= IF
        DROP CBUS-S-NOT-FOUND _FRP-STATUS ! EXIT
    THEN
    IN.TYPE @ VFS-T-FILE <> IF
        _FRP-REQ @ CBR.RESULT CV-NULL!
        CBUS-S-OK _FRP-STATUS ! EXIT
    THEN
    _FEXP-VOLPATH _FRP-VOL-U @ VFS-FF-READ
    _FEXP-PREVIEW-SCOPE VFA-SCOPE-OPEN?
    DUP IF
        VFS-IOR-REASON VFS-R-NOENT = IF
            CBUS-S-NOT-FOUND _FRP-STATUS !
        THEN
        DROP EXIT
    THEN
    DROP
    \ The whole file, read into a block of its size; the handler frees it.
    DUP VFA-FILE-SIZE? IF 2DROP EXIT THEN                ( fd size )
    DUP CV-MAX-STRING-LEN > IF 2DROP EXIT THEN
    DUP 1 MAX DUP _FRP-ROOM ! ALLOCATE IF
        2DROP DROP CBUS-S-NOMEM _FRP-STATUS ! EXIT
    THEN                                                 ( fd size buf )
    DUP _FRP-BUF ! SWAP ROT VFA-READ-FILE? IF DROP EXIT THEN
    _FRP-BUF @ SWAP 2DUP UTF8-VALID? 0= IF 2DROP EXIT THEN
    _FRP-REQ @ CBR.RESULT CV-STRING!
    ?DUP IF CV-E-NOMEM = IF CBUS-S-NOMEM _FRP-STATUS ! THEN EXIT THEN
    CBUS-S-OK _FRP-STATUS ! ;

\ _FEXP-CAP-PREVIEW-RUN ( -- primary cleanup )
\   Bind the selection to its volume, point the read's scope at that
\   volume, and read, all in the caller's one exclusion region.
: _FEXP-CAP-PREVIEW-RUN  ( -- primary cleanup )
    _FEXP-SEL-LEN @ 0= IF
        _FRP-REQ @ CBR.RESULT CV-NULL!
        CBUS-S-OK _FRP-STATUS ! 0 0 EXIT
    THEN
    _FEXP-SEL-PATH _FEXP-SEL-LEN @ _FEXP-SEL-PLACE @
        _FEXP-VOLPATH VFS-PATH-MAX PLACE-BIND           ( vfs len ior )
    IF 2DROP CBUS-S-NOT-FOUND _FRP-STATUS ! 0 0 EXIT THEN
    _FRP-VOL-U !
    _FEXP-PREVIEW-SCOPE VFA-SCOPE-INIT ?DUP IF 0 EXIT THEN
    ['] _FEXP-CAP-PREVIEW-BODY _FEXP-PREVIEW-SCOPE VFA-SCOPE-CALL ;

\ The selected file's whole text, when it is valid UTF-8; a file memory
\ cannot hold is NOMEM.  The answer keeps its own copy, and the block
\ the file was read into is wiped, since a file may hold a secret.
: _FEXP-CAP-PREVIEW-HANDLER  ( request instance -- status )
    _FEXP-ACTIVATE _FRP-REQ !
    CBUS-S-FAILED _FRP-STATUS !  0 _FRP-BUF !
    ['] _FEXP-CAP-PREVIEW-RUN VFS-TRANSACTION
    _FRP-BUF @ ?DUP IF DUP _FRP-ROOM @ 0 FILL FREE THEN  0 _FRP-BUF !
    OR IF CBUS-S-FAILED ELSE _FRP-STATUS @ THEN ;

\ ---------------------------------------------------------------------
\  fexplorer.file.text: a named file's text
\ ---------------------------------------------------------------------
\ The request names a file by its locator, { resource }, in a place of
\ this instance's set, which a Practice's scope may narrow further to the
\ places it binds.  A PDF's text comes through Akashic's PDF reader
\ (media/document-text.f), each page's start a line "[page LABEL]"; a
\ text, Markdown or HTML file comes whole.  The answer is the text, valid
\ UTF-8 and no longer than a string value holds (CV-MAX-STRING-LEN), read
\ within one exclusion region as the preview's is.  A folder, a file of
\ another kind, a PDF that needs a password and text past that bound are
\ refused, each with why; blocks that held the text are wiped and freed.

VARIABLE _FFT-REQ
VARIABLE _FFT-STATUS
VARIABLE _FFT-VOL-U
VARIABLE _FFT-PATH-A
VARIABLE _FFT-PATH-U
VARIABLE _FFT-FD
VARIABLE _FFT-SIZE
VARIABLE _FFT-BUF      \ the text gathered, or 0
VARIABLE _FFT-CAP      \ and its block's size
VARIABLE _FFT-LEN
VARIABLE _FFA-A
VARIABLE _FFA-U
VARIABLE _FFA-NEW
VARIABLE _FFA-CAP
CREATE _FFT-SRC-RAW MEDSRC-SIZE 7 + ALLOT
_FFT-SRC-RAW 7 + -8 AND CONSTANT _FFT-SRC
CREATE _FFT-SNIFF MEDIA-SNIFF-BYTES ALLOT

\ The appending word's answers that are not the document's own.
-1 CONSTANT _FFT-E-LONG
-2 CONSTANT _FFT-E-NOMEM

: _FFT-REFUSE  ( a u status -- )
    DUP _FFT-STATUS ! _FFT-REQ @ CBR-ERROR! ;

\ Room for NEED bytes of text, the block grown by doubling up to what a
\ string value holds.
: _FFT-ROOM  ( need -- ior )
    DUP CV-MAX-STRING-LEN > IF DROP _FFT-E-LONG EXIT THEN
    DUP _FFT-CAP @ > 0= IF DROP 0 EXIT THEN
    _FFT-CAP @ 2* 4096 MAX MAX CV-MAX-STRING-LEN MIN _FFA-CAP !
    _FFA-CAP @ ALLOCATE IF DROP _FFT-E-NOMEM EXIT THEN _FFA-NEW !
    _FFT-BUF @ ?DUP IF
        DUP _FFA-NEW @ _FFT-LEN @ CMOVE
        DUP _FFT-CAP @ 0 FILL FREE
    THEN
    _FFA-NEW @ _FFT-BUF !  _FFA-CAP @ _FFT-CAP !  0 ;

\ Appends one piece of a document's text (DOC-TEXT-EACH).
: _FFT-APPEND  ( a u context -- ior )
    DROP _FFA-U ! _FFA-A !
    _FFT-LEN @ _FFA-U @ + _FFT-ROOM ?DUP IF EXIT THEN
    _FFA-A @ _FFT-BUF @ _FFT-LEN @ + _FFA-U @ CMOVE
    _FFA-U @ _FFT-LEN +!  0 ;

: _FFT-PDF  ( -- )
    _FFT-SIZE @ ['] VFA-READ-RANGE? 0 _FFT-FD @ _FFT-SRC MEDSRC-INIT
    _FFT-SRC PDF-DOC-READER MEDIA-HEAP ['] _FFT-APPEND 0 DOC-TEXT-EACH
    CASE
        DOC-S-OK OF CBUS-S-OK _FFT-STATUS ! ENDOF
        _FFT-E-LONG OF
            S" The file's text is longer than a value holds" CBUS-S-FAILED _FFT-REFUSE
        ENDOF
        _FFT-E-NOMEM OF CBUS-S-NOMEM _FFT-STATUS ! ENDOF
        DOC-S-MEMORY OF CBUS-S-NOMEM _FFT-STATUS ! ENDOF
        DOC-S-LOCKED OF
            S" The PDF needs a password" CBUS-S-FAILED _FFT-REFUSE
        ENDOF
        >R S" The file cannot be read as a PDF" CBUS-S-FAILED _FFT-REFUSE R>
    ENDCASE ;

: _FFT-TEXT  ( -- )
    _FFT-SIZE @ _FFT-ROOM CASE
        0 OF ENDOF
        _FFT-E-LONG OF
            S" The file's text is longer than a value holds" CBUS-S-FAILED _FFT-REFUSE
            EXIT
        ENDOF
        >R CBUS-S-NOMEM _FFT-STATUS ! R> DROP EXIT
    ENDCASE
    _FFT-SIZE @ IF
        _FFT-BUF @ _FFT-SIZE @ 0 _FFT-FD @ VFA-READ-RANGE? IF EXIT THEN
    THEN
    _FFT-SIZE @ _FFT-LEN !
    CBUS-S-OK _FFT-STATUS ! ;

: _FFT-BODY  ( -- )
    _FEXP-VOLPATH _FFT-VOL-U @ VFS-FF-READ _FEXP-PREVIEW-SCOPE VFA-SCOPE-OPEN?
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF
            S" No such file" CBUS-S-NOT-FOUND _FFT-REFUSE
        THEN EXIT
    THEN
    DUP _FFT-FD ! VFA-FILE-SIZE? ?DUP IF
        NIP VFS-E-ISDIR = IF S" A folder holds no text" CBUS-S-FAILED _FFT-REFUSE THEN
        EXIT
    THEN
    _FFT-SIZE !
    _FFT-SNIFF _FFT-SIZE @ MEDIA-SNIFF-BYTES MIN 0 _FFT-FD @ VFA-READ-RANGE?
    IF EXIT THEN
    _FFT-SNIFF _FFT-SIZE @ MEDIA-SNIFF-BYTES MIN
        _FFT-PATH-A @ _FFT-PATH-U @ _FEXP-BASENAME MEDIA-KIND
    CASE
        MEDIA-K-PDF OF _FFT-PDF ENDOF
        MEDIA-K-TEXT OF _FFT-TEXT ENDOF
        MEDIA-K-MARKDOWN OF _FFT-TEXT ENDOF
        MEDIA-K-HTML OF _FFT-TEXT ENDOF
        >R S" The file holds no text" CBUS-S-FAILED _FFT-REFUSE R>
    ENDCASE
    _FFT-STATUS @ CBUS-S-OK <> IF EXIT THEN
    _FFT-BUF @ _FFT-LEN @ UTF8-VALID? IF EXIT THEN
    S" The file's text is not valid UTF-8" CBUS-S-FAILED _FFT-REFUSE ;

\ Finds the file the request names among the instance's places, binds it
\ to its volume and reads it, in the caller's one exclusion region.
: _FFT-RUN  ( -- primary cleanup )
    S" resource" _FFT-REQ @ CBR.ARGS CV-MAP-FIND
    _FEXP-SET @ IRES-PLACE@ ?DUP IF
        >R DROP 2DROP R> IRES-S-NO-PLACE = IF
            S" No place of File Explorer's holds the file" CBUS-S-NOT-FOUND
        ELSE
            S" The request names no file" CBUS-S-INVALID
        THEN _FFT-REFUSE 0 0 EXIT
    THEN
    >R 2DUP _FFT-PATH-U ! _FFT-PATH-A ! R>
    _FEXP-VOLPATH VFS-PATH-MAX PLACE-BIND               ( vfs len ior )
    IF 2DROP S" No place of File Explorer's holds the file" CBUS-S-NOT-FOUND
        _FFT-REFUSE 0 0 EXIT
    THEN
    _FFT-VOL-U !
    _FEXP-PREVIEW-SCOPE VFA-SCOPE-INIT ?DUP IF 0 EXIT THEN
    ['] _FFT-BODY _FEXP-PREVIEW-SCOPE VFA-SCOPE-CALL ;

: _FEXP-CAP-FILE-TEXT-HANDLER  ( request instance -- status )
    _FEXP-ACTIVATE _FFT-REQ !
    CBUS-S-FAILED _FFT-STATUS !  0 _FFT-BUF ! 0 _FFT-CAP ! 0 _FFT-LEN !
    \ A failure the read's scope records undoes an answer, and keeps a
    \ refusal the body already gave.
    ['] _FFT-RUN VFS-TRANSACTION OR IF
        _FFT-STATUS @ CBUS-S-OK = IF CBUS-S-FAILED _FFT-STATUS ! THEN
    THEN
    _FFT-STATUS @ CBUS-S-OK = IF
        _FFT-BUF @ ?DUP 0= IF _FFT-SNIFF THEN _FFT-LEN @
            _FFT-REQ @ CBR.RESULT CV-STRING!
        IF CBUS-S-NOMEM _FFT-STATUS ! THEN
    THEN
    _FFT-BUF @ ?DUP IF DUP _FFT-CAP @ 0 FILL FREE THEN
    0 _FFT-BUF ! 0 _FFT-CAP ! 0 _FFT-LEN !
    _FFT-STATUS @ ;

: _FEXP-CAP-SETUP  ( -- )
    _FEXP-RESOURCE-SCHEMA CS-INIT
    CV-T-RESOURCE _FEXP-RESOURCE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _FEXP-RESOURCE-SCHEMA CS-MAX-LEN!
    _FEXP-OPTIONAL-RESOURCE-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-RESOURCE CS-TYPE-BIT OR
    _FEXP-OPTIONAL-RESOURCE-SCHEMA CS-ALLOW-MASK!
    IRES-VFS-URI-MAX _FEXP-OPTIONAL-RESOURCE-SCHEMA CS-MAX-LEN!
    _FEXP-PREVIEW-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-STRING CS-TYPE-BIT OR
    _FEXP-PREVIEW-SCHEMA CS-ALLOW-MASK!
    CV-MAX-STRING-LEN _FEXP-PREVIEW-SCHEMA CS-MAX-LEN!
    _FEXP-FILE-IN-FIELDS CS-FIELD-SIZE 0 FILL
    S" resource" _FEXP-FILE-IN-FIELDS CSF.KEY-U ! _FEXP-FILE-IN-FIELDS CSF.KEY-A !
    _FEXP-RESOURCE-SCHEMA _FEXP-FILE-IN-FIELDS CSF.SCHEMA !
    CSF-F-REQUIRED _FEXP-FILE-IN-FIELDS CSF.FLAGS !
    _FEXP-FILE-IN-SCHEMA CS-INIT CV-T-MAP _FEXP-FILE-IN-SCHEMA CS-ALLOW!
    1 _FEXP-FILE-IN-SCHEMA CS-MAX-LEN!
    _FEXP-FILE-IN-FIELDS _FEXP-FILE-IN-SCHEMA CS.FIELDS !
    1 _FEXP-FILE-IN-SCHEMA CS.FIELD-N !
    _FEXP-TEXT-SCHEMA CS-INIT CV-T-STRING _FEXP-TEXT-SCHEMA CS-ALLOW!
    CV-MAX-STRING-LEN _FEXP-TEXT-SCHEMA CS-MAX-LEN!

    FEXP-CAP-REVEAL CAP-DESC-INIT
    CAP-K-COMMAND FEXP-CAP-REVEAL CAP.KIND !
    S" fexplorer.resource.reveal"
    FEXP-CAP-REVEAL CAP.ID-U ! FEXP-CAP-REVEAL CAP.ID-A !
    S" Reveal resource"
    FEXP-CAP-REVEAL CAP.TITLE-U ! FEXP-CAP-REVEAL CAP.TITLE-A !
    S" Navigate to and select a VFS resource"
    FEXP-CAP-REVEAL CAP.DESC-U ! FEXP-CAP-REVEAL CAP.DESC-A !
    _FEXP-RESOURCE-SCHEMA FEXP-CAP-REVEAL CAP.IN-SCHEMA !
    _FEXP-RESOURCE-SCHEMA FEXP-CAP-REVEAL CAP.OUT-SCHEMA !
    CAP-E-NAVIGATE FEXP-CAP-REVEAL CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR FEXP-CAP-REVEAL CAP.FLAGS !
    IRES-VFS-URI-MAX FEXP-CAP-REVEAL CAP.MAX-RESULT !
    ['] _FEXP-CAP-REVEAL-HANDLER FEXP-CAP-REVEAL CAP.HANDLER-XT !

    FEXP-CAP-SELECTED CAP-DESC-INIT
    CAP-K-RESOURCE FEXP-CAP-SELECTED CAP.KIND !
    S" fexplorer.resource.selected"
    FEXP-CAP-SELECTED CAP.ID-U ! FEXP-CAP-SELECTED CAP.ID-A !
    S" Selected resource"
    FEXP-CAP-SELECTED CAP.TITLE-U ! FEXP-CAP-SELECTED CAP.TITLE-A !
    S" Read the selected VFS resource"
    FEXP-CAP-SELECTED CAP.DESC-U ! FEXP-CAP-SELECTED CAP.DESC-A !
    _FEXP-OPTIONAL-RESOURCE-SCHEMA FEXP-CAP-SELECTED CAP.OUT-SCHEMA !
    CAP-E-OBSERVE FEXP-CAP-SELECTED CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    FEXP-CAP-SELECTED CAP.FLAGS !
    IRES-VFS-URI-MAX FEXP-CAP-SELECTED CAP.MAX-RESULT !
    ['] _FEXP-CAP-SELECTED-HANDLER FEXP-CAP-SELECTED CAP.HANDLER-XT !

    FEXP-CAP-PREVIEW CAP-DESC-INIT
    CAP-K-RESOURCE FEXP-CAP-PREVIEW CAP.KIND !
    S" fexplorer.preview.text"
    FEXP-CAP-PREVIEW CAP.ID-U ! FEXP-CAP-PREVIEW CAP.ID-A !
    S" Selected file text"
    FEXP-CAP-PREVIEW CAP.TITLE-U ! FEXP-CAP-PREVIEW CAP.TITLE-A !
    S" Read the whole text of the selected VFS file, as valid UTF-8"
    FEXP-CAP-PREVIEW CAP.DESC-U ! FEXP-CAP-PREVIEW CAP.DESC-A !
    _FEXP-PREVIEW-SCHEMA FEXP-CAP-PREVIEW CAP.OUT-SCHEMA !
    CAP-E-OBSERVE FEXP-CAP-PREVIEW CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    FEXP-CAP-PREVIEW CAP.FLAGS !
    CAP-RESULT-ANY FEXP-CAP-PREVIEW CAP.MAX-RESULT !
    ['] _FEXP-CAP-PREVIEW-HANDLER FEXP-CAP-PREVIEW CAP.HANDLER-XT !

    FEXP-CAP-FILE-TEXT CAP-DESC-INIT
    CAP-K-RESOURCE FEXP-CAP-FILE-TEXT CAP.KIND !
    S" fexplorer.file.text"
    FEXP-CAP-FILE-TEXT CAP.ID-U ! FEXP-CAP-FILE-TEXT CAP.ID-A !
    S" File text"
    FEXP-CAP-FILE-TEXT CAP.TITLE-U ! FEXP-CAP-FILE-TEXT CAP.TITLE-A !
    S" Read the text of the file a locator names, a PDF's page by page"
    FEXP-CAP-FILE-TEXT CAP.DESC-U ! FEXP-CAP-FILE-TEXT CAP.DESC-A !
    _FEXP-FILE-IN-SCHEMA FEXP-CAP-FILE-TEXT CAP.IN-SCHEMA !
    _FEXP-TEXT-SCHEMA FEXP-CAP-FILE-TEXT CAP.OUT-SCHEMA !
    CAP-E-OBSERVE FEXP-CAP-FILE-TEXT CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR FEXP-CAP-FILE-TEXT CAP.FLAGS !
    CAP-RESULT-ANY FEXP-CAP-FILE-TEXT CAP.MAX-RESULT !
    ['] _FEXP-CAP-FILE-TEXT-HANDLER FEXP-CAP-FILE-TEXT CAP.HANDLER-XT !

    FEXP-INTENTS CINT-DESC-INIT
    S" resource.reveal"
    FEXP-INTENTS CINTD.ID-U ! FEXP-INTENTS CINTD.ID-A !
    FEXP-CAP-REVEAL FEXP-INTENTS CINTD.CAP !
    100 FEXP-INTENTS CINTD.PRIORITY ! ;

CREATE FEXP-COMP-DESC COMP-DESC ALLOT

: _FEXP-COMP-SETUP  ( -- )
    _FEXP-CAP-SETUP
    FEXP-COMP-DESC COMP-DESC-INIT
    \ File Explorer writes the documents place and reads every other.
    PLACES-NEED-DOCUMENTS PLACES-NEED-LIST OR FEXP-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.fexplorer"
    FEXP-COMP-DESC COMP.ID-U ! FEXP-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    FEXP-COMP-DESC COMP.VERSION-U ! FEXP-COMP-DESC COMP.VERSION-A !
    _FEXP-STATE-SIZE FEXP-COMP-DESC COMP.STATE-SIZE !
    FEXP-CAPS FEXP-COMP-DESC COMP.CAPS-A !
    _FEXP-CAP-COUNT FEXP-COMP-DESC COMP.CAPS-N !
    FEXP-INTENTS FEXP-COMP-DESC COMP.INTENTS-A !
    1 FEXP-COMP-DESC COMP.INTENTS-N ! ;

: FEXP-ENTRY  ( desc -- )
    _FEXP-COMP-SETUP
    DUP APP-DESC-INIT
    FEXP-COMP-DESC      OVER APP.COMP-DESC !
    ['] FEXP-INIT-CB     OVER APP.INIT-XT !
    ['] FEXP-EVENT-CB    OVER APP.EVENT-XT !
    0                    OVER APP.TICK-XT !
    ['] FEXP-PAINT-CB    OVER APP.PAINT-XT !
    ['] FEXP-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _FEXP-ACTIVATE   OVER APP.ACTIVATE-XT !
    ['] FEXP-SERVICE-CB  OVER APP.SERVICE-XT !
    \ S" pushes two values — switch to R-stack for desc
    S" tui/applets/fexplorer/fexplorer.uidl"
                         ROT DUP >R
                         APP.UIDL-FILE-U !
                         R@ APP.UIDL-FILE-A !
    0                    R@ APP.WIDTH !
    0                    R@ APP.HEIGHT !
    S" File Explorer"    R@ APP.TITLE-U !
                         R> APP.TITLE-A ! ;

CREATE FEXP-DESC  APP-DESC ALLOT

: FEXP-RUN  ( -- )
    FEXP-DESC FEXP-ENTRY
    FEXP-DESC ASHELL-RUN ;

\ =====================================================================
\  §18 — Guard (Concurrency Safety)
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../../concurrency/guard.f
GUARD _fexp-guard

' FEXP-ENTRY       CONSTANT _fexp-entry-xt
' FEXP-RUN         CONSTANT _fexp-run-xt
' FEXP-CLIP-COPY   CONSTANT _fexp-clip-copy-xt
' FEXP-CLIP-CUT    CONSTANT _fexp-clip-cut-xt
' FEXP-CLIP-PASTE  CONSTANT _fexp-clip-paste-xt

: FEXP-ENTRY       _fexp-entry-xt      _fexp-guard WITH-GUARD ;
\ FEXP-RUN owns the shell lifecycle and may block/yield in its event loop.
\ Invoke it only on the applet's owner core; cross-core callers must post a
\ launch request rather than holding _fexp-guard for the applet lifetime.
: FEXP-RUN         _fexp-run-xt EXECUTE ;
: FEXP-CLIP-COPY   _fexp-clip-copy-xt  _fexp-guard WITH-GUARD ;
: FEXP-CLIP-CUT    _fexp-clip-cut-xt   _fexp-guard WITH-GUARD ;
: FEXP-CLIP-PASTE  _fexp-clip-paste-xt _fexp-guard WITH-GUARD ;
[THEN] [THEN]
