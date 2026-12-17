\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  engine.f -- backend-neutral retained semantic-engine facade
\ =====================================================================
\
\  This internal composition interface keeps renderer-neutral producers above
\  concrete terminal engines.  It exposes the bound provider's
\  owner and transaction operations, one immutable negotiated-limits snapshot,
\  call-borrowed neutral GLYPH-RUN, semantic-control, and instrument
\  definitions, plus mutation-free admission plans.  The descriptor is
\  caller-owned, immutable
\  after provider construction, carries one explicit provider context, and
\  reports only the neutral state of the session-global update slot.  It owns
\  no transport, host, UCTX, Desk, or application authority.  Its only
\  storage beyond its own fields is the copy each admission boundary keeps
\  of what it last admitted, in blocks from a memory source the caller gives
\  it (RTE-ADMITTED-MEMORY!).
\
\  Prefix: RTE- (public), _RTE- (private)
\  Provider: akashic-tui-rte

PROVIDED akashic-tui-rte

REQUIRE ../../utils/memory-span.f
REQUIRE ../../utils/memory-source.f
REQUIRE ../check-mode.f
REQUIRE ../../utils/string.f
REQUIRE fdc1.f
REQUIRE dlg1.f

\ Caller storage stays apart from the private scratch of every content
\ validator the engine runs on it: FDC1's and DLG1's.
: _RTE-CONTENT-SCRATCH-DISJOINT?  ( a u -- flag )
    2DUP FDC1-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    DLG1-STORAGE-DISJOINT? ;

\ Stable neutral statuses used by the composed rich-terminal modules.
0 CONSTANT RTE-S-OK
1 CONSTANT RTE-S-WOULD-BLOCK
2 CONSTANT RTE-S-UNAVAILABLE
3 CONSTANT RTE-S-CAPACITY
4 CONSTANT RTE-S-STALE
5 CONSTANT RTE-S-INVALID
6 CONSTANT RTE-S-SESSION-LOST
7 CONSTANT RTE-S-SOURCE

: RTE-STATUS-VALID?  ( status -- flag )  8 U< ;

\ Coarse owner states deliberately hide provider queue/tombstone details.
0 CONSTANT RTE-OWNER-ST-FREE
1 CONSTANT RTE-OWNER-ST-OPENING
2 CONSTANT RTE-OWNER-ST-OPEN
3 CONSTANT RTE-OWNER-ST-DROPPING
4 CONSTANT RTE-OWNER-ST-TOMBSTONE
5 CONSTANT RTE-OWNER-ST-QUARANTINED
\ An open owner whose request for more space awaits the terminal's answer.
\ Its granted quotas stay in force meanwhile.
6 CONSTANT RTE-OWNER-ST-RESIZING

: RTE-OWNER-STATE-VALID?  ( owner-state -- flag )
    7 U< ;

\ One owner quota set: what an owner holds, asks for, or a candidate needs.
\ The order matches RTE-OWNER-OPEN's quota arguments.
64 CONSTANT RTE-QUOTA-SIZE
: RTE-Q.REGIONS        ( q -- a )       ;
: RTE-Q.RESOURCES      ( q -- a )   8 + ;
: RTE-Q.OBJECTS        ( q -- a )  16 + ;
: RTE-Q.SERIES         ( q -- a )  24 + ;
: RTE-Q.RESOURCE-BYTES ( q -- a )  32 + ;
: RTE-Q.UTF8-BYTES     ( q -- a )  40 + ;
: RTE-Q.SAMPLE-SLOTS   ( q -- a )  48 + ;
: RTE-Q.PATH-POINTS    ( q -- a )  56 + ;

\ Neutral retained feature families.  These are Akashic capability bits, not
\ provider-specific values.  CORE is required; SERIES depends on INSTRUMENT,
\ CONTROL-COLLECTIONS on CONTROLS, and CONTROL-ITEMS and CONTROL-DOCUMENTS
\ on CONTROL-COLLECTIONS.
1  CONSTANT RTE-F-CORE
2  CONSTANT RTE-F-VECTOR
4  CONSTANT RTE-F-IMAGE
8  CONSTANT RTE-F-INSTRUMENT
16 CONSTANT RTE-F-SERIES
32 CONSTANT RTE-F-CADENCE
64 CONSTANT RTE-F-CONTROLS
128 CONSTANT RTE-F-CONTROL-COLLECTIONS
256 CONSTANT RTE-F-CONTROL-ITEMS
\ Typed TEXT_GRID roles share the existing CONTROL/STX1 records and quotas.
0x2000 CONSTANT RTE-F-GRID-CELLS
0x400 CONSTANT RTE-F-STATUS-FIELDS
0x1000 CONSTANT RTE-F-FIELDS
0x200 CONSTANT RTE-F-PANES
0x800 CONSTANT RTE-F-TASKBARS
0x4000 CONSTANT RTE-F-CONTROL-DOCUMENTS
\ Dialogs, buttons and modal regions; they need CONTROLS.
0x8000 CONSTANT RTE-F-DIALOGS
\ Structural chrome: SCROLLBAR and DIVIDER statics; zero UTF-8 required.
0x10000 CONSTANT RTE-F-CHROME
\ Negotiated numeric layout metrics (LAYOUT_QUERY / LAYOUT_METRICS) and
\ multi-row STATUS_FIELD / TASKBAR bounds (1..8 rows).
0x20000 CONSTANT RTE-F-LAYOUT-METRICS
0x3FFFF CONSTANT _RTE-FEATURE-MASK

\ Neutral picture formats: raw RGBA8 pixels, or a QOI, PNG or JPEG file the
\ terminal decodes.  A limits record's image formats hold format N as bit
\ N-1; a terminal that takes pictures always takes raw pixels.
1 CONSTANT RTE-PICTURE-RGBA8
2 CONSTANT RTE-PICTURE-QOI
3 CONSTANT RTE-PICTURE-PNG
4 CONSTANT RTE-PICTURE-JPEG

\ One fixed record captures negotiated admission bounds.  Its size is a
\ record shape, never a product capacity.  Every count and byte maximum comes
\ from the provider's coherent current-epoch capability snapshot.
: _RTE-L.FEATURES        ( l -- a )       ;
: _RTE-L.OWNER-RECORDS   ( l -- a )   8 + ;
: _RTE-L.LIVE-OWNERS     ( l -- a )  16 + ;
: _RTE-L.REGIONS         ( l -- a )  24 + ;
: _RTE-L.RESOURCES       ( l -- a )  32 + ;
: _RTE-L.OBJECTS         ( l -- a )  40 + ;
: _RTE-L.SERIES          ( l -- a )  48 + ;
: _RTE-L.OPS             ( l -- a )  56 + ;
: _RTE-L.UPDATE-BYTES    ( l -- a )  64 + ;
: _RTE-L.CHUNK-BYTES     ( l -- a )  72 + ;
: _RTE-L.RESOURCE-BYTES  ( l -- a )  80 + ;
: _RTE-L.IMAGE-WIDTH     ( l -- a )  88 + ;
: _RTE-L.IMAGE-HEIGHT    ( l -- a )  96 + ;
: _RTE-L.PATH-POINTS     ( l -- a ) 104 + ;
: _RTE-L.GLYPH-RUN-BYTES ( l -- a ) 112 + ;
: _RTE-L.UTF8-BYTES      ( l -- a ) 120 + ;
: _RTE-L.SAMPLES-APPEND  ( l -- a ) 128 + ;
: _RTE-L.SERIES-HISTORY  ( l -- a ) 136 + ;
: _RTE-L.SAMPLE-SLOTS    ( l -- a ) 144 + ;
: _RTE-L.MIN-INTERVAL-US ( l -- a ) 152 + ;
: _RTE-L.OUTBOUND-PAYLOAD ( l -- a ) 160 + ;
: _RTE-L.IMAGE-FORMATS   ( l -- a ) 168 + ;
\ The terminal's budget for the points of every owner's lines, from which
\ an owner reserves its PATH-POINTS quota; PATH-POINTS above bounds one line.
: _RTE-L.TOTAL-PATH-POINTS ( l -- a ) 176 + ;

184 CONSTANT RTE-LIMITS-SIZE

: RTE-LIMITS-BYTES  ( -- bytes )  RTE-LIMITS-SIZE ;

: RTE-LIMITS-FEATURES@        ( l -- u )  _RTE-L.FEATURES @ ;
: RTE-LIMITS-OWNER-RECORDS@   ( l -- u )  _RTE-L.OWNER-RECORDS @ ;
: RTE-LIMITS-LIVE-OWNERS@     ( l -- u )  _RTE-L.LIVE-OWNERS @ ;
: RTE-LIMITS-REGIONS@         ( l -- u )  _RTE-L.REGIONS @ ;
: RTE-LIMITS-RESOURCES@       ( l -- u )  _RTE-L.RESOURCES @ ;
: RTE-LIMITS-OBJECTS@         ( l -- u )  _RTE-L.OBJECTS @ ;
: RTE-LIMITS-SERIES@          ( l -- u )  _RTE-L.SERIES @ ;
: RTE-LIMITS-OPS@             ( l -- u )  _RTE-L.OPS @ ;
: RTE-LIMITS-UPDATE-BYTES@    ( l -- u )  _RTE-L.UPDATE-BYTES @ ;
: RTE-LIMITS-CHUNK-BYTES@     ( l -- u )  _RTE-L.CHUNK-BYTES @ ;
: RTE-LIMITS-RESOURCE-BYTES@  ( l -- u )  _RTE-L.RESOURCE-BYTES @ ;
: RTE-LIMITS-IMAGE-WIDTH@     ( l -- u )  _RTE-L.IMAGE-WIDTH @ ;
: RTE-LIMITS-IMAGE-HEIGHT@    ( l -- u )  _RTE-L.IMAGE-HEIGHT @ ;
: RTE-LIMITS-PATH-POINTS@     ( l -- u )  _RTE-L.PATH-POINTS @ ;
: RTE-LIMITS-GLYPH-RUN-BYTES@  ( l -- u )  _RTE-L.GLYPH-RUN-BYTES @ ;
: RTE-LIMITS-UTF8-BYTES@      ( l -- u )  _RTE-L.UTF8-BYTES @ ;
: RTE-LIMITS-SAMPLES-APPEND@  ( l -- u )  _RTE-L.SAMPLES-APPEND @ ;
: RTE-LIMITS-SERIES-HISTORY@  ( l -- u )  _RTE-L.SERIES-HISTORY @ ;
: RTE-LIMITS-SAMPLE-SLOTS@    ( l -- u )  _RTE-L.SAMPLE-SLOTS @ ;
: RTE-LIMITS-MIN-INTERVAL-US@ ( l -- u )  _RTE-L.MIN-INTERVAL-US @ ;
: RTE-LIMITS-OUTBOUND-PAYLOAD@ ( l -- u )
    _RTE-L.OUTBOUND-PAYLOAD @ ;
: RTE-LIMITS-IMAGE-FORMATS@   ( l -- u )  _RTE-L.IMAGE-FORMATS @ ;
: RTE-LIMITS-TOTAL-PATH-POINTS@ ( l -- u )  _RTE-L.TOTAL-PATH-POINTS @ ;

\ RTE-LIMITS-PICTURE? ( format limits -- flag )
\   The terminal takes pictures in FORMAT, one of RTE-PICTURE-.
: RTE-LIMITS-PICTURE?  ( format limits -- flag )
    OVER 1- 4 U< 0= IF 2DROP 0 EXIT THEN
    _RTE-L.IMAGE-FORMATS @ SWAP 1- RSHIFT 1 AND 0<> ;

\ Neutral retained update vocabulary.  Values need not equal any provider's.
1 CONSTANT RTE-RETAINED-DELTA
2 CONSTANT RTE-RETAINED-REPLACE-START
3 CONSTANT RTE-RETAINED-REPLACE-CONTINUE
4 CONSTANT RTE-RETAINED-LAYOUT-START
5 CONSTANT RTE-RETAINED-LAYOUT-CONTINUE

0 CONSTANT RTE-COMMIT
1 CONSTANT RTE-COMMIT-AND-REVEAL

\ Neutral state of the one session-global retained/unified update slot.  A
\ provider may use any private representation; these values let the lifecycle
\ materializer correlate its sole active attempt without observing a renderer,
\ wire opcode, or CELL-specific state name.
0 CONSTANT RTE-UPDATE-IDLE
1 CONSTANT RTE-UPDATE-CAPTURING
2 CONSTANT RTE-UPDATE-SEALED
3 CONSTANT RTE-UPDATE-PUBLISHING
4 CONSTANT RTE-UPDATE-AWAITING

: RTE-UPDATE-STATE-VALID?  ( update-state -- flag )
    5 U< ;

0x5254454641434144 CONSTANT _RTE-MAGIC  \ "RTEFACAD"

: _RTE-F.MAGIC          ( f -- a )       ;
: _RTE-F.RESERVED       ( f -- a )   8 + ;
: _RTE-F.SIZE           ( f -- a )  16 + ;
: _RTE-F.SELF           ( f -- a )  24 + ;
: _RTE-F.CONTEXT        ( f -- a )  32 + ;
: _RTE-F.DISJOINT-XT    ( f -- a )  40 + ;
: _RTE-F.STATUS-XT      ( f -- a )  48 + ;
: _RTE-F.OWNER-OPEN-XT  ( f -- a )  56 + ;
: _RTE-F.OWNER-STATE-XT ( f -- a )  64 + ;
: _RTE-F.RETAINED-BEGIN-XT  ( f -- a )  72 + ;
: _RTE-F.REGION-DEF-XT  ( f -- a )  80 + ;
: _RTE-F.RETAINED-SEAL-XT   ( f -- a )  88 + ;
: _RTE-F.RETAINED-CANCEL-XT ( f -- a )  96 + ;
: _RTE-F.OWNER-DROP-XT  ( f -- a ) 104 + ;
: _RTE-F.LIMITS-XT      ( f -- a ) 112 + ;
: _RTE-F.GLYPH-RUN-DEF-XT   ( f -- a ) 120 + ;
: _RTE-F.GLYPH-RUN-PREFLIGHT-XT ( f -- a ) 128 + ;
: _RTE-F.UPDATE-STATE-XT ( f -- a ) 136 + ;
: _RTE-F.GLYPH-RUN-REPLACE-XT ( f -- a ) 144 + ;
: _RTE-F.CONTROL-PREFLIGHT-XT ( f -- a ) 152 + ;
: _RTE-F.CONTROL-DEF-XT  ( f -- a ) 160 + ;
: _RTE-F.CONTROL-REPLACE-XT ( f -- a ) 168 + ;
: _RTE-F.CONTROL-DROP-XT ( f -- a ) 176 + ;
: _RTE-F.HYBRID-PREFLIGHT-XT ( f -- a ) 184 + ;
: _RTE-F.INSTRUMENT-DEF-XT ( f -- a ) 192 + ;

: _RTE-F.STATIC-DEF-XT ( f -- a ) 200 + ;
: _RTE-F.STATIC-REPLACE-XT ( f -- a ) 208 + ;
: _RTE-F.SERIES-DEFINE-XT ( f -- a ) 216 + ;
: _RTE-F.OWNER-RESIZE-XT ( f -- a ) 224 + ;
: _RTE-F.OWNER-QUOTAS-XT ( f -- a ) 232 + ;
: _RTE-F.ADMISSION-NEEDS-XT ( f -- a ) 240 + ;
: _RTE-F.STORAGE-GROW-XT ( f -- a ) 248 + ;
\ Pictures: one job at a time, an upload, a drop or a pixel question.  The
\ IMAGE statics that show what an upload committed go through the static
\ calls.
: _RTE-F.RESOURCE-UPLOAD-XT ( f -- a ) 256 + ;
: _RTE-F.RESOURCE-DROP-XT ( f -- a ) 264 + ;
: _RTE-F.RESOURCE-CANCEL-XT ( f -- a ) 272 + ;
: _RTE-F.JOB-XT ( f -- a ) 280 + ;
: _RTE-F.JOB-CLEAR-XT ( f -- a ) 288 + ;
: _RTE-F.PIXELS-ASK-XT ( f -- a ) 296 + ;
: _RTE-F.PIXELS-XT ( f -- a ) 304 + ;
: _RTE-F.RESOURCE-WANTS-XT ( f -- a ) 312 + ;
: _RTE-F.RESOURCE-FEED-XT ( f -- a ) 320 + ;
\ A DELTA drops a region on screen after the controls in it.
: _RTE-F.REGION-DROP-XT ( f -- a ) 328 + ;

336 CONSTANT RTE-FACADE-SIZE

: RTE-FACADE-BYTES  ( -- bytes )  RTE-FACADE-SIZE ;

\ A GLYPH-RUN plan describes one root REGION_DEFINE followed by a positive,
\ caller-bounded sequence of GLYPH-RUN_DEFINE operations.  Each item carries the
\ exact retained reservation derived from current semantic text for this
\ desired generation.  Object IDs are strictly increasing but may be sparse,
\ so the final item's ID remains
\ identity-validation high-water only.  The exact owner object quota is item
\ count; the operation quota adds the root REGION_DEFINE.  The plan carries
\ no renderer or provider representation and is borrowed only for
\ RTE-GLYPH-RUN-PREFLIGHT's dynamic extent.
: _RTE-LP.OWNER         ( plan -- a )        ;
: _RTE-LP.GENERATION    ( plan -- a )    8 + ;
: _RTE-LP.SURFACE-COLS  ( plan -- a )   16 + ;
: _RTE-LP.SURFACE-ROWS  ( plan -- a )   24 + ;
: _RTE-LP.REGION-ID     ( plan -- a )   32 + ;
: _RTE-LP.REGION-X      ( plan -- a )   40 + ;
: _RTE-LP.REGION-Y      ( plan -- a )   48 + ;
: _RTE-LP.REGION-COLS   ( plan -- a )   56 + ;
: _RTE-LP.REGION-ROWS   ( plan -- a )   64 + ;
: _RTE-LP.CLIP-X        ( plan -- a )   72 + ;
: _RTE-LP.CLIP-Y        ( plan -- a )   80 + ;
: _RTE-LP.CLIP-COLS     ( plan -- a )   88 + ;
: _RTE-LP.CLIP-ROWS     ( plan -- a )   96 + ;
: _RTE-LP.REGION-Z      ( plan -- a )  104 + ;
: _RTE-LP.REGION-FLAGS  ( plan -- a )  112 + ;
: _RTE-LP.ITEMS-A       ( plan -- a )  120 + ;
: _RTE-LP.ITEMS-U       ( plan -- a )  128 + ;
: _RTE-LP.RESERVED      ( plan -- a )  136 + ;

144 CONSTANT RTE-GLYPH-RUN-PLAN-SIZE

: RTE-GLYPH-RUN-PLAN-BYTES  ( -- bytes )  RTE-GLYPH-RUN-PLAN-SIZE ;

: _RTE-LPI.OBJECT        ( item -- a )        ;
: _RTE-LPI.PARENT        ( item -- a )    8 + ;
: _RTE-LPI.ROW           ( item -- a )   16 + ;
: _RTE-LPI.COL           ( item -- a )   24 + ;
: _RTE-LPI.HEIGHT        ( item -- a )   32 + ;
: _RTE-LPI.WIDTH         ( item -- a )   40 + ;
: _RTE-LPI.ROOT-HEIGHT   ( item -- a )   48 + ;
: _RTE-LPI.ROOT-WIDTH    ( item -- a )   56 + ;
: _RTE-LPI.Z             ( item -- a )   64 + ;
: _RTE-LPI.VISIBLE       ( item -- a )   72 + ;
: _RTE-LPI.FG-RGBA       ( item -- a )   80 + ;
: _RTE-LPI.BG-RGBA       ( item -- a )   88 + ;
: _RTE-LPI.ATTRS         ( item -- a )   96 + ;
: _RTE-LPI.TEXT-CAPACITY ( item -- a )  104 + ;
: _RTE-LPI.RESERVED      ( item -- a )  112 + ;

120 CONSTANT RTE-GLYPH-RUN-PLAN-ITEM-SIZE

: RTE-GLYPH-RUN-PLAN-ITEM-BYTES  ( -- bytes )
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE ;

\ A GLYPH-RUN definition is a call-borrowed renderer-neutral value record.  Its
\ geometry is expressed in integer cells relative to the projection root;
\ providers perform any representation-specific conversion below this
\ interface.
\ The text bytes are borrowed only for RTE-GLYPH-RUN-DEFINE's dynamic extent.
: _RTE-GLYPH-RUN.OWNER       ( run -- a )        ;
: _RTE-GLYPH-RUN.GENERATION  ( run -- a )    8 + ;
: _RTE-GLYPH-RUN.OBJECT      ( run -- a )   16 + ;
: _RTE-GLYPH-RUN.REGION      ( run -- a )   24 + ;
: _RTE-GLYPH-RUN.PARENT      ( run -- a )   32 + ;
: _RTE-GLYPH-RUN.ROW         ( run -- a )   40 + ;
: _RTE-GLYPH-RUN.COL         ( run -- a )   48 + ;
: _RTE-GLYPH-RUN.HEIGHT      ( run -- a )   56 + ;
: _RTE-GLYPH-RUN.WIDTH       ( run -- a )   64 + ;
: _RTE-GLYPH-RUN.ROOT-HEIGHT ( run -- a )   72 + ;
: _RTE-GLYPH-RUN.ROOT-WIDTH  ( run -- a )   80 + ;
: _RTE-GLYPH-RUN.Z           ( run -- a )   88 + ;
: _RTE-GLYPH-RUN.VISIBLE     ( run -- a )   96 + ;
: _RTE-GLYPH-RUN.FG-RGBA     ( run -- a )  104 + ;
: _RTE-GLYPH-RUN.BG-RGBA     ( run -- a )  112 + ;
: _RTE-GLYPH-RUN.ATTRS       ( run -- a )  120 + ;
: _RTE-GLYPH-RUN.TEXT-A      ( run -- a )  128 + ;
: _RTE-GLYPH-RUN.TEXT-U      ( run -- a )  136 + ;
: _RTE-GLYPH-RUN.RESERVED    ( run -- a )  144 + ;

152 CONSTANT RTE-GLYPH-RUN-SIZE

: RTE-GLYPH-RUN-BYTES  ( -- bytes )  RTE-GLYPH-RUN-SIZE ;

\ Renderer-neutral INSTRUMENT vocabulary.  One strict descriptor covers the
\ complete READOUT/METER/STATUS family without exposing a renderer or wire
\ object type.  COLOR-A/COLOR-B mean foreground/background for READOUT and
\ METER, and inactive/active for STATUS; both are packed 0xRRGGBBAA straight-
\ alpha sRGB.  MODE and OPTIONS are kind-specific; every inapplicable union
\ field must be canonical zero.
\ Static OBJECT envelope, initially structured STATUS_FIELD only.
1 CONSTANT RTE-STATIC-STATUS-FIELD

: _RTE-STATIC.OWNER              ( record -- a )       ;
: _RTE-STATIC.GENERATION         ( record -- a )   8 + ;
: _RTE-STATIC.ID                 ( record -- a )  16 + ;
: _RTE-STATIC.KIND               ( record -- a )  24 + ;
: _RTE-STATIC.VISIBLE            ( record -- a )  32 + ;
: _RTE-STATIC.Z                  ( record -- a )  40 + ;
: _RTE-STATIC.REGION             ( record -- a )  48 + ;
: _RTE-STATIC.PARENT             ( record -- a )  56 + ;
: _RTE-STATIC.ROW                ( record -- a )  64 + ;
: _RTE-STATIC.COL                ( record -- a )  72 + ;
: _RTE-STATIC.HEIGHT             ( record -- a )  80 + ;
: _RTE-STATIC.WIDTH              ( record -- a )  88 + ;
: _RTE-STATIC.ROOT-HEIGHT        ( record -- a )  96 + ;
: _RTE-STATIC.ROOT-WIDTH         ( record -- a ) 104 + ;
: _RTE-STATIC.LABEL-COLS         ( record -- a ) 112 + ;
: _RTE-STATIC.SEVERITY           ( record -- a ) 120 + ;
: _RTE-STATIC.EMPHASIZED         ( record -- a ) 128 + ;
: _RTE-STATIC.LABEL-A            ( record -- a ) 136 + ;
: _RTE-STATIC.LABEL-U            ( record -- a ) 144 + ;
: _RTE-STATIC.VALUE-A            ( record -- a ) 152 + ;
: _RTE-STATIC.VALUE-U            ( record -- a ) 160 + ;
: _RTE-STATIC.RESERVED           ( record -- a ) 168 + ;
\ An IMAGE may show only part of its rectangle: CLIP-X, CLIP-Y, CLIP-COLS
\ and CLIP-ROWS, a rectangle of cells relative to its origin with positive
\ extents inside its own, or all four zero for the whole.  A status field's
\ are zero.
: _RTE-STATIC.CLIP-X             ( record -- a ) 176 + ;
: _RTE-STATIC.CLIP-Y             ( record -- a ) 184 + ;
: _RTE-STATIC.CLIP-COLS          ( record -- a ) 192 + ;
: _RTE-STATIC.CLIP-ROWS          ( record -- a ) 200 + ;

208 CONSTANT RTE-STATIC-SIZE
: RTE-STATIC-BYTES ( -- bytes ) RTE-STATIC-SIZE ;

\ An IMAGE static shows one picture its owner generation has committed,
\ scaled by FIT into its cell rectangle.  BACKDROP has the renderer paint its
\ own background under the whole rectangle first, so nothing beneath shows.
\ It has no text: its kind-specific cells take the places of a status
\ field's LABEL-COLS, SEVERITY, EMPHASIZED and RESERVED.
2 CONSTANT RTE-STATIC-IMAGE
0 CONSTANT RTE-IMAGE-FIT-STRETCH
1 CONSTANT RTE-IMAGE-FIT-CONTAIN
2 CONSTANT RTE-IMAGE-FIT-COVER
: _RTE-STATIC.FIT       ( record -- a ) 112 + ;
: _RTE-STATIC.OPACITY   ( record -- a ) 120 + ;
: _RTE-STATIC.BACKDROP  ( record -- a ) 128 + ;
: _RTE-STATIC.RESOURCE  ( record -- a ) 168 + ;

\ Structural chrome statics (SCROLLBAR and DIVIDER) share the 208-byte static
\ envelope with zero UTF-8 text and no clip rectangle.  CHROME-FLAGS uses
\ bit 0 (horizontal) and bit 1 (focused for SCROLLBAR / emphasized for DIVIDER).
3 CONSTANT RTE-STATIC-SCROLLBAR
4 CONSTANT RTE-STATIC-DIVIDER
1 CONSTANT RTE-CHROME-HORIZONTAL
2 CONSTANT RTE-CHROME-EMPHASIZED
: _RTE-STATIC.CHROME-FLAGS   ( record -- a ) 112 + ;
: _RTE-STATIC.SCROLL-TOTAL   ( record -- a ) 120 + ;
: _RTE-STATIC.SCROLL-OFFSET  ( record -- a ) 128 + ;
: _RTE-STATIC.SCROLL-VISIBLE ( record -- a ) 168 + ;

\ The one job a provider runs beside its updates.  QUEUED waits to be sent,
\ AWAITING for the terminal, and WANTS for the caller to feed an upload's
\ next chunk; DONE and FAILED hold the outcome until RTE-JOB-CLEAR.  Updates
\ run between a job's frames: one may begin while the job is QUEUED or
\ WANTS, and the job's next frame waits for it to end.  The two take turns,
\ and no update may begin while the job is AWAITING.
0 CONSTANT RTE-JOB-NONE
1 CONSTANT RTE-JOB-QUEUED
2 CONSTANT RTE-JOB-AWAITING
3 CONSTANT RTE-JOB-DONE
4 CONSTANT RTE-JOB-FAILED
5 CONSTANT RTE-JOB-WANTS
1 CONSTANT RTE-JOB-UPLOAD
2 CONSTANT RTE-JOB-DROP
3 CONSTANT RTE-JOB-PIXELS

\ PANE carries ordinary outer/content geometry without requiring a title row.
\ CONTENT coordinates are relative to its outer rectangle, and its unique
\ same-owner content region is authenticated by the complete region graph.
1 CONSTANT RTE-PANE-STANDARD
: _RTE-PANE.OWNER ( pane -- a ) ;
: _RTE-PANE.GENERATION ( pane -- a ) 8 + ;
: _RTE-PANE.ID ( pane -- a ) 16 + ;
: _RTE-PANE.KIND ( pane -- a ) 24 + ;
: _RTE-PANE.VISIBLE ( pane -- a ) 32 + ;
: _RTE-PANE.Z ( pane -- a ) 40 + ;
: _RTE-PANE.REGION ( pane -- a ) 48 + ;
: _RTE-PANE.PARENT ( pane -- a ) 56 + ;
: _RTE-PANE.ROW ( pane -- a ) 64 + ;
: _RTE-PANE.COL ( pane -- a ) 72 + ;
: _RTE-PANE.HEIGHT ( pane -- a ) 80 + ;
: _RTE-PANE.WIDTH ( pane -- a ) 88 + ;
: _RTE-PANE.ROOT-HEIGHT ( pane -- a ) 96 + ;
: _RTE-PANE.ROOT-WIDTH ( pane -- a ) 104 + ;
: _RTE-PANE.CONTENT-REGION ( pane -- a ) 112 + ;
: _RTE-PANE.CONTENT-ROW ( pane -- a ) 120 + ;
: _RTE-PANE.CONTENT-COL ( pane -- a ) 128 + ;
: _RTE-PANE.CONTENT-HEIGHT ( pane -- a ) 136 + ;
: _RTE-PANE.CONTENT-WIDTH ( pane -- a ) 144 + ;
: _RTE-PANE.FOCUSED ( pane -- a ) 152 + ;
: _RTE-PANE.TITLE-A ( pane -- a ) 160 + ;
: _RTE-PANE.TITLE-U ( pane -- a ) 168 + ;
: _RTE-PANE.RESERVED ( pane -- a ) 176 + ;
184 CONSTANT RTE-PANE-SIZE
: RTE-PANE-BYTES ( -- bytes ) RTE-PANE-SIZE ;

1 CONSTANT RTE-INSTRUMENT-READOUT
2 CONSTANT RTE-INSTRUMENT-METER
3 CONSTANT RTE-INSTRUMENT-STATUS
4 CONSTANT RTE-INSTRUMENT-WAVEFORM
\ PLOT draws a same-candidate SERIES as WAVEFORM does: SERIES-ID, MINIMUM
\ and MAXIMUM, COLOR-A the line, COLOR-B the fill and OPTIONS its flags.
5 CONSTANT RTE-INSTRUMENT-PLOT
\ POLYLINE is straight segments: COLOR-A its color, VALUE its stroke as a
\ positive UNORM32 fraction of the smaller side of its rectangle, OPTIONS
\ its path flags, and UNIT-A/UNIT-U, in place of a unit, its points: at
\ least two pairs of native cells, x then y, each a UNORM32 relative to the
\ rectangle.
6 CONSTANT RTE-INSTRUMENT-POLYLINE
1 CONSTANT RTE-WAVEFORM-ZERO-LINE
1 CONSTANT RTE-PLOT-FILL
2 CONSTANT RTE-PLOT-POINTS
1 CONSTANT RTE-POLYLINE-CLOSED

0 CONSTANT RTE-READOUT-INTEGER
1 CONSTANT RTE-READOUT-FIXED
2 CONSTANT RTE-READOUT-PERCENT

0 CONSTANT RTE-METER-HORIZONTAL
1 CONSTANT RTE-METER-VERTICAL
1 CONSTANT RTE-METER-SHOW-VALUE

0 CONSTANT RTE-STATUS-CIRCLE
1 CONSTANT RTE-STATUS-SQUARE
2 CONSTANT RTE-STATUS-DIAMOND

\ Geometry is in signed root-local cells.  UNIT is borrowed only for the
\ dynamic extent of validation or INSTRUMENT-DEFINE.  FORMATTED-BYTES is the
\ exact complete READOUT length (number, punctuation, percent marker, and unit
\ once), not a retained string or a terminal allocation request.
: _RTE-INSTRUMENT.OWNER       ( instrument -- a )        ;
: _RTE-INSTRUMENT.GENERATION  ( instrument -- a )    8 + ;
: _RTE-INSTRUMENT.ID          ( instrument -- a )   16 + ;
: _RTE-INSTRUMENT.KIND        ( instrument -- a )   24 + ;
: _RTE-INSTRUMENT.VISIBLE     ( instrument -- a )   32 + ;
: _RTE-INSTRUMENT.Z           ( instrument -- a )   40 + ;
: _RTE-INSTRUMENT.REGION      ( instrument -- a )   48 + ;
: _RTE-INSTRUMENT.PARENT      ( instrument -- a )   56 + ;
: _RTE-INSTRUMENT.ROW         ( instrument -- a )   64 + ;
: _RTE-INSTRUMENT.COL         ( instrument -- a )   72 + ;
: _RTE-INSTRUMENT.HEIGHT      ( instrument -- a )   80 + ;
: _RTE-INSTRUMENT.WIDTH       ( instrument -- a )   88 + ;
: _RTE-INSTRUMENT.ROOT-HEIGHT ( instrument -- a )   96 + ;
: _RTE-INSTRUMENT.ROOT-WIDTH  ( instrument -- a )  104 + ;
: _RTE-INSTRUMENT.COLOR-A     ( instrument -- a )  112 + ;
: _RTE-INSTRUMENT.COLOR-B     ( instrument -- a )  120 + ;
: _RTE-INSTRUMENT.MODE        ( instrument -- a )  128 + ;
: _RTE-INSTRUMENT.OPTIONS     ( instrument -- a )  136 + ;
: _RTE-INSTRUMENT.MINIMUM     ( instrument -- a )  144 + ;
: _RTE-INSTRUMENT.MAXIMUM     ( instrument -- a )  152 + ;
: _RTE-INSTRUMENT.VALUE       ( instrument -- a )  160 + ;
: _RTE-INSTRUMENT.SCALE       ( instrument -- a )  168 + ;
: _RTE-INSTRUMENT.UNIT-A      ( instrument -- a )  176 + ;
: _RTE-INSTRUMENT.UNIT-U      ( instrument -- a )  184 + ;
: _RTE-INSTRUMENT.FORMATTED-U ( instrument -- a )  192 + ;
: _RTE-INSTRUMENT.RESERVED    ( instrument -- a )  200 + ;
: _RTE-INSTRUMENT.SERIES-ID   ( instrument -- a )  208 + ;

216 CONSTANT RTE-INSTRUMENT-SIZE

: RTE-INSTRUMENT-BYTES  ( -- bytes )  RTE-INSTRUMENT-SIZE ;

\ One optional hybrid family plan carries positive, caller-bounded banks of
\ renderer-neutral regions and the same strict descriptors.  Regions are
\ sorted by native retained identity; items are sorted by object identity and
\ canonically grouped by region so both banks need only one validation pass.
: _RTE-IP.OWNER         ( plan -- a )        ;
: _RTE-IP.GENERATION    ( plan -- a )    8 + ;
: _RTE-IP.SURFACE-COLS  ( plan -- a )   16 + ;
: _RTE-IP.SURFACE-ROWS  ( plan -- a )   24 + ;
: _RTE-IP.REGIONS-A     ( plan -- a )   32 + ;
: _RTE-IP.REGIONS-U     ( plan -- a )   40 + ;
: _RTE-IP.ITEMS-A       ( plan -- a )   48 + ;
: _RTE-IP.ITEMS-U       ( plan -- a )   56 + ;
: _RTE-IP.RESERVED      ( plan -- a )   64 + ;

72 CONSTANT RTE-INSTRUMENT-PLAN-SIZE

1 CONSTANT RTE-REGION-VISIBLE
2 CONSTANT RTE-REGION-CLIPPED
\ A modal region is a modal scope: the controls beneath its barrier are
\ inactive while it is visible.  It needs RTE-F-DIALOGS, which only a family
\ batch's catalog charges, so only a catalog row may be modal.
4 CONSTANT RTE-REGION-MODAL
8 CONSTANT RTE-REGION-GROUND
RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-MODAL OR RTE-REGION-GROUND OR
    CONSTANT _RTE-REGION-FLAG-MASK

: _RTE-IR.ID          ( region -- a )       ;
: _RTE-IR.X           ( region -- a )   8 + ;
: _RTE-IR.Y           ( region -- a )  16 + ;
: _RTE-IR.COLS        ( region -- a )  24 + ;
: _RTE-IR.ROWS        ( region -- a )  32 + ;
: _RTE-IR.CLIP-X      ( region -- a )  40 + ;
: _RTE-IR.CLIP-Y      ( region -- a )  48 + ;
: _RTE-IR.CLIP-COLS   ( region -- a )  56 + ;
: _RTE-IR.CLIP-ROWS   ( region -- a )  64 + ;
: _RTE-IR.Z           ( region -- a )  72 + ;
: _RTE-IR.FLAGS       ( region -- a )  80 + ;
: _RTE-IR.RESERVED    ( region -- a )  88 + ;

96 CONSTANT RTE-INSTRUMENT-REGION-SIZE

: RTE-INSTRUMENT-PLAN-BYTES  ( -- bytes )
    RTE-INSTRUMENT-PLAN-SIZE ;
: RTE-INSTRUMENT-REGION-BYTES  ( -- bytes )
    RTE-INSTRUMENT-REGION-SIZE ;
: RTE-INSTRUMENT-PLAN-ITEM-BYTES  ( -- bytes )
    RTE-INSTRUMENT-SIZE ;

\ Renderer-neutral semantic CONTROL vocabulary.  These values describe
\ meaning above any terminal protocol; a concrete bridge maps each admitted
\ kind and state bit explicitly.  TEXT_AREA, TEXT_GRID, TABSET, TAB,
\ ITEM_VIEW, and DOCUMENT extend the existing CONTROL family and are gated by
\ RTE-F-CONTROL-COLLECTIONS, ITEM_VIEW also by RTE-F-CONTROL-ITEMS, and
\ DOCUMENT also by RTE-F-CONTROL-DOCUMENTS; they are not a second operation
\ family.  DIALOG and BUTTON are gated by RTE-F-DIALOGS.
1 CONSTANT RTE-CONTROL-MENU-BAR
2 CONSTANT RTE-CONTROL-MENU
3 CONSTANT RTE-CONTROL-MENU-ITEM
4 CONSTANT RTE-CONTROL-MENU-SEPARATOR
5 CONSTANT RTE-CONTROL-TEXT-AREA
6 CONSTANT RTE-CONTROL-TEXT-GRID
7 CONSTANT RTE-CONTROL-TABSET
8 CONSTANT RTE-CONTROL-TAB
9 CONSTANT RTE-CONTROL-ITEM-VIEW
10 CONSTANT RTE-CONTROL-TASKBAR
11 CONSTANT RTE-CONTROL-TASK
12 CONSTANT RTE-CONTROL-LAUNCHER
13 CONSTANT RTE-CONTROL-FIELD
14 CONSTANT RTE-CONTROL-DOCUMENT
15 CONSTANT RTE-CONTROL-DIALOG
16 CONSTANT RTE-CONTROL-BUTTON

\ Input intents a renderer may report against one retained control.  The
\ values are the APT-1 CONTROL_EVENT kinds, so a transport passes them
\ through unchanged.
1 CONSTANT RTE-INTENT-ACTIVATE
2 CONSTANT RTE-INTENT-PLACE
3 CONSTANT RTE-INTENT-EXTEND
4 CONSTANT RTE-INTENT-SCROLL
5 CONSTANT RTE-INTENT-FOLLOW
6 CONSTANT RTE-INTENT-SELECT
7 CONSTANT RTE-INTENT-OPEN
8 CONSTANT RTE-INTENT-EXPAND
9 CONSTANT RTE-INTENT-COLLAPSE
10 CONSTANT RTE-INTENT-CHECK
11 CONSTANT RTE-INTENT-ADJUST

1  CONSTANT RTE-CONTROL-VISIBLE
2  CONSTANT RTE-CONTROL-ENABLED
4  CONSTANT RTE-CONTROL-OPEN
8  CONSTANT RTE-CONTROL-SELECTED
16 CONSTANT RTE-CONTROL-CHECKED
32 CONSTANT RTE-CONTROL-MINIMIZED
0x3F CONSTANT _RTE-CONTROL-STATE-MASK
RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR
    RTE-CONTROL-OPEN OR RTE-CONTROL-SELECTED OR
    CONSTANT _RTE-CONTROL-MENU-STATE-MASK
RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR
    RTE-CONTROL-SELECTED OR RTE-CONTROL-CHECKED OR
    CONSTANT _RTE-CONTROL-ITEM-STATE-MASK
RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR
    RTE-CONTROL-SELECTED OR
    CONSTANT _RTE-CONTROL-COLLECTION-STATE-MASK
RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR
    CONSTANT _RTE-CONTROL-TABSET-STATE-MASK

\ A semantic control is one call-borrowed renderer-neutral value record.
\ Geometry is expressed in integer cells relative to the projection root.
\ LABEL, SHORTCUT, and CONTENT are borrowed only for the dynamic extent of a
\ CONTROL or hybrid preflight, definition, or replacement call; the facade
\ retains no pointer.  CONTENT is one canonical renderer-neutral binary value.
\ CONTENT-ITEMS and CONTENT-UTF8 are its already-derived quota aggregates,
\ CONTENT-RUNS its total style runs, and CONTENT-FIELDS an item view's total
\ fields or a document's total containers.  With an item view's column count
\ from its ITM1 header, they fix CONTENT-U exactly.  They are not capacities
\ or a parallel item representation.
: _RTE-CONTROL.OWNER       ( control -- a )        ;
: _RTE-CONTROL.GENERATION  ( control -- a )    8 + ;
: _RTE-CONTROL.ID          ( control -- a )   16 + ;
: _RTE-CONTROL.KIND        ( control -- a )   24 + ;
: _RTE-CONTROL.STATE       ( control -- a )   32 + ;
: _RTE-CONTROL.Z           ( control -- a )   40 + ;
: _RTE-CONTROL.REGION      ( control -- a )   48 + ;
: _RTE-CONTROL.PARENT      ( control -- a )   56 + ;
: _RTE-CONTROL.ORDER       ( control -- a )   64 + ;
: _RTE-CONTROL.ROW         ( control -- a )   72 + ;
: _RTE-CONTROL.COL         ( control -- a )   80 + ;
: _RTE-CONTROL.HEIGHT      ( control -- a )   88 + ;
: _RTE-CONTROL.WIDTH       ( control -- a )   96 + ;
: _RTE-CONTROL.ROOT-HEIGHT ( control -- a )  104 + ;
: _RTE-CONTROL.ROOT-WIDTH  ( control -- a )  112 + ;
: _RTE-CONTROL.LABEL-A     ( control -- a )  120 + ;
: _RTE-CONTROL.LABEL-U     ( control -- a )  128 + ;
: _RTE-CONTROL.SHORTCUT-A  ( control -- a )  136 + ;
: _RTE-CONTROL.SHORTCUT-U  ( control -- a )  144 + ;
: _RTE-CONTROL.CONTENT-A   ( control -- a )  152 + ;
: _RTE-CONTROL.CONTENT-U   ( control -- a )  160 + ;
: _RTE-CONTROL.CONTENT-ITEMS ( control -- a ) 168 + ;
: _RTE-CONTROL.CONTENT-UTF8  ( control -- a ) 176 + ;
: _RTE-CONTROL.CONTENT-RUNS ( control -- a ) 184 + ;
: _RTE-CONTROL.CONTENT-FIELDS ( control -- a ) 192 + ;

200 CONSTANT RTE-CONTROL-SIZE

: RTE-CONTROL-BYTES  ( -- bytes )  RTE-CONTROL-SIZE ;

\ One CONTROL plan describes an initial/full-replacement root REGION_DEFINE
\ followed by a positive, caller-bounded bank of CONTROL_DEFINE operations.
\ Item payload is borrowed through each 200-byte item record.  The preflight
\ callback receives only the checked scalar aggregates derived by the neutral
\ plan's sole item-bank pass.  Callback stack: plan count variable-bytes,
\ aligned-variable-bytes, max-item-variable-bytes, last-id,
\ collection-controls, item-view-controls, semantic-items, utf8-bytes, field-controls,
\ document-controls, context -- status.
\ It may inspect already-validated header scalars but must not traverse the
\ plan's ITEMS-A/ITEMS-U bank.
: _RTE-CP.OWNER        ( plan -- a )        ;
: _RTE-CP.GENERATION   ( plan -- a )    8 + ;
: _RTE-CP.SURFACE-COLS ( plan -- a )   16 + ;
: _RTE-CP.SURFACE-ROWS ( plan -- a )   24 + ;
: _RTE-CP.REGION-ID    ( plan -- a )   32 + ;
: _RTE-CP.REGION-X     ( plan -- a )   40 + ;
: _RTE-CP.REGION-Y     ( plan -- a )   48 + ;
: _RTE-CP.REGION-COLS  ( plan -- a )   56 + ;
: _RTE-CP.REGION-ROWS  ( plan -- a )   64 + ;
: _RTE-CP.CLIP-X       ( plan -- a )   72 + ;
: _RTE-CP.CLIP-Y       ( plan -- a )   80 + ;
: _RTE-CP.CLIP-COLS    ( plan -- a )   88 + ;
: _RTE-CP.CLIP-ROWS    ( plan -- a )   96 + ;
: _RTE-CP.REGION-Z     ( plan -- a )  104 + ;
: _RTE-CP.REGION-FLAGS ( plan -- a )  112 + ;
: _RTE-CP.ITEMS-A      ( plan -- a )  120 + ;
: _RTE-CP.ITEMS-U      ( plan -- a )  128 + ;
: _RTE-CP.RESERVED     ( plan -- a )  136 + ;

144 CONSTANT RTE-CONTROL-PLAN-SIZE

: RTE-CONTROL-PLAN-BYTES  ( -- bytes )  RTE-CONTROL-PLAN-SIZE ;

: RTE-CONTROL-PLAN-ITEM-BYTES  ( -- bytes )  RTE-CONTROL-SIZE ;

\ Static definitions share the ordinary root region and own a distinct bank.
: _RTE-SP.OWNER        ( plan -- a )        ;
: _RTE-SP.GENERATION   ( plan -- a )    8 + ;
: _RTE-SP.SURFACE-COLS ( plan -- a )   16 + ;
: _RTE-SP.SURFACE-ROWS ( plan -- a )   24 + ;
: _RTE-SP.REGION-ID    ( plan -- a )   32 + ;
: _RTE-SP.REGION-X     ( plan -- a )   40 + ;
: _RTE-SP.REGION-Y     ( plan -- a )   48 + ;
: _RTE-SP.REGION-COLS  ( plan -- a )   56 + ;
: _RTE-SP.REGION-ROWS  ( plan -- a )   64 + ;
: _RTE-SP.CLIP-X       ( plan -- a )   72 + ;
: _RTE-SP.CLIP-Y       ( plan -- a )   80 + ;
: _RTE-SP.CLIP-COLS    ( plan -- a )   88 + ;
: _RTE-SP.CLIP-ROWS    ( plan -- a )   96 + ;
: _RTE-SP.REGION-Z     ( plan -- a )  104 + ;
: _RTE-SP.REGION-FLAGS ( plan -- a )  112 + ;
: _RTE-SP.ITEMS-A      ( plan -- a )  120 + ;
: _RTE-SP.ITEMS-U      ( plan -- a )  128 + ;
: _RTE-SP.RESERVED     ( plan -- a )  136 + ;

144 CONSTANT RTE-STATIC-PLAN-SIZE

: RTE-STATIC-PLAN-BYTES  ( -- bytes )  RTE-STATIC-PLAN-SIZE ;

: RTE-STATIC-PLAN-ITEM-BYTES  ( -- bytes )  RTE-STATIC-SIZE ;

\ One complete hybrid plan joins the optional CONTROL, INSTRUMENT, STATIC,
\ and residual GLYPH-RUN families under one owner, generation, surface, and
\ root region.  Its positive attempt token, authoritative source generation,
\ and ordinary painted-surface generation bind this derived projection to the
\ exact lifecycle selection it represents.  A missing family is represented
\ only by its canonical zero fields; at least one family must be present.
\ Residual text references are parallel pointer-free (offset,length) records
\ over one dense copied-text span.  Every source address is borrowed only
\ through RTE-HYBRID-PREFLIGHT.  On exact success that call copies the
\ provider-admitted fixed summary into caller-owned admission storage.  The
\ provider may prove either a future OWNER_OPEN or a full replacement within
\ that exact open owner's existing reservation; the caller must ignore the
\ admission storage after every other status.
\ Complete immutable SERIES history; CHUNK-SAMPLES bounds frames without
\ changing the authored sample count, values, or timestamp spacing.
0 CONSTANT RTE-SERIES-EXPLICIT
1 CONSTANT RTE-SERIES-UNIFORM
: _RTE-SERIES.OWNER ( series -- a )  ;
: _RTE-SERIES.GENERATION ( series -- a ) 8 + ;
: _RTE-SERIES.ID ( series -- a ) 16 + ;
: _RTE-SERIES.CAPACITY ( series -- a ) 24 + ;
: _RTE-SERIES.MODE ( series -- a ) 32 + ;
: _RTE-SERIES.INTERVAL-US ( series -- a ) 40 + ;
: _RTE-SERIES.FIRST-US ( series -- a ) 48 + ;
: _RTE-SERIES.SAMPLES-A ( series -- a ) 56 + ;
: _RTE-SERIES.SAMPLES-U ( series -- a ) 64 + ;
: _RTE-SERIES.CHUNK-SAMPLES ( series -- a ) 72 + ;
: _RTE-SERIES.RESERVED ( series -- a ) 80 + ;
88 CONSTANT RTE-SERIES-SIZE
: RTE-SERIES-BYTES ( -- bytes ) RTE-SERIES-SIZE ;
: _RTE-SRP.OWNER ( plan -- a )  ;
: _RTE-SRP.GENERATION ( plan -- a ) 8 + ;
: _RTE-SRP.SURFACE-COLS ( plan -- a ) 16 + ;
: _RTE-SRP.SURFACE-ROWS ( plan -- a ) 24 + ;
: _RTE-SRP.ITEMS-A ( plan -- a ) 32 + ;
: _RTE-SRP.ITEMS-U ( plan -- a ) 40 + ;
48 CONSTANT RTE-SERIES-PLAN-SIZE
: RTE-SERIES-PLAN-BYTES ( -- bytes ) RTE-SERIES-PLAN-SIZE ;

: _RTE-HP.ATTEMPT          ( hybrid -- a )      ;
: _RTE-HP.SOURCE-GENERATION ( hybrid -- a )  8 + ;
: _RTE-HP.SURFACE-GENERATION ( hybrid -- a ) 16 + ;
: _RTE-HP.CONTROL-PLAN     ( hybrid -- a ) 24 + ;
: _RTE-HP.GLYPH-PLAN       ( hybrid -- a ) 32 + ;
: _RTE-HP.GLYPH-REFS-A     ( hybrid -- a ) 40 + ;
: _RTE-HP.GLYPH-REFS-U     ( hybrid -- a ) 48 + ;
: _RTE-HP.GLYPH-TEXT-A     ( hybrid -- a ) 56 + ;
: _RTE-HP.GLYPH-TEXT-U     ( hybrid -- a ) 64 + ;
: _RTE-HP.CONTROL-BYTES-A  ( hybrid -- a ) 72 + ;
: _RTE-HP.CONTROL-BYTES-U  ( hybrid -- a ) 80 + ;
: _RTE-HP.INSTRUMENT-PLAN  ( hybrid -- a ) 88 + ;
: _RTE-HP.INSTRUMENT-BYTES-A ( hybrid -- a ) 96 + ;
: _RTE-HP.INSTRUMENT-BYTES-U ( hybrid -- a ) 104 + ;
: _RTE-HP.RESERVED         ( hybrid -- a ) 112 + ;

: _RTE-HP.STATIC-PLAN ( hybrid -- a ) 120 + ;
: _RTE-HP.STATIC-BYTES-A ( hybrid -- a ) 128 + ;
: _RTE-HP.STATIC-BYTES-U ( hybrid -- a ) 136 + ;
: _RTE-HP.SERIES-PLAN ( hybrid -- a ) 144 + ;
: _RTE-HP.SERIES-SAMPLES-A ( hybrid -- a ) 152 + ;
: _RTE-HP.SERIES-SAMPLES-U ( hybrid -- a ) 160 + ;

168 CONSTANT RTE-HYBRID-PLAN-SIZE
16 CONSTANT RTE-HYBRID-TEXT-REF-SIZE

: RTE-HYBRID-PLAN-BYTES  ( -- bytes )  RTE-HYBRID-PLAN-SIZE ;
: RTE-HYBRID-TEXT-REF-BYTES  ( -- bytes )
    RTE-HYBRID-TEXT-REF-SIZE ;

: _RTE-HTR.OFFSET  ( ref -- a )      ;
: _RTE-HTR.BYTES   ( ref -- a )  8 + ;

\ The neutral layer creates this call-borrowed checked summary only after its
\ sole traversal of every present caller bank.  A provider may validate these
\ fixed scalars and negotiated arithmetic, but must not revisit a plan, item,
\ reference, or text bank.  Instrument UNIT-BYTES and UNIT-ALIGNED are the
\ exact raw total and the sum of per-operation 8-byte-aligned totals of the
\ spans kept where a unit is, a line's points among them; UNIT-MAX is the
\ longest unit text.  FORMATTED-BYTES and FORMATTED-MAX
\ are the exact retained formatted-text total and largest one-readout need.
\ LAST fields are identity high-water, never quota.
: _RTE-HA.OWNER          ( summary -- a )       ;
: _RTE-HA.GENERATION     ( summary -- a )   8 + ;
: _RTE-HA.SURFACE-COLS   ( summary -- a )  16 + ;
: _RTE-HA.SURFACE-ROWS   ( summary -- a )  24 + ;
: _RTE-HA.REGION-ID      ( summary -- a )  32 + ;
: _RTE-HA.REGION-X       ( summary -- a )  40 + ;
: _RTE-HA.REGION-Y       ( summary -- a )  48 + ;
: _RTE-HA.REGION-COLS    ( summary -- a )  56 + ;
: _RTE-HA.REGION-ROWS    ( summary -- a )  64 + ;
: _RTE-HA.CLIP-X          ( summary -- a )  72 + ;
: _RTE-HA.CLIP-Y          ( summary -- a )  80 + ;
: _RTE-HA.CLIP-COLS       ( summary -- a )  88 + ;
: _RTE-HA.CLIP-ROWS       ( summary -- a )  96 + ;
: _RTE-HA.REGION-Z        ( summary -- a ) 104 + ;
: _RTE-HA.REGION-FLAGS    ( summary -- a ) 112 + ;
: _RTE-HA.CONTROL-COUNT   ( summary -- a ) 120 + ;
: _RTE-HA.CONTROL-BYTES   ( summary -- a ) 128 + ;
: _RTE-HA.CONTROL-ALIGNED ( summary -- a ) 136 + ;
: _RTE-HA.CONTROL-MAX     ( summary -- a ) 144 + ;
: _RTE-HA.CONTROL-LAST    ( summary -- a ) 152 + ;
: _RTE-HA.CONTROL-COLLECTIONS ( summary -- a ) 160 + ;
: _RTE-HA.CONTROL-ITEMS   ( summary -- a ) 168 + ;
: _RTE-HA.CONTROL-UTF8    ( summary -- a ) 176 + ;
: _RTE-HA.GLYPH-COUNT     ( summary -- a ) 184 + ;
: _RTE-HA.GLYPH-TEXT      ( summary -- a ) 192 + ;
: _RTE-HA.GLYPH-ALIGNED   ( summary -- a ) 200 + ;
: _RTE-HA.GLYPH-MAX       ( summary -- a ) 208 + ;
: _RTE-HA.GLYPH-LAST      ( summary -- a ) 216 + ;
: _RTE-HA.INSTRUMENT-REGION-COUNT ( summary -- a ) 224 + ;
: _RTE-HA.INSTRUMENT-COUNT ( summary -- a ) 232 + ;
: _RTE-HA.READOUT-COUNT   ( summary -- a ) 240 + ;
: _RTE-HA.METER-COUNT     ( summary -- a ) 248 + ;
: _RTE-HA.STATUS-COUNT    ( summary -- a ) 256 + ;
: _RTE-HA.INSTRUMENT-UNIT-BYTES ( summary -- a ) 264 + ;
: _RTE-HA.INSTRUMENT-UNIT-ALIGNED ( summary -- a ) 272 + ;
: _RTE-HA.INSTRUMENT-UNIT-MAX ( summary -- a ) 280 + ;
: _RTE-HA.INSTRUMENT-FORMATTED-BYTES ( summary -- a ) 288 + ;
: _RTE-HA.INSTRUMENT-FORMATTED-MAX ( summary -- a ) 296 + ;
: _RTE-HA.INSTRUMENT-LAST ( summary -- a ) 304 + ;
: _RTE-HA.CONTROL-ITEM-VIEWS ( summary -- a ) 312 + ;

: _RTE-HA.STATIC-COUNT       ( summary -- a ) 320 + ;
: _RTE-HA.STATIC-TEXT        ( summary -- a ) 328 + ;
: _RTE-HA.STATIC-ALIGNED     ( summary -- a ) 336 + ;
: _RTE-HA.STATIC-MAX         ( summary -- a ) 344 + ;
: _RTE-HA.STATIC-LAST        ( summary -- a ) 352 + ;
: _RTE-HA.STATIC-COPY        ( summary -- a ) 360 + ;
: _RTE-HA.STATIC-OPS         ( summary -- a ) 368 + ;

: _RTE-HA.FIELD-CONTROLS     ( summary -- a ) 376 + ;
: _RTE-HA.SERIES-COUNT       ( summary -- a ) 384 + ;
: _RTE-HA.SERIES-LAST        ( summary -- a ) 392 + ;
: _RTE-HA.SERIES-SLOTS       ( summary -- a ) 400 + ;
: _RTE-HA.SERIES-HISTORY-MAX ( summary -- a ) 408 + ;
: _RTE-HA.SERIES-SAMPLE-BYTES ( summary -- a ) 416 + ;
: _RTE-HA.SERIES-CHUNKS      ( summary -- a ) 424 + ;
: _RTE-HA.SERIES-CHUNK-SAMPLES-MAX ( summary -- a ) 432 + ;
: _RTE-HA.SERIES-CHUNK-BYTES-MAX ( summary -- a ) 440 + ;
: _RTE-HA.WAVEFORM-COUNT     ( summary -- a ) 448 + ;
\ How many of STATIC-COUNT are IMAGE statics.  STATIC-COPY, -TEXT, -ALIGNED
\ and -MAX describe the status fields; a provider sizes images itself.
: _RTE-HA.STATIC-IMAGES      ( summary -- a ) 456 + ;
: _RTE-HA.DOCUMENT-CONTROLS  ( summary -- a ) 464 + ;
\ PLOT and POLYLINE instruments, the points of every line, and the most
\ points in one line: the owner's path-point need and the terminal's limit.
: _RTE-HA.PLOT-COUNT         ( summary -- a ) 472 + ;
: _RTE-HA.POLYLINE-COUNT     ( summary -- a ) 480 + ;
: _RTE-HA.PATH-POINTS        ( summary -- a ) 488 + ;
: _RTE-HA.PATH-POINTS-MAX    ( summary -- a ) 496 + ;
\ How many of STATIC-COUNT are SCROLLBAR and DIVIDER chrome statics.
: _RTE-HA.STATIC-SCROLLBARS  ( summary -- a ) 504 + ;
: _RTE-HA.STATIC-DIVIDERS    ( summary -- a ) 512 + ;

520 CONSTANT RTE-HYBRID-ADMISSION-SIZE

: RTE-HYBRID-ADMISSION-BYTES  ( -- bytes )
    RTE-HYBRID-ADMISSION-SIZE ;

: _RTE-SPAN?  ( a u -- flag )
    OVER 0<> OVER 0> AND 0= IF 2DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RTE-BYTE-SPAN?  ( a u -- flag )
    OVER 0<> OVER 0> AND 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RTE-BOOL?  ( x -- flag )
    DUP 0= SWAP -1 = OR ;

: _RTE-U16?  ( u -- flag )
    DUP 0< IF DROP 0 EXIT THEN
    0xFFFF U> 0= ;

: _RTE-U32?  ( u -- flag )
    DUP 0< IF DROP 0 EXIT THEN
    0xFFFFFFFF U> 0= ;

: _RTE-I32?  ( n -- flag )
    DUP -2147483648 < IF DROP 0 EXIT THEN
    2147483647 > 0= ;

0x006F CONSTANT _RTE-GLYPH-RUN-ATTR-MASK

: _RTE-GLYPH-RUN-ATTRS?  ( attrs -- flag )
    DUP 0< IF DROP 0 EXIT THEN
    DUP 0xFFFF U> IF DROP 0 EXIT THEN
    _RTE-GLYPH-RUN-ATTR-MASK INVERT AND 0= ;

: _RTE-UADD?  ( a b -- sum flag )
    OVER + DUP ROT U< 0= ;

: _RTE-UMUL?  ( a b -- product flag )
    UM* DUP IF 2DROP 0 0 EXIT THEN DROP -1 ;

: _RTE-POSITIVE-EXACT?  ( value feature-present? -- flag )
    IF 0<> ELSE 0= THEN ;

\ Hybrid admission writes the GLYPH-RUN, CONTROL, INSTRUMENT, and STATIC validator
\ scratch as well as its own checked summary.  Keep the whole mutable range
\ explicit so every caller-owned span can be rejected before any of that
\ scratch is touched.
CREATE _RTE-HPV-OWNED-START

VARIABLE _RTE-SADD-A
VARIABLE _RTE-SADD-B
VARIABLE _RTE-SADD-SUM

\ Return the signed sum only when native-cell addition is exact.  Keep the
\ scratch off the return stack because plan validation calls this from a DO
\ loop, whose return-stack state belongs to the loop counter.
: _RTE-SADD?  ( a b -- sum flag )
    _RTE-SADD-B ! _RTE-SADD-A !
    _RTE-SADD-A @ _RTE-SADD-B @ + _RTE-SADD-SUM !
    _RTE-SADD-A @ _RTE-SADD-SUM @ XOR
    _RTE-SADD-B @ _RTE-SADD-SUM @ XOR AND 0< IF
        0 0 EXIT
    THEN
    _RTE-SADD-SUM @ -1 ;

VARIABLE _RTE-RV-X
VARIABLE _RTE-RV-Y
VARIABLE _RTE-RV-COLS
VARIABLE _RTE-RV-ROWS
VARIABLE _RTE-RV-CLIP-X
VARIABLE _RTE-RV-CLIP-Y
VARIABLE _RTE-RV-CLIP-COLS
VARIABLE _RTE-RV-CLIP-ROWS
VARIABLE _RTE-RV-FLAGS
VARIABLE _RTE-RV-SURFACE-COLS
VARIABLE _RTE-RV-SURFACE-ROWS
VARIABLE _RTE-RV-X-END
VARIABLE _RTE-RV-Y-END
VARIABLE _RTE-RV-CLIP-X-END
VARIABLE _RTE-RV-CLIP-Y-END

: _RTE-RV-FINISH  ( flag -- flag )
    0 _RTE-RV-X ! 0 _RTE-RV-Y !
    0 _RTE-RV-COLS ! 0 _RTE-RV-ROWS !
    0 _RTE-RV-CLIP-X ! 0 _RTE-RV-CLIP-Y !
    0 _RTE-RV-CLIP-COLS ! 0 _RTE-RV-CLIP-ROWS !
    0 _RTE-RV-FLAGS !
    0 _RTE-RV-SURFACE-COLS ! 0 _RTE-RV-SURFACE-ROWS !
    0 _RTE-RV-X-END ! 0 _RTE-RV-Y-END !
    0 _RTE-RV-CLIP-X-END ! 0 _RTE-RV-CLIP-Y-END ! ;

: _RTE-REGION-GEOMETRY-BODY?  ( -- flag )
    _RTE-RV-SURFACE-COLS @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-RV-SURFACE-ROWS @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-RV-X @ _RTE-I32? 0= _RTE-RV-Y @ _RTE-I32? 0= OR IF
        0 EXIT
    THEN
    _RTE-RV-COLS @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-RV-ROWS @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-RV-CLIP-X @ _RTE-U32? 0=
    _RTE-RV-CLIP-Y @ _RTE-U32? 0= OR
    _RTE-RV-CLIP-COLS @ _RTE-U32? 0= OR
    _RTE-RV-CLIP-ROWS @ _RTE-U32? 0= OR IF 0 EXIT THEN
    _RTE-RV-FLAGS @ _RTE-REGION-FLAG-MASK INVERT AND IF 0 EXIT THEN

    \ Logical endpoints need only fit the native signed cell.  They may exceed
    \ i32 because a signed i32 origin plus a positive u32 extent is the neutral
    \ geometry being represented, not another i32 coordinate.
    _RTE-RV-X @ _RTE-RV-COLS @ _RTE-SADD? 0= IF DROP 0 EXIT THEN
        _RTE-RV-X-END !
    _RTE-RV-Y @ _RTE-RV-ROWS @ _RTE-SADD? 0= IF DROP 0 EXIT THEN
        _RTE-RV-Y-END !

    _RTE-RV-FLAGS @ RTE-REGION-CLIPPED AND 0= IF
        _RTE-RV-CLIP-X @ _RTE-RV-CLIP-Y @ OR
        _RTE-RV-CLIP-COLS @ OR _RTE-RV-CLIP-ROWS @ OR 0= EXIT
    THEN
    _RTE-RV-CLIP-X @ _RTE-RV-CLIP-Y @ OR
    _RTE-RV-CLIP-COLS @ OR _RTE-RV-CLIP-ROWS @ OR 0= IF -1 EXIT THEN
    _RTE-RV-CLIP-COLS @ 0= _RTE-RV-CLIP-ROWS @ 0= OR IF 0 EXIT THEN

    _RTE-RV-CLIP-X @ _RTE-RV-CLIP-COLS @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-RV-CLIP-X-END !
    _RTE-RV-SURFACE-COLS @ U> IF 0 EXIT THEN
    _RTE-RV-CLIP-Y @ _RTE-RV-CLIP-ROWS @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-RV-CLIP-Y-END !
    _RTE-RV-SURFACE-ROWS @ U> IF 0 EXIT THEN

    _RTE-RV-CLIP-X @ _RTE-RV-X @ < IF 0 EXIT THEN
    _RTE-RV-CLIP-X-END @ _RTE-RV-X-END @ > IF 0 EXIT THEN
    _RTE-RV-CLIP-Y @ _RTE-RV-Y @ < IF 0 EXIT THEN
    _RTE-RV-CLIP-Y-END @ _RTE-RV-Y-END @ > IF 0 EXIT THEN
    -1 ;

: _RTE-REGION-GEOMETRY?
    ( x y cols rows clip-x clip-y clip-cols clip-rows flags surface-cols surface-rows -- flag )
    _RTE-RV-SURFACE-ROWS ! _RTE-RV-SURFACE-COLS ! _RTE-RV-FLAGS !
    _RTE-RV-CLIP-ROWS ! _RTE-RV-CLIP-COLS !
    _RTE-RV-CLIP-Y ! _RTE-RV-CLIP-X !
    _RTE-RV-ROWS ! _RTE-RV-COLS ! _RTE-RV-Y ! _RTE-RV-X !
    _RTE-REGION-GEOMETRY-BODY? _RTE-RV-FINISH ;

VARIABLE _RTE-LPV-PLAN
VARIABLE _RTE-LPV-ITEM
VARIABLE _RTE-LPV-ITEMS-A
VARIABLE _RTE-LPV-ITEMS-U
VARIABLE _RTE-LPV-PRIOR-OBJECT
VARIABLE _RTE-LPV-ROW-END
VARIABLE _RTE-LPV-COL-END

: _RTE-GLYPH-RUN-PLAN-VALID-FINISH  ( flag -- flag )
    0 _RTE-LPV-PLAN !
    0 _RTE-LPV-ITEM !
    0 _RTE-LPV-ITEMS-A !
    0 _RTE-LPV-ITEMS-U !
    0 _RTE-LPV-PRIOR-OBJECT !
    0 _RTE-LPV-ROW-END !
    0 _RTE-LPV-COL-END ! ;

: _RTE-GLYPH-RUN-PLAN-ITEM-GEOMETRY?  ( -- flag )
    _RTE-LPV-ITEM @ _RTE-LPI.HEIGHT @ DUP 0=
        SWAP _RTE-U32? 0= OR IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.WIDTH @ DUP 0=
        SWAP _RTE-U32? 0= OR IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ROOT-HEIGHT @ 0> 0=
    _RTE-LPV-ITEM @ _RTE-LPI.ROOT-WIDTH @ 0> 0= OR IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ROOT-HEIGHT @
        _RTE-LPV-PLAN @ _RTE-LP.REGION-ROWS @ <> IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ROOT-WIDTH @
        _RTE-LPV-PLAN @ _RTE-LP.REGION-COLS @ <> IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ROW @
    _RTE-LPV-ITEM @ _RTE-LPI.HEIGHT @ _RTE-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTE-LPV-ROW-END !
    _RTE-LPV-ITEM @ _RTE-LPI.COL @
    _RTE-LPV-ITEM @ _RTE-LPI.WIDTH @ _RTE-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTE-LPV-COL-END !
    _RTE-LPV-ITEM @ _RTE-LPI.VISIBLE @ IF
        _RTE-LPV-ITEM @ _RTE-LPI.ROW @
            _RTE-LPV-ITEM @ _RTE-LPI.ROOT-HEIGHT @ < 0=
        _RTE-LPV-ROW-END @ 0> 0= OR
        _RTE-LPV-ITEM @ _RTE-LPI.COL @
            _RTE-LPV-ITEM @ _RTE-LPI.ROOT-WIDTH @ < 0= OR
        _RTE-LPV-COL-END @ 0> 0= OR IF 0 EXIT THEN
    THEN
    -1 ;

\ A run's identity, against the one before it.
: _RTE-GLYPH-RUN-PLAN-ITEM-ID?  ( -- flag )
    _RTE-LPV-ITEM @ _RTE-LPI.OBJECT @ DUP 0= IF DROP 0 EXIT THEN
    DUP _RTE-LPV-PRIOR-OBJECT @ U> 0= IF DROP 0 EXIT THEN
    _RTE-LPV-PRIOR-OBJECT ! -1 ;

\ Everything else about a run reads only its other fields and its plan's
\ region size.
: _RTE-GLYPH-RUN-PLAN-ITEM-FIELDS?  ( -- flag )
    _RTE-LPV-ITEM @ _RTE-LPI.PARENT @ IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.VISIBLE @ _RTE-BOOL? 0= IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.FG-RGBA @ 0xFFFFFFFF U> IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.BG-RGBA @ 0xFFFFFFFF U> IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ATTRS @
        _RTE-GLYPH-RUN-ATTRS? 0= IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.TEXT-CAPACITY @ 0< IF 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.RESERVED @ IF 0 EXIT THEN
    _RTE-GLYPH-RUN-PLAN-ITEM-GEOMETRY? ;

: _RTE-GLYPH-RUN-PLAN-ITEM?  ( -- flag )
    _RTE-GLYPH-RUN-PLAN-ITEM-ID? 0= IF 0 EXIT THEN
    _RTE-GLYPH-RUN-PLAN-ITEM-FIELDS? ;

: _RTE-GLYPH-RUN-PLAN-HEADER?  ( -- flag )
    _RTE-LPV-PLAN @ RTE-GLYPH-RUN-PLAN-SIZE _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.OWNER @ 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.GENERATION @ 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.SURFACE-COLS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.SURFACE-ROWS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.REGION-ID @ 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.REGION-Z @ _RTE-I32? 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.RESERVED @ IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.REGION-X @
    _RTE-LPV-PLAN @ _RTE-LP.REGION-Y @
    _RTE-LPV-PLAN @ _RTE-LP.REGION-COLS @
    _RTE-LPV-PLAN @ _RTE-LP.REGION-ROWS @
    _RTE-LPV-PLAN @ _RTE-LP.CLIP-X @
    _RTE-LPV-PLAN @ _RTE-LP.CLIP-Y @
    _RTE-LPV-PLAN @ _RTE-LP.CLIP-COLS @
    _RTE-LPV-PLAN @ _RTE-LP.CLIP-ROWS @
    _RTE-LPV-PLAN @ _RTE-LP.REGION-FLAGS @
    _RTE-LPV-PLAN @ _RTE-LP.SURFACE-COLS @
    _RTE-LPV-PLAN @ _RTE-LP.SURFACE-ROWS @
        _RTE-REGION-GEOMETRY? 0= IF 0 EXIT THEN
    _RTE-LPV-PLAN @ _RTE-LP.ITEMS-A @ _RTE-LPV-ITEMS-A !
    _RTE-LPV-PLAN @ _RTE-LP.ITEMS-U @ _RTE-LPV-ITEMS-U !
    _RTE-LPV-ITEMS-A @ _RTE-LPV-ITEMS-U @ _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-LPV-ITEMS-U @ 0= IF 0 EXIT THEN
    _RTE-LPV-ITEMS-U @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE MOD IF 0 EXIT THEN
    _RTE-LPV-PLAN @ RTE-GLYPH-RUN-PLAN-SIZE
        _RTE-LPV-ITEMS-A @ _RTE-LPV-ITEMS-U @ MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    -1 ;

: _RTE-GLYPH-RUN-PLAN-VALID-BODY  ( -- flag )
    _RTE-GLYPH-RUN-PLAN-HEADER? 0= IF 0 EXIT THEN
    0 _RTE-LPV-PRIOR-OBJECT !
    _RTE-LPV-ITEMS-A @ _RTE-LPV-ITEM !
    _RTE-LPV-ITEMS-U @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE / 0 ?DO
        _RTE-GLYPH-RUN-PLAN-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RTE-LPV-ITEM +!
    LOOP
    -1 ;

: RTE-GLYPH-RUN-PLAN-VALID?  ( plan -- flag )
    _RTE-LPV-PLAN !
    _RTE-GLYPH-RUN-PLAN-VALID-BODY
    _RTE-GLYPH-RUN-PLAN-VALID-FINISH ;

: _RTE-UTF8-CONT?  ( byte -- flag )
    0xC0 AND 0x80 = ;

\ Return the exact byte length of one admitted scalar, or zero.  GLYPH-RUN text
\ additionally excludes the three structural control bytes NUL, LF, and CR.
: _RTE-GLYPH-RUN-UTF8-ONE  ( a u -- bytes|0 )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER C@ DUP 0x80 < IF
        DUP 0= OVER 10 = OR SWAP 13 = OR IF
            2DROP 0 EXIT
        THEN
        2DROP 1 EXIT
    THEN
    DUP 0xC2 0xE0 WITHIN IF
        DROP
        DUP 2 < IF 2DROP 0 EXIT THEN
        OVER 1+ C@ _RTE-UTF8-CONT? IF 2DROP 2 ELSE 2DROP 0 THEN
        EXIT
    THEN
    DUP 0xE0 0xF0 WITHIN IF
        >R
        DUP 3 < IF 2DROP R> DROP 0 EXIT THEN
        OVER 1+ C@
        R@ 0xE0 = IF
            0xA0 0xC0 WITHIN
        ELSE
            R@ 0xED = IF
                0x80 0xA0 WITHIN
            ELSE
                _RTE-UTF8-CONT?
            THEN
        THEN
        2 PICK 2 + C@ _RTE-UTF8-CONT? AND 0= IF
            2DROP R> DROP 0 EXIT
        THEN
        2DROP R> DROP 3 EXIT
    THEN
    DUP 0xF0 0xF5 WITHIN IF
        >R
        DUP 4 < IF 2DROP R> DROP 0 EXIT THEN
        OVER 1+ C@
        R@ 0xF0 = IF
            0x90 0xC0 WITHIN
        ELSE
            R@ 0xF4 = IF
                0x80 0x90 WITHIN
            ELSE
                _RTE-UTF8-CONT?
            THEN
        THEN
        2 PICK 2 + C@ _RTE-UTF8-CONT? AND
        2 PICK 3 + C@ _RTE-UTF8-CONT? AND 0= IF
            2DROP R> DROP 0 EXIT
        THEN
        2DROP R> DROP 4 EXIT
    THEN
    2DROP DROP 0 ;

: _RTE-GLYPH-RUN-TEXT-SPAN?  ( a u -- flag )
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RTE-GLYPH-RUN-TEXT?  ( a u -- flag )
    2DUP _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF 2DROP 0 EXIT THEN
    BEGIN DUP 0> WHILE
        2DUP _RTE-GLYPH-RUN-UTF8-ONE DUP 0= IF
            DROP 2DROP 0 EXIT
        THEN
        /STRING
    REPEAT
    2DROP -1 ;


\ Each field is an independent single-line scalar UTF-8 string.  Validate the
\ complete scalar before reading its continuation bytes for excluded C1 and
\ Unicode line/paragraph separators.
: _RTE-STATIC-TEXT?  ( a u -- flag )
    2DUP _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF 2DROP 0 EXIT THEN
    BEGIN DUP WHILE
        2DUP _RTE-GLYPH-RUN-UTF8-ONE DUP 0= IF
            DROP 2DROP 0 EXIT
        THEN >R
        OVER C@ DUP 32 U< SWAP 127 = OR IF
            2DROP R> DROP 0 EXIT
        THEN
        OVER C@ 0xC2 = IF
            OVER 1+ C@ 0xA0 U< IF 2DROP R> DROP 0 EXIT THEN
        THEN
        OVER C@ 0xE2 = R@ 3 = AND IF
            OVER 1+ C@ 0x80 = IF
                OVER 2 + C@ DUP 0xA8 = SWAP 0xA9 = OR IF
                    2DROP R> DROP 0 EXIT
                THEN
            THEN
        THEN
        R> /STRING
    REPEAT 2DROP -1 ;

: _RTE-STATIC-COMMON?  ( static -- flag )
    DUP _RTE-STATIC.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.ID @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.REGION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.PARENT @ IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.VISIBLE @ _RTE-BOOL? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.Z @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.ROW @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.COL @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.WIDTH @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.ROOT-HEIGHT @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    _RTE-STATIC.ROOT-WIDTH @ DUP 0= IF DROP 0 EXIT THEN _RTE-U32? ;

\ No clip, or one of positive extents inside the static's rectangle.
: _RTE-STATIC-CLIP?  ( static -- flag )
    DUP _RTE-STATIC.CLIP-X @ OVER _RTE-STATIC.CLIP-Y @ OR
    OVER _RTE-STATIC.CLIP-COLS @ OR OVER _RTE-STATIC.CLIP-ROWS @ OR
        0= IF DROP -1 EXIT THEN
    DUP _RTE-STATIC.CLIP-X @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CLIP-Y @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CLIP-COLS @ DUP 0= SWAP _RTE-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CLIP-ROWS @ DUP 0= SWAP _RTE-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CLIP-X @ OVER _RTE-STATIC.CLIP-COLS @ +
        OVER _RTE-STATIC.WIDTH @ U> IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CLIP-Y @ OVER _RTE-STATIC.CLIP-ROWS @ +
        SWAP _RTE-STATIC.HEIGHT @ U> 0= ;

: _RTE-STATIC-UNCLIPPED?  ( static -- flag )
    DUP _RTE-STATIC.CLIP-X @ OVER _RTE-STATIC.CLIP-Y @ OR
    OVER _RTE-STATIC.CLIP-COLS @ OR SWAP _RTE-STATIC.CLIP-ROWS @ OR 0= ;

\ An IMAGE static: any positive height, a committed resource, a fit, an
\ opacity and a backdrop flag, a clip, and no text.
: _RTE-IMAGE-STATIC-FIELDS?  ( static -- flag )
    DUP _RTE-STATIC.HEIGHT @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC-CLIP? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.RESOURCE @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.FIT @ RTE-IMAGE-FIT-COVER U> IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.OPACITY @ 256 U< 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.BACKDROP @ _RTE-BOOL? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-A @ OVER _RTE-STATIC.LABEL-U @ OR
    OVER _RTE-STATIC.VALUE-A @ OR SWAP _RTE-STATIC.VALUE-U @ OR 0= ;

: _RTE-STATUS-FIELD-FIELDS?  ( static -- flag )
    DUP _RTE-STATIC.RESERVED @ IF DROP 0 EXIT THEN
    DUP _RTE-STATIC-UNCLIPPED? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.EMPHASIZED @ _RTE-BOOL? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.HEIGHT @ DUP 1 < SWAP 8 > OR IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SEVERITY @ 5 U< 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-COLS @ OVER _RTE-STATIC.WIDTH @ U> IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-U @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.VALUE-U @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-COLS @ 0= IF
        DUP _RTE-STATIC.LABEL-U @ IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-STATIC.LABEL-COLS @ OVER _RTE-STATIC.WIDTH @ = IF
        DUP _RTE-STATIC.VALUE-U @ IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-STATIC.LABEL-A @ OVER _RTE-STATIC.LABEL-U @
        _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.VALUE-A @ OVER _RTE-STATIC.VALUE-U @
        _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF DROP 0 EXIT THEN
    DROP -1 ;

: _RTE-CHROME-STATIC-COMMON?  ( static -- flag )
    DUP _RTE-STATIC.HEIGHT @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC-UNCLIPPED? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.CHROME-FLAGS @ 3 INVERT AND IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-A @ OVER _RTE-STATIC.LABEL-U @ OR
    OVER _RTE-STATIC.VALUE-A @ OR SWAP _RTE-STATIC.VALUE-U @ OR 0= ;

: _RTE-SCROLLBAR-STATIC-FIELDS?  ( static -- flag )
    DUP _RTE-CHROME-STATIC-COMMON? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-TOTAL @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-OFFSET @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-VISIBLE @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-TOTAL @ 0<>
    OVER _RTE-STATIC.SCROLL-VISIBLE @ 0= AND IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-TOTAL @ OVER _RTE-STATIC.SCROLL-VISIBLE @ U> 0= IF
        _RTE-STATIC.SCROLL-OFFSET @ 0= EXIT
    THEN
    DUP _RTE-STATIC.SCROLL-OFFSET @
    OVER _RTE-STATIC.SCROLL-TOTAL @ ROT _RTE-STATIC.SCROLL-VISIBLE @ -
    U> 0= ;

: _RTE-DIVIDER-STATIC-FIELDS?  ( static -- flag )
    DUP _RTE-CHROME-STATIC-COMMON? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.SCROLL-TOTAL @
    OVER _RTE-STATIC.SCROLL-OFFSET @ OR
    SWAP _RTE-STATIC.SCROLL-VISIBLE @ OR 0= ;

: _RTE-STATIC-FIELDS?  ( static -- flag )
    DUP _RTE-STATIC-COMMON? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.KIND @
    DUP RTE-STATIC-STATUS-FIELD = IF DROP _RTE-STATUS-FIELD-FIELDS? EXIT THEN
    DUP RTE-STATIC-IMAGE = IF DROP _RTE-IMAGE-STATIC-FIELDS? EXIT THEN
    DUP RTE-STATIC-SCROLLBAR = IF DROP _RTE-SCROLLBAR-STATIC-FIELDS? EXIT THEN
    RTE-STATIC-DIVIDER = IF _RTE-DIVIDER-STATIC-FIELDS? EXIT THEN
    DROP 0 ;

: RTE-STATIC-VALID?  ( static -- flag )
    DUP RTE-STATIC-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC-FIELDS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.LABEL-A @ OVER _RTE-STATIC.LABEL-U @
        _RTE-STATIC-TEXT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-STATIC.VALUE-A @ SWAP _RTE-STATIC.VALUE-U @
        _RTE-STATIC-TEXT? ;

VARIABLE _RTE-LG-GLYPH-RUN
VARIABLE _RTE-LG-ROW-END
VARIABLE _RTE-LG-COL-END

: _RTE-LG-FINISH  ( flag -- flag )
    0 _RTE-LG-GLYPH-RUN ! 0 _RTE-LG-ROW-END ! 0 _RTE-LG-COL-END ! ;

: _RTE-GLYPH-RUN-GEOMETRY?  ( glyph run -- flag )
    _RTE-LG-GLYPH-RUN !
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.HEIGHT @ 0<
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.WIDTH @ 0< OR IF
        0 _RTE-LG-FINISH EXIT
    THEN
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROOT-HEIGHT @ 0> 0=
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROOT-WIDTH @ 0> 0= OR IF
        0 _RTE-LG-FINISH EXIT
    THEN
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROW @
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.HEIGHT @ _RTE-SADD? 0= IF
        DROP 0 _RTE-LG-FINISH EXIT
    THEN _RTE-LG-ROW-END !
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.COL @
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.WIDTH @ _RTE-SADD? 0= IF
        DROP 0 _RTE-LG-FINISH EXIT
    THEN _RTE-LG-COL-END !
    _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.VISIBLE @ IF
        _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.HEIGHT @ 0=
        _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.WIDTH @ 0= OR
        _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROW @
            _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROOT-HEIGHT @ < 0= OR
        _RTE-LG-ROW-END @ 0> 0= OR
        _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.COL @
            _RTE-LG-GLYPH-RUN @ _RTE-GLYPH-RUN.ROOT-WIDTH @ < 0= OR
        _RTE-LG-COL-END @ 0> 0= OR IF
            0 _RTE-LG-FINISH EXIT
        THEN
    THEN
    -1 _RTE-LG-FINISH ;

: _RTE-GLYPH-RUN-FIELDS?  ( glyph run -- flag )
    DUP _RTE-GLYPH-RUN.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.OBJECT @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.REGION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.PARENT @ OVER _RTE-GLYPH-RUN.OBJECT @ = IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.VISIBLE @ _RTE-BOOL? 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.FG-RGBA @ 0xFFFFFFFF U> IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.BG-RGBA @ 0xFFFFFFFF U> IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.ATTRS @
        _RTE-GLYPH-RUN-ATTRS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.RESERVED @ IF DROP 0 EXIT THEN
    _RTE-GLYPH-RUN-GEOMETRY? ;

: RTE-GLYPH-RUN-VALID?  ( run -- flag )
    DUP RTE-GLYPH-RUN-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN-FIELDS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-GLYPH-RUN.TEXT-A @ SWAP _RTE-GLYPH-RUN.TEXT-U @
        _RTE-GLYPH-RUN-TEXT? ;

\ CONTROL strings are scalar UTF-8 presentation text.  In addition to the
\ structural bytes excluded from GLYPH-RUNs, every C0 control and DEL is
\ rejected so a semantic label cannot smuggle terminal behavior.
: _RTE-CONTROL-TEXT-SPAN?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

\ CONTENT is renderer-neutral binary data, not presentation text.  Its
\ canonical empty/nonempty pointer rules are nevertheless identical to the
\ scalar string spans above.
: _RTE-CONTROL-CONTENT-SPAN?  ( a u -- flag )
    _RTE-CONTROL-TEXT-SPAN? ;

: _RTE-CONTROL-TEXT?  ( a u -- flag )
    2DUP _RTE-CONTROL-TEXT-SPAN? 0= IF 2DROP 0 EXIT THEN
    BEGIN DUP 0> WHILE
        2DUP _RTE-GLYPH-RUN-UTF8-ONE DUP 0= IF
            DROP 2DROP 0 EXIT
        THEN
        >R
        OVER C@ DUP 32 U< SWAP 127 = OR IF
            2DROP R> DROP 0 EXIT
        THEN
        R> /STRING
    REPEAT
    2DROP -1 ;

VARIABLE _RTE-LC-CONTROL
VARIABLE _RTE-LC-ROW-END
VARIABLE _RTE-LC-COL-END
VARIABLE _RTE-CSD-CONTROL

: _RTE-LC-FINISH  ( flag -- flag )
    0 _RTE-LC-CONTROL !
    0 _RTE-LC-ROW-END !
    0 _RTE-LC-COL-END ! ;

\ Canonical READOUT measurement.  This computes only the exact byte count and
\ never allocates or retains formatted text.  The percent path decomposes the
\ wide 100*value calculation so the complete signed-cell domain remains valid.
-1 1 RSHIFT CONSTANT _RTE-SIGNED-MAX
0x8000000000000000 CONSTANT _RTE-SIGNED-MIN

VARIABLE _RTE-DV-SCALE
VARIABLE _RTE-DV-REM
VARIABLE _RTE-DV-QUOT

: _RTE-MAGNITUDE/MOD  ( value positive-scale -- remainder quotient )
    _RTE-DV-SCALE !
    DUP 0< IF
        DUP _RTE-SIGNED-MIN = IF
            DROP _RTE-SIGNED-MAX _RTE-DV-SCALE @ /MOD
            _RTE-DV-QUOT ! 1+ DUP _RTE-DV-SCALE @ = IF
                DROP 0 _RTE-DV-REM !
                _RTE-DV-QUOT @ 1+ _RTE-DV-QUOT !
            ELSE
                _RTE-DV-REM !
            THEN
            _RTE-DV-REM @ _RTE-DV-QUOT @ EXIT
        THEN
        NEGATE
    THEN
    _RTE-DV-SCALE @ /MOD ;

VARIABLE _RTE-RFL-FORMAT
VARIABLE _RTE-RFL-DECIMALS
VARIABLE _RTE-RFL-VALUE
VARIABLE _RTE-RFL-SCALE
VARIABLE _RTE-RFL-UNIT-U
VARIABLE _RTE-RFL-REM
VARIABLE _RTE-RFL-QUOT
VARIABLE _RTE-RFL-PROD-LO
VARIABLE _RTE-RFL-PROD-HI
VARIABLE _RTE-RFL-EXTRA
VARIABLE _RTE-RFL-Q-LO
VARIABLE _RTE-RFL-Q-HI
VARIABLE _RTE-RFL-POW10
VARIABLE _RTE-RFL-T-LO
VARIABLE _RTE-RFL-T-HI
VARIABLE _RTE-RFL-DIGITS
VARIABLE _RTE-RFL-LENGTH

: _RTE-RFL-PRODUCT>=SCALE?  ( -- flag )
    _RTE-RFL-PROD-HI @ IF -1 EXIT THEN
    _RTE-RFL-PROD-LO @ _RTE-RFL-SCALE @ U< 0= ;

: _RTE-RFL-PRODUCT-SCALE-  ( -- )
    _RTE-RFL-PROD-LO @ _RTE-RFL-SCALE @ U< IF
        -1 _RTE-RFL-PROD-HI +!
    THEN
    _RTE-RFL-PROD-LO @ _RTE-RFL-SCALE @ - _RTE-RFL-PROD-LO ! ;

: _RTE-RFL-PERCENT-REMAINDER  ( -- remainder quotient-extra )
    _RTE-RFL-REM @ 100 UM*
    _RTE-RFL-PROD-HI ! _RTE-RFL-PROD-LO !
    0 _RTE-RFL-EXTRA !
    BEGIN _RTE-RFL-PRODUCT>=SCALE? WHILE
        _RTE-RFL-PRODUCT-SCALE-
        1 _RTE-RFL-EXTRA +!
    REPEAT
    _RTE-RFL-PROD-LO @ _RTE-RFL-EXTRA @ ;

: _RTE-RFL-Q+  ( u -- )
    _RTE-RFL-Q-LO @ OVER + DUP
    _RTE-RFL-Q-LO @ U< IF 1 _RTE-RFL-Q-HI +! THEN
    _RTE-RFL-Q-LO ! DROP ;

: _RTE-RFL-INTEGER-CARRY?  ( -- flag )
    _RTE-RFL-REM @ 0= IF 0 EXIT THEN
    _RTE-RFL-DECIMALS @ 19 U> IF 0 EXIT THEN
    1 _RTE-RFL-POW10 !
    _RTE-RFL-DECIMALS @ 0 ?DO
        _RTE-RFL-POW10 @ 10 * _RTE-RFL-POW10 !
    LOOP
    _RTE-RFL-SCALE @ _RTE-RFL-REM @ -
        _RTE-RFL-POW10 @ UM*
    DUP IF 2DROP 0 EXIT THEN DROP
    _RTE-RFL-SCALE @ 2/ U> 0= ;

: _RTE-RFL-DOUBLE>=THRESHOLD?  ( -- flag )
    _RTE-RFL-Q-HI @ _RTE-RFL-T-HI @ U< IF 0 EXIT THEN
    _RTE-RFL-Q-HI @ _RTE-RFL-T-HI @ U> IF -1 EXIT THEN
    _RTE-RFL-Q-LO @ _RTE-RFL-T-LO @ U< 0= ;

: _RTE-RFL-THRESHOLD*10  ( -- )
    _RTE-RFL-T-LO @ 10 UM*
    _RTE-RFL-PROD-HI ! _RTE-RFL-T-LO !
    _RTE-RFL-T-HI @ 10 * _RTE-RFL-PROD-HI @ + _RTE-RFL-T-HI ! ;

: _RTE-RFL-INTEGER-DIGITS  ( -- digits )
    1 _RTE-RFL-DIGITS !
    10 _RTE-RFL-T-LO ! 0 _RTE-RFL-T-HI !
    BEGIN _RTE-RFL-DOUBLE>=THRESHOLD? WHILE
        1 _RTE-RFL-DIGITS +!
        _RTE-RFL-THRESHOLD*10
    REPEAT
    _RTE-RFL-DIGITS @ ;

: _RTE-RFL-BASE-RATIONAL  ( -- )
    _RTE-RFL-VALUE @ _RTE-RFL-SCALE @ _RTE-MAGNITUDE/MOD
    _RTE-RFL-QUOT ! _RTE-RFL-REM !
    _RTE-RFL-FORMAT @ RTE-READOUT-PERCENT = IF
        _RTE-RFL-QUOT @ 100 UM*
        _RTE-RFL-Q-HI ! _RTE-RFL-Q-LO !
        _RTE-RFL-PERCENT-REMAINDER
        _RTE-RFL-EXTRA ! _RTE-RFL-REM !
        _RTE-RFL-EXTRA @ _RTE-RFL-Q+
    ELSE
        _RTE-RFL-QUOT @ _RTE-RFL-Q-LO !
        0 _RTE-RFL-Q-HI !
    THEN
    _RTE-RFL-INTEGER-CARRY? IF 1 _RTE-RFL-Q+ THEN ;

: _RTE-RFL-ADD?  ( u -- flag )
    _RTE-RFL-LENGTH @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN
    _RTE-RFL-LENGTH ! -1 ;

: RTE-READOUT-FORMATTED-BYTES?
    ( format decimals value scale unit-bytes -- bytes flag )
    _RTE-RFL-UNIT-U ! _RTE-RFL-SCALE ! _RTE-RFL-VALUE !
    _RTE-RFL-DECIMALS ! _RTE-RFL-FORMAT !
    _RTE-RFL-FORMAT @ DUP RTE-READOUT-INTEGER U<
        SWAP RTE-READOUT-PERCENT U> OR IF 0 0 EXIT THEN
    _RTE-RFL-DECIMALS @ _RTE-U32? 0= IF 0 0 EXIT THEN
    _RTE-RFL-UNIT-U @ _RTE-U32? 0= IF 0 0 EXIT THEN
    _RTE-RFL-FORMAT @ RTE-READOUT-INTEGER = IF
        _RTE-RFL-DECIMALS @ IF 0 0 EXIT THEN
        _RTE-RFL-SCALE @ 1 <> IF 0 0 EXIT THEN
    ELSE
        _RTE-RFL-SCALE @ 0> 0= IF 0 0 EXIT THEN
    THEN
    _RTE-RFL-BASE-RATIONAL
    _RTE-RFL-INTEGER-DIGITS _RTE-RFL-LENGTH !
    _RTE-RFL-VALUE @ 0< IF 1 _RTE-RFL-ADD? 0= IF 0 0 EXIT THEN THEN
    _RTE-RFL-DECIMALS @ IF
        1 _RTE-RFL-ADD? 0= IF 0 0 EXIT THEN
        _RTE-RFL-DECIMALS @ _RTE-RFL-ADD? 0= IF 0 0 EXIT THEN
    THEN
    _RTE-RFL-FORMAT @ RTE-READOUT-PERCENT = IF
        1 _RTE-RFL-ADD? 0= IF 0 0 EXIT THEN
    THEN
    _RTE-RFL-UNIT-U @ _RTE-RFL-ADD? 0= IF 0 0 EXIT THEN
    _RTE-RFL-LENGTH @ -1 ;

VARIABLE _RTE-LI-INSTRUMENT

: _RTE-INSTRUMENT-GEOMETRY?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ROW @ _RTE-I32? 0= IF
        0 EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.COL @ _RTE-I32? 0= IF
        0 EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.HEIGHT @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.WIDTH @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ROOT-HEIGHT @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ROOT-WIDTH @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ROW @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.HEIGHT @ _RTE-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.COL @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.WIDTH @ _RTE-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    -1 ;

: _RTE-INSTRUMENT-READOUT?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ OR IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @
        RTE-READOUT-FORMATTED-BYTES? 0= IF DROP 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ = ;

: _RTE-INSTRUMENT-METER?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @ DUP
        RTE-METER-HORIZONTAL =
    SWAP RTE-METER-VERTICAL = OR 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
        RTE-METER-SHOW-VALUE INVERT AND IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @ < IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ > IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-A @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ OR 0= ;

: _RTE-INSTRUMENT-STATUS?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @ DUP
        RTE-STATUS-CIRCLE U<
    SWAP RTE-STATUS-DIAMOND U> OR IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-A @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ OR 0= ;

\ A POLYLINE's points: whole pairs, at least two, every coordinate a
\ UNORM32.  The span itself was proved by the caller.
: _RTE-POLYLINE-POINTS?  ( a u -- flag )
    DUP 15 AND IF 2DROP 0 EXIT THEN
    DUP 32 U< IF 2DROP 0 EXIT THEN
    3 RSHIFT 0 ?DO
        DUP I 8 * + @ _RTE-U32? 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP DROP -1 ;

: _RTE-INSTRUMENT-PLOT?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SERIES-ID @ 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
        RTE-PLOT-FILL RTE-PLOT-POINTS OR INVERT AND IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-A @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ OR 0= ;

: _RTE-INSTRUMENT-POLYLINE?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @ DUP 0= SWAP _RTE-U32? 0= OR
        IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
        RTE-POLYLINE-CLOSED INVERT AND IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-A @ 0= IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ DUP 15 AND
        SWAP 32 U< OR IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.COLOR-B @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @ OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ OR 0= ;

: _RTE-INSTRUMENT-KIND?  ( -- flag )
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-PLOT = IF _RTE-INSTRUMENT-PLOT? EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-WAVEFORM = IF
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SERIES-ID @ 0= IF 0 EXIT THEN
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MINIMUM @ < IF 0 EXIT THEN
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VALUE @
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MAXIMUM @ > IF 0 EXIT THEN
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OPTIONS @
            RTE-WAVEFORM-ZERO-LINE INVERT AND IF 0 EXIT THEN
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.MODE @
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SCALE @ OR
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-A @ OR
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ OR
        _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ OR 0= EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.SERIES-ID @ IF 0 EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-POLYLINE = IF _RTE-INSTRUMENT-POLYLINE? EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-READOUT = IF _RTE-INSTRUMENT-READOUT? EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-METER = IF _RTE-INSTRUMENT-METER? EXIT THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-STATUS = IF _RTE-INSTRUMENT-STATUS? EXIT THEN
    0 ;

: _RTE-INSTRUMENT-FIELDS?  ( instrument -- flag )
    _RTE-LI-INSTRUMENT !
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.OWNER @ 0=
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.GENERATION @ 0= OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ID @ 0= OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.REGION @ 0= OR IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.PARENT @
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.ID @ = IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.VISIBLE @ _RTE-BOOL? 0= IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.Z @ _RTE-I32? 0= IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.COLOR-A @ _RTE-U32? 0=
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.COLOR-B @ _RTE-U32? 0= OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.UNIT-U @ _RTE-U32? 0= OR
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.FORMATTED-U @ _RTE-U32? 0= OR IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-LI-INSTRUMENT @ _RTE-INSTRUMENT.RESERVED @ IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-INSTRUMENT-GEOMETRY? 0= IF
        0 0 _RTE-LI-INSTRUMENT ! EXIT
    THEN
    _RTE-INSTRUMENT-KIND?
    0 _RTE-LI-INSTRUMENT ! ;

: _RTE-INSTRUMENT-STRUCTURAL?  ( instrument -- flag )
    DUP RTE-INSTRUMENT-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-INSTRUMENT-FIELDS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-INSTRUMENT.UNIT-A @ SWAP _RTE-INSTRUMENT.UNIT-U @
        _RTE-CONTROL-TEXT-SPAN? ;

: RTE-INSTRUMENT-VALID?  ( instrument -- flag )
    DUP _RTE-INSTRUMENT-STRUCTURAL? 0= IF DROP 0 EXIT THEN
    DUP _RTE-INSTRUMENT.KIND @ RTE-INSTRUMENT-POLYLINE = IF
        DUP _RTE-INSTRUMENT.UNIT-A @ SWAP _RTE-INSTRUMENT.UNIT-U @
            _RTE-POLYLINE-POINTS? EXIT
    THEN
    DUP _RTE-INSTRUMENT.UNIT-A @ SWAP _RTE-INSTRUMENT.UNIT-U @
        _RTE-CONTROL-TEXT? ;

: _RTE-CONTROL-DESCENDANT?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @ 0<>
    _RTE-LC-CONTROL @ _RTE-CONTROL.Z @ 0= AND
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROW @
    _RTE-LC-CONTROL @ _RTE-CONTROL.COL @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.HEIGHT @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.WIDTH @ OR 0= AND ;

: _RTE-CONTROL-TEXT-COLLECTION-KIND?  ( kind -- flag )
    DUP RTE-CONTROL-TEXT-AREA =
    SWAP RTE-CONTROL-TEXT-GRID = OR ;

: _RTE-CONTROL-COLLECTION-KIND?  ( kind -- flag )
    DUP _RTE-CONTROL-TEXT-COLLECTION-KIND? IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-ITEM-VIEW = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-TABSET =
    SWAP RTE-CONTROL-TAB = OR ;

: _RTE-CONTROL-TASK-ENTRY? ( kind -- flag )
    DUP RTE-CONTROL-TASK = SWAP RTE-CONTROL-LAUNCHER = OR ;

: _RTE-CONTROL-TASKBAR-KIND? ( kind -- flag )
    DUP RTE-CONTROL-TASKBAR = SWAP _RTE-CONTROL-TASK-ENTRY? OR ;

: _RTE-CONTROL-ROOT-KIND?  ( kind -- flag )
    DUP RTE-CONTROL-TASKBAR = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-MENU-BAR = IF DROP -1 EXIT THEN
    DUP _RTE-CONTROL-TEXT-COLLECTION-KIND? IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-ITEM-VIEW = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-DIALOG = IF DROP -1 EXIT THEN
    DUP RTE-CONTROL-BUTTON = IF DROP -1 EXIT THEN
    RTE-CONTROL-TABSET = ;

: _RTE-CONTROL-CONTENT-ZERO?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-A @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-UTF8 @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @ OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @ OR 0= ;

: _RTE-CONTROL-SPANS-DISJOINT-FINISH  ( flag -- flag )
    0 _RTE-CSD-CONTROL ! ;

: _RTE-CONTROL-SPANS-DISJOINT?  ( control -- flag )
    _RTE-CSD-CONTROL !
    _RTE-CSD-CONTROL @ _RTE-CONTROL.LABEL-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.LABEL-U @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.SHORTCUT-U @
        MSPAN-OVERLAP? IF 0 _RTE-CONTROL-SPANS-DISJOINT-FINISH EXIT THEN
    _RTE-CSD-CONTROL @ _RTE-CONTROL.LABEL-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.LABEL-U @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.CONTENT-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.CONTENT-U @
        MSPAN-OVERLAP? IF 0 _RTE-CONTROL-SPANS-DISJOINT-FINISH EXIT THEN
    _RTE-CSD-CONTROL @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.SHORTCUT-U @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.CONTENT-A @
    _RTE-CSD-CONTROL @ _RTE-CONTROL.CONTENT-U @
        MSPAN-OVERLAP? IF 0 _RTE-CONTROL-SPANS-DISJOINT-FINISH EXIT THEN
    -1 _RTE-CONTROL-SPANS-DISJOINT-FINISH ;

\ Canonical STX1 is a 72-byte header, 36 bytes per item, the items' UTF-8,
\ and 12 bytes per style run (SEMANTIC-CONTENT-1).
: _RTE-STX1-BYTES?  ( items utf8 runs -- bytes flag )
    12 _RTE-UMUL? 0= IF DROP 2DROP 0 0 EXIT THEN
    ROT 36 _RTE-UMUL? 0= IF DROP 2DROP 0 0 EXIT THEN
    _RTE-UADD? 0= IF 2DROP 0 0 EXIT THEN
    _RTE-UADD? 0= IF DROP 0 0 EXIT THEN
    72 _RTE-UADD? ;

\ Only a text area carries style runs, and text has no fields.
: _RTE-CONTROL-COLLECTION-CONTENT?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-TEXT-GRID =
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @ 0<> AND IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @ IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ 72 U< IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-UTF8 @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @
        _RTE-STX1-BYTES? 0= IF DROP 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ = ;

\ Canonical ITM1 is a 48-byte header, 8 bytes per column, 32 per item, 8
\ per field, the labels' and fields' UTF-8, and 12 bytes per style run
\ (SEMANTIC-CONTENT-1).
VARIABLE _RTE-ITM1-SUM

: _RTE-ITM1-ADD?  ( bytes -- flag )
    _RTE-ITM1-SUM @ _RTE-UADD? SWAP _RTE-ITM1-SUM ! ;

: _RTE-ITM1-TERM?  ( count size -- flag )
    _RTE-UMUL? 0= IF DROP 0 EXIT THEN _RTE-ITM1-ADD? ;

: _RTE-ITM1-BYTES?  ( columns items fields utf8 runs -- bytes flag )
    48 _RTE-ITM1-SUM !
    12 _RTE-ITM1-TERM? 0= IF 2DROP 2DROP 0 0 EXIT THEN
    _RTE-ITM1-ADD? 0= IF 2DROP DROP 0 0 EXIT THEN
    8 _RTE-ITM1-TERM? 0= IF 2DROP 0 0 EXIT THEN
    32 _RTE-ITM1-TERM? 0= IF DROP 0 0 EXIT THEN
    8 _RTE-ITM1-TERM? 0= IF 0 0 EXIT THEN
    _RTE-ITM1-SUM @ -1 ;

\ What an item view's scalars alone show: the 56-byte smallest ITM1 body,
\ and at least one field per item.  The exact length needs the column
\ count from the content's header, which _RTE-CONTROL-CONTENT? reads once
\ the content span is proved.
: _RTE-CONTROL-ITEM-VIEW-SHAPE?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ 56 U< IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @ U< 0= ;

\ These readers are safe for the byte-aligned canonical content span.
: _RTE-LE16@  ( a -- u )  DUP C@ SWAP 1+ C@ 8 LSHIFT OR ;
: _RTE-LE32@  ( a -- u )  DUP _RTE-LE16@ SWAP 2 + _RTE-LE16@ 16 LSHIFT OR ;

0x314D5449 CONSTANT _RTE-ITM1-TAG

\ An item view's content is one ITM1 value.  Its header names version 1
\ and the carried item count, its reserved fields are zero, and its column
\ count, with the aggregates, fixes the exact length.
: _RTE-ITEM-VIEW-CONTENT?  ( control -- flag )
    DUP _RTE-CONTROL.CONTENT-A @
    DUP _RTE-LE32@ _RTE-ITM1-TAG <> IF 2DROP 0 EXIT THEN
    DUP 4 + _RTE-LE16@ 1 <> IF 2DROP 0 EXIT THEN
    DUP 6 + _RTE-LE16@ IF 2DROP 0 EXIT THEN
    DUP 18 + _RTE-LE16@ 4 AND IF
        DUP 44 + _RTE-LE32@ 0= IF 2DROP 0 EXIT THEN
    ELSE
        DUP 44 + _RTE-LE32@ IF 2DROP 0 EXIT THEN
    THEN
    DUP 36 + _RTE-LE32@ 2 PICK _RTE-CONTROL.CONTENT-ITEMS @ <> IF
        2DROP 0 EXIT
    THEN
    20 + _RTE-LE32@ DUP 0= IF 2DROP 0 EXIT THEN   ( control columns )
    OVER _RTE-CONTROL.CONTENT-ITEMS @
    2 PICK _RTE-CONTROL.CONTENT-FIELDS @
    3 PICK _RTE-CONTROL.CONTENT-UTF8 @
    4 PICK _RTE-CONTROL.CONTENT-RUNS @
        _RTE-ITM1-BYTES? 0= IF 2DROP 0 EXIT THEN
    SWAP _RTE-CONTROL.CONTENT-U @ = ;

\ Canonical DOC1 is a 32-byte header, 32 bytes per block, 8 per container,
\ the blocks' UTF-8, and 12 bytes per style run (SEMANTIC-CONTENT-1), so a
\ document's scalars alone fix its exact length.
: _RTE-DOC1-BYTES?  ( blocks containers utf8 runs -- bytes flag )
    32 _RTE-ITM1-SUM !
    12 _RTE-ITM1-TERM? 0= IF 2DROP DROP 0 0 EXIT THEN
    _RTE-ITM1-ADD? 0= IF 2DROP 0 0 EXIT THEN
    8 _RTE-ITM1-TERM? 0= IF DROP 0 0 EXIT THEN
    32 _RTE-ITM1-TERM? 0= IF 0 0 EXIT THEN
    _RTE-ITM1-SUM @ -1 ;

\ A document carries at least the 32-byte smallest DOC1 body, exactly the
\ length its block, container, UTF-8 and run totals give.
: _RTE-CONTROL-DOCUMENT-SHAPE?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ 32 U< IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-UTF8 @
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @
        _RTE-DOC1-BYTES? 0= IF DROP 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ = ;

0x31434F44 CONSTANT _RTE-DOC1-TAG

\ A document's content is one DOC1 value: its header names version 1 and
\ the carried block count, and its reserved fields are zero.
: _RTE-DOCUMENT-CONTENT?  ( control -- flag )
    DUP _RTE-CONTROL.CONTENT-A @
    DUP _RTE-LE32@ _RTE-DOC1-TAG <> IF 2DROP 0 EXIT THEN
    DUP 4 + _RTE-LE16@ 1 <> IF 2DROP 0 EXIT THEN
    DUP 6 + _RTE-LE16@ IF 2DROP 0 EXIT THEN
    DUP 18 + _RTE-LE16@ IF 2DROP 0 EXIT THEN
    DUP 28 + _RTE-LE32@ IF 2DROP 0 EXIT THEN
    20 + _RTE-LE32@ SWAP _RTE-CONTROL.CONTENT-ITEMS @ = ;

\ _RTE-CONTROL-CONTENT? ( control -- flag )
\   The content span is canonical and, for an item view or a document, its
\   bytes agree with the scalars.  Callers prove the record's fields first.
\ Exact FDC1 derives its own aggregates; caller declarations must agree.
: _RTE-FIELD-CONTENT? ( control -- flag )
    >R
    R@ _RTE-CONTROL.CONTENT-A @ R@ _RTE-CONTROL.CONTENT-U @
    R@ _RTE-CONTROL.LABEL-A @ R@ _RTE-CONTROL.LABEL-U @
    R@ _RTE-CONTROL.WIDTH @ R@ _RTE-CONTROL.HEIGHT @
        FDC1-VALIDATE 0= IF 2DROP R> DROP 0 EXIT THEN
    R@ _RTE-CONTROL.CONTENT-UTF8 @ =
    SWAP R> _RTE-CONTROL.CONTENT-ITEMS @ = AND ;

\ Exact DLG1 derives the message's bytes; the title is the label, checked
\ strictly inside DLG1, and a dialog carries no items.
: _RTE-DIALOG-CONTENT? ( control -- flag )
    >R
    R@ _RTE-CONTROL.CONTENT-A @ R@ _RTE-CONTROL.CONTENT-U @
    R@ _RTE-CONTROL.LABEL-A @ R@ _RTE-CONTROL.LABEL-U @
    R@ _RTE-CONTROL.WIDTH @ R@ _RTE-CONTROL.HEIGHT @
        DLG1-VALIDATE 0= IF DROP R> DROP 0 EXIT THEN
    R@ _RTE-CONTROL.CONTENT-UTF8 @ =
    R> _RTE-CONTROL.CONTENT-ITEMS @ 0= AND ;

: _RTE-BUTTON-CONTENT? ( control -- flag )
    DUP _RTE-CONTROL.CONTENT-A @ SWAP _RTE-CONTROL.CONTENT-U @ BTN1-VALIDATE ;

: _RTE-CONTROL-CONTENT?  ( control -- flag )
    DUP _RTE-CONTROL.CONTENT-A @ OVER _RTE-CONTROL.CONTENT-U @
        _RTE-CONTROL-CONTENT-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CONTROL.KIND @ RTE-CONTROL-ITEM-VIEW = IF
        _RTE-ITEM-VIEW-CONTENT? EXIT
    THEN
    DUP _RTE-CONTROL.KIND @ RTE-CONTROL-DOCUMENT = IF
        _RTE-DOCUMENT-CONTENT? EXIT
    THEN
    DUP _RTE-CONTROL.KIND @ RTE-CONTROL-FIELD = IF
        _RTE-FIELD-CONTENT? EXIT
    THEN
    DUP _RTE-CONTROL.KIND @ RTE-CONTROL-DIALOG = IF
        _RTE-DIALOG-CONTENT? EXIT
    THEN
    DUP _RTE-CONTROL.KIND @ RTE-CONTROL-BUTTON = IF
        _RTE-BUTTON-CONTENT? EXIT
    THEN
    DROP -1 ;

: _RTE-CONTROL-GEOMETRY?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROW @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.COL @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.HEIGHT @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.WIDTH @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROOT-HEIGHT @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROOT-WIDTH @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @
        DUP _RTE-CONTROL-ROOT-KIND? SWAP _RTE-CONTROL-TASK-ENTRY? OR 0= IF
        _RTE-CONTROL-DESCENDANT? EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.HEIGHT @ 0=
    _RTE-LC-CONTROL @ _RTE-CONTROL.WIDTH @ 0= OR IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROW @
    _RTE-LC-CONTROL @ _RTE-CONTROL.HEIGHT @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-LC-ROW-END !
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROOT-HEIGHT @ U> IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.COL @
    _RTE-LC-CONTROL @ _RTE-CONTROL.WIDTH @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-LC-COL-END !
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROOT-WIDTH @ U> IF 0 EXIT THEN
    -1 ;

: _RTE-CONTROL-TASKBAR-SHAPE? ( -- flag )
    _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.HEIGHT @ DUP 1 < SWAP 8 > OR IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-TASKBAR = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @ 3 INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @ 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.Z @
    _RTE-LC-CONTROL @ _RTE-CONTROL.ROW @ OR IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-LAUNCHER = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @ 3 INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @ 0x2B INVERT AND IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @ 0x28 AND 0x28 <> ;

: _RTE-CONTROL-KIND?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ _RTE-CONTROL-TASKBAR-KIND? IF
        _RTE-CONTROL-TASKBAR-SHAPE? EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-FIELD = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ 96 U< 0= EXIT
    THEN
    \ A dialog permits only VISIBLE; its label is its title, its shortcut is
    \ empty, and it has no items.
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-DIALOG = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            RTE-CONTROL-VISIBLE INVERT AND IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ DLG1-HEADER-SIZE U< 0= EXIT
    THEN
    \ A button has a label, permits VISIBLE, ENABLED and SELECTED, and its
    \ content is exactly BTN1.
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-BUTTON = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-UTF8 @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @ OR
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ BTN1-SIZE = EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @
        RTE-CONTROL-MENU-BAR = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @ IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-MENU = IF
        _RTE-CONTROL-DESCENDANT? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ 0> 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-MENU-STATE-MASK INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-MENU-ITEM = IF
        _RTE-CONTROL-DESCENDANT? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ 0> 0= IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-ITEM-STATE-MASK INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @
        RTE-CONTROL-MENU-SEPARATOR = IF
        _RTE-CONTROL-DESCENDANT? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            RTE-CONTROL-VISIBLE INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @
        _RTE-CONTROL-TEXT-COLLECTION-KIND? IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND IF
            0 EXIT
        THEN
        _RTE-CONTROL-COLLECTION-CONTENT? EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-ITEM-VIEW = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND IF
            0 EXIT
        THEN
        _RTE-CONTROL-ITEM-VIEW-SHAPE? EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-DOCUMENT = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND IF
            0 EXIT
        THEN
        _RTE-CONTROL-DOCUMENT-SHAPE? EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-TABSET = IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
        _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ OR IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-TABSET-STATE-MASK INVERT AND 0= EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ RTE-CONTROL-TAB = IF
        _RTE-CONTROL-DESCENDANT? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ 0> 0= IF 0 EXIT THEN
        _RTE-CONTROL-CONTENT-ZERO? 0= IF 0 EXIT THEN
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            _RTE-CONTROL-COLLECTION-STATE-MASK INVERT AND 0= EXIT
    THEN
    0 ;

: _RTE-CONTROL-FIELDS-BODY?  ( -- flag )
    _RTE-LC-CONTROL @ _RTE-CONTROL.OWNER @ 0=
    _RTE-LC-CONTROL @ _RTE-CONTROL.GENERATION @ 0= OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.ID @ 0= OR
    _RTE-LC-CONTROL @ _RTE-CONTROL.REGION @ 0= OR IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.PARENT @
    _RTE-LC-CONTROL @ _RTE-CONTROL.ID @ = IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.KIND @ _RTE-U16? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @ _RTE-U16? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.Z @ _RTE-I32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.ORDER @ _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @ _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-ITEMS @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-UTF8 @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-RUNS @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-FIELDS @
        _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.LABEL-U @
    _RTE-LC-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.CONTENT-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
        _RTE-CONTROL-STATE-MASK INVERT AND IF 0 EXIT THEN
    _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
        RTE-CONTROL-OPEN RTE-CONTROL-SELECTED OR AND IF
        _RTE-LC-CONTROL @ _RTE-CONTROL.STATE @
            RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR AND
        RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR <> IF 0 EXIT THEN
    THEN
    _RTE-CONTROL-GEOMETRY? 0= IF 0 EXIT THEN
    _RTE-CONTROL-KIND? ;

: _RTE-CONTROL-FIELDS?  ( control -- flag )
    _RTE-LC-CONTROL !
    _RTE-CONTROL-FIELDS-BODY?
    _RTE-LC-FINISH ;

: _RTE-CONTROL-LABELS? ( control -- flag )
    DUP _RTE-CONTROL.KIND @ DUP _RTE-CONTROL-TASKBAR-KIND?
        SWAP RTE-CONTROL-BUTTON = OR IF
        DUP _RTE-CONTROL.LABEL-A @ OVER _RTE-CONTROL.LABEL-U @
            FDC1-TEXT? 0= IF DROP 0 EXIT THEN
        DUP _RTE-CONTROL.SHORTCUT-A @ SWAP _RTE-CONTROL.SHORTCUT-U @
            FDC1-TEXT? EXIT
    THEN
    DUP _RTE-CONTROL.LABEL-A @ OVER _RTE-CONTROL.LABEL-U @
        _RTE-CONTROL-TEXT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CONTROL.SHORTCUT-A @ SWAP _RTE-CONTROL.SHORTCUT-U @
        _RTE-CONTROL-TEXT? ;

: RTE-CONTROL-VALID?  ( control -- flag )
    DUP RTE-CONTROL-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP RTE-CONTROL-SIZE _RTE-CONTENT-SCRATCH-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CONTROL-FIELDS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CONTROL-LABELS? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CONTROL-CONTENT? 0= IF DROP 0 EXIT THEN
    _RTE-CONTROL-SPANS-DISJOINT? ;

CREATE _RTE-SV-OWNED-START
VARIABLE _RTE-SV-R
VARIABLE _RTE-SV-N
VARIABLE _RTE-SV-STRIDE
VARIABLE _RTE-SV-PREV
CREATE _RTE-SV-OWNED-END

: _RTE-SV-DISJOINT? ( a u -- flag )
    _RTE-SV-OWNED-START _RTE-SV-OWNED-END _RTE-SV-OWNED-START -
    MSPAN-OVERLAP? 0= ;

: _RTE-SERIES-AUTHORITY? ( series -- flag )
    DUP RTE-SERIES-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP RTE-SERIES-SIZE _RTE-SV-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-SERIES.SAMPLES-A @ OVER _RTE-SERIES.SAMPLES-U @
    2DUP _RTE-CONTROL-TEXT-SPAN? 0= IF 2DROP DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP DROP 0 EXIT THEN
    2DUP _RTE-SV-DISJOINT? 0= IF 2DROP DROP 0 EXIT THEN
    2 PICK RTE-SERIES-SIZE MSPAN-OVERLAP? IF DROP 0 EXIT THEN
    DROP -1 ;

: _RTE-SERIES-FIELDS? ( -- flag )
    _RTE-SV-R @ _RTE-SERIES.OWNER @ 0=
    _RTE-SV-R @ _RTE-SERIES.GENERATION @ 0= OR
    _RTE-SV-R @ _RTE-SERIES.ID @ 0= OR IF 0 EXIT THEN
    _RTE-SV-R @ _RTE-SERIES.RESERVED @ IF 0 EXIT THEN
    _RTE-SV-R @ _RTE-SERIES.CAPACITY @ DUP 0= SWAP _RTE-U32? 0= OR IF
        0 EXIT
    THEN
    _RTE-SV-R @ _RTE-SERIES.CHUNK-SAMPLES @ _RTE-U32? 0= IF
        0 EXIT
    THEN
    _RTE-SV-R @ _RTE-SERIES.MODE @ DUP RTE-SERIES-UNIFORM U> IF
        DROP 0 EXIT
    THEN IF 8 ELSE 16 THEN _RTE-SV-STRIDE !
    _RTE-SV-R @ _RTE-SERIES.SAMPLES-U @ _RTE-SV-STRIDE @ MOD IF
        0 EXIT
    THEN
    _RTE-SV-R @ _RTE-SERIES.SAMPLES-U @ _RTE-SV-STRIDE @ /
        DUP _RTE-SV-N !
    _RTE-SV-R @ _RTE-SERIES.CAPACITY @ U> IF 0 EXIT THEN
    _RTE-SV-N @ 0= _RTE-SV-R @ _RTE-SERIES.CHUNK-SAMPLES @ 0= <> IF
        0 EXIT
    THEN
    _RTE-SV-R @ _RTE-SERIES.MODE @ RTE-SERIES-UNIFORM = IF
        _RTE-SV-R @ _RTE-SERIES.INTERVAL-US @ 0= IF 0 EXIT THEN
        _RTE-SV-N @ 0= IF _RTE-SV-R @ _RTE-SERIES.FIRST-US @ 0= EXIT THEN
        _RTE-SV-N @ 1- _RTE-SV-R @ _RTE-SERIES.INTERVAL-US @
            _RTE-UMUL? 0= IF DROP 0 EXIT THEN
        _RTE-SV-R @ _RTE-SERIES.FIRST-US @ _RTE-UADD? NIP EXIT
    THEN
    _RTE-SV-R @ _RTE-SERIES.INTERVAL-US @
    _RTE-SV-R @ _RTE-SERIES.FIRST-US @ OR IF 0 EXIT THEN
    _RTE-SV-N @ 0 ?DO
        _RTE-SV-R @ _RTE-SERIES.SAMPLES-A @ I 16 * + @
        I IF DUP _RTE-SV-PREV @ U> 0= IF DROP 0 UNLOOP EXIT THEN THEN
        _RTE-SV-PREV !
    LOOP -1 ;

: RTE-SERIES-VALID? ( series -- flag )
    DUP _RTE-SERIES-AUTHORITY? 0= IF DROP 0 EXIT THEN
    _RTE-SV-R ! _RTE-SERIES-FIELDS?
    0 _RTE-SV-R ! 0 _RTE-SV-N ! 0 _RTE-SV-STRIDE ! 0 _RTE-SV-PREV ! ;

VARIABLE _RTE-SRPV-PLAN
VARIABLE _RTE-SRPV-FIND-ID

: _RTE-SRPV-REFERENCE? ( series-id -- flag )
    _RTE-SRPV-FIND-ID !
    _RTE-SRPV-PLAN @ 0= IF 0 EXIT THEN
    _RTE-SRPV-PLAN @ _RTE-SRP.ITEMS-U @ RTE-SERIES-SIZE / 0 ?DO
        _RTE-SRPV-PLAN @ _RTE-SRP.ITEMS-A @ I RTE-SERIES-SIZE * +
            _RTE-SERIES.ID @ _RTE-SRPV-FIND-ID @ = IF -1 UNLOOP EXIT THEN
    LOOP 0 ;

\ INSTRUMENT plan validation performs one caller-bounded pass over the exact
\ region bank and one pass over the exact descriptor bank.  It derives all
\ hybrid admission aggregates itself; a provider never receives authority to
\ revisit either bank or any unit source.
VARIABLE _RTE-IPV-PLAN
VARIABLE _RTE-IPV-REGION
VARIABLE _RTE-IPV-ITEM
VARIABLE _RTE-IPV-REGIONS-A
VARIABLE _RTE-IPV-REGIONS-U
VARIABLE _RTE-IPV-REGIONS-END
VARIABLE _RTE-IPV-ITEMS-A
VARIABLE _RTE-IPV-ITEMS-U
VARIABLE _RTE-IPV-BYTES-A
VARIABLE _RTE-IPV-BYTES-U
VARIABLE _RTE-IPV-FIXED-AUTHORITY
VARIABLE _RTE-IPV-REGION-COUNT
VARIABLE _RTE-IPV-PRIOR-REGION-ID
VARIABLE _RTE-IPV-FIRST-REGION-ID
VARIABLE _RTE-IPV-REGION-USED
VARIABLE _RTE-IPV-COUNT
VARIABLE _RTE-IPV-READOUTS
VARIABLE _RTE-IPV-METERS
VARIABLE _RTE-IPV-STATUSES
VARIABLE _RTE-IPV-WAVEFORMS
VARIABLE _RTE-IPV-PLOTS
VARIABLE _RTE-IPV-POLYLINES
VARIABLE _RTE-IPV-PATH-POINTS
VARIABLE _RTE-IPV-PATH-MAX
VARIABLE _RTE-IPV-UNIT-BYTES
VARIABLE _RTE-IPV-UNIT-ALIGNED
VARIABLE _RTE-IPV-UNIT-MAX
VARIABLE _RTE-IPV-FORMATTED-BYTES
VARIABLE _RTE-IPV-FORMATTED-MAX
VARIABLE _RTE-IPV-PRIOR-ID
VARIABLE _RTE-IPV-LAST-ID
VARIABLE _RTE-IPV-SPAN-A
VARIABLE _RTE-IPV-SPAN-U
VARIABLE _RTE-IPV-END

: _RTE-IPV-FINISH  ( x -- x )
    0 _RTE-IPV-PLAN ! 0 _RTE-IPV-REGION ! 0 _RTE-IPV-ITEM !
    0 _RTE-IPV-REGIONS-A ! 0 _RTE-IPV-REGIONS-U !
    0 _RTE-IPV-REGIONS-END !
    0 _RTE-IPV-ITEMS-A ! 0 _RTE-IPV-ITEMS-U !
    0 _RTE-IPV-BYTES-A ! 0 _RTE-IPV-BYTES-U !
    0 _RTE-IPV-FIXED-AUTHORITY !
    0 _RTE-IPV-REGION-COUNT ! 0 _RTE-IPV-PRIOR-REGION-ID !
    0 _RTE-IPV-FIRST-REGION-ID !
    0 _RTE-IPV-REGION-USED !
    0 _RTE-IPV-COUNT ! 0 _RTE-IPV-READOUTS !
    0 _RTE-IPV-METERS ! 0 _RTE-IPV-STATUSES ! 0 _RTE-IPV-WAVEFORMS !
    0 _RTE-IPV-PLOTS ! 0 _RTE-IPV-POLYLINES !
    0 _RTE-IPV-PATH-POINTS ! 0 _RTE-IPV-PATH-MAX !
    0 _RTE-IPV-UNIT-BYTES ! 0 _RTE-IPV-UNIT-ALIGNED !
    0 _RTE-IPV-UNIT-MAX ! 0 _RTE-IPV-FORMATTED-BYTES !
    0 _RTE-IPV-FORMATTED-MAX !
    0 _RTE-IPV-PRIOR-ID ! 0 _RTE-IPV-LAST-ID !
    0 _RTE-IPV-SPAN-A ! 0 _RTE-IPV-SPAN-U ! 0 _RTE-IPV-END ! ;

: _RTE-IPV-HEADER?  ( -- flag )
    _RTE-IPV-FIXED-AUTHORITY @ 0= IF
        _RTE-IPV-PLAN @ RTE-INSTRUMENT-PLAN-SIZE _RTE-SPAN? 0= IF
            0 EXIT
        THEN
    THEN
    _RTE-IPV-PLAN @ _RTE-IP.OWNER @ 0= IF 0 EXIT THEN
    _RTE-IPV-PLAN @ _RTE-IP.GENERATION @ 0= IF 0 EXIT THEN
    _RTE-IPV-PLAN @ _RTE-IP.SURFACE-COLS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-IPV-PLAN @ _RTE-IP.SURFACE-ROWS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-IPV-PLAN @ _RTE-IP.RESERVED @ IF 0 EXIT THEN

    _RTE-IPV-PLAN @ _RTE-IP.REGIONS-A @ _RTE-IPV-REGIONS-A !
    _RTE-IPV-PLAN @ _RTE-IP.REGIONS-U @ _RTE-IPV-REGIONS-U !
    _RTE-IPV-PLAN @ _RTE-IP.ITEMS-A @ _RTE-IPV-ITEMS-A !
    _RTE-IPV-PLAN @ _RTE-IP.ITEMS-U @ _RTE-IPV-ITEMS-U !
    _RTE-IPV-REGIONS-A @ _RTE-IPV-REGIONS-U @ _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-IPV-REGIONS-U @ 0= IF 0 EXIT THEN
    _RTE-IPV-REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE MOD IF 0 EXIT THEN
    _RTE-IPV-ITEMS-A @ _RTE-IPV-ITEMS-U @ _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-IPV-ITEMS-U @ 0= IF 0 EXIT THEN
    _RTE-IPV-ITEMS-U @ RTE-INSTRUMENT-SIZE MOD IF 0 EXIT THEN
    _RTE-IPV-FIXED-AUTHORITY @ 0= IF
        _RTE-IPV-PLAN @ RTE-INSTRUMENT-PLAN-SIZE
        _RTE-IPV-REGIONS-A @ _RTE-IPV-REGIONS-U @ MSPAN-OVERLAP? IF
            0 EXIT
        THEN
        _RTE-IPV-PLAN @ RTE-INSTRUMENT-PLAN-SIZE
        _RTE-IPV-ITEMS-A @ _RTE-IPV-ITEMS-U @ MSPAN-OVERLAP? IF
            0 EXIT
        THEN
        _RTE-IPV-REGIONS-A @ _RTE-IPV-REGIONS-U @
        _RTE-IPV-ITEMS-A @ _RTE-IPV-ITEMS-U @ MSPAN-OVERLAP? IF
            0 EXIT
        THEN
    THEN
    -1 ;

: _RTE-IPV-REGION-ID?  ( -- flag )
    _RTE-IPV-REGION @ _RTE-IR.ID @ DUP 0= IF DROP 0 EXIT THEN
    DUP _RTE-IPV-PRIOR-REGION-ID @ U> 0= IF DROP 0 EXIT THEN
    _RTE-IPV-REGION-COUNT @ 0= IF
        DUP _RTE-IPV-FIRST-REGION-ID !
    THEN
    _RTE-IPV-PRIOR-REGION-ID !
    _RTE-IPV-REGION-COUNT @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-REGION-COUNT !
    -1 ;

: _RTE-IPV-REGION?  ( -- flag )
    _RTE-IPV-REGION-ID? 0= IF 0 EXIT THEN
    _RTE-IPV-REGION @ _RTE-IR.Z @ _RTE-I32? 0= IF 0 EXIT THEN
    _RTE-IPV-REGION @ _RTE-IR.RESERVED @ IF 0 EXIT THEN
    _RTE-IPV-REGION @ _RTE-IR.X @
    _RTE-IPV-REGION @ _RTE-IR.Y @
    _RTE-IPV-REGION @ _RTE-IR.COLS @
    _RTE-IPV-REGION @ _RTE-IR.ROWS @
    _RTE-IPV-REGION @ _RTE-IR.CLIP-X @
    _RTE-IPV-REGION @ _RTE-IR.CLIP-Y @
    _RTE-IPV-REGION @ _RTE-IR.CLIP-COLS @
    _RTE-IPV-REGION @ _RTE-IR.CLIP-ROWS @
    _RTE-IPV-REGION @ _RTE-IR.FLAGS @
    _RTE-IPV-PLAN @ _RTE-IP.SURFACE-COLS @
    _RTE-IPV-PLAN @ _RTE-IP.SURFACE-ROWS @
        _RTE-REGION-GEOMETRY? ;

: _RTE-IPV-UNIT-AUTHORITY?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-A @ _RTE-IPV-SPAN-A !
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @ _RTE-IPV-SPAN-U !
    _RTE-IPV-SPAN-U @ 0= IF _RTE-IPV-SPAN-A @ 0= EXIT THEN
    _RTE-IPV-FIXED-AUTHORITY @ IF
        _RTE-IPV-BYTES-U @ 0= IF 0 EXIT THEN
        _RTE-IPV-SPAN-A @ _RTE-IPV-BYTES-A @ U< IF 0 EXIT THEN
        _RTE-IPV-SPAN-A @ _RTE-IPV-SPAN-U @ _RTE-UADD? 0= IF
            DROP 0 EXIT
        THEN _RTE-IPV-END !
        _RTE-IPV-BYTES-A @ _RTE-IPV-BYTES-U @ _RTE-UADD? 0= IF
            DROP 0 EXIT
        THEN
        _RTE-IPV-END @ SWAP U> 0= EXIT
    THEN
    _RTE-IPV-SPAN-A @ _RTE-IPV-SPAN-U @
    _RTE-IPV-PLAN @ RTE-INSTRUMENT-PLAN-SIZE MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    _RTE-IPV-SPAN-A @ _RTE-IPV-SPAN-U @
    _RTE-IPV-REGIONS-A @ _RTE-IPV-REGIONS-U @ MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    _RTE-IPV-SPAN-A @ _RTE-IPV-SPAN-U @
    _RTE-IPV-ITEMS-A @ _RTE-IPV-ITEMS-U @ MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    -1 ;

: _RTE-IPV-CORRELATES?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.OWNER @
        _RTE-IPV-PLAN @ _RTE-IP.OWNER @ <> IF 0 EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.GENERATION @
        _RTE-IPV-PLAN @ _RTE-IP.GENERATION @ <> IF 0 EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.REGION @
        _RTE-IPV-REGION @ _RTE-IR.ID @ <> IF
        _RTE-IPV-REGION-USED @ 0= IF 0 EXIT THEN
        _RTE-IPV-REGION @ RTE-INSTRUMENT-REGION-SIZE + DUP
            _RTE-IPV-REGIONS-END @ U< 0= IF DROP 0 EXIT THEN
        _RTE-IPV-REGION !
        _RTE-IPV-ITEM @ _RTE-INSTRUMENT.REGION @
            _RTE-IPV-REGION @ _RTE-IR.ID @ <> IF 0 EXIT THEN
        0 _RTE-IPV-REGION-USED !
    THEN
    -1 _RTE-IPV-REGION-USED !
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.ROOT-HEIGHT @
        _RTE-IPV-REGION @ _RTE-IR.ROWS @ <> IF 0 EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.ROOT-WIDTH @
        _RTE-IPV-REGION @ _RTE-IR.COLS @ <> IF 0 EXIT THEN
    -1 ;

: _RTE-IPV-ID?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.ID @ DUP
    _RTE-IPV-PRIOR-ID @ U> 0= IF DROP 0 EXIT THEN
    DUP _RTE-IPV-PRIOR-ID ! _RTE-IPV-LAST-ID ! -1 ;

: _RTE-IPV-COUNT+?  ( variable -- flag )
    DUP @ 1 _RTE-UADD? 0= IF 2DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF 2DROP 0 EXIT THEN SWAP ! -1 ;

\ A line's points count toward the owner's path-point need, and its
\ largest toward the terminal's limit on one line.
: _RTE-IPV-POLYLINE-COUNT?  ( -- flag )
    _RTE-IPV-POLYLINES _RTE-IPV-COUNT+? 0= IF 0 EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @ 4 RSHIFT
    DUP _RTE-IPV-PATH-MAX @ MAX _RTE-IPV-PATH-MAX !
    _RTE-IPV-PATH-POINTS @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-PATH-POINTS ! -1 ;

: _RTE-IPV-KIND-COUNT?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-PLOT = IF _RTE-IPV-PLOTS _RTE-IPV-COUNT+? EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-POLYLINE = IF _RTE-IPV-POLYLINE-COUNT? EXIT THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-WAVEFORM = IF
        _RTE-IPV-WAVEFORMS @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-WAVEFORMS ! -1 EXIT
    THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-READOUT = IF
        _RTE-IPV-READOUTS @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-READOUTS ! -1 EXIT
    THEN
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @
        RTE-INSTRUMENT-METER = IF
        _RTE-IPV-METERS @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-METERS ! -1 EXIT
    THEN
    _RTE-IPV-STATUSES @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-STATUSES ! -1 ;

: _RTE-IPV-AGGREGATE?  ( -- flag )
    _RTE-IPV-COUNT @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-COUNT !
    _RTE-IPV-UNIT-BYTES @
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-UNIT-BYTES !
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @ 7 _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN 7 INVERT AND
    _RTE-IPV-UNIT-ALIGNED @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-IPV-UNIT-ALIGNED !
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @ RTE-INSTRUMENT-POLYLINE <> IF
        _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @
            _RTE-IPV-UNIT-MAX @ MAX _RTE-IPV-UNIT-MAX !
    THEN
    _RTE-IPV-FORMATTED-BYTES @
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.FORMATTED-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-U32? 0= IF DROP 0 EXIT THEN
    _RTE-IPV-FORMATTED-BYTES !
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.FORMATTED-U @
        _RTE-IPV-FORMATTED-MAX @ MAX _RTE-IPV-FORMATTED-MAX !
    _RTE-IPV-KIND-COUNT? ;

: _RTE-IPV-ITEM-STRUCTURAL?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT-STRUCTURAL? ;

: _RTE-IPV-ITEM-TEXT?  ( -- flag )
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-A @
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.UNIT-U @
    _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @ RTE-INSTRUMENT-POLYLINE = IF
        _RTE-POLYLINE-POINTS? EXIT
    THEN
        _RTE-CONTROL-TEXT? ;

: _RTE-IPV-ITEM?  ( -- flag )
    _RTE-IPV-ITEM-STRUCTURAL? 0= IF 0 EXIT THEN
    _RTE-IPV-FIXED-AUTHORITY @ IF
        _RTE-IPV-ITEM @ _RTE-INSTRUMENT.KIND @ DUP RTE-INSTRUMENT-WAVEFORM =
        SWAP RTE-INSTRUMENT-PLOT = OR IF
            _RTE-IPV-ITEM @ _RTE-INSTRUMENT.SERIES-ID @
                _RTE-SRPV-REFERENCE? 0= IF 0 EXIT THEN
        THEN
    THEN
    _RTE-IPV-UNIT-AUTHORITY? 0= IF 0 EXIT THEN
    _RTE-IPV-ITEM-TEXT? 0= IF 0 EXIT THEN
    _RTE-IPV-CORRELATES? 0= IF 0 EXIT THEN
    _RTE-IPV-ID? 0= IF 0 EXIT THEN
    _RTE-IPV-AGGREGATE? ;

: _RTE-INSTRUMENT-PLAN-VALID-BODY  ( -- flag )
    _RTE-IPV-HEADER? 0= IF 0 EXIT THEN
    0 _RTE-IPV-REGION-COUNT ! 0 _RTE-IPV-PRIOR-REGION-ID !
    0 _RTE-IPV-FIRST-REGION-ID !
    _RTE-IPV-REGIONS-A @ _RTE-IPV-REGION !
    _RTE-IPV-REGIONS-A @ _RTE-IPV-REGIONS-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTE-IPV-REGIONS-END !
    _RTE-IPV-REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        _RTE-IPV-REGION? 0= IF 0 UNLOOP EXIT THEN
        RTE-INSTRUMENT-REGION-SIZE _RTE-IPV-REGION +!
    LOOP

    0 _RTE-IPV-COUNT ! 0 _RTE-IPV-READOUTS !
    0 _RTE-IPV-METERS ! 0 _RTE-IPV-STATUSES ! 0 _RTE-IPV-WAVEFORMS !
    0 _RTE-IPV-PLOTS ! 0 _RTE-IPV-POLYLINES !
    0 _RTE-IPV-PATH-POINTS ! 0 _RTE-IPV-PATH-MAX !
    0 _RTE-IPV-UNIT-BYTES ! 0 _RTE-IPV-UNIT-ALIGNED !
    0 _RTE-IPV-UNIT-MAX ! 0 _RTE-IPV-FORMATTED-BYTES !
    0 _RTE-IPV-FORMATTED-MAX !
    0 _RTE-IPV-PRIOR-ID ! 0 _RTE-IPV-LAST-ID !
    _RTE-IPV-REGIONS-A @ _RTE-IPV-REGION !
    0 _RTE-IPV-REGION-USED !
    _RTE-IPV-ITEMS-A @ _RTE-IPV-ITEM !
    _RTE-IPV-ITEMS-U @ RTE-INSTRUMENT-SIZE / 0 ?DO
        _RTE-IPV-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-INSTRUMENT-SIZE _RTE-IPV-ITEM +!
    LOOP
    _RTE-IPV-REGION-USED @ 0= IF 0 EXIT THEN
    _RTE-IPV-REGION @ RTE-INSTRUMENT-REGION-SIZE +
        _RTE-IPV-REGIONS-END @ = ;

: RTE-INSTRUMENT-PLAN-VALID?  ( plan -- flag )
    _RTE-IPV-PLAN !
    0 _RTE-IPV-FIXED-AUTHORITY !
    _RTE-INSTRUMENT-PLAN-VALID-BODY
    _RTE-IPV-FINISH ;

VARIABLE _RTE-LV-L
VARIABLE _RTE-LV-FEATURES

: _RTE-LIMIT-FLOOR?  ( required limits -- flag )
    _RTE-L.UPDATE-BYTES @ U> 0= ;

: _RTE-LIMITS-VALID-BODY  ( limits -- flag )
    DUP RTE-LIMITS-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LV-L !
    _RTE-L.FEATURES @ DUP _RTE-LV-FEATURES !
    DUP _RTE-FEATURE-MASK INVERT AND IF DROP 0 EXIT THEN
    DUP RTE-F-CORE AND 0= IF DROP 0 EXIT THEN
    DUP RTE-F-SERIES AND SWAP RTE-F-INSTRUMENT AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-CONTROL-ITEMS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-CONTROL-DOCUMENTS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-FIELDS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-TASKBARS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-GRID-CELLS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND 0= AND IF 0 EXIT THEN
    _RTE-LV-FEATURES @ RTE-F-DIALOGS AND
    _RTE-LV-FEATURES @ RTE-F-CONTROLS AND 0= AND IF 0 EXIT THEN

    _RTE-LV-L @ _RTE-L.OWNER-RECORDS @ 0=
    _RTE-LV-L @ _RTE-L.LIVE-OWNERS @ 0= OR
    _RTE-LV-L @ _RTE-L.REGIONS @ 0= OR
    _RTE-LV-L @ _RTE-L.OPS @ 0= OR IF 0 EXIT THEN
    _RTE-LV-L @ _RTE-L.LIVE-OWNERS @
    _RTE-LV-L @ _RTE-L.OWNER-RECORDS @ U> IF 0 EXIT THEN
    264 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 64 U< IF 0 EXIT THEN

    _RTE-LV-L @ _RTE-L.RESOURCES @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.CHUNK-BYTES @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.RESOURCE-BYTES @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.IMAGE-WIDTH @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.IMAGE-HEIGHT @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.IMAGE-FORMATS @
    _RTE-LV-FEATURES @ RTE-F-IMAGE AND IF
        DUP 15 INVERT AND SWAP 1 AND 0= OR IF 0 EXIT THEN
    ELSE
        IF 0 EXIT THEN
    THEN

    _RTE-LV-FEATURES @
        RTE-F-VECTOR RTE-F-IMAGE OR RTE-F-INSTRUMENT OR RTE-F-SERIES OR
        RTE-F-CONTROLS OR RTE-F-STATUS-FIELDS OR RTE-F-PANES OR
        RTE-F-CHROME OR AND IF
        _RTE-LV-L @ _RTE-L.OBJECTS @ 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-L @ _RTE-L.PATH-POINTS @
    _RTE-LV-FEATURES @ RTE-F-VECTOR AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.TOTAL-PATH-POINTS @
    _RTE-LV-FEATURES @ RTE-F-VECTOR AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.PATH-POINTS @
    _RTE-LV-L @ _RTE-L.TOTAL-PATH-POINTS @ U> IF 0 EXIT THEN
    _RTE-LV-L @ _RTE-L.GLYPH-RUN-BYTES @ ?DUP IF
        _RTE-LV-L @ _RTE-L.OBJECTS @ 0= IF DROP 0 EXIT THEN
        DUP _RTE-LV-L @ _RTE-L.UTF8-BYTES @ U> IF DROP 0 EXIT THEN
        280 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    ELSE
        _RTE-LV-FEATURES @ RTE-F-CONTROLS RTE-F-STATUS-FIELDS OR RTE-F-PANES OR AND 0= IF
            _RTE-LV-L @ _RTE-L.UTF8-BYTES @ IF 0 EXIT THEN
        THEN
        _RTE-LV-FEATURES @ RTE-F-INSTRUMENT AND IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-PANES AND IF
        _RTE-LV-L @ _RTE-L.UTF8-BYTES @ 0= IF 0 EXIT THEN
        _RTE-LV-L @ _RTE-L.REGIONS @ 2 U< IF 0 EXIT THEN
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 104 U< IF 0 EXIT THEN
        304 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-FIELDS AND IF
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 176 U< IF 0 EXIT THEN
        376 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    \ The smallest DIALOG: the CONTROL prefix and a 56-byte DLG1 header.
    _RTE-LV-FEATURES @ RTE-F-DIALOGS AND IF
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 136 U< IF 0 EXIT THEN
        336 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-STATUS-FIELDS AND IF
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 96 U< IF 0 EXIT THEN
        296 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-CHROME AND IF
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 88 U< IF 0 EXIT THEN
        288 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-CONTROLS AND IF
        _RTE-LV-L @ _RTE-L.OBJECTS @ 0= IF 0 EXIT THEN
        _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND 0= IF
            _RTE-LV-L @ _RTE-L.UTF8-BYTES @ 0= IF 0 EXIT THEN
        THEN
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 80 U< IF 0 EXIT THEN
        280 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-CONTROL-COLLECTIONS AND IF
        _RTE-LV-L @ _RTE-L.OUTBOUND-PAYLOAD @ 152 U< IF 0 EXIT THEN
        352 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN

    _RTE-LV-L @ _RTE-L.SERIES @
    _RTE-LV-FEATURES @ RTE-F-SERIES AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.SAMPLES-APPEND @
    _RTE-LV-FEATURES @ RTE-F-SERIES AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.SERIES-HISTORY @
    _RTE-LV-FEATURES @ RTE-F-SERIES AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-L @ _RTE-L.SAMPLE-SLOTS @
    _RTE-LV-FEATURES @ RTE-F-SERIES AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN
    _RTE-LV-FEATURES @ RTE-F-SERIES AND IF
        _RTE-LV-L @ _RTE-L.SAMPLES-APPEND @
        _RTE-LV-L @ _RTE-L.SERIES-HISTORY @ U> IF 0 EXIT THEN
        _RTE-LV-L @ _RTE-L.SERIES-HISTORY @
        _RTE-LV-L @ _RTE-L.SAMPLE-SLOTS @ U> IF 0 EXIT THEN
    THEN
    _RTE-LV-L @ _RTE-L.MIN-INTERVAL-US @
    _RTE-LV-FEATURES @ RTE-F-CADENCE AND 0<> _RTE-POSITIVE-EXACT? 0= IF
        0 EXIT
    THEN

    _RTE-LV-FEATURES @ RTE-F-IMAGE AND IF
        _RTE-LV-L @ _RTE-L.IMAGE-WIDTH @
        _RTE-LV-L @ _RTE-L.IMAGE-HEIGHT @ _RTE-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        4 _RTE-UMUL? 0= IF DROP 0 EXIT THEN
        _RTE-LV-L @ _RTE-L.RESOURCE-BYTES @ U> IF 0 EXIT THEN
        280 _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-VECTOR AND IF
        _RTE-LV-L @ _RTE-L.PATH-POINTS @ 8 _RTE-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        280 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-INSTRUMENT AND IF
        _RTE-LV-L @ _RTE-L.GLYPH-RUN-BYTES @ 304 _RTE-UADD? 0= IF
            DROP 0 EXIT
        THEN
        312 MAX _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTE-LV-FEATURES @ RTE-F-SERIES AND IF
        _RTE-LV-L @ _RTE-L.SAMPLES-APPEND @ 16 _RTE-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        240 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        312 MAX _RTE-LV-L @ _RTE-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    -1 ;

: RTE-LIMITS-VALID?  ( limits -- flag )
    DUP RTE-LIMITS-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP RTE-LIMITS-SIZE _RTE-LV-L 8 MSPAN-OVERLAP? IF DROP 0 EXIT THEN
    DUP RTE-LIMITS-SIZE _RTE-LV-FEATURES 8 MSPAN-OVERLAP? IF DROP 0 EXIT THEN
    DUP _RTE-LV-L !
    _RTE-LIMITS-VALID-BODY
    0 _RTE-LV-L !
    0 _RTE-LV-FEATURES ! ;

: _RTE-DROP3  ( x1 x2 x3 -- )
    2DROP DROP ;

: _RTE-MODE?  ( mode -- flag )
    DUP RTE-RETAINED-DELTA =
    OVER RTE-RETAINED-REPLACE-START = OR
    OVER RTE-RETAINED-REPLACE-CONTINUE = OR
    OVER RTE-RETAINED-LAYOUT-START = OR
    SWAP RTE-RETAINED-LAYOUT-CONTINUE = OR ;

: _RTE-DISPOSITION?  ( disposition -- flag )
    DUP RTE-COMMIT = SWAP RTE-COMMIT-AND-REVEAL = OR ;

: RTE-VALID?  ( facade -- flag )
    DUP RTE-FACADE-SIZE _RTE-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTE-F.MAGIC @ _RTE-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RTE-F.RESERVED @ IF DROP 0 EXIT THEN
    DUP _RTE-F.SIZE @ RTE-FACADE-SIZE <> IF DROP 0 EXIT THEN
    DUP _RTE-F.SELF @ OVER <> IF DROP 0 EXIT THEN
    DUP _RTE-F.CONTEXT @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-F.DISJOINT-XT @ 0=
    OVER _RTE-F.STATUS-XT @ 0= OR
    OVER _RTE-F.OWNER-OPEN-XT @ 0= OR
    OVER _RTE-F.OWNER-STATE-XT @ 0= OR
    OVER _RTE-F.RETAINED-BEGIN-XT @ 0= OR
    OVER _RTE-F.REGION-DEF-XT @ 0= OR
    OVER _RTE-F.RETAINED-SEAL-XT @ 0= OR
    OVER _RTE-F.RETAINED-CANCEL-XT @ 0= OR
    OVER _RTE-F.OWNER-DROP-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.LIMITS-XT @ 0=
    OVER _RTE-F.GLYPH-RUN-DEF-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.GLYPH-RUN-PREFLIGHT-XT @ 0=
    OVER _RTE-F.UPDATE-STATE-XT @ 0= OR
    OVER _RTE-F.GLYPH-RUN-REPLACE-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.CONTROL-PREFLIGHT-XT @ 0=
    OVER _RTE-F.CONTROL-DEF-XT @ 0= OR
    OVER _RTE-F.CONTROL-REPLACE-XT @ 0= OR
    OVER _RTE-F.CONTROL-DROP-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.HYBRID-PREFLIGHT-XT @ 0=
    OVER _RTE-F.INSTRUMENT-DEF-XT @ 0= OR
    OVER _RTE-F.STATIC-DEF-XT @ 0= OR
    OVER _RTE-F.STATIC-REPLACE-XT @ 0= OR
    OVER _RTE-F.SERIES-DEFINE-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.OWNER-RESIZE-XT @ 0=
    OVER _RTE-F.OWNER-QUOTAS-XT @ 0= OR
    OVER _RTE-F.ADMISSION-NEEDS-XT @ 0= OR
    OVER _RTE-F.STORAGE-GROW-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.RESOURCE-UPLOAD-XT @ 0=
    OVER _RTE-F.RESOURCE-DROP-XT @ 0= OR
    OVER _RTE-F.RESOURCE-CANCEL-XT @ 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-F.JOB-XT @ 0=
    OVER _RTE-F.JOB-CLEAR-XT @ 0= OR
    OVER _RTE-F.PIXELS-ASK-XT @ 0= OR
    OVER _RTE-F.PIXELS-XT @ 0= OR
    OVER _RTE-F.RESOURCE-WANTS-XT @ 0= OR
    OVER _RTE-F.RESOURCE-FEED-XT @ 0= OR
    OVER _RTE-F.REGION-DROP-XT @ 0= OR IF DROP 0 EXIT THEN
    DROP -1 ;

: RTE-STORAGE-DISJOINT?  ( a u facade -- flag )
    DUP RTE-VALID? 0= IF _RTE-DROP3 0 EXIT THEN
    >R
    2DUP _RTE-BYTE-SPAN? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP _RTE-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ RTE-FACADE-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _RTE-F.CONTEXT @ R> _RTE-F.DISJOINT-XT @ EXECUTE
    DUP _RTE-BOOL? 0= IF DROP 0 THEN ;

\ ---------------------------------------------------------------------
\  Admitted copies
\ ---------------------------------------------------------------------
\ Each admission boundary, the hybrid preflight and the family batch
\ preflight, keeps a copy of what it last admitted.  An item equal to its
\ copy in every byte that its own checks read, against the same context,
\ passes those checks again, so they are not repeated.  Checks that read
\ anything else, such as identity, order, offsets and totals, run for every
\ item.  Only the boundary writes its copy, and only from items it has just
\ checked.  The copy lives in a block the engine takes from the memory
\ source RTE-ADMITTED-MEMORY! gives it; every caller span an admission
\ reads or writes is proved apart from that block.  Without a memory source
\ nothing is kept and every item is checked.
\
\ A store: its block and the block's bytes, the bytes its copy uses (zero
\ for none), and what the last admission needed, which the next one grows
\ the block to before its first proof.  The copy is a sequence of records,
\ one for each plan: the record's bytes, its kind, its items, its text or
\ span bytes, the first 120 bytes of its plan's header, the items, then the
\ bytes in item order.
: _RTE-AM.A     ( store -- a ) ;
: _RTE-AM.U     ( store -- a ) 8 + ;
: _RTE-AM.USED  ( store -- a ) 16 + ;
: _RTE-AM.NEED  ( store -- a ) 24 + ;
32 CONSTANT _RTE-AM-SIZE
CREATE _RTE-AM-HYBRID-MEM _RTE-AM-SIZE 7 + ALLOT
_RTE-AM-HYBRID-MEM 7 + -8 AND CONSTANT _RTE-AM-HYBRID
CREATE _RTE-AM-FAMILY-MEM _RTE-AM-SIZE 7 + ALLOT
_RTE-AM-FAMILY-MEM 7 + -8 AND CONSTANT _RTE-AM-FAMILY
VARIABLE _RTE-AM-MEMORY     \ the memory source, or 0
VARIABLE _RTE-AM-S          \ the store of the admission in progress, or 0
VARIABLE _RTE-AM-W          \ bytes of the copy being written
VARIABLE _RTE-AM-SHORT      \ true once the block cannot hold the copy
VARIABLE _RTE-AM-R          \ the copy record of the plan being checked
VARIABLE _RTE-AM-J          \ the record's next run
VARIABLE _RTE-AM-N          \ the record's runs
VARIABLE _RTE-AM-RUN        \ run J
VARIABLE _RTE-AM-TEXT       \ run J's text
VARIABLE _RTE-AM-KIND
VARIABLE _RTE-AM-PLAN
VARIABLE _RTE-AM-END
VARIABLE _RTE-AM-W-PLAN
VARIABLE _RTE-AM-W-ITEMS
VARIABLE _RTE-AM-W-N
VARIABLE _RTE-AM-W-TEXT
VARIABLE _RTE-AM-W-TEXT-U
VARIABLE _RTE-AM-W-BYTES
VARIABLE _RTE-AM-AT         \ where the next span's bytes are, in a record
VARIABLE _RTE-AM-C          \ the control being compared
1 CONSTANT _RTE-AM-K-GLYPH
2 CONSTANT _RTE-AM-K-CONTROL
152 CONSTANT _RTE-AM-RECORD

\ The copy's record of KIND for PLAN, whose first 120 header bytes it
\ holds, or 0.
: _RTE-AM-FIND  ( kind plan -- record|0 )
    _RTE-AM-PLAN ! _RTE-AM-KIND !
    _RTE-AM-S @ ?DUP 0= IF 0 EXIT THEN
    DUP _RTE-AM.USED @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-AM.A @ SWAP _RTE-AM.USED @ OVER + _RTE-AM-END !
    BEGIN DUP _RTE-AM-END @ U< WHILE
        DUP 8 + @ _RTE-AM-KIND @ = IF
            DUP 32 + 120 _RTE-AM-PLAN @ 120 COMPARE 0= IF EXIT THEN
        THEN
        DUP @ +
    REPEAT DROP 0 ;

\ Start comparing PLAN's runs with its record, if the copy holds one.
: _RTE-AM-RUNS-BEGIN  ( plan -- )
    _RTE-AM-K-GLYPH SWAP _RTE-AM-FIND DUP _RTE-AM-R ! ?DUP 0= IF EXIT THEN
    DUP 16 + @ _RTE-AM-N ! 0 _RTE-AM-J !
    _RTE-AM-RECORD + DUP _RTE-AM-RUN !
    _RTE-AM-N @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RTE-AM-TEXT ! ;

: _RTE-AM-RUN-NEXT  ( -- )
    _RTE-AM-RUN @ _RTE-LPI.TEXT-CAPACITY @ _RTE-AM-TEXT +!
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RTE-AM-RUN +! 1 _RTE-AM-J +! ;

\ Whether the record's run J comes before ITEM's place in row-major order.
: _RTE-AM-RUN-BEFORE?  ( item -- flag )
    _RTE-AM-RUN @ _RTE-LPI.ROW @ OVER _RTE-LPI.ROW @ 2DUP <> IF
        < NIP EXIT
    THEN 2DROP
    _RTE-AM-RUN @ _RTE-LPI.COL @ SWAP _RTE-LPI.COL @ < ;

\ Whether ITEM, a visible run whose TEXT has already been bounded, equals
\ the record's run at its place in every byte but its identity, text
\ included.  Visible runs come row by row and left to right, so the search
\ resumes where the last one stopped; anything else only finds no run.
: _RTE-AM-RUN-SAME?  ( item text -- flag )
    _RTE-AM-R @ 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-LPI.VISIBLE @ 0= IF 2DROP 0 EXIT THEN
    BEGIN
        _RTE-AM-J @ _RTE-AM-N @ U< 0= IF 2DROP 0 EXIT THEN
        _RTE-AM-RUN @ _RTE-LPI.VISIBLE @ 0= IF 2DROP 0 EXIT THEN
        OVER _RTE-AM-RUN-BEFORE?
    WHILE _RTE-AM-RUN-NEXT REPEAT
    OVER _RTE-LPI.ROW @ _RTE-AM-RUN @ _RTE-LPI.ROW @ <>
    2 PICK _RTE-LPI.COL @ _RTE-AM-RUN @ _RTE-LPI.COL @ <> OR IF
        2DROP 0 EXIT
    THEN
    OVER 8 + RTE-GLYPH-RUN-PLAN-ITEM-SIZE 8 -
    _RTE-AM-RUN @ 8 + RTE-GLYPH-RUN-PLAN-ITEM-SIZE 8 - COMPARE IF
        2DROP 0 _RTE-AM-RUN-NEXT EXIT
    THEN
    SWAP _RTE-LPI.TEXT-CAPACITY @ _RTE-AM-TEXT @ OVER COMPARE 0=
    _RTE-AM-RUN-NEXT ;

\ Start comparing PLAN's controls with its record, if the copy holds one.
: _RTE-AM-CONTROLS-BEGIN  ( plan -- )
    _RTE-AM-K-CONTROL SWAP _RTE-AM-FIND DUP _RTE-AM-R ! ?DUP 0= IF EXIT THEN
    DUP 16 + @ _RTE-AM-N ! 0 _RTE-AM-J !
    _RTE-AM-RECORD + DUP _RTE-AM-RUN !
    _RTE-AM-N @ RTE-CONTROL-SIZE * + _RTE-AM-TEXT ! ;

: _RTE-AM-CONTROL-NEXT  ( -- )
    _RTE-AM-RUN @ DUP _RTE-CONTROL.LABEL-U @ OVER _RTE-CONTROL.SHORTCUT-U @ +
        SWAP _RTE-CONTROL.CONTENT-U @ + _RTE-AM-TEXT +!
    RTE-CONTROL-SIZE _RTE-AM-RUN +! 1 _RTE-AM-J +! ;

\ The record parts the control checks read but for its identity, its
\ parent and its span addresses, and whether it has a parent.
: _RTE-AM-CONTROL-PARTS=  ( control copy -- flag )
    OVER 16 2 PICK 16 COMPARE IF 2DROP 0 EXIT THEN
    OVER 24 + 32 2 PICK 24 + 32 COMPARE IF 2DROP 0 EXIT THEN
    OVER 64 + 56 2 PICK 64 + 56 COMPARE IF 2DROP 0 EXIT THEN
    OVER 128 + 8 2 PICK 128 + 8 COMPARE IF 2DROP 0 EXIT THEN
    OVER 144 + 8 2 PICK 144 + 8 COMPARE IF 2DROP 0 EXIT THEN
    OVER 160 + 40 2 PICK 160 + 40 COMPARE IF 2DROP 0 EXIT THEN
    _RTE-CONTROL.PARENT @ 0= SWAP _RTE-CONTROL.PARENT @ 0= = ;

\ Whether the span's bytes equal the record's at AT, which moves past them.
: _RTE-AM-SPAN=  ( a u -- flag )
    DUP >R _RTE-AM-AT @ R@ COMPARE 0= R> _RTE-AM-AT +! ;

\ Whether CONTROL, whose spans have already been bounded, equals the
\ record's control in its place: in its parts, and in its label, shortcut
\ and content bytes.  Controls are compared in order.  A field's or a
\ dialog's content is checked together with its label's place, so each is
\ always checked.
: _RTE-AM-CONTROL-SAME?  ( control -- flag )
    _RTE-AM-C !
    _RTE-AM-R @ 0= IF 0 EXIT THEN
    _RTE-AM-J @ _RTE-AM-N @ U< 0= IF 0 EXIT THEN
    _RTE-AM-TEXT @ _RTE-AM-AT !
    _RTE-AM-C @ _RTE-CONTROL.KIND @ DUP RTE-CONTROL-FIELD <>
        SWAP RTE-CONTROL-DIALOG <> AND IF
        _RTE-AM-C @ _RTE-AM-RUN @ _RTE-AM-CONTROL-PARTS=
    ELSE 0 THEN
    DUP IF
        DROP
        _RTE-AM-C @ DUP _RTE-CONTROL.LABEL-A @ SWAP _RTE-CONTROL.LABEL-U @
            _RTE-AM-SPAN=
        _RTE-AM-C @ DUP _RTE-CONTROL.SHORTCUT-A @
            SWAP _RTE-CONTROL.SHORTCUT-U @ _RTE-AM-SPAN= AND
        _RTE-AM-C @ DUP _RTE-CONTROL.CONTENT-A @
            SWAP _RTE-CONTROL.CONTENT-U @ _RTE-AM-SPAN= AND
    THEN
    _RTE-AM-CONTROL-NEXT ;

\ CONTROL plan validation performs exactly one pass over the caller's item
\ bank.  Besides full intrinsic validation it proves header correlation,
\ contiguous parent-first identity, fixed-depth menu graph/order/state,
\ standalone semantic collection roots, and the exact scalar aggregates
\ consumed by provider admission.  A nonzero FACADE adds storage-authority
\ checks to that same pass; it never triggers a second item traversal.
VARIABLE _RTE-CPV-PLAN
VARIABLE _RTE-CPV-FACADE
VARIABLE _RTE-CPV-ITEM
VARIABLE _RTE-CPV-ITEMS-A
VARIABLE _RTE-CPV-ITEMS-U
VARIABLE _RTE-CPV-FIRST-ID
VARIABLE _RTE-CPV-PRIOR-ID
VARIABLE _RTE-CPV-COUNT
VARIABLE _RTE-CPV-BYTES
VARIABLE _RTE-CPV-ALIGNED-BYTES
VARIABLE _RTE-CPV-MAX-ITEM-BYTES
VARIABLE _RTE-CPV-LAST-ID
VARIABLE _RTE-CPV-ROOTS
VARIABLE _RTE-CPV-COLLECTIONS
VARIABLE _RTE-CPV-ITEM-VIEWS
VARIABLE _RTE-CPV-FIELDS
VARIABLE _RTE-CPV-DOCUMENTS
VARIABLE _RTE-CPV-CONTENT-ITEMS
VARIABLE _RTE-CPV-UTF8-BYTES
VARIABLE _RTE-CPV-ROOT-ID
VARIABLE _RTE-CPV-ITEM-BYTES
VARIABLE _RTE-CPV-ITEM-UTF8
VARIABLE _RTE-CPV-ITEM-ALIGNED
VARIABLE _RTE-CPV-SPAN-A
VARIABLE _RTE-CPV-SPAN-U
VARIABLE _RTE-CPV-PHASE
VARIABLE _RTE-CPV-GROUP-ACTIVE
VARIABLE _RTE-CPV-GROUP-PARENT
VARIABLE _RTE-CPV-PRIOR-ORDER
VARIABLE _RTE-CPV-OPEN-SEEN
VARIABLE _RTE-CPV-SELECTED-SEEN
VARIABLE _RTE-CPV-PARENT-ID
VARIABLE _RTE-CPV-PARENT-INDEX
VARIABLE _RTE-CPV-PARENT-OFFSET
VARIABLE _RTE-CPV-PARENT-RECORD
VARIABLE _RTE-CPV-CONTROL-BYTES-A
VARIABLE _RTE-CPV-CONTROL-BYTES-U
VARIABLE _RTE-CPV-FIXED-AUTHORITY
\ A plan whose controls keep the identities of the frame on screen, as a
\ DELTA's batch does, need not number them contiguously: each parent is
\ then found by its identity among the controls of its root.  The family
\ admission sets this for a DELTA's batch; nothing else does.
VARIABLE _RTE-CPV-INHERITED
0 _RTE-CPV-INHERITED !
\ The record of the current root.
VARIABLE _RTE-CPV-ROOT-RECORD

0 CONSTANT _RTE-CPV-PHASE-MENUBAR
1 CONSTANT _RTE-CPV-PHASE-MENU
2 CONSTANT _RTE-CPV-PHASE-ROW
3 CONSTANT _RTE-CPV-PHASE-STANDALONE
4 CONSTANT _RTE-CPV-PHASE-TABSET
5 CONSTANT _RTE-CPV-PHASE-TAB
6 CONSTANT _RTE-CPV-PHASE-TASKBAR

: _RTE-CPV-FINISH  ( x -- x )
    0 _RTE-CPV-PLAN !
    0 _RTE-CPV-FACADE !
    0 _RTE-CPV-ITEM !
    0 _RTE-CPV-ITEMS-A !
    0 _RTE-CPV-ITEMS-U !
    0 _RTE-CPV-FIRST-ID !
    0 _RTE-CPV-PRIOR-ID !
    0 _RTE-CPV-COUNT !
    0 _RTE-CPV-BYTES !
    0 _RTE-CPV-ALIGNED-BYTES !
    0 _RTE-CPV-MAX-ITEM-BYTES !
    0 _RTE-CPV-LAST-ID !
    0 _RTE-CPV-ROOTS !
    0 _RTE-CPV-COLLECTIONS !
    0 _RTE-CPV-ITEM-VIEWS !
    0 _RTE-CPV-FIELDS !
    0 _RTE-CPV-DOCUMENTS !
    0 _RTE-CPV-CONTENT-ITEMS !
    0 _RTE-CPV-UTF8-BYTES !
    0 _RTE-CPV-ROOT-ID !
    0 _RTE-CPV-ITEM-BYTES !
    0 _RTE-CPV-ITEM-UTF8 !
    0 _RTE-CPV-ITEM-ALIGNED !
    0 _RTE-CPV-SPAN-A !
    0 _RTE-CPV-SPAN-U !
    0 _RTE-CPV-PHASE !
    0 _RTE-CPV-GROUP-ACTIVE !
    0 _RTE-CPV-GROUP-PARENT !
    0 _RTE-CPV-PRIOR-ORDER !
    0 _RTE-CPV-OPEN-SEEN !
    0 _RTE-CPV-SELECTED-SEEN !
    0 _RTE-CPV-PARENT-ID !
    0 _RTE-CPV-PARENT-INDEX !
    0 _RTE-CPV-PARENT-OFFSET !
    0 _RTE-CPV-PARENT-RECORD !
    0 _RTE-CPV-ROOT-RECORD !
    0 _RTE-CPV-CONTROL-BYTES-A !
    0 _RTE-CPV-CONTROL-BYTES-U !
    0 _RTE-CPV-FIXED-AUTHORITY ! ;

: _RTE-CPV-HEADER?  ( -- flag )
    _RTE-CPV-FIXED-AUTHORITY @ 0= IF
        _RTE-CPV-PLAN @ RTE-CONTROL-PLAN-SIZE _RTE-SPAN? 0= IF
            0 EXIT
        THEN
        _RTE-CPV-PLAN @ RTE-CONTROL-PLAN-SIZE
            _RTE-CONTENT-SCRATCH-DISJOINT? 0= IF 0 EXIT THEN
        _RTE-CPV-FACADE @ IF
            _RTE-CPV-PLAN @ RTE-CONTROL-PLAN-SIZE _RTE-CPV-FACADE @
                RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
        THEN
    THEN
    _RTE-CPV-PLAN @ _RTE-CP.OWNER @ 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.GENERATION @ 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.SURFACE-COLS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.SURFACE-ROWS @ DUP 0= IF
        DROP 0 EXIT
    THEN _RTE-U32? 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.REGION-ID @ 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.REGION-Z @ _RTE-I32? 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.RESERVED @ IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.REGION-X @
    _RTE-CPV-PLAN @ _RTE-CP.REGION-Y @
    _RTE-CPV-PLAN @ _RTE-CP.REGION-COLS @
    _RTE-CPV-PLAN @ _RTE-CP.REGION-ROWS @
    _RTE-CPV-PLAN @ _RTE-CP.CLIP-X @
    _RTE-CPV-PLAN @ _RTE-CP.CLIP-Y @
    _RTE-CPV-PLAN @ _RTE-CP.CLIP-COLS @
    _RTE-CPV-PLAN @ _RTE-CP.CLIP-ROWS @
    _RTE-CPV-PLAN @ _RTE-CP.REGION-FLAGS @
    _RTE-CPV-PLAN @ _RTE-CP.SURFACE-COLS @
    _RTE-CPV-PLAN @ _RTE-CP.SURFACE-ROWS @
        _RTE-REGION-GEOMETRY? 0= IF 0 EXIT THEN
    _RTE-CPV-PLAN @ _RTE-CP.ITEMS-A @ _RTE-CPV-ITEMS-A !
    _RTE-CPV-PLAN @ _RTE-CP.ITEMS-U @ _RTE-CPV-ITEMS-U !
    _RTE-CPV-FIXED-AUTHORITY @ 0= IF
        _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEMS-U @
            _RTE-SPAN? 0= IF 0 EXIT THEN
        _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEMS-U @
            _RTE-CONTENT-SCRATCH-DISJOINT? 0= IF 0 EXIT THEN
        _RTE-CPV-ITEMS-U @ RTE-CONTROL-SIZE MOD IF 0 EXIT THEN
        _RTE-CPV-PLAN @ RTE-CONTROL-PLAN-SIZE
            _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEMS-U @ MSPAN-OVERLAP? IF
            0 EXIT
        THEN
        _RTE-CPV-FACADE @ IF
            _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEMS-U @ _RTE-CPV-FACADE @
                RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
        THEN
    THEN
    -1 ;

: _RTE-CPV-BYTES-AUTHORITY?  ( a u -- flag )
    _RTE-CPV-SPAN-U ! _RTE-CPV-SPAN-A !
    _RTE-CPV-SPAN-U @ 0= IF _RTE-CPV-SPAN-A @ 0= EXIT THEN
    _RTE-CPV-FIXED-AUTHORITY @ IF
        _RTE-CPV-CONTROL-BYTES-U @ 0= IF 0 EXIT THEN
        _RTE-CPV-SPAN-A @ _RTE-CPV-CONTROL-BYTES-A @ U< IF 0 EXIT THEN
        _RTE-CPV-SPAN-A @ _RTE-CPV-SPAN-U @ +
        _RTE-CPV-CONTROL-BYTES-A @ _RTE-CPV-CONTROL-BYTES-U @ +
            U> IF 0 EXIT THEN
        -1 EXIT
    THEN
    _RTE-CPV-SPAN-A @ _RTE-CPV-SPAN-U @
        _RTE-CPV-PLAN @ RTE-CONTROL-PLAN-SIZE MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    _RTE-CPV-SPAN-A @ _RTE-CPV-SPAN-U @
        _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEMS-U @ MSPAN-OVERLAP? IF
        0 EXIT
    THEN
    _RTE-CPV-FACADE @ IF
        _RTE-CPV-SPAN-A @ _RTE-CPV-SPAN-U @ _RTE-CPV-FACADE @
            RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    THEN
    -1 ;

: _RTE-CPV-ITEM-CORRELATES?  ( -- flag )
    _RTE-CPV-ITEM @ _RTE-CONTROL.OWNER @
        _RTE-CPV-PLAN @ _RTE-CP.OWNER @ <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.GENERATION @
        _RTE-CPV-PLAN @ _RTE-CP.GENERATION @ <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.REGION @
        _RTE-CPV-PLAN @ _RTE-CP.REGION-ID @ <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ROOT-HEIGHT @
        _RTE-CPV-PLAN @ _RTE-CP.REGION-ROWS @ <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ROOT-WIDTH @
        _RTE-CPV-PLAN @ _RTE-CP.REGION-COLS @ <> IF 0 EXIT THEN
    -1 ;

: _RTE-CPV-ITEM-STRUCTURAL?  ( -- flag )
    _RTE-CPV-ITEM @ RTE-CONTROL-SIZE _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL-FIELDS? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ DUP RTE-CONTROL-FIELD =
        SWAP RTE-CONTROL-DIALOG = OR IF
        _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-A @
        _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-U @
            _RTE-CONTROL-CONTENT-SPAN? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL-CONTENT? ;

: _RTE-CPV-ITEM-BYTES-AUTHORITY?  ( -- flag )
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-U @
        _RTE-CPV-BYTES-AUTHORITY? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-U @
        _RTE-CPV-BYTES-AUTHORITY? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-U @
        _RTE-CPV-BYTES-AUTHORITY? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL-SPANS-DISJOINT? ;

: _RTE-CPV-ITEM-TEXT?  ( -- flag )
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-FIELD = IF
        _RTE-CPV-ITEM @ _RTE-FIELD-CONTENT? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-DIALOG = IF
        _RTE-CPV-ITEM @ _RTE-DIALOG-CONTENT? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL-LABELS? ;

: _RTE-CPV-ID?  ( -- flag )
    _RTE-CPV-INHERITED @ IF
        \ Kept identities: nonzero, and the last is the largest.
        _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-CPV-COUNT @ 0= IF DUP _RTE-CPV-FIRST-ID ! THEN
        DUP _RTE-CPV-PRIOR-ID !
        _RTE-CPV-LAST-ID @ 2DUP U< IF SWAP THEN DROP _RTE-CPV-LAST-ID !
        -1 EXIT
    THEN
    _RTE-CPV-COUNT @ 0= IF
        _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ DUP _RTE-CPV-FIRST-ID !
        DUP _RTE-CPV-PRIOR-ID !
        _RTE-CPV-LAST-ID !
        -1 EXIT
    THEN
    _RTE-CPV-PRIOR-ID @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ DUP _RTE-CPV-PRIOR-ID !
    _RTE-CPV-LAST-ID !
    -1 ;

\ With kept identities the parent is the record of its identity among the
\ current root's controls before this one.
: _RTE-CPV-PARENT-FOUND?  ( -- flag )
    _RTE-CPV-ITEM @ _RTE-CONTROL.PARENT @ DUP 0= IF DROP 0 EXIT THEN
    DUP _RTE-CPV-PARENT-ID !
    _RTE-CPV-ROOT-RECORD @ DUP 0= IF 2DROP 0 EXIT THEN
    _RTE-CPV-ITEM @ SWAP ?DO
        I _RTE-CONTROL.ID @ OVER = IF
            DROP I _RTE-CPV-PARENT-RECORD ! -1 UNLOOP EXIT
        THEN
    RTE-CONTROL-SIZE +LOOP
    DROP 0 ;

: _RTE-CPV-PARENT-RECORD?  ( -- flag )
    _RTE-CPV-INHERITED @ IF _RTE-CPV-PARENT-FOUND? EXIT THEN
    \ Contiguous identities make the already-validated parent an O(1)
    \ lookup at ITEMS-A + (parent - FIRST-ID) * CONTROL-SIZE.
    _RTE-CPV-ITEM @ _RTE-CONTROL.PARENT @ DUP 0= IF DROP 0 EXIT THEN
    DUP _RTE-CPV-PARENT-ID !
    DUP _RTE-CPV-ROOT-ID @ U< IF DROP 0 EXIT THEN
    _RTE-CPV-FIRST-ID @ U< IF 0 EXIT THEN
    _RTE-CPV-PARENT-ID @ _RTE-CPV-FIRST-ID @ -
        DUP _RTE-CPV-PARENT-INDEX !
    _RTE-CPV-COUNT @ U< 0= IF 0 EXIT THEN
    _RTE-CPV-PARENT-INDEX @ RTE-CONTROL-SIZE _RTE-UMUL? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-CPV-PARENT-OFFSET !
    _RTE-CPV-ITEMS-A @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CPV-PARENT-RECORD !
    _RTE-CONTROL.ID @ _RTE-CPV-PARENT-ID @ = ;

\ A group is the run of controls under one parent, and the groups follow
\ their parents' places, which with contiguous identities is their order.
: _RTE-CPV-GROUP-RESET  ( -- )
    -1 _RTE-CPV-GROUP-ACTIVE !
    _RTE-CPV-PARENT-RECORD @ _RTE-CPV-GROUP-PARENT !
    _RTE-CPV-ITEM @ _RTE-CONTROL.ORDER @ _RTE-CPV-PRIOR-ORDER !
    0 _RTE-CPV-OPEN-SEEN !
    0 _RTE-CPV-SELECTED-SEEN ! ;

: _RTE-CPV-GROUP-ORDER?  ( -- flag )
    _RTE-CPV-GROUP-ACTIVE @ 0= IF _RTE-CPV-GROUP-RESET -1 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CPV-GROUP-PARENT @ U< IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CPV-GROUP-PARENT @ <> IF
        _RTE-CPV-GROUP-RESET -1 EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ORDER @
        _RTE-CPV-PRIOR-ORDER @ U> 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.ORDER @ _RTE-CPV-PRIOR-ORDER !
    -1 ;

: _RTE-CPV-GROUP-STATE?  ( -- flag )
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-MENU = IF
        _RTE-CPV-ITEM @ _RTE-CONTROL.STATE @ RTE-CONTROL-OPEN AND IF
            _RTE-CPV-OPEN-SEEN @ IF 0 EXIT THEN
            -1 _RTE-CPV-OPEN-SEEN !
        THEN
        _RTE-CPV-ITEM @ _RTE-CONTROL.STATE @
            RTE-CONTROL-SELECTED AND IF
            _RTE-CPV-SELECTED-SEEN @ IF 0 EXIT THEN
            -1 _RTE-CPV-SELECTED-SEEN !
        THEN
        -1 EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.STATE @ RTE-CONTROL-SELECTED AND IF
        _RTE-CPV-SELECTED-SEEN @ IF 0 EXIT THEN
        -1 _RTE-CPV-SELECTED-SEEN !
    THEN
    -1 ;

: _RTE-CPV-GROUP?  ( -- flag )
    _RTE-CPV-GROUP-ORDER? 0= IF 0 EXIT THEN
    _RTE-CPV-GROUP-STATE? ;

: _RTE-CPV-PHASE-MENU?  ( -- flag )
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-ROW = IF 0 EXIT THEN
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-MENUBAR = IF
        _RTE-CPV-PHASE-MENU _RTE-CPV-PHASE !
        0 _RTE-CPV-GROUP-ACTIVE !
    THEN
    _RTE-CPV-PARENT-RECORD? 0= IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CONTROL.KIND @
        RTE-CONTROL-MENU-BAR <> IF 0 EXIT THEN
    _RTE-CPV-GROUP? ;

: _RTE-CPV-PHASE-ROW?  ( -- flag )
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-MENUBAR = IF 0 EXIT THEN
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-MENU = IF
        _RTE-CPV-PHASE-ROW _RTE-CPV-PHASE !
        0 _RTE-CPV-GROUP-ACTIVE !
    THEN
    _RTE-CPV-PARENT-RECORD? 0= IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CONTROL.KIND @
        RTE-CONTROL-MENU <> IF 0 EXIT THEN
    _RTE-CPV-GROUP? ;

: _RTE-CPV-PHASE-TAB?  ( -- flag )
    _RTE-CPV-PHASE @ DUP _RTE-CPV-PHASE-TABSET =
    SWAP _RTE-CPV-PHASE-TAB = OR 0= IF 0 EXIT THEN
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-TABSET = IF
        _RTE-CPV-PHASE-TAB _RTE-CPV-PHASE !
        0 _RTE-CPV-GROUP-ACTIVE !
    THEN
    _RTE-CPV-PARENT-RECORD? 0= IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CONTROL.KIND @
        RTE-CONTROL-TABSET <> IF 0 EXIT THEN
    _RTE-CPV-GROUP? ;

: _RTE-CPV-TASK-SLOT-DISJOINT? ( prior -- flag )
    DUP _RTE-CONTROL.COL @ OVER _RTE-CONTROL.WIDTH @ +
        _RTE-CPV-ITEM @ _RTE-CONTROL.COL @ U> 0= IF DROP -1 EXIT THEN
    _RTE-CONTROL.COL @
        _RTE-CPV-ITEM @ _RTE-CONTROL.COL @
        _RTE-CPV-ITEM @ _RTE-CONTROL.WIDTH @ + U< 0= ;

: _RTE-CPV-PHASE-TASK? ( -- flag )
    _RTE-CPV-PHASE @ _RTE-CPV-PHASE-TASKBAR <> IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD? 0= IF 0 EXIT THEN
    _RTE-CPV-PARENT-RECORD @ _RTE-CONTROL.KIND @
        RTE-CONTROL-TASKBAR <> IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.COL @
    _RTE-CPV-ITEM @ _RTE-CONTROL.WIDTH @ +
        _RTE-CPV-PARENT-RECORD @ _RTE-CONTROL.WIDTH @ U> IF 0 EXIT THEN
    _RTE-CPV-GROUP? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @
    _RTE-CPV-PARENT-RECORD @ RTE-CONTROL-SIZE + ?DO
        I _RTE-CPV-TASK-SLOT-DISJOINT? 0= IF 0 UNLOOP EXIT THEN
    RTE-CONTROL-SIZE +LOOP -1 ;

: _RTE-CPV-ROOT-START  ( phase -- )
    _RTE-CPV-PHASE !
    _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ _RTE-CPV-ROOT-ID !
    _RTE-CPV-ITEM @ _RTE-CPV-ROOT-RECORD !
    0 _RTE-CPV-GROUP-ACTIVE !
    0 _RTE-CPV-GROUP-PARENT !
    0 _RTE-CPV-PRIOR-ORDER !
    0 _RTE-CPV-OPEN-SEEN !
    0 _RTE-CPV-SELECTED-SEEN ! ;

\ One plan may concatenate complete per-document menu forests and standalone
\ semantic collection roots.  A TABSET may be followed by its ordered TAB
\ children before the next root.  Object IDs remain globally contiguous,
\ while each new root resets only root-local order and selection state and
\ becomes the lower bound for later parents.  Thus no descendant can attach
\ back across an intervening root.
: _RTE-CPV-GRAPH?  ( -- flag )
    _RTE-CPV-ID? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @
        _RTE-CONTROL-ROOT-KIND? IF
        _RTE-CPV-ITEM @ _RTE-CONTROL.PARENT @ IF 0 EXIT THEN
        _RTE-CPV-ROOTS @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
            _RTE-CPV-ROOTS !
        _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @
            RTE-CONTROL-MENU-BAR = IF
            _RTE-CPV-PHASE-MENUBAR
        ELSE
            _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @
                RTE-CONTROL-TABSET = IF
                _RTE-CPV-PHASE-TABSET
            ELSE
                _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @
                    RTE-CONTROL-TASKBAR = IF
                    _RTE-CPV-PHASE-TASKBAR
                ELSE _RTE-CPV-PHASE-STANDALONE THEN
            THEN
        THEN
        _RTE-CPV-ROOT-START
        -1 EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ _RTE-CONTROL-TASK-ENTRY? IF
        _RTE-CPV-PHASE-TASK? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-MENU = IF
        _RTE-CPV-PHASE-MENU? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-TAB = IF
        _RTE-CPV-PHASE-TAB? EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ DUP
        RTE-CONTROL-MENU-ITEM =
    SWAP RTE-CONTROL-MENU-SEPARATOR = OR IF
        _RTE-CPV-PHASE-ROW? EXIT
    THEN
    0 ;

: _RTE-CPV-ITEM-AGGREGATE?  ( -- flag )
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-U @
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-UTF8 @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CPV-ITEM-UTF8 !
    _RTE-CPV-UTF8-BYTES @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-CPV-UTF8-BYTES !

    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-U @
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-U @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-CPV-ITEM-BYTES !
    _RTE-CPV-BYTES @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-CPV-BYTES !
    _RTE-CPV-ITEM-BYTES @ 7 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    7 INVERT AND DUP _RTE-CPV-ITEM-ALIGNED !
    _RTE-CPV-ALIGNED-BYTES @ SWAP _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTE-CPV-ALIGNED-BYTES !
    _RTE-CPV-ITEM-BYTES @ _RTE-CPV-MAX-ITEM-BYTES @ MAX
        _RTE-CPV-MAX-ITEM-BYTES !

    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @
        _RTE-CONTROL-COLLECTION-KIND? IF
        _RTE-CPV-COLLECTIONS @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-CPV-COLLECTIONS !
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-ITEM-VIEW = IF
        1 _RTE-CPV-ITEM-VIEWS +!
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-FIELD = IF
        1 _RTE-CPV-FIELDS +!
    THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.KIND @ RTE-CONTROL-DOCUMENT = IF
        1 _RTE-CPV-DOCUMENTS +!
    THEN
    _RTE-CPV-CONTENT-ITEMS @
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-ITEMS @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-CPV-CONTENT-ITEMS !
    _RTE-CPV-COUNT @ 1 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-CPV-COUNT !
    -1 ;

\ Every control's spans: their shape and their place among the plan's bytes.
: _RTE-CPV-ITEM-SPANS?  ( -- flag )
    _RTE-CPV-ITEM @ RTE-CONTROL-SIZE _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.LABEL-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.SHORTCUT-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-A @
    _RTE-CPV-ITEM @ _RTE-CONTROL.CONTENT-U @
        _RTE-CONTROL-CONTENT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM-BYTES-AUTHORITY? ;

\ The checks a control passes again when it equals its admitted copy.  They
\ read its record but for its identity, its parent and its span addresses,
\ whether it has a parent, and the bytes its spans hold: an empty span's
\ address is zero by its shape, and a field, whose content check also
\ places its label, is never taken from the copy.
: _RTE-CPV-ITEM-CHECKED?  ( -- flag )
    _RTE-CPV-ITEM-STRUCTURAL? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM-TEXT? ;

\ Identity, spans, correlation, graph and totals are checked for every
\ control; the record's own checks unless it equals its copy, and then the
\ two of them that read its identity.
: _RTE-CPV-ITEM?  ( -- flag )
    _RTE-CPV-ITEM-SPANS? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM @ _RTE-AM-CONTROL-SAME? IF
        _RTE-CPV-ITEM @ _RTE-CONTROL.ID @ DUP 0= IF DROP 0 EXIT THEN
        _RTE-CPV-ITEM @ _RTE-CONTROL.PARENT @ = IF 0 EXIT THEN
    ELSE
        _RTE-CPV-ITEM-CHECKED? 0= IF 0 EXIT THEN
    THEN
    _RTE-CPV-ITEM-CORRELATES? 0= IF 0 EXIT THEN
    _RTE-CPV-GRAPH? 0= IF 0 EXIT THEN
    _RTE-CPV-ITEM-AGGREGATE? ;

: _RTE-CONTROL-PLAN-VALID-BODY  ( -- flag )
    _RTE-CPV-HEADER? 0= IF 0 EXIT THEN
    0 _RTE-CPV-FIRST-ID !
    0 _RTE-CPV-PRIOR-ID !
    0 _RTE-CPV-COUNT !
    0 _RTE-CPV-BYTES !
    0 _RTE-CPV-ALIGNED-BYTES !
    0 _RTE-CPV-MAX-ITEM-BYTES !
    0 _RTE-CPV-LAST-ID !
    0 _RTE-CPV-ROOTS !
    0 _RTE-CPV-COLLECTIONS !
    0 _RTE-CPV-ITEM-VIEWS !
    0 _RTE-CPV-FIELDS !
    0 _RTE-CPV-DOCUMENTS !
    0 _RTE-CPV-CONTENT-ITEMS !
    0 _RTE-CPV-UTF8-BYTES !
    0 _RTE-CPV-ROOT-ID !
    _RTE-CPV-PHASE-MENUBAR _RTE-CPV-PHASE !
    0 _RTE-CPV-GROUP-ACTIVE !
    0 _RTE-CPV-GROUP-PARENT !
    0 _RTE-CPV-PRIOR-ORDER !
    0 _RTE-CPV-OPEN-SEEN !
    0 _RTE-CPV-SELECTED-SEEN !
    0 _RTE-CPV-PARENT-ID !
    0 _RTE-CPV-PARENT-INDEX !
    0 _RTE-CPV-PARENT-OFFSET !
    0 _RTE-CPV-PARENT-RECORD !
    0 _RTE-CPV-ROOT-RECORD !
    _RTE-CPV-ITEMS-A @ _RTE-CPV-ITEM !
    _RTE-CPV-ITEMS-U @ RTE-CONTROL-SIZE / 0 ?DO
        _RTE-CPV-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-CONTROL-SIZE _RTE-CPV-ITEM +!
    LOOP
    _RTE-CPV-ROOTS @ 0<> ;

: RTE-CONTROL-PLAN-VALID?  ( plan -- flag )
    _RTE-CPV-PLAN !
    0 _RTE-CPV-FACADE !
    _RTE-CONTROL-PLAN-VALID-BODY
    _RTE-CPV-FINISH ;

: RTE-STATUS@  ( facade -- status )
    DUP RTE-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.STATUS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-UPDATE-STATE@  ( facade -- update-state status )
    DUP RTE-VALID? 0= IF
        DROP RTE-UPDATE-IDLE RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.UPDATE-STATE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF
        2DROP RTE-UPDATE-IDLE RTE-S-INVALID EXIT
    THEN
    OVER RTE-UPDATE-STATE-VALID? 0= IF
        2DROP RTE-UPDATE-IDLE RTE-S-INVALID
    THEN ;

: RTE-LIMITS@  ( limits facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-LIMITS-SIZE _RTE-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-LIMITS-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER >R
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.LIMITS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN
    DUP RTE-S-OK = IF
        R@ RTE-LIMITS-VALID? 0= IF DROP RTE-S-INVALID THEN
    THEN
    R> DROP ;

: RTE-OWNER-OPEN  ( owner generation region-q resource-q object-q series-q resource-bytes utf8-bytes sample-slots path-points facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP 2DROP 2DROP 2DROP DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.OWNER-OPEN-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-OWNER-RESIZE asks the terminal to change an open owner's reservation to
\ the complete quota set given: each at least the one held, except the
\ resource count and bytes, which may fall to what the owner's committed
\ pictures use.  The owner is RESIZING until the terminal answers, then OPEN
\ with the new set if it said yes and the old one if it had no room;
\ RTE-OWNER-QUOTAS@ tells which.
: RTE-OWNER-RESIZE  ( owner generation region-q resource-q object-q series-q resource-bytes utf8-bytes sample-slots path-points facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP 2DROP 2DROP 2DROP DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.OWNER-RESIZE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-OWNER-QUOTAS@ copies the quotas an open owner holds into a caller's
\ RTE-QUOTA-SIZE record.
: RTE-OWNER-QUOTAS@  ( quotas owner generation facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP RTE-S-INVALID EXIT THEN
    3 PICK RTE-QUOTA-SIZE _RTE-SPAN? 0= IF 2DROP 2DROP RTE-S-INVALID EXIT THEN
    3 PICK RTE-QUOTA-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP 2DROP RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.OWNER-QUOTAS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-ADMISSION-NEEDS@ copies the owner quotas the latest admission found
\ its candidate needs into a caller's RTE-QUOTA-SIZE record.  UNAVAILABLE
\ when that admission stopped before counting them.
: RTE-ADMISSION-NEEDS@  ( quotas facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-QUOTA-SIZE _RTE-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-QUOTA-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.ADMISSION-NEEDS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-STORAGE-GROW asks the provider to grow its own working storage, from
\ the memory its caller gave it, to what the latest admission refused for
\ lack of it.  OK when it grew; UNAVAILABLE when nothing needed to grow or
\ the provider cannot grow; CAPACITY when the caller's memory refused, with
\ ASKED the bytes it asked for and HELD those it already held (else 0 0).
: RTE-STORAGE-GROW  ( facade -- asked held status )
    DUP RTE-VALID? 0= IF DROP 0 0 RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.STORAGE-GROW-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP 2DROP 0 0 RTE-S-INVALID THEN ;

: RTE-OWNER-STATE@  ( owner generation facade -- owner-state status )
    DUP RTE-VALID? 0= IF
        _RTE-DROP3 RTE-OWNER-ST-FREE RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.OWNER-STATE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF
        2DROP RTE-OWNER-ST-FREE RTE-S-INVALID
        EXIT
    THEN
    OVER RTE-OWNER-STATE-VALID? 0= IF
        2DROP RTE-OWNER-ST-FREE RTE-S-INVALID
    THEN ;

: RTE-RETAINED-BEGIN  ( retained-mode facade -- status )
    OVER _RTE-MODE? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RETAINED-BEGIN-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-REGION-DEFINE
    ( owner generation region x y cols rows clip-x clip-y clip-cols clip-rows z flags facade -- status )
    DUP RTE-VALID? 0= IF
        2DROP 2DROP 2DROP 2DROP 2DROP 2DROP 2DROP
        RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.REGION-DEF-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ =====================================================================
\  One-pass hybrid CONTROL / INSTRUMENT / residual GLYPH-RUN admission
\ =====================================================================
\
\ The wrapper contains only borrowed spans.  Authority is proved for the
\ complete graph before either item bank, the reference bank, or text bytes
\ are dereferenced.  Each present family is then traversed exactly once and
\ reduced to the fixed summary passed to the provider.

VARIABLE _RTE-SPV-PLAN
VARIABLE _RTE-SPV-ITEM
VARIABLE _RTE-SPV-COUNT
VARIABLE _RTE-SPV-TEXT
VARIABLE _RTE-SPV-ALIGNED
VARIABLE _RTE-SPV-MAX
VARIABLE _RTE-SPV-FIRST
VARIABLE _RTE-SPV-LAST
VARIABLE _RTE-SPV-COPY
VARIABLE _RTE-SPV-OPS
VARIABLE _RTE-SPV-ITEM-TEXT
VARIABLE _RTE-SPV-TEXT-OFF
VARIABLE _RTE-SPV-BYTES-A
VARIABLE _RTE-SPV-BYTES-U
VARIABLE _RTE-SPV-IMAGES
VARIABLE _RTE-SPV-SCROLLBARS
VARIABLE _RTE-SPV-DIVIDERS

VARIABLE _RTE-SRPV-ITEM
VARIABLE _RTE-SRPV-COUNT
VARIABLE _RTE-SRPV-LAST
VARIABLE _RTE-SRPV-SLOTS
VARIABLE _RTE-SRPV-HISTORY-MAX
VARIABLE _RTE-SRPV-SAMPLE-BYTES
VARIABLE _RTE-SRPV-CHUNKS
VARIABLE _RTE-SRPV-CHUNK-SAMPLES-MAX
VARIABLE _RTE-SRPV-CHUNK-BYTES-MAX
VARIABLE _RTE-SRPV-SAMPLES-A
VARIABLE _RTE-SRPV-SAMPLES-U
VARIABLE _RTE-SRPV-SAMPLE-OFF
VARIABLE _RTE-SRPV-N
VARIABLE _RTE-SRPV-STRIDE
VARIABLE _RTE-SRPV-CHUNK

VARIABLE _RTE-HPV-HYBRID
VARIABLE _RTE-HPV-ADMISSION
VARIABLE _RTE-HPV-FACADE
VARIABLE _RTE-HPV-CONTROL
VARIABLE _RTE-HPV-GLYPH
VARIABLE _RTE-HPV-INSTRUMENT
VARIABLE _RTE-HPV-CONTROL-ITEMS-A
VARIABLE _RTE-HPV-CONTROL-ITEMS-U
VARIABLE _RTE-HPV-GLYPH-ITEMS-A
VARIABLE _RTE-HPV-GLYPH-ITEMS-U
VARIABLE _RTE-HPV-REFS-A
VARIABLE _RTE-HPV-REFS-U
VARIABLE _RTE-HPV-TEXT-A
VARIABLE _RTE-HPV-TEXT-U
VARIABLE _RTE-HPV-CONTROL-BYTES-A
VARIABLE _RTE-HPV-CONTROL-BYTES-U
VARIABLE _RTE-HPV-INSTRUMENT-BYTES-A
VARIABLE _RTE-HPV-INSTRUMENT-BYTES-U
VARIABLE _RTE-HPV-REF
VARIABLE _RTE-HPV-TEXT-OFF
VARIABLE _RTE-HPV-TEXT-END
VARIABLE _RTE-HPV-ITEM-TEXT
VARIABLE _RTE-HPV-ITEM-ALIGNED
VARIABLE _RTE-HPV-GLYPH-COUNT
VARIABLE _RTE-HPV-GLYPH-TEXT
VARIABLE _RTE-HPV-GLYPH-ALIGNED
VARIABLE _RTE-HPV-GLYPH-MAX
VARIABLE _RTE-HPV-GLYPH-FIRST
VARIABLE _RTE-HPV-GLYPH-LAST
VARIABLE _RTE-HPV-INSTRUMENT-LAST
VARIABLE _RTE-HPV-INSTRUMENT-FIRST-REGION
\ The checked summary crosses the neutral/provider callback boundary, whose
\ fixed-record ABI requires cell alignment.
CREATE _RTE-HPV-SUMMARY-MEM RTE-HYBRID-ADMISSION-SIZE 7 + ALLOT
_RTE-HPV-SUMMARY-MEM 7 + -8 AND CONSTANT _RTE-HPV-SUMMARY

CREATE _RTE-HPV-OWNED-END

: _RTE-AM-APART?  ( a u store -- flag )
    DUP _RTE-AM.A @ 0= IF DROP 2DROP -1 EXIT THEN
    DUP _RTE-AM.A @ SWAP _RTE-AM.U @ MSPAN-OVERLAP? 0= ;

\ Only the two admission boundaries read or write the copies, so only
\ their proofs of a caller span include the copies' blocks.  The general
\ proof below guards each validator's own scratch, which the copies are
\ not, so other modules' proofs need not, and do not, name them.
: _RTE-AM-OUTSIDE?  ( a u -- flag )
    2DUP _RTE-AM-HYBRID _RTE-AM-APART? 0= IF 2DROP 0 EXIT THEN
    _RTE-AM-FAMILY _RTE-AM-APART? ;

: _RTE-HPV-OWNED-DISJOINT?  ( a u -- flag )
    2DUP _RTE-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-OWNED-START
        _RTE-HPV-OWNED-END _RTE-HPV-OWNED-START -
        MSPAN-OVERLAP? 0= NIP NIP ;

\ RTE-ADMITTED-MEMORY! ( memory -- rte-status )
\   The memory source the engine takes its admitted copies from.  Attach it
\   before the first admission; RTE-ADMITTED-FINI gives the blocks back.
: RTE-ADMITTED-MEMORY!  ( memory -- rte-status )
    DUP MSRC-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    _RTE-AM-MEMORY @ ?DUP IF = IF RTE-S-OK ELSE RTE-S-INVALID THEN EXIT THEN
    _RTE-AM-MEMORY ! RTE-S-OK ;

: _RTE-AM-RELEASE  ( store -- )
    DUP _RTE-AM.A @ ?DUP IF OVER _RTE-AM.U @ _RTE-AM-MEMORY @ MSRC-FREE THEN
    _RTE-AM-SIZE 0 FILL ;

\ RTE-ADMITTED-FINI ( -- )
\   Give back the admitted copies' blocks and forget the memory source.
\   Call it once no admission is in progress.
: RTE-ADMITTED-FINI  ( -- )
    _RTE-AM-MEMORY @ 0= IF EXIT THEN
    _RTE-AM-HYBRID _RTE-AM-RELEASE _RTE-AM-FAMILY _RTE-AM-RELEASE
    0 _RTE-AM-MEMORY ! ;

\ Before an admission's first proof: when the last admission needed more
\ than STORE's block holds, take a block for that and half again.  The copy
\ in the old block is dropped, so this admission checks every item.  A block
\ that is refused or touches the engine's storage leaves no copy.
: _RTE-AM-READY  ( store -- )
    _RTE-AM-MEMORY @ 0= IF DROP EXIT THEN
    DUP _RTE-AM.NEED @ OVER _RTE-AM.U @ U> 0= IF DROP EXIT THEN
    DUP _RTE-AM.A @ ?DUP IF OVER _RTE-AM.U @ _RTE-AM-MEMORY @ MSRC-FREE THEN
    0 OVER _RTE-AM.A ! 0 OVER _RTE-AM.U ! 0 OVER _RTE-AM.USED !
    DUP _RTE-AM.NEED @ DUP 1 RSHIFT + 7 + -8 AND
    DUP _RTE-AM-MEMORY @ MSRC-ALLOC ?DUP 0= IF 2DROP EXIT THEN
    2DUP SWAP 2DUP _RTE-HPV-OWNED-DISJOINT? >R _RTE-AM-OUTSIDE? R> AND
        S" Desk's memory source" CHK-HANDOVER 0= IF
        SWAP _RTE-AM-MEMORY @ MSRC-FREE DROP EXIT
    THEN
    ROT TUCK _RTE-AM.A ! _RTE-AM.U ! ;

\ After an admission's checks passed: its copy replaces the old one.  A
\ record that does not fit leaves no copy and grows the block next time.
: _RTE-AM-WRITE-BEGIN  ( store -- )
    DUP _RTE-AM-S ! 0 SWAP _RTE-AM.USED ! 0 _RTE-AM-W ! 0 _RTE-AM-SHORT ! ;
: _RTE-AM-WRITE-END  ( -- )
    _RTE-AM-W @ _RTE-AM-S @ _RTE-AM.NEED !
    _RTE-AM-SHORT @ IF 0 ELSE _RTE-AM-W @ THEN _RTE-AM-S @ _RTE-AM.USED ! ;

\ A glyph record's bytes are its runs' text.
: _RTE-AM-PUT-GLYPHS  ( plan items-a count text-a text-u -- )
    _RTE-AM-W-TEXT-U ! _RTE-AM-W-TEXT ! _RTE-AM-W-N ! _RTE-AM-W-ITEMS !
    _RTE-AM-W-PLAN !
    _RTE-AM-W-N @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RTE-AM-RECORD +
        _RTE-AM-W-TEXT-U @ 7 + -8 AND + _RTE-AM-W-BYTES !
    _RTE-AM-S @ _RTE-AM.A @ 0=
    _RTE-AM-W @ _RTE-AM-W-BYTES @ + _RTE-AM-S @ _RTE-AM.U @ U> OR IF
        -1 _RTE-AM-SHORT !
    THEN
    _RTE-AM-SHORT @ 0= IF
        _RTE-AM-S @ _RTE-AM.A @ _RTE-AM-W @ + >R
        _RTE-AM-W-BYTES @ R@ !
        _RTE-AM-K-GLYPH R@ 8 + !
        _RTE-AM-W-N @ R@ 16 + !
        _RTE-AM-W-TEXT-U @ R@ 24 + !
        _RTE-AM-W-PLAN @ R@ 32 + 120 MOVE
        _RTE-AM-W-ITEMS @ R@ _RTE-AM-RECORD +
            _RTE-AM-W-N @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * MOVE
        _RTE-AM-W-TEXT @
            R> _RTE-AM-RECORD + _RTE-AM-W-N @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * +
            _RTE-AM-W-TEXT-U @ MOVE
    THEN
    _RTE-AM-W-BYTES @ _RTE-AM-W +! ;

\ A control record holds the plan's controls, then each one's label,
\ shortcut and content bytes in turn.  Their total is the plan's checked
\ byte count, so the bytes fill the record exactly.
: _RTE-AM-PUT-SPAN  ( a u -- )
    DUP IF _RTE-AM-AT @ SWAP DUP _RTE-AM-AT +! MOVE ELSE 2DROP THEN ;
: _RTE-AM-PUT-CONTROLS  ( plan items-a count bytes -- )
    _RTE-AM-W-TEXT-U ! _RTE-AM-W-N ! _RTE-AM-W-ITEMS ! _RTE-AM-W-PLAN !
    _RTE-AM-W-N @ RTE-CONTROL-SIZE * _RTE-AM-RECORD +
        _RTE-AM-W-TEXT-U @ 7 + -8 AND + _RTE-AM-W-BYTES !
    _RTE-AM-S @ _RTE-AM.A @ 0=
    _RTE-AM-W @ _RTE-AM-W-BYTES @ + _RTE-AM-S @ _RTE-AM.U @ U> OR IF
        -1 _RTE-AM-SHORT !
    THEN
    _RTE-AM-SHORT @ 0= IF
        _RTE-AM-S @ _RTE-AM.A @ _RTE-AM-W @ + >R
        _RTE-AM-W-BYTES @ R@ !
        _RTE-AM-K-CONTROL R@ 8 + !
        _RTE-AM-W-N @ R@ 16 + !
        _RTE-AM-W-TEXT-U @ R@ 24 + !
        _RTE-AM-W-PLAN @ R@ 32 + 120 MOVE
        _RTE-AM-W-ITEMS @ R@ _RTE-AM-RECORD +
            _RTE-AM-W-N @ RTE-CONTROL-SIZE * MOVE
        R> _RTE-AM-RECORD + _RTE-AM-W-N @ RTE-CONTROL-SIZE * + _RTE-AM-AT !
        _RTE-AM-W-N @ 0 ?DO
            _RTE-AM-W-ITEMS @ I RTE-CONTROL-SIZE * +
            DUP _RTE-CONTROL.LABEL-A @ OVER _RTE-CONTROL.LABEL-U @
                _RTE-AM-PUT-SPAN
            DUP _RTE-CONTROL.SHORTCUT-A @ OVER _RTE-CONTROL.SHORTCUT-U @
                _RTE-AM-PUT-SPAN
            DUP _RTE-CONTROL.CONTENT-A @ SWAP _RTE-CONTROL.CONTENT-U @
                _RTE-AM-PUT-SPAN
        LOOP
    THEN
    _RTE-AM-W-BYTES @ _RTE-AM-W +! ;

\ Renderer-neutral planners may validate negotiated limits without a facade.
\ This read-only authority proof covers every admission/limits validator,
\ including nested content parsers, and accepts canonical empty spans.
: RTE-ADMISSION-STORAGE-DISJOINT? ( a u -- flag )
    2DUP _RTE-CONTROL-TEXT-SPAN? 0= IF 2DROP 0 EXIT THEN
    _RTE-HPV-OWNED-DISJOINT? ;

: _RTE-HPV-FIXED-RECORD?  ( a u facade -- flag )
    >R
    2DUP _RTE-SPAN? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP _RTE-HPV-OWNED-DISJOINT? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP _RTE-AM-OUTSIDE? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> RTE-STORAGE-DISJOINT? ;

: _RTE-HPV-FIXED-BYTE?  ( a u facade -- flag )
    >R
    2DUP _RTE-CONTROL-TEXT-SPAN? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    DUP 0= IF 2DROP R> DROP -1 EXIT THEN
    2DUP _RTE-HPV-OWNED-DISJOINT? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP _RTE-AM-OUTSIDE? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> RTE-STORAGE-DISJOINT? ;

: _RTE-HPV-FIXED-DISJOINT?  ( a1 u1 a2 u2 -- flag )
    MSPAN-OVERLAP? 0= ;

: _RTE-HPV-SERIES-PLAN-SPAN ( hybrid -- a u )
    _RTE-HP.SERIES-PLAN @ RTE-SERIES-PLAN-SIZE ;
: _RTE-HPV-SERIES-ITEMS-SPAN ( hybrid -- a u )
    DUP _RTE-HP.SERIES-PLAN @ _RTE-SRP.ITEMS-A @
    SWAP _RTE-HP.SERIES-PLAN @ _RTE-SRP.ITEMS-U @ ;
: _RTE-HPV-SERIES-SAMPLES-SPAN ( hybrid -- a u )
    DUP _RTE-HP.SERIES-SAMPLES-A @ SWAP _RTE-HP.SERIES-SAMPLES-U @ ;

: _RTE-HPV-CONTROL-PLAN-SPAN  ( hybrid -- a u )
    _RTE-HP.CONTROL-PLAN @ RTE-CONTROL-PLAN-SIZE ;

: _RTE-HPV-CONTROL-ITEMS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.CONTROL-PLAN @ _RTE-CP.ITEMS-A @
    SWAP _RTE-HP.CONTROL-PLAN @ _RTE-CP.ITEMS-U @ ;

: _RTE-HPV-CONTROL-BYTES-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.CONTROL-BYTES-A @
    SWAP _RTE-HP.CONTROL-BYTES-U @ ;

: _RTE-HPV-STATIC-PLAN-SPAN  ( hybrid -- a u )
    _RTE-HP.STATIC-PLAN @ RTE-STATIC-PLAN-SIZE ;

: _RTE-HPV-STATIC-ITEMS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.STATIC-PLAN @ _RTE-SP.ITEMS-A @
    SWAP _RTE-HP.STATIC-PLAN @ _RTE-SP.ITEMS-U @ ;

: _RTE-HPV-STATIC-BYTES-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.STATIC-BYTES-A @
    SWAP _RTE-HP.STATIC-BYTES-U @ ;

: _RTE-HPV-INSTRUMENT-PLAN-SPAN  ( hybrid -- a u )
    _RTE-HP.INSTRUMENT-PLAN @ RTE-INSTRUMENT-PLAN-SIZE ;

: _RTE-HPV-INSTRUMENT-REGIONS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.INSTRUMENT-PLAN @ _RTE-IP.REGIONS-A @
    SWAP _RTE-HP.INSTRUMENT-PLAN @ _RTE-IP.REGIONS-U @ ;

: _RTE-HPV-INSTRUMENT-ITEMS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.INSTRUMENT-PLAN @ _RTE-IP.ITEMS-A @
    SWAP _RTE-HP.INSTRUMENT-PLAN @ _RTE-IP.ITEMS-U @ ;

: _RTE-HPV-INSTRUMENT-BYTES-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.INSTRUMENT-BYTES-A @
    SWAP _RTE-HP.INSTRUMENT-BYTES-U @ ;

: _RTE-HPV-GLYPH-PLAN-SPAN  ( hybrid -- a u )
    _RTE-HP.GLYPH-PLAN @ RTE-GLYPH-RUN-PLAN-SIZE ;

: _RTE-HPV-GLYPH-ITEMS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.GLYPH-PLAN @ _RTE-LP.ITEMS-A @
    SWAP _RTE-HP.GLYPH-PLAN @ _RTE-LP.ITEMS-U @ ;

: _RTE-HPV-GLYPH-REFS-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.GLYPH-REFS-A @
    SWAP _RTE-HP.GLYPH-REFS-U @ ;

: _RTE-HPV-GLYPH-TEXT-SPAN  ( hybrid -- a u )
    DUP _RTE-HP.GLYPH-TEXT-A @
    SWAP _RTE-HP.GLYPH-TEXT-U @ ;

: _RTE-HPV-FIXED-PLAN?  ( plan -- flag )
    DUP _RTE-LP.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.SURFACE-COLS @ DUP 0= IF
        2DROP 0 EXIT
    THEN _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.SURFACE-ROWS @ DUP 0= IF
        2DROP 0 EXIT
    THEN _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-ID @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-X @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-Y @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-COLS @ DUP 0= IF
        2DROP 0 EXIT
    THEN _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-ROWS @ DUP 0= IF
        2DROP 0 EXIT
    THEN _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.CLIP-X @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.CLIP-Y @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.CLIP-COLS @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.CLIP-ROWS @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-Z @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-LP.REGION-FLAGS @
        _RTE-REGION-FLAG-MASK INVERT AND IF DROP 0 EXIT THEN
    DUP _RTE-LP.RESERVED @ IF DROP 0 EXIT THEN
    DROP -1 ;

: _RTE-HPV-FIXED-INSTRUMENT-PLAN?  ( plan -- flag )
    DUP _RTE-IP.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-IP.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-IP.SURFACE-COLS @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-IP.SURFACE-ROWS @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTE-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTE-IP.REGIONS-U @ DUP 0= IF 2DROP 0 EXIT THEN
        RTE-INSTRUMENT-REGION-SIZE MOD IF DROP 0 EXIT THEN
    DUP _RTE-IP.ITEMS-U @ DUP 0= IF 2DROP 0 EXIT THEN
        RTE-INSTRUMENT-SIZE MOD IF DROP 0 EXIT THEN
    _RTE-IP.RESERVED @ 0= ;

: _RTE-HPV-FIXED-WRAPPER?  ( hybrid facade -- flag )
    OVER RTE-HYBRID-PLAN-SIZE 2 PICK
        _RTE-HPV-FIXED-RECORD? 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.ATTEMPT @ 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.SOURCE-GENERATION @ 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.SURFACE-GENERATION @ 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.RESERVED @ IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.CONTROL-PLAN @
    2 PICK _RTE-HP.GLYPH-PLAN @ OR
    2 PICK _RTE-HP.INSTRUMENT-PLAN @ OR
    2 PICK _RTE-HP.STATIC-PLAN @ OR
    2 PICK _RTE-HP.SERIES-PLAN @ OR 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HP.CONTROL-PLAN @ 0= IF
        OVER _RTE-HP.CONTROL-BYTES-A @
        2 PICK _RTE-HP.CONTROL-BYTES-U @ OR IF 2DROP 0 EXIT THEN
    THEN
    OVER _RTE-HP.GLYPH-PLAN @ 0= IF
        OVER _RTE-HP.GLYPH-REFS-A @
        2 PICK _RTE-HP.GLYPH-REFS-U @ OR
        2 PICK _RTE-HP.GLYPH-TEXT-A @ OR
        2 PICK _RTE-HP.GLYPH-TEXT-U @ OR IF 2DROP 0 EXIT THEN
    THEN
    OVER _RTE-HP.INSTRUMENT-PLAN @ 0= IF
        OVER _RTE-HP.INSTRUMENT-BYTES-A @
        2 PICK _RTE-HP.INSTRUMENT-BYTES-U @ OR IF 2DROP 0 EXIT THEN
    THEN
    OVER _RTE-HP.STATIC-PLAN @ 0= IF
        OVER _RTE-HP.STATIC-BYTES-A @
        2 PICK _RTE-HP.STATIC-BYTES-U @ OR IF 2DROP 0 EXIT THEN
    THEN
    OVER _RTE-HP.SERIES-PLAN @ 0= IF
        OVER _RTE-HP.SERIES-SAMPLES-A @
        2 PICK _RTE-HP.SERIES-SAMPLES-U @ OR IF 2DROP 0 EXIT THEN
    THEN
    2DROP -1 ;

: _RTE-HPV-FIXED-SERIES-PLAN? ( plan -- flag )
    DUP _RTE-SRP.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-SRP.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTE-SRP.SURFACE-COLS @ DUP 0= SWAP _RTE-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTE-SRP.SURFACE-ROWS @ DUP 0= SWAP _RTE-U32? 0= OR IF DROP 0 EXIT THEN
    _RTE-SRP.ITEMS-U @ DUP 0= IF DROP 0 EXIT THEN
    RTE-SERIES-SIZE MOD 0= ;

: _RTE-HPV-FIXED-SERIES? ( hybrid facade -- flag )
    >R
    DUP _RTE-HP.SERIES-PLAN @ 0= IF DROP R> DROP -1 EXIT THEN
    DUP _RTE-HPV-SERIES-PLAN-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.SERIES-PLAN @
        _RTE-HPV-FIXED-SERIES-PLAN? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-SERIES-ITEMS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-SERIES-SAMPLES-SPAN R@
        _RTE-HPV-FIXED-BYTE? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.SERIES-SAMPLES-A @ 7 AND IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-SERIES-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-SERIES-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-SERIES-PLAN-SPAN
    2 PICK _RTE-HPV-SERIES-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.SERIES-SAMPLES-U @ IF
        DUP RTE-HYBRID-PLAN-SIZE
        2 PICK _RTE-HPV-SERIES-SAMPLES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-SERIES-PLAN-SPAN
        2 PICK _RTE-HPV-SERIES-SAMPLES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-SERIES-ITEMS-SPAN
        2 PICK _RTE-HPV-SERIES-SAMPLES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-FIXED-CONTROL?  ( hybrid facade -- flag )
    >R
    DUP _RTE-HP.CONTROL-PLAN @ 0= IF DROP R> DROP -1 EXIT THEN
    DUP _RTE-HPV-CONTROL-PLAN-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @
        _RTE-HPV-FIXED-PLAN? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-ITEMS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @ _RTE-CP.ITEMS-U @
        RTE-CONTROL-SIZE MOD IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-BYTES-SPAN R@
        _RTE-HPV-FIXED-BYTE? 0= IF DROP R> DROP 0 EXIT THEN

    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-CONTROL-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-CONTROL-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-PLAN-SPAN
    2 PICK _RTE-HPV-CONTROL-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.CONTROL-BYTES-U @ IF
        DUP RTE-HYBRID-PLAN-SIZE
        2 PICK _RTE-HPV-CONTROL-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-PLAN-SPAN
        2 PICK _RTE-HPV-CONTROL-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-ITEMS-SPAN
        2 PICK _RTE-HPV-CONTROL-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-FIXED-STATIC?  ( hybrid facade -- flag )
    >R
    DUP _RTE-HP.STATIC-PLAN @ 0= IF DROP R> DROP -1 EXIT THEN
    DUP _RTE-HPV-STATIC-PLAN-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.STATIC-PLAN @
        _RTE-HPV-FIXED-PLAN? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-STATIC-ITEMS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.STATIC-PLAN @ _RTE-SP.ITEMS-U @
        RTE-STATIC-SIZE MOD IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-STATIC-BYTES-SPAN R@
        _RTE-HPV-FIXED-BYTE? 0= IF DROP R> DROP 0 EXIT THEN

    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-STATIC-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-STATIC-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-STATIC-PLAN-SPAN
    2 PICK _RTE-HPV-STATIC-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.STATIC-BYTES-U @ IF
        DUP RTE-HYBRID-PLAN-SIZE
        2 PICK _RTE-HPV-STATIC-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-STATIC-PLAN-SPAN
        2 PICK _RTE-HPV-STATIC-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-STATIC-ITEMS-SPAN
        2 PICK _RTE-HPV-STATIC-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-FIXED-INSTRUMENT?  ( hybrid facade -- flag )
    >R
    DUP _RTE-HP.INSTRUMENT-PLAN @ 0= IF DROP R> DROP -1 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.INSTRUMENT-PLAN @
        _RTE-HPV-FIXED-INSTRUMENT-PLAN? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-ITEMS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-BYTES-SPAN R@
        _RTE-HPV-FIXED-BYTE? 0= IF DROP R> DROP 0 EXIT THEN

    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-INSTRUMENT-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-INSTRUMENT-REGIONS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-INSTRUMENT-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
    2 PICK _RTE-HPV-INSTRUMENT-REGIONS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
    2 PICK _RTE-HPV-INSTRUMENT-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN
    2 PICK _RTE-HPV-INSTRUMENT-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.INSTRUMENT-BYTES-U @ IF
        DUP RTE-HYBRID-PLAN-SIZE
        2 PICK _RTE-HPV-INSTRUMENT-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
        2 PICK _RTE-HPV-INSTRUMENT-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN
        2 PICK _RTE-HPV-INSTRUMENT-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-INSTRUMENT-ITEMS-SPAN
        2 PICK _RTE-HPV-INSTRUMENT-BYTES-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-FIXED-GLYPH?  ( hybrid facade -- flag )
    >R
    DUP _RTE-HP.GLYPH-PLAN @ 0= IF DROP R> DROP -1 EXIT THEN
    DUP _RTE-HPV-GLYPH-PLAN-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.GLYPH-PLAN @
        _RTE-HPV-FIXED-PLAN? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-ITEMS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.GLYPH-PLAN @ _RTE-LP.ITEMS-U @
        RTE-GLYPH-RUN-PLAN-ITEM-SIZE MOD IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-REFS-SPAN R@
        _RTE-HPV-FIXED-RECORD? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.GLYPH-PLAN @ _RTE-LP.ITEMS-U @
        RTE-GLYPH-RUN-PLAN-ITEM-SIZE /
        DUP _RTE-U32? 0= IF 2DROP R> DROP 0 EXIT THEN
    RTE-HYBRID-TEXT-REF-SIZE _RTE-UMUL? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    OVER _RTE-HP.GLYPH-REFS-U @ <> IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-TEXT-SPAN R@
        _RTE-HPV-FIXED-BYTE? 0= IF DROP R> DROP 0 EXIT THEN

    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-GLYPH-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-GLYPH-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-PLAN-SIZE
    2 PICK _RTE-HPV-GLYPH-REFS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-PLAN-SPAN
    2 PICK _RTE-HPV-GLYPH-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-PLAN-SPAN
    2 PICK _RTE-HPV-GLYPH-REFS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HPV-GLYPH-ITEMS-SPAN
    2 PICK _RTE-HPV-GLYPH-REFS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.GLYPH-TEXT-U @ IF
        DUP RTE-HYBRID-PLAN-SIZE
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-GLYPH-PLAN-SPAN
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-GLYPH-ITEMS-SPAN
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-GLYPH-REFS-SPAN
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-FIXED-HEADERS-SAME?  ( control-plan glyph-plan -- flag )
    >R
    DUP _RTE-CP.OWNER @ R@ _RTE-LP.OWNER @ =
    OVER _RTE-CP.GENERATION @ R@ _RTE-LP.GENERATION @ = AND
    OVER _RTE-CP.SURFACE-COLS @ R@ _RTE-LP.SURFACE-COLS @ = AND
    OVER _RTE-CP.SURFACE-ROWS @ R@ _RTE-LP.SURFACE-ROWS @ = AND
    OVER _RTE-CP.REGION-ID @ R@ _RTE-LP.REGION-ID @ = AND
    OVER _RTE-CP.REGION-X @ R@ _RTE-LP.REGION-X @ = AND
    OVER _RTE-CP.REGION-Y @ R@ _RTE-LP.REGION-Y @ = AND
    OVER _RTE-CP.REGION-COLS @ R@ _RTE-LP.REGION-COLS @ = AND
    OVER _RTE-CP.REGION-ROWS @ R@ _RTE-LP.REGION-ROWS @ = AND
    OVER _RTE-CP.CLIP-X @ R@ _RTE-LP.CLIP-X @ = AND
    OVER _RTE-CP.CLIP-Y @ R@ _RTE-LP.CLIP-Y @ = AND
    OVER _RTE-CP.CLIP-COLS @ R@ _RTE-LP.CLIP-COLS @ = AND
    OVER _RTE-CP.CLIP-ROWS @ R@ _RTE-LP.CLIP-ROWS @ = AND
    OVER _RTE-CP.REGION-Z @ R@ _RTE-LP.REGION-Z @ = AND
    OVER _RTE-CP.REGION-FLAGS @ R@ _RTE-LP.REGION-FLAGS @ = AND
    NIP R> DROP ;

: _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME?  ( base-plan instrument-plan -- flag )
    >R
    DUP _RTE-LP.OWNER @ R@ _RTE-IP.OWNER @ =
    OVER _RTE-LP.GENERATION @ R@ _RTE-IP.GENERATION @ = AND
    OVER _RTE-LP.SURFACE-COLS @ R@ _RTE-IP.SURFACE-COLS @ = AND
    OVER _RTE-LP.SURFACE-ROWS @ R@ _RTE-IP.SURFACE-ROWS @ = AND
    NIP R> DROP ;

: _RTE-HPV-FIXED-CROSS?  ( hybrid -- flag )
    DUP _RTE-HP.CONTROL-PLAN @ 0=
    OVER _RTE-HP.GLYPH-PLAN @ 0= OR IF DROP -1 EXIT THEN
    DUP _RTE-HPV-CONTROL-PLAN-SPAN
    2 PICK _RTE-HPV-GLYPH-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-PLAN-SPAN
    2 PICK _RTE-HPV-GLYPH-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-PLAN-SPAN
    2 PICK _RTE-HPV-GLYPH-REFS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-ITEMS-SPAN
    2 PICK _RTE-HPV-GLYPH-PLAN-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-ITEMS-SPAN
    2 PICK _RTE-HPV-GLYPH-ITEMS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-CONTROL-ITEMS-SPAN
    2 PICK _RTE-HPV-GLYPH-REFS-SPAN
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HP.GLYPH-TEXT-U @ IF
        DUP _RTE-HPV-CONTROL-PLAN-SPAN
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-ITEMS-SPAN
        2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.CONTROL-BYTES-U @ IF
        DUP _RTE-HPV-CONTROL-BYTES-SPAN
        2 PICK _RTE-HPV-GLYPH-PLAN-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-BYTES-SPAN
        2 PICK _RTE-HPV-GLYPH-ITEMS-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-BYTES-SPAN
        2 PICK _RTE-HPV-GLYPH-REFS-SPAN
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.GLYPH-TEXT-U @ IF
            DUP _RTE-HPV-CONTROL-BYTES-SPAN
            2 PICK _RTE-HPV-GLYPH-TEXT-SPAN
                _RTE-HPV-FIXED-DISJOINT? 0= IF DROP 0 EXIT THEN
        THEN
    THEN
    DUP _RTE-HP.CONTROL-PLAN @
    OVER _RTE-HP.GLYPH-PLAN @ _RTE-HPV-FIXED-HEADERS-SAME? 0= IF
        DROP 0 EXIT
    THEN
    DROP -1 ;

: _RTE-HPV-INSTRUMENT-WITH-SPAN?  ( hybrid a u -- flag )
    2 PICK _RTE-HPV-INSTRUMENT-PLAN-SPAN
    3 PICK 3 PICK
        _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HPV-INSTRUMENT-REGIONS-SPAN
    3 PICK 3 PICK
        _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HPV-INSTRUMENT-ITEMS-SPAN
    3 PICK 3 PICK
        _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HP.INSTRUMENT-BYTES-U @ IF
        2 PICK _RTE-HPV-INSTRUMENT-BYTES-SPAN
        3 PICK 3 PICK
            _RTE-HPV-FIXED-DISJOINT? 0= IF
            2DROP DROP 0 EXIT
        THEN
    THEN
    2DROP DROP -1 ;

: _RTE-HPV-FIXED-INSTRUMENT-CROSS?  ( hybrid -- flag )
    DUP _RTE-HP.INSTRUMENT-PLAN @ 0= IF DROP -1 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @ IF
        DUP DUP _RTE-HPV-CONTROL-PLAN-SPAN
            _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-CONTROL-ITEMS-SPAN
            _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.CONTROL-BYTES-U @ IF
            DUP DUP _RTE-HPV-CONTROL-BYTES-SPAN
                _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RTE-HP.CONTROL-PLAN @
        OVER _RTE-HP.INSTRUMENT-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.GLYPH-PLAN @ IF
        DUP DUP _RTE-HPV-GLYPH-PLAN-SPAN
            _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-ITEMS-SPAN
            _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-REFS-SPAN
            _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.GLYPH-TEXT-U @ IF
            DUP DUP _RTE-HPV-GLYPH-TEXT-SPAN
                _RTE-HPV-INSTRUMENT-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RTE-HP.GLYPH-PLAN @
        OVER _RTE-HP.INSTRUMENT-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: _RTE-HPV-STATIC-WITH-SPAN?  ( hybrid a u -- flag )
    2 PICK _RTE-HPV-STATIC-PLAN-SPAN
    3 PICK 3 PICK
        _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HPV-STATIC-ITEMS-SPAN
    3 PICK 3 PICK
        _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HP.STATIC-BYTES-U @ IF
        2 PICK _RTE-HPV-STATIC-BYTES-SPAN
        3 PICK 3 PICK
            _RTE-HPV-FIXED-DISJOINT? 0= IF
            2DROP DROP 0 EXIT
        THEN
    THEN
    2DROP DROP -1 ;

: _RTE-HPV-FIXED-STATIC-CROSS? ( hybrid -- flag )
    DUP _RTE-HP.STATIC-PLAN @ 0= IF DROP -1 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @ IF
        DUP DUP _RTE-HPV-CONTROL-PLAN-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-CONTROL-ITEMS-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.CONTROL-BYTES-U @ IF
            DUP DUP _RTE-HPV-CONTROL-BYTES-SPAN
                _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RTE-HP.STATIC-PLAN @
        OVER _RTE-HP.CONTROL-PLAN @
            _RTE-HPV-FIXED-HEADERS-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.GLYPH-PLAN @ IF
        DUP DUP _RTE-HPV-GLYPH-PLAN-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-ITEMS-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-REFS-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.GLYPH-TEXT-U @ IF
            DUP DUP _RTE-HPV-GLYPH-TEXT-SPAN
                _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RTE-HP.STATIC-PLAN @
        OVER _RTE-HP.GLYPH-PLAN @
            _RTE-HPV-FIXED-HEADERS-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.INSTRUMENT-PLAN @ IF
        DUP DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-INSTRUMENT-ITEMS-SPAN
            _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.INSTRUMENT-BYTES-U @ IF
            DUP DUP _RTE-HPV-INSTRUMENT-BYTES-SPAN
                _RTE-HPV-STATIC-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RTE-HP.STATIC-PLAN @
        OVER _RTE-HP.INSTRUMENT-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: _RTE-HPV-SERIES-WITH-SPAN? ( hybrid a u -- flag )
    2 PICK _RTE-HPV-SERIES-PLAN-SPAN
    3 PICK 3 PICK _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HPV-SERIES-ITEMS-SPAN
    3 PICK 3 PICK _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK _RTE-HPV-SERIES-SAMPLES-SPAN
    3 PICK 3 PICK _RTE-HPV-FIXED-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2DROP DROP -1 ;

: _RTE-HPV-FIXED-SERIES-CROSS? ( hybrid -- flag )
    DUP _RTE-HP.SERIES-PLAN @ 0= IF DROP -1 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @ IF
        DUP DUP _RTE-HPV-CONTROL-PLAN-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-CONTROL-ITEMS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-CONTROL-BYTES-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.SERIES-PLAN @ OVER _RTE-HP.CONTROL-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.GLYPH-PLAN @ IF
        DUP DUP _RTE-HPV-GLYPH-PLAN-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-ITEMS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-REFS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-GLYPH-TEXT-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.SERIES-PLAN @ OVER _RTE-HP.GLYPH-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.INSTRUMENT-PLAN @ IF
        DUP DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-INSTRUMENT-ITEMS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-INSTRUMENT-BYTES-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.SERIES-PLAN @ OVER _RTE-HP.INSTRUMENT-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTE-HP.STATIC-PLAN @ IF
        DUP DUP _RTE-HPV-STATIC-PLAN-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-STATIC-ITEMS-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP DUP _RTE-HPV-STATIC-BYTES-SPAN
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP 0 EXIT THEN
        DUP _RTE-HP.SERIES-PLAN @ OVER _RTE-HP.STATIC-PLAN @
            _RTE-HPV-FIXED-INSTRUMENT-HEADER-SAME? 0= IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: _RTE-HPV-FIXED-AUTHORITY?  ( hybrid facade -- flag )
    2DUP _RTE-HPV-FIXED-WRAPPER? 0= IF 2DROP 0 EXIT THEN
    _RTE-HPV-OWNED-START _RTE-HPV-OWNED-END _RTE-HPV-OWNED-START -
    2 PICK RTE-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-FIXED-CONTROL? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-FIXED-GLYPH? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-FIXED-INSTRUMENT? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-FIXED-STATIC? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTE-HPV-FIXED-SERIES? 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HPV-FIXED-CROSS? 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HPV-FIXED-INSTRUMENT-CROSS? 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HPV-FIXED-STATIC-CROSS? 0= IF 2DROP 0 EXIT THEN
    OVER _RTE-HPV-FIXED-SERIES-CROSS? 0= IF 2DROP 0 EXIT THEN
    2DROP -1 ;

\ The admitted summary is caller output, so prove its authority before any
\ engine scratch or caller byte is written.  The complete source graph has
\ already been fixed-authority checked, making these span reads safe.  This
\ remains a fixed stack-only proof: it never revisits an item or reference.
: _RTE-HPV-ADMISSION-GRAPH-DISJOINT?  ( hybrid admission -- flag )
    >R
    DUP RTE-HYBRID-PLAN-SIZE
    R@ RTE-HYBRID-ADMISSION-SIZE
        _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP _RTE-HP.CONTROL-PLAN @ IF
        DUP _RTE-HPV-CONTROL-PLAN-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-CONTROL-ITEMS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HP.CONTROL-BYTES-U @ IF
            DUP _RTE-HPV-CONTROL-BYTES-SPAN
            R@ RTE-HYBRID-ADMISSION-SIZE
                _RTE-HPV-FIXED-DISJOINT? 0= IF
                    DROP R> DROP 0 EXIT
                THEN
        THEN
    THEN
    DUP _RTE-HP.GLYPH-PLAN @ IF
        DUP _RTE-HPV-GLYPH-PLAN-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-GLYPH-ITEMS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-GLYPH-REFS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HP.GLYPH-TEXT-U @ IF
            DUP _RTE-HPV-GLYPH-TEXT-SPAN
            R@ RTE-HYBRID-ADMISSION-SIZE
                _RTE-HPV-FIXED-DISJOINT? 0= IF
                    DROP R> DROP 0 EXIT
                THEN
        THEN
    THEN
    DUP _RTE-HP.INSTRUMENT-PLAN @ IF
        DUP _RTE-HPV-INSTRUMENT-PLAN-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-INSTRUMENT-REGIONS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-INSTRUMENT-ITEMS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HP.INSTRUMENT-BYTES-U @ IF
            DUP _RTE-HPV-INSTRUMENT-BYTES-SPAN
            R@ RTE-HYBRID-ADMISSION-SIZE
                _RTE-HPV-FIXED-DISJOINT? 0= IF
                    DROP R> DROP 0 EXIT
                THEN
        THEN
    THEN
    DUP _RTE-HP.STATIC-PLAN @ IF
        DUP _RTE-HPV-STATIC-PLAN-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HPV-STATIC-ITEMS-SPAN
        R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-FIXED-DISJOINT? 0= IF DROP R> DROP 0 EXIT THEN
        DUP _RTE-HP.STATIC-BYTES-U @ IF
            DUP _RTE-HPV-STATIC-BYTES-SPAN
            R@ RTE-HYBRID-ADMISSION-SIZE
                _RTE-HPV-FIXED-DISJOINT? 0= IF
                    DROP R> DROP 0 EXIT
                THEN
        THEN
    THEN
    DUP _RTE-HP.SERIES-PLAN @ IF
        DUP R@ RTE-HYBRID-ADMISSION-SIZE
            _RTE-HPV-SERIES-WITH-SPAN? 0= IF DROP R> DROP 0 EXIT THEN
    THEN
    DROP R> DROP -1 ;

: _RTE-HPV-ADMISSION-AUTHORITY?  ( hybrid admission facade -- flag )
    >R
    DUP RTE-HYBRID-ADMISSION-SIZE _RTE-SPAN? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    DUP RTE-HYBRID-ADMISSION-SIZE
        _RTE-HPV-OWNED-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-ADMISSION-SIZE
        _RTE-AM-OUTSIDE? 0= IF 2DROP R> DROP 0 EXIT THEN
    DUP RTE-HYBRID-ADMISSION-SIZE R@
        RTE-STORAGE-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    _RTE-HPV-ADMISSION-GRAPH-DISJOINT?
    R> DROP ;

: _RTE-HPV-INIT  ( -- )
    _RTE-HPV-HYBRID @ _RTE-HP.SERIES-PLAN @ _RTE-SRPV-PLAN !
    _RTE-HPV-HYBRID @ _RTE-HP.SERIES-SAMPLES-A @ _RTE-SRPV-SAMPLES-A !
    _RTE-HPV-HYBRID @ _RTE-HP.SERIES-SAMPLES-U @ _RTE-SRPV-SAMPLES-U !
    _RTE-HPV-HYBRID @ _RTE-HP.STATIC-PLAN @ _RTE-SPV-PLAN !
    _RTE-HPV-HYBRID @ _RTE-HP.STATIC-BYTES-A @ _RTE-SPV-BYTES-A !
    _RTE-HPV-HYBRID @ _RTE-HP.STATIC-BYTES-U @ _RTE-SPV-BYTES-U !
    _RTE-HPV-HYBRID @ _RTE-HP.CONTROL-PLAN @ _RTE-HPV-CONTROL !
    _RTE-HPV-HYBRID @ _RTE-HP.GLYPH-PLAN @ _RTE-HPV-GLYPH !
    _RTE-HPV-HYBRID @ _RTE-HP.INSTRUMENT-PLAN @ _RTE-HPV-INSTRUMENT !
    _RTE-HPV-HYBRID @ _RTE-HP.GLYPH-REFS-A @ _RTE-HPV-REFS-A !
    _RTE-HPV-HYBRID @ _RTE-HP.GLYPH-REFS-U @ _RTE-HPV-REFS-U !
    _RTE-HPV-HYBRID @ _RTE-HP.GLYPH-TEXT-A @ _RTE-HPV-TEXT-A !
    _RTE-HPV-HYBRID @ _RTE-HP.GLYPH-TEXT-U @ _RTE-HPV-TEXT-U !
    _RTE-HPV-HYBRID @ _RTE-HP.CONTROL-BYTES-A @
        _RTE-HPV-CONTROL-BYTES-A !
    _RTE-HPV-HYBRID @ _RTE-HP.CONTROL-BYTES-U @
        _RTE-HPV-CONTROL-BYTES-U !
    _RTE-HPV-HYBRID @ _RTE-HP.INSTRUMENT-BYTES-A @
        _RTE-HPV-INSTRUMENT-BYTES-A !
    _RTE-HPV-HYBRID @ _RTE-HP.INSTRUMENT-BYTES-U @
        _RTE-HPV-INSTRUMENT-BYTES-U !
    _RTE-HPV-CONTROL @ IF
        _RTE-HPV-CONTROL @ _RTE-CP.ITEMS-A @
            _RTE-HPV-CONTROL-ITEMS-A !
        _RTE-HPV-CONTROL @ _RTE-CP.ITEMS-U @
            _RTE-HPV-CONTROL-ITEMS-U !
    THEN
    _RTE-HPV-GLYPH @ IF
        _RTE-HPV-GLYPH @ _RTE-LP.ITEMS-A @ _RTE-HPV-GLYPH-ITEMS-A !
        _RTE-HPV-GLYPH @ _RTE-LP.ITEMS-U @ _RTE-HPV-GLYPH-ITEMS-U !
        _RTE-HPV-GLYPH-ITEMS-U @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE /
            _RTE-HPV-GLYPH-COUNT !
    THEN ;

: _RTE-HPV-COPY-BASE-HEADER  ( plan -- )
    _RTE-HPV-SUMMARY 120 MOVE ;

: _RTE-HPV-COPY-COMMON-HEADER  ( plan -- )
    _RTE-HPV-SUMMARY 32 MOVE ;

: _RTE-SRPV-ITEM? ( -- flag )
    _RTE-SRPV-ITEM @ _RTE-SERIES.OWNER @
    _RTE-SRPV-PLAN @ _RTE-SRP.OWNER @ <> IF 0 EXIT THEN
    _RTE-SRPV-ITEM @ _RTE-SERIES.GENERATION @
    _RTE-SRPV-PLAN @ _RTE-SRP.GENERATION @ <> IF 0 EXIT THEN
    _RTE-SRPV-ITEM @ _RTE-SERIES.ID @ _RTE-SRPV-LAST @ U> 0= IF
        0 EXIT
    THEN
    _RTE-SRPV-ITEM @ _RTE-SERIES.SAMPLES-U @ IF
        _RTE-SRPV-ITEM @ _RTE-SERIES.SAMPLES-A @
        _RTE-SRPV-SAMPLES-A @ _RTE-SRPV-SAMPLE-OFF @ + <> IF 0 EXIT THEN
    ELSE
        _RTE-SRPV-ITEM @ _RTE-SERIES.SAMPLES-A @ IF 0 EXIT THEN
    THEN
    _RTE-SRPV-SAMPLE-OFF @ _RTE-SRPV-ITEM @ _RTE-SERIES.SAMPLES-U @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-SRPV-SAMPLES-U @ U> IF DROP 0 EXIT THEN
    _RTE-SRPV-SAMPLE-OFF !
    _RTE-SRPV-ITEM @ RTE-SERIES-VALID? 0= IF 0 EXIT THEN
    _RTE-SRPV-ITEM @ _RTE-SERIES.ID @ _RTE-SRPV-LAST !
    _RTE-SRPV-SLOTS @ _RTE-SRPV-ITEM @ _RTE-SERIES.CAPACITY @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN _RTE-SRPV-SLOTS !
    _RTE-SRPV-ITEM @ _RTE-SERIES.CAPACITY @
        _RTE-SRPV-HISTORY-MAX @ MAX _RTE-SRPV-HISTORY-MAX !
    _RTE-SRPV-ITEM @ _RTE-SERIES.MODE @ IF 8 ELSE 16 THEN
        _RTE-SRPV-STRIDE !
    _RTE-SRPV-ITEM @ _RTE-SERIES.SAMPLES-U @ _RTE-SRPV-STRIDE @ /
        _RTE-SRPV-N !
    _RTE-SRPV-ITEM @ _RTE-SERIES.CHUNK-SAMPLES @ _RTE-SRPV-CHUNK !
    _RTE-SRPV-CHUNK @ _RTE-SRPV-CHUNK-SAMPLES-MAX @ MAX
        _RTE-SRPV-CHUNK-SAMPLES-MAX !
    _RTE-SRPV-N @ _RTE-SRPV-CHUNK @ MIN _RTE-SRPV-STRIDE @ *
        _RTE-SRPV-CHUNK-BYTES-MAX @ MAX _RTE-SRPV-CHUNK-BYTES-MAX !
    _RTE-SRPV-N @ IF
        _RTE-SRPV-N @ _RTE-SRPV-CHUNK @ /MOD SWAP IF 1+ THEN
    ELSE 0 THEN
    _RTE-SRPV-CHUNKS @ _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-SRPV-CHUNKS !
    -1 ;

: _RTE-HPV-SERIES? ( -- flag )
    _RTE-SRPV-PLAN @ 0= IF -1 EXIT THEN
    _RTE-SRPV-PLAN @ _RTE-SRP.ITEMS-U @ RTE-SERIES-SIZE /
        DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-SRPV-COUNT !
    _RTE-SRPV-PLAN @ _RTE-SRP.ITEMS-A @ _RTE-SRPV-ITEM !
    0 _RTE-SRPV-LAST ! 0 _RTE-SRPV-SLOTS ! 0 _RTE-SRPV-HISTORY-MAX !
    0 _RTE-SRPV-SAMPLE-OFF ! 0 _RTE-SRPV-CHUNKS !
    0 _RTE-SRPV-CHUNK-SAMPLES-MAX ! 0 _RTE-SRPV-CHUNK-BYTES-MAX !
    _RTE-SRPV-COUNT @ 0 ?DO
        _RTE-SRPV-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-SERIES-SIZE _RTE-SRPV-ITEM +!
    LOOP
    _RTE-SRPV-SAMPLE-OFF @ _RTE-SRPV-SAMPLES-U @ <> IF 0 EXIT THEN
    _RTE-SRPV-PLAN @ _RTE-HPV-COPY-COMMON-HEADER
    _RTE-SRPV-COUNT @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-COUNT !
    _RTE-SRPV-LAST @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-LAST !
    _RTE-SRPV-SLOTS @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-SLOTS !
    _RTE-SRPV-HISTORY-MAX @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-HISTORY-MAX !
    _RTE-SRPV-SAMPLE-OFF @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-SAMPLE-BYTES !
    _RTE-SRPV-CHUNKS @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-CHUNKS !
    _RTE-SRPV-CHUNK-SAMPLES-MAX @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-CHUNK-SAMPLES-MAX !
    _RTE-SRPV-CHUNK-BYTES-MAX @ _RTE-HPV-SUMMARY _RTE-HA.SERIES-CHUNK-BYTES-MAX !
    -1 ;

: _RTE-HPV-CONTROL?  ( -- flag )
    _RTE-HPV-CONTROL @ 0= IF -1 EXIT THEN
    _RTE-HPV-CONTROL @ _RTE-CPV-PLAN !
    _RTE-HPV-FACADE @ _RTE-CPV-FACADE !
    -1 _RTE-CPV-FIXED-AUTHORITY !
    _RTE-HPV-CONTROL-BYTES-A @ _RTE-CPV-CONTROL-BYTES-A !
    _RTE-HPV-CONTROL-BYTES-U @ _RTE-CPV-CONTROL-BYTES-U !
    _RTE-HPV-CONTROL @ _RTE-AM-CONTROLS-BEGIN
    _RTE-CONTROL-PLAN-VALID-BODY 0= IF 0 EXIT THEN
    0 _RTE-AM-R !
    _RTE-HPV-CONTROL-BYTES-U @ _RTE-CPV-BYTES @ <> IF 0 EXIT THEN
    _RTE-HPV-CONTROL @ _RTE-HPV-COPY-BASE-HEADER
    _RTE-CPV-COUNT @ _RTE-HPV-SUMMARY _RTE-HA.CONTROL-COUNT !
    _RTE-CPV-BYTES @ _RTE-HPV-SUMMARY _RTE-HA.CONTROL-BYTES !
    _RTE-CPV-ALIGNED-BYTES @
        _RTE-HPV-SUMMARY _RTE-HA.CONTROL-ALIGNED !
    _RTE-CPV-MAX-ITEM-BYTES @ _RTE-HPV-SUMMARY _RTE-HA.CONTROL-MAX !
    _RTE-CPV-LAST-ID @ _RTE-HPV-SUMMARY _RTE-HA.CONTROL-LAST !
    _RTE-CPV-COLLECTIONS @
        _RTE-HPV-SUMMARY _RTE-HA.CONTROL-COLLECTIONS !
    _RTE-CPV-ITEM-VIEWS @
        _RTE-HPV-SUMMARY _RTE-HA.CONTROL-ITEM-VIEWS !
    _RTE-CPV-FIELDS @
        _RTE-HPV-SUMMARY _RTE-HA.FIELD-CONTROLS !
    _RTE-CPV-DOCUMENTS @
        _RTE-HPV-SUMMARY _RTE-HA.DOCUMENT-CONTROLS !
    _RTE-CPV-CONTENT-ITEMS @
        _RTE-HPV-SUMMARY _RTE-HA.CONTROL-ITEMS !
    _RTE-CPV-UTF8-BYTES @ _RTE-HPV-SUMMARY _RTE-HA.CONTROL-UTF8 !
    0 _RTE-CPV-FINISH DROP
    -1 ;

: _RTE-HPV-INSTRUMENT?  ( -- flag )
    _RTE-HPV-INSTRUMENT @ 0= IF -1 EXIT THEN
    _RTE-HPV-INSTRUMENT @ _RTE-IPV-PLAN !
    -1 _RTE-IPV-FIXED-AUTHORITY !
    _RTE-HPV-INSTRUMENT-BYTES-A @ _RTE-IPV-BYTES-A !
    _RTE-HPV-INSTRUMENT-BYTES-U @ _RTE-IPV-BYTES-U !
    _RTE-INSTRUMENT-PLAN-VALID-BODY 0= IF 0 EXIT THEN
    _RTE-HPV-INSTRUMENT-BYTES-U @ _RTE-IPV-UNIT-BYTES @ <> IF
        0 EXIT
    THEN
    _RTE-HPV-CONTROL @ 0= IF
        _RTE-HPV-INSTRUMENT @ _RTE-HPV-COPY-COMMON-HEADER
    THEN
    _RTE-IPV-REGION-COUNT @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-REGION-COUNT !
    _RTE-IPV-COUNT @ _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-COUNT !
    _RTE-IPV-READOUTS @ _RTE-HPV-SUMMARY _RTE-HA.READOUT-COUNT !
    _RTE-IPV-METERS @ _RTE-HPV-SUMMARY _RTE-HA.METER-COUNT !
    _RTE-IPV-STATUSES @ _RTE-HPV-SUMMARY _RTE-HA.STATUS-COUNT !
    _RTE-IPV-WAVEFORMS @ _RTE-HPV-SUMMARY _RTE-HA.WAVEFORM-COUNT !
    _RTE-IPV-PLOTS @ _RTE-HPV-SUMMARY _RTE-HA.PLOT-COUNT !
    _RTE-IPV-POLYLINES @ _RTE-HPV-SUMMARY _RTE-HA.POLYLINE-COUNT !
    _RTE-IPV-PATH-POINTS @ _RTE-HPV-SUMMARY _RTE-HA.PATH-POINTS !
    _RTE-IPV-PATH-MAX @ _RTE-HPV-SUMMARY _RTE-HA.PATH-POINTS-MAX !
    _RTE-IPV-UNIT-BYTES @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-UNIT-BYTES !
    _RTE-IPV-UNIT-ALIGNED @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-UNIT-ALIGNED !
    _RTE-IPV-UNIT-MAX @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-UNIT-MAX !
    _RTE-IPV-FORMATTED-BYTES @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-FORMATTED-BYTES !
    _RTE-IPV-FORMATTED-MAX @
        _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-FORMATTED-MAX !
    _RTE-IPV-LAST-ID @ _RTE-HPV-SUMMARY _RTE-HA.INSTRUMENT-LAST !
    _RTE-IPV-LAST-ID @ _RTE-HPV-INSTRUMENT-LAST !
    _RTE-IPV-FIRST-REGION-ID @ _RTE-HPV-INSTRUMENT-FIRST-REGION !
    0 _RTE-IPV-FINISH DROP
    -1 ;


: _RTE-SPV-SPAN?  ( a u -- flag )
    DUP 0= IF DROP 0= EXIT THEN
    OVER _RTE-SPV-BYTES-A @ _RTE-SPV-TEXT-OFF @ + <> IF
        2DROP 0 EXIT
    THEN
    _RTE-SPV-TEXT-OFF @ OVER _RTE-UADD? 0= IF
        DROP 2DROP 0 EXIT
    THEN
    DUP _RTE-SPV-BYTES-U @ U> IF DROP 2DROP 0 EXIT THEN
    _RTE-SPV-TEXT-OFF !
    _RTE-STATIC-TEXT? ;

: _RTE-SPV-ITEM?  ( -- flag )
    _RTE-SPV-ITEM @ _RTE-STATIC-FIELDS? 0= IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.OWNER @
    _RTE-SPV-PLAN @ _RTE-SP.OWNER @ <> IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.GENERATION @
    _RTE-SPV-PLAN @ _RTE-SP.GENERATION @ <> IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.REGION @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-ID @ <> IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.ROOT-HEIGHT @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-ROWS @ <> IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.ROOT-WIDTH @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-COLS @ <> IF 0 EXIT THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.ID @ _RTE-SPV-LAST @ U> 0= IF
        0 EXIT
    THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.LABEL-A @
    _RTE-SPV-ITEM @ _RTE-STATIC.LABEL-U @ _RTE-SPV-SPAN? 0= IF
        0 EXIT
    THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.VALUE-A @
    _RTE-SPV-ITEM @ _RTE-STATIC.VALUE-U @ _RTE-SPV-SPAN? 0= IF
        0 EXIT
    THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.LABEL-U @
    _RTE-SPV-ITEM @ _RTE-STATIC.VALUE-U @ _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-SPV-ITEM-TEXT !
    _RTE-SPV-TEXT @ SWAP _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-SPV-TEXT !
    _RTE-SPV-ITEM-TEXT @ 7 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    -8 AND _RTE-SPV-ALIGNED @ _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-SPV-ALIGNED !
    _RTE-SPV-ITEM-TEXT @ _RTE-SPV-MAX @ MAX _RTE-SPV-MAX !
    _RTE-SPV-ITEM @ _RTE-STATIC.KIND @ DUP RTE-STATIC-IMAGE = IF
        DROP 1 _RTE-SPV-IMAGES +!
    ELSE DUP RTE-STATIC-SCROLLBAR = IF
        DROP 1 _RTE-SPV-SCROLLBARS +!
    ELSE RTE-STATIC-DIVIDER = IF
        1 _RTE-SPV-DIVIDERS +!
    THEN THEN THEN
    _RTE-SPV-FIRST @ 0= IF
        _RTE-SPV-ITEM @ _RTE-STATIC.ID @ _RTE-SPV-FIRST !
    THEN
    _RTE-SPV-ITEM @ _RTE-STATIC.ID @ _RTE-SPV-LAST !
    -1 ;

: _RTE-HPV-STATIC?  ( -- flag )
    _RTE-SPV-PLAN @ 0= IF -1 EXIT THEN
    _RTE-SPV-PLAN @ _RTE-SP.REGION-X @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-Y @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-COLS @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-ROWS @
    _RTE-SPV-PLAN @ _RTE-SP.CLIP-X @
    _RTE-SPV-PLAN @ _RTE-SP.CLIP-Y @
    _RTE-SPV-PLAN @ _RTE-SP.CLIP-COLS @
    _RTE-SPV-PLAN @ _RTE-SP.CLIP-ROWS @
    _RTE-SPV-PLAN @ _RTE-SP.REGION-FLAGS @
    _RTE-SPV-PLAN @ _RTE-SP.SURFACE-COLS @
    _RTE-SPV-PLAN @ _RTE-SP.SURFACE-ROWS @
        _RTE-REGION-GEOMETRY? 0= IF 0 EXIT THEN
    _RTE-SPV-PLAN @ _RTE-SP.ITEMS-U @ RTE-STATIC-SIZE /
        DUP _RTE-U32? 0= IF DROP 0 EXIT THEN _RTE-SPV-COUNT !
    _RTE-SPV-PLAN @ _RTE-SP.ITEMS-A @ _RTE-SPV-ITEM !
    0 _RTE-SPV-TEXT ! 0 _RTE-SPV-TEXT-OFF ! 0 _RTE-SPV-ALIGNED !
    0 _RTE-SPV-MAX ! 0 _RTE-SPV-FIRST ! 0 _RTE-SPV-LAST !
    0 _RTE-SPV-IMAGES ! 0 _RTE-SPV-SCROLLBARS ! 0 _RTE-SPV-DIVIDERS !
    _RTE-SPV-COUNT @ 0 ?DO
        _RTE-SPV-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-STATIC-SIZE _RTE-SPV-ITEM +!
    LOOP
    _RTE-SPV-TEXT @ _RTE-SPV-BYTES-U @ <> IF 0 EXIT THEN
    _RTE-SPV-COUNT @ _RTE-SPV-IMAGES @ - RTE-STATIC-SIZE _RTE-UMUL? 0= IF
        DROP 0 EXIT
    THEN _RTE-SPV-ALIGNED @ _RTE-UADD? 0= IF DROP 0 EXIT THEN
        _RTE-SPV-COPY !
    _RTE-SPV-COUNT @ _RTE-SPV-OPS !
    _RTE-HPV-CONTROL @ 0= IF
        _RTE-SPV-PLAN @ _RTE-HPV-COPY-BASE-HEADER
    THEN
    _RTE-SPV-COUNT @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-COUNT !
    _RTE-SPV-TEXT @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-TEXT !
    _RTE-SPV-ALIGNED @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-ALIGNED !
    _RTE-SPV-MAX @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-MAX !
    _RTE-SPV-LAST @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-LAST !
    _RTE-SPV-COPY @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-COPY !
    _RTE-SPV-OPS @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-OPS !
    _RTE-SPV-IMAGES @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-IMAGES !
    _RTE-SPV-SCROLLBARS @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-SCROLLBARS !
    _RTE-SPV-DIVIDERS @ _RTE-HPV-SUMMARY _RTE-HA.STATIC-DIVIDERS !
    -1 ;

\ The checks a run passes again when it equals its admitted copy: they read
\ only its fields other than its identity, its TEXT, and its plan's region
\ size, which the copy's record matched.
: _RTE-HPV-GLYPH-ITEM-CHECKED?  ( text -- flag )
    _RTE-GLYPH-RUN-PLAN-ITEM-FIELDS? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.ROW @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.COL @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.HEIGHT @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.WIDTH @ _RTE-U32? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ _RTE-LPI.Z @ _RTE-I32? 0= IF DROP 0 EXIT THEN
    _RTE-HPV-ITEM-TEXT @ IF _RTE-HPV-ITEM-TEXT @ _RTE-GLYPH-RUN-TEXT? EXIT THEN
    DROP -1 ;

\ Identity, the text reference and the totals are checked for every run;
\ the reference also bounds the text before anything reads it.
: _RTE-HPV-GLYPH-ITEM?  ( -- flag )
    _RTE-GLYPH-RUN-PLAN-ITEM-ID? 0= IF 0 EXIT THEN
    _RTE-HPV-REF @ _RTE-HTR.OFFSET @ DUP _RTE-U32? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-HPV-TEXT-OFF !
    _RTE-HPV-GLYPH-TEXT @ <> IF 0 EXIT THEN
    _RTE-HPV-REF @ _RTE-HTR.BYTES @ DUP _RTE-U32? 0= IF
        DROP 0 EXIT
    THEN DUP _RTE-HPV-ITEM-TEXT !
    _RTE-LPV-ITEM @ _RTE-LPI.TEXT-CAPACITY @ <> IF 0 EXIT THEN
    _RTE-HPV-TEXT-OFF @ _RTE-HPV-ITEM-TEXT @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTE-HPV-TEXT-END !
    _RTE-HPV-TEXT-U @ U> IF 0 EXIT THEN
    _RTE-HPV-TEXT-A @ _RTE-HPV-TEXT-OFF @
        _RTE-UADD? 0= IF DROP 0 EXIT THEN
    _RTE-LPV-ITEM @ OVER _RTE-AM-RUN-SAME? IF DROP ELSE
        _RTE-HPV-GLYPH-ITEM-CHECKED? 0= IF 0 EXIT THEN
    THEN
    _RTE-HPV-TEXT-END @ _RTE-HPV-GLYPH-TEXT !
    _RTE-HPV-ITEM-TEXT @ 7 _RTE-UADD? 0= IF DROP 0 EXIT THEN
    7 INVERT AND DUP _RTE-HPV-ITEM-ALIGNED !
    _RTE-HPV-GLYPH-ALIGNED @ SWAP _RTE-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTE-HPV-GLYPH-ALIGNED !
    _RTE-HPV-ITEM-TEXT @ _RTE-HPV-GLYPH-MAX @ MAX
        _RTE-HPV-GLYPH-MAX !
    _RTE-HPV-GLYPH-LAST @ 0= IF
        _RTE-LPV-ITEM @ _RTE-LPI.OBJECT @ _RTE-HPV-GLYPH-FIRST !
    THEN
    _RTE-LPV-ITEM @ _RTE-LPI.OBJECT @ _RTE-HPV-GLYPH-LAST !
    -1 ;

: _RTE-HPV-GLYPH?  ( -- flag )
    _RTE-HPV-GLYPH @ 0= IF -1 EXIT THEN
    _RTE-HPV-CONTROL @ 0= IF
        _RTE-HPV-GLYPH @ _RTE-HPV-COPY-BASE-HEADER
    THEN
    _RTE-HPV-GLYPH @ _RTE-LPV-PLAN !
    _RTE-GLYPH-RUN-PLAN-HEADER? 0= IF 0 EXIT THEN
    _RTE-HPV-GLYPH @ _RTE-AM-RUNS-BEGIN
    _RTE-HPV-GLYPH-ITEMS-A @ _RTE-LPV-ITEMS-A !
    _RTE-HPV-GLYPH-ITEMS-U @ _RTE-LPV-ITEMS-U !
    0 _RTE-LPV-PRIOR-OBJECT !
    _RTE-HPV-GLYPH-ITEMS-A @ _RTE-LPV-ITEM !
    _RTE-HPV-REFS-A @ _RTE-HPV-REF !
    0 _RTE-HPV-GLYPH-TEXT !
    0 _RTE-HPV-GLYPH-ALIGNED !
    0 _RTE-HPV-GLYPH-MAX !
    0 _RTE-HPV-GLYPH-FIRST !
    0 _RTE-HPV-GLYPH-LAST !
    _RTE-HPV-GLYPH-COUNT @ 0 ?DO
        _RTE-HPV-GLYPH-ITEM? 0= IF 0 UNLOOP EXIT THEN
        RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RTE-LPV-ITEM +!
        RTE-HYBRID-TEXT-REF-SIZE _RTE-HPV-REF +!
    LOOP
    _RTE-HPV-GLYPH-TEXT @ _RTE-HPV-TEXT-U @ <> IF 0 EXIT THEN
    _RTE-HPV-GLYPH-COUNT @ _RTE-HPV-SUMMARY _RTE-HA.GLYPH-COUNT !
    _RTE-HPV-GLYPH-TEXT @ _RTE-HPV-SUMMARY _RTE-HA.GLYPH-TEXT !
    _RTE-HPV-GLYPH-ALIGNED @
        _RTE-HPV-SUMMARY _RTE-HA.GLYPH-ALIGNED !
    _RTE-HPV-GLYPH-MAX @ _RTE-HPV-SUMMARY _RTE-HA.GLYPH-MAX !
    _RTE-HPV-GLYPH-LAST @ _RTE-HPV-SUMMARY _RTE-HA.GLYPH-LAST !
    0 _RTE-GLYPH-RUN-PLAN-VALID-FINISH DROP
    0 _RTE-AM-R !
    -1 ;

: _RTE-HPV-IDENTITY-RANGES?  ( -- flag )
    _RTE-SPV-PLAN @ IF
        _RTE-HPV-INSTRUMENT @ IF
            _RTE-HPV-INSTRUMENT-LAST @ _RTE-SPV-FIRST @ U< 0= IF
                0 EXIT
            THEN
        THEN
        _RTE-HPV-GLYPH @ IF
            _RTE-SPV-LAST @ _RTE-HPV-GLYPH-FIRST @ U< 0= IF
                0 EXIT
            THEN
        THEN
    THEN
    _RTE-HPV-INSTRUMENT @ IF
        _RTE-HPV-GLYPH @ IF
            _RTE-HPV-INSTRUMENT-LAST @ _RTE-HPV-GLYPH-FIRST @ U< 0= IF
                0 EXIT
            THEN
        THEN
        _RTE-HPV-SUMMARY _RTE-HA.REGION-ID @ IF
            _RTE-HPV-SUMMARY _RTE-HA.REGION-ID @
            _RTE-HPV-INSTRUMENT-FIRST-REGION @ U< 0= IF 0 EXIT THEN
        THEN
    THEN
    -1 ;

: _RTE-HPV-FINISH  ( status -- status )
    0 _RTE-SRPV-PLAN !
    0 _RTE-SRPV-ITEM !
    0 _RTE-SRPV-COUNT !
    0 _RTE-SRPV-LAST !
    0 _RTE-SRPV-SLOTS !
    0 _RTE-SRPV-HISTORY-MAX !
    0 _RTE-SRPV-SAMPLE-BYTES !
    0 _RTE-SRPV-CHUNKS !
    0 _RTE-SRPV-CHUNK-SAMPLES-MAX !
    0 _RTE-SRPV-CHUNK-BYTES-MAX !
    0 _RTE-SRPV-SAMPLES-A !
    0 _RTE-SRPV-SAMPLES-U !
    0 _RTE-SRPV-SAMPLE-OFF !
    0 _RTE-SRPV-N !
    0 _RTE-SRPV-STRIDE !
    0 _RTE-SRPV-CHUNK !
    0 _RTE-SRPV-FIND-ID !
    0 _RTE-SPV-PLAN !
    0 _RTE-SPV-ITEM !
    0 _RTE-SPV-COUNT !
    0 _RTE-SPV-TEXT !
    0 _RTE-SPV-ALIGNED !
    0 _RTE-SPV-MAX !
    0 _RTE-SPV-FIRST !
    0 _RTE-SPV-LAST !
    0 _RTE-SPV-COPY !
    0 _RTE-SPV-OPS !
    0 _RTE-SPV-ITEM-TEXT !
    0 _RTE-SPV-TEXT-OFF !
    0 _RTE-SPV-BYTES-A !
    0 _RTE-SPV-BYTES-U !
    0 _RTE-SPV-IMAGES !
    0 _RTE-SPV-SCROLLBARS !
    0 _RTE-SPV-DIVIDERS !
    _RTE-HPV-SUMMARY RTE-HYBRID-ADMISSION-SIZE 0 FILL
    0 _RTE-HPV-HYBRID ! 0 _RTE-HPV-ADMISSION !
    0 _RTE-HPV-FACADE !
    0 _RTE-HPV-CONTROL ! 0 _RTE-HPV-GLYPH !
    0 _RTE-HPV-INSTRUMENT !
    0 _RTE-HPV-CONTROL-ITEMS-A ! 0 _RTE-HPV-CONTROL-ITEMS-U !
    0 _RTE-HPV-GLYPH-ITEMS-A ! 0 _RTE-HPV-GLYPH-ITEMS-U !
    0 _RTE-HPV-REFS-A ! 0 _RTE-HPV-REFS-U !
    0 _RTE-HPV-TEXT-A ! 0 _RTE-HPV-TEXT-U !
    0 _RTE-HPV-CONTROL-BYTES-A ! 0 _RTE-HPV-CONTROL-BYTES-U !
    0 _RTE-HPV-INSTRUMENT-BYTES-A !
    0 _RTE-HPV-INSTRUMENT-BYTES-U !
    0 _RTE-HPV-REF ! 0 _RTE-HPV-TEXT-OFF !
    0 _RTE-HPV-TEXT-END ! 0 _RTE-HPV-ITEM-TEXT !
    0 _RTE-HPV-ITEM-ALIGNED ! 0 _RTE-HPV-GLYPH-COUNT !
    0 _RTE-HPV-GLYPH-TEXT ! 0 _RTE-HPV-GLYPH-ALIGNED !
    0 _RTE-HPV-GLYPH-MAX ! 0 _RTE-HPV-GLYPH-FIRST !
    0 _RTE-HPV-GLYPH-LAST !
    0 _RTE-HPV-INSTRUMENT-LAST !
    0 _RTE-HPV-INSTRUMENT-FIRST-REGION !
    0 _RTE-AM-R ! 0 _RTE-AM-J ! 0 _RTE-AM-N !
    0 _RTE-AM-RUN ! 0 _RTE-AM-TEXT !
    0 _RTE-SADD-A ! 0 _RTE-SADD-B ! 0 _RTE-SADD-SUM !
    0 _RTE-CPV-FINISH DROP
    0 _RTE-IPV-FINISH DROP
    0 _RTE-GLYPH-RUN-PLAN-VALID-FINISH DROP ;

\ The hybrid admission's copy: its control and glyph plans.
: _RTE-HPV-KEEP  ( -- )
    _RTE-AM-MEMORY @ 0= IF EXIT THEN
    _RTE-AM-HYBRID _RTE-AM-WRITE-BEGIN
    _RTE-HPV-CONTROL @ IF
        _RTE-HPV-CONTROL @ _RTE-HPV-CONTROL-ITEMS-A @
        _RTE-HPV-CONTROL-ITEMS-U @ RTE-CONTROL-SIZE /
        _RTE-HPV-CONTROL-BYTES-U @ _RTE-AM-PUT-CONTROLS
    THEN
    _RTE-HPV-GLYPH @ IF
        _RTE-HPV-GLYPH @ _RTE-HPV-GLYPH-ITEMS-A @ _RTE-HPV-GLYPH-COUNT @
        _RTE-HPV-TEXT-A @ _RTE-HPV-TEXT-U @ _RTE-AM-PUT-GLYPHS
    THEN
    _RTE-AM-WRITE-END ;

: _RTE-MODAL?  ( flags -- flag )  RTE-REGION-MODAL AND 0<> ;
: _RTE-GROUND? ( flags -- flag )  RTE-REGION-GROUND AND 0<> ;
: _RTE-BATCH-ONLY-REGION? ( flags -- flag )
    DUP _RTE-MODAL? SWAP _RTE-GROUND? OR ;

\ Only a family batch's catalog charges a modal or ground region to
\ RTE-F-DIALOGS / RTE-F-CHROME, so a hybrid candidate's shared and
\ instrument regions never carry those flags.
: _RTE-HPV-MODAL?  ( -- flag )
    _RTE-HPV-SUMMARY _RTE-HA.REGION-FLAGS @ _RTE-BATCH-ONLY-REGION? IF -1 EXIT THEN
    _RTE-HPV-INSTRUMENT @ ?DUP 0= IF 0 EXIT THEN
    DUP _RTE-IP.REGIONS-A @ SWAP _RTE-IP.REGIONS-U @
    RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        DUP _RTE-IR.FLAGS @ _RTE-BATCH-ONLY-REGION? IF DROP -1 UNLOOP EXIT THEN
        RTE-INSTRUMENT-REGION-SIZE +
    LOOP DROP 0 ;

: _RTE-HYBRID-PREFLIGHT-BODY  ( -- status )
    _RTE-HPV-INIT
    _RTE-HPV-SUMMARY RTE-HYBRID-ADMISSION-SIZE 0 FILL
    _RTE-HPV-SERIES? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-CONTROL? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-INSTRUMENT? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-STATIC? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-GLYPH? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-IDENTITY-RANGES? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-MODAL? IF RTE-S-INVALID EXIT THEN
    _RTE-HPV-SUMMARY _RTE-HPV-FACADE @ _RTE-F.CONTEXT @
    _RTE-HPV-FACADE @ _RTE-F.HYBRID-PREFLIGHT-XT @ EXECUTE
    DUP RTE-S-OK = IF
        _RTE-HPV-SUMMARY _RTE-HPV-ADMISSION @
            RTE-HYBRID-ADMISSION-SIZE MOVE
        _RTE-HPV-KEEP
    THEN ;

: RTE-HYBRID-PREFLIGHT  ( hybrid admission facade -- status )
    _RTE-AM-HYBRID _RTE-AM-READY
    >R
    OVER R@ _RTE-HPV-FIXED-AUTHORITY? 0= IF
        2DROP R> DROP RTE-S-INVALID EXIT
    THEN
    2DUP R@ _RTE-HPV-ADMISSION-AUTHORITY? 0= IF
        2DROP R> DROP RTE-S-INVALID EXIT
    THEN
    R@ _RTE-F.HYBRID-PREFLIGHT-XT @ 0= IF
        2DROP R> DROP RTE-S-INVALID EXIT
    THEN
    R> _RTE-HPV-FACADE !
    _RTE-HPV-ADMISSION ! _RTE-HPV-HYBRID !
    _RTE-AM-HYBRID _RTE-AM-S !
    ['] _RTE-HYBRID-PREFLIGHT-BODY CATCH ?DUP IF
        DROP RTE-S-INVALID
    THEN
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN
    0 _RTE-AM-S !
    _RTE-HPV-FINISH ;

: RTE-CONTROL-PREFLIGHT  ( plan facade -- status )
    DUP RTE-VALID? 0= IF
        2DROP RTE-S-INVALID _RTE-CPV-FINISH EXIT
    THEN
    DUP _RTE-CPV-FACADE !
    OVER _RTE-CPV-PLAN !
    2DROP
    _RTE-CONTROL-PLAN-VALID-BODY 0= IF
        RTE-S-INVALID _RTE-CPV-FINISH EXIT
    THEN
    _RTE-CPV-PLAN @ _RTE-CP.REGION-FLAGS @ _RTE-BATCH-ONLY-REGION? IF
        RTE-S-INVALID _RTE-CPV-FINISH EXIT
    THEN
    _RTE-CPV-PLAN @
    _RTE-CPV-COUNT @
    _RTE-CPV-BYTES @
    _RTE-CPV-ALIGNED-BYTES @
    _RTE-CPV-MAX-ITEM-BYTES @
    _RTE-CPV-LAST-ID @
    _RTE-CPV-COLLECTIONS @
    _RTE-CPV-ITEM-VIEWS @
    _RTE-CPV-CONTENT-ITEMS @
    _RTE-CPV-UTF8-BYTES @
    _RTE-CPV-FIELDS @
    _RTE-CPV-DOCUMENTS @
    _RTE-CPV-FACADE @ _RTE-F.CONTEXT @
    _RTE-CPV-FACADE @ _RTE-F.CONTROL-PREFLIGHT-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN
    _RTE-CPV-FINISH ;

: RTE-GLYPH-RUN-PREFLIGHT  ( plan facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-GLYPH-RUN-PLAN-SIZE _RTE-SPAN? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER RTE-GLYPH-RUN-PLAN-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-LP.ITEMS-A @ 2 PICK _RTE-LP.ITEMS-U @ _RTE-SPAN? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-LP.ITEMS-A @ 2 PICK _RTE-LP.ITEMS-U @
        2 PICK RTE-STORAGE-DISJOINT? 0= IF
            2DROP RTE-S-INVALID EXIT
        THEN
    OVER RTE-GLYPH-RUN-PLAN-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-LP.REGION-FLAGS @ _RTE-BATCH-ONLY-REGION? IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.GLYPH-RUN-PREFLIGHT-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-GLYPH-RUN-DEFINE  ( run facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-GLYPH-RUN-SIZE _RTE-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-GLYPH-RUN-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-GLYPH-RUN.TEXT-A @ 2 PICK _RTE-GLYPH-RUN.TEXT-U @
        _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-GLYPH-RUN.TEXT-U @ IF
        OVER _RTE-GLYPH-RUN.TEXT-A @ 2 PICK _RTE-GLYPH-RUN.TEXT-U @
            2 PICK RTE-STORAGE-DISJOINT? 0= IF
                2DROP RTE-S-INVALID EXIT
            THEN
    THEN
    \ Dispatch proves bounded-span and scalar structure only.  The installed
    \ provider owns negotiated length admission before its linear UTF-8 scan.
    \ Imposing a facade-local text ceiling would violate caller-bounded design.
    OVER _RTE-GLYPH-RUN-FIELDS? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.GLYPH-RUN-DEF-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-GLYPH-RUN-REPLACE  ( run facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-GLYPH-RUN-SIZE _RTE-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-GLYPH-RUN-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-GLYPH-RUN.TEXT-A @ 2 PICK _RTE-GLYPH-RUN.TEXT-U @
        _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-GLYPH-RUN.TEXT-U @ IF
        OVER _RTE-GLYPH-RUN.TEXT-A @ 2 PICK _RTE-GLYPH-RUN.TEXT-U @
            2 PICK RTE-STORAGE-DISJOINT? 0= IF
                2DROP RTE-S-INVALID EXIT
            THEN
    THEN
    OVER _RTE-GLYPH-RUN-FIELDS? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.GLYPH-RUN-REPLACE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-INSTRUMENT-DEFINE  ( instrument facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-INSTRUMENT-SIZE _RTE-SPAN? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER RTE-INSTRUMENT-SIZE _RTE-HPV-OWNED-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER RTE-INSTRUMENT-SIZE 2 PICK RTE-STORAGE-DISJOINT? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-INSTRUMENT.UNIT-A @
    2 PICK _RTE-INSTRUMENT.UNIT-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-INSTRUMENT.UNIT-U @ IF
        OVER _RTE-INSTRUMENT.UNIT-A @
        2 PICK _RTE-INSTRUMENT.UNIT-U @
        2 PICK RTE-STORAGE-DISJOINT? 0= IF
            2DROP RTE-S-INVALID EXIT
        THEN
        OVER _RTE-INSTRUMENT.UNIT-A @
        2 PICK _RTE-INSTRUMENT.UNIT-U @
        _RTE-HPV-OWNED-DISJOINT? 0= IF
            2DROP RTE-S-INVALID EXIT
        THEN
        OVER _RTE-INSTRUMENT.UNIT-A @
        2 PICK _RTE-INSTRUMENT.UNIT-U @
        3 PICK RTE-INSTRUMENT-SIZE MSPAN-OVERLAP? IF
            2DROP RTE-S-INVALID EXIT
        THEN
    THEN
    OVER RTE-INSTRUMENT-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.INSTRUMENT-DEF-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;


: RTE-SERIES-DEFINE ( series facade -- status )
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-SERIES-SIZE 2 PICK _RTE-HPV-FIXED-RECORD? 0= IF
        2DROP RTE-S-INVALID EXIT
    THEN
    OVER _RTE-SERIES.SAMPLES-A @ 2 PICK _RTE-SERIES.SAMPLES-U @
    2 PICK _RTE-HPV-FIXED-BYTE? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER RTE-SERIES-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.SERIES-DEFINE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: _RTE-STATIC-TEXT-AUTHORITY?  ( static facade a u -- flag )
    2DUP _RTE-GLYPH-RUN-TEXT-SPAN? 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    2DUP _RTE-HPV-OWNED-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
    2DUP 5 PICK RTE-STATIC-SIZE MSPAN-OVERLAP? IF
        2DROP 2DROP 0 EXIT
    THEN
    ROT RTE-STORAGE-DISJOINT? NIP ;

: _RTE-STATIC-AUTHORITY?  ( static facade -- flag )
    DUP RTE-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER RTE-STATIC-SIZE 2 PICK _RTE-HPV-FIXED-RECORD? 0= IF
        2DROP 0 EXIT
    THEN
    2DUP 3 PICK _RTE-STATIC.LABEL-A @
        4 PICK _RTE-STATIC.LABEL-U @ _RTE-STATIC-TEXT-AUTHORITY? 0= IF
        2DROP 0 EXIT
    THEN
    2DUP 3 PICK _RTE-STATIC.VALUE-A @
        4 PICK _RTE-STATIC.VALUE-U @ _RTE-STATIC-TEXT-AUTHORITY? 0= IF
        2DROP 0 EXIT
    THEN 2DROP -1 ;

: RTE-STATIC-DEFINE  ( static facade -- status )
    2DUP _RTE-STATIC-AUTHORITY? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-STATIC-FIELDS? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.STATIC-DEF-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-STATIC-REPLACE  ( static facade -- status )
    2DUP _RTE-STATIC-AUTHORITY? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    OVER _RTE-STATIC-FIELDS? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.STATIC-REPLACE-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

VARIABLE _RTE-CD-CONTROL
VARIABLE _RTE-CD-FACADE
VARIABLE _RTE-CD-CALLBACK-XT

: _RTE-CD-FINISH  ( x -- x )
    0 _RTE-CD-CONTROL !
    0 _RTE-CD-FACADE !
    0 _RTE-CD-CALLBACK-XT ! ;

: _RTE-CONTROL-DISPATCH-READY?  ( -- flag )
    _RTE-CD-FACADE @ RTE-VALID? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ RTE-CONTROL-SIZE _RTE-SPAN? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ RTE-CONTROL-SIZE _RTE-CD-FACADE @
        RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.LABEL-A @
    _RTE-CD-CONTROL @ _RTE-CONTROL.LABEL-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.LABEL-U @ IF
        _RTE-CD-CONTROL @ _RTE-CONTROL.LABEL-A @
        _RTE-CD-CONTROL @ _RTE-CONTROL.LABEL-U @ _RTE-CD-FACADE @
            RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.SHORTCUT-A @
    _RTE-CD-CONTROL @ _RTE-CONTROL.SHORTCUT-U @
        _RTE-CONTROL-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ IF
        _RTE-CD-CONTROL @ _RTE-CONTROL.SHORTCUT-A @
        _RTE-CD-CONTROL @ _RTE-CONTROL.SHORTCUT-U @ _RTE-CD-FACADE @
            RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.CONTENT-A @
    _RTE-CD-CONTROL @ _RTE-CONTROL.CONTENT-U @
        _RTE-CONTROL-CONTENT-SPAN? 0= IF 0 EXIT THEN
    _RTE-CD-CONTROL @ _RTE-CONTROL.CONTENT-U @ IF
        _RTE-CD-CONTROL @ _RTE-CONTROL.CONTENT-A @
        _RTE-CD-CONTROL @ _RTE-CONTROL.CONTENT-U @ _RTE-CD-FACADE @
            RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    THEN
    _RTE-CD-CONTROL @ RTE-CONTROL-VALID? ;

: _RTE-CONTROL-DISPATCH  ( control facade callback-field-xt -- status )
    _RTE-CD-CALLBACK-XT !
    _RTE-CD-FACADE !
    _RTE-CD-CONTROL !
    _RTE-CONTROL-DISPATCH-READY? 0= IF
        RTE-S-INVALID _RTE-CD-FINISH EXIT
    THEN
    _RTE-CD-CONTROL @
    _RTE-CD-FACADE @ _RTE-F.CONTEXT @
    _RTE-CD-FACADE @ _RTE-CD-CALLBACK-XT @ EXECUTE @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN
    _RTE-CD-FINISH ;

: RTE-CONTROL-DEFINE  ( control facade -- status )
    ['] _RTE-F.CONTROL-DEF-XT _RTE-CONTROL-DISPATCH ;

: RTE-CONTROL-REPLACE  ( control facade -- status )
    ['] _RTE-F.CONTROL-REPLACE-XT _RTE-CONTROL-DISPATCH ;

: RTE-CONTROL-DROP  ( owner generation control facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP RTE-S-INVALID EXIT THEN
    3 PICK 0= 3 PICK 0= OR 2 PICK 0= OR IF
        2DROP 2DROP RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.CONTROL-DROP-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ A DELTA drops a region on screen once nothing it keeps lies in it.
: RTE-REGION-DROP  ( owner generation region facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP RTE-S-INVALID EXIT THEN
    3 PICK 0= 3 PICK 0= OR 2 PICK 0= OR IF
        2DROP 2DROP RTE-S-INVALID EXIT
    THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.REGION-DROP-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-RETAINED-SEAL  ( disposition facade -- status )
    OVER _RTE-DISPOSITION? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP RTE-VALID? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RETAINED-SEAL-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-RETAINED-CANCEL  ( facade -- status )
    DUP RTE-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RETAINED-CANCEL-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

: RTE-OWNER-DROP  ( owner generation facade -- status )
    DUP RTE-VALID? 0= IF _RTE-DROP3 RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.OWNER-DROP-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ =====================================================================
\  Pictures
\ =====================================================================
\
\ A picture goes to the terminal once as an immutable resource of its owner
\ generation, as raw RGBA8 pixels or as a file in a format the terminal
\ decodes; IMAGE statics then show it.  Uploads, drops and pixel
\ questions run as the provider's one job, so a producer queues one, steps
\ the provider until RTE-JOB@ says DONE or FAILED, reads the outcome and
\ clears it.  An upload's bytes are fed a chunk at a time: whenever the job
\ WANTS, the producer reads the chunk RTE-RESOURCE-WANTS@ names and hands
\ it over with RTE-RESOURCE-FEED, so it holds one chunk, never the picture.
\ Updates run between the job's frames, so an upload never holds up the
\ screen (APT-1-RETAINED-1 section 8).

VARIABLE _RTE-RU-U
VARIABLE _RTE-RU-F

: _RTE-RU-CLEAR  ( status -- status )
    0 _RTE-RU-U ! 0 _RTE-RU-F ! ;

\ RTE-RESOURCE-UPLOAD
\   ( owner generation resource format width height bytes facade -- status )
\   Queue an upload of BYTES bytes, a WIDTH by HEIGHT picture in FORMAT, one
\   of RTE-PICTURE-, as RESOURCE of an open owner: raw row-major RGBA8
\   pixels, or a file the terminal decodes, as it is.  The terminal must
\   take FORMAT (RTE-LIMITS-PICTURE?).  RESOURCE must be above every ID the
\   owner generation has used.  Once the terminal has begun the upload, the
\   job WANTS each chunk in turn, which the caller feeds.  The owner holds
\   the decoded picture, WIDTH * HEIGHT * 4 bytes, whatever the format;
\   CAPACITY when it has no room for that: ask with RTE-OWNER-RESIZE.
: RTE-RESOURCE-UPLOAD
    _RTE-RU-F ! _RTE-RU-U !
    _RTE-RU-F @ RTE-VALID? 0= IF
        2DROP 2DROP 2DROP RTE-S-INVALID _RTE-RU-CLEAR EXIT
    THEN
    _RTE-RU-U @ 0= IF 2DROP 2DROP 2DROP RTE-S-INVALID _RTE-RU-CLEAR EXIT THEN
    _RTE-RU-U @
    _RTE-RU-F @ _RTE-F.CONTEXT @ _RTE-RU-F @ _RTE-F.RESOURCE-UPLOAD-XT @
        EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN _RTE-RU-CLEAR ;

\ RTE-RESOURCE-WANTS@ ( facade -- offset most status )
\   The chunk an upload WANTS: where it starts in the upload's bytes, and
\   the most bytes it may carry.  INVALID unless the job WANTS a chunk.
: RTE-RESOURCE-WANTS@  ( facade -- offset most status )
    DUP RTE-VALID? 0= IF DROP 0 0 RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RESOURCE-WANTS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-RESOURCE-FEED ( a u facade -- status )
\   Hand an upload that WANTS its next chunk the chunk's bytes: U of them at
\   A, at least one and no more than RTE-RESOURCE-WANTS@ allows, outside
\   the facade and the provider.  The job's next frame carries them, and the
\   caller keeps them unchanged until the job no longer holds them: once it
\   WANTS again or ends.  INVALID, with nothing taken, for a chunk it does
\   not want.
: RTE-RESOURCE-FEED  ( a u facade -- status )
    DUP RTE-VALID? 0= IF DROP 2DROP RTE-S-INVALID EXIT THEN
    >R
    DUP 0= IF 2DROP R> DROP RTE-S-INVALID EXIT THEN
    2DUP R@ _RTE-HPV-FIXED-BYTE? 0= IF 2DROP R> DROP RTE-S-INVALID EXIT THEN
    R@ _RTE-F.CONTEXT @ R> _RTE-F.RESOURCE-FEED-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-RESOURCE-DROP ( owner generation resource bytes facade -- status )
\   Queue a drop of the owner's committed RESOURCE, whose decoded size is
\   BYTES, which no IMAGE static shown or committed for showing may still
\   name.  It gives back the owner's usage; RTE-OWNER-RESIZE gives back the
\   reservation.
: RTE-RESOURCE-DROP  ( owner generation resource bytes facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RESOURCE-DROP-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-RESOURCE-CANCEL ( facade -- status )
\   Stop an upload that is QUEUED or WANTS; WOULD-BLOCK while its frame
\   awaits the terminal.
: RTE-RESOURCE-CANCEL  ( facade -- status )
    DUP RTE-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.RESOURCE-CANCEL-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-JOB@ ( facade -- state kind item result status )
\   The job: its RTE-JOB- state and kind, its resource, or a pixel
\   question's query ID, and once DONE or FAILED its outcome: OK, CAPACITY
\   when the terminal had no room, SOURCE when it refused an upload's bytes
\   as no picture of the size named, STALE when cancelled, WOULD-BLOCK when
\   a drop found the picture still shown, INVALID otherwise.
: RTE-JOB@  ( facade -- state kind item result status )
    DUP RTE-VALID? 0= IF DROP 0 0 0 0 RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.JOB-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-JOB-CLEAR ( facade -- status )
\   Forget a finished job so another can start; WOULD-BLOCK while one is in
\   progress.
: RTE-JOB-CLEAR  ( facade -- status )
    DUP RTE-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.JOB-CLEAR-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-PIXELS-ASK ( x y cols rows facade -- status )
\   Queue a question of how many pixels the cell rectangle X Y COLS ROWS of
\   the surface covers.  The answer is advice: the terminal scales every
\   picture to its IMAGE static's rectangle whatever its size.
: RTE-PIXELS-ASK  ( x y cols rows facade -- status )
    DUP RTE-VALID? 0= IF 2DROP 2DROP DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.PIXELS-ASK-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;

\ RTE-PIXELS@ ( facade -- geometry width height status )
\   A DONE pixel question's answer: the geometry generation it holds for
\   and the pixels the rectangle covers, zero when the terminal cannot say.
\   WOULD-BLOCK while the question is in progress.
: RTE-PIXELS@  ( facade -- geometry width height status )
    DUP RTE-VALID? 0= IF DROP 0 0 0 RTE-S-INVALID EXIT THEN
    DUP _RTE-F.CONTEXT @ SWAP _RTE-F.PIXELS-XT @ EXECUTE
    DUP RTE-STATUS-VALID? 0= IF DROP RTE-S-INVALID THEN ;
