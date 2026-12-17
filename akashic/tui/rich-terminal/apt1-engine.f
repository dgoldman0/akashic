\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  apt1-engine.f -- neutral Akashic APT-1 rich-terminal engine
\ =====================================================================
\
\  This module is an explicitly composed owner of one caller-supplied PT
\  session.  It is not discoverable and contains no consumer or environment
\  policy.  The PT module remains the sole authority for wire framing,
\  session epochs, transaction IDs, revisions, credit, and result ordering.
\
\  Prefix:   RTAPT- (public), _RTAPT- (private)
\  Provider: akashic-tui-rtapt

PROVIDED akashic-tui-rtapt

REQUIRE ../../utils/memory-span.f
REQUIRE ../../utils/memory-source.f
REQUIRE phase-profile.f
REQUIRE stx1-roles.f
REQUIRE fdc1.f
REQUIRE dlg1.f
REQUIRE ../check-mode.f

\ Caller storage stays apart from the private scratch of every content
\ validator the provider runs on it: FDC1's and DLG1's.
: _RTAPT-CONTENT-SCRATCH-DISJOINT?  ( a u -- flag )
    2DUP FDC1-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    DLG1-STORAGE-DISJOINT? ;

\ =====================================================================
\  Public status and lifecycle values
\ =====================================================================

0 CONSTANT RTAPT-S-OK
1 CONSTANT RTAPT-S-WOULD-BLOCK
2 CONSTANT RTAPT-S-SESSION-LOST
3 CONSTANT RTAPT-S-INVALID
4 CONSTANT RTAPT-S-UNSUPPORTED
5 CONSTANT RTAPT-S-CAPACITY
6 CONSTANT RTAPT-S-BUSY
7 CONSTANT RTAPT-S-REJECTED
\ A CELL begin fits only without its cluster tails (PT-S-TOO-LARGE).
8 CONSTANT RTAPT-S-TOO-LARGE
\ Only a job's outcome: the terminal refused an upload's bytes as no picture
\ of the size it named (RET_BAD_CONTENT).
9 CONSTANT RTAPT-S-BAD-CONTENT

\ Public retained-operation vocabulary accepted by RTAPT-RICH-BEGIN and
\ RTAPT-RICH-SEAL.  The aliases keep concrete PT values below provider
\ bridges rather than leaking them into backend-neutral consumers.
PT-RET-DELTA            CONSTANT RTAPT-RICH-DELTA
PT-RET-REPLACE-START    CONSTANT RTAPT-RICH-REPLACE-START
PT-RET-REPLACE-CONTINUE CONSTANT RTAPT-RICH-REPLACE-CONTINUE
PT-RET-LAYOUT-START     CONSTANT RTAPT-RICH-LAYOUT-START
PT-RET-LAYOUT-CONTINUE  CONSTANT RTAPT-RICH-LAYOUT-CONTINUE

PT-COMMIT            CONSTANT RTAPT-COMMIT
PT-COMMIT-AND-REVEAL CONSTANT RTAPT-COMMIT-AND-REVEAL

0 CONSTANT RTAPT-OWNER-ST-FREE
1 CONSTANT RTAPT-OWNER-ST-OPEN-QUEUED
2 CONSTANT RTAPT-OWNER-ST-OPENING
3 CONSTANT RTAPT-OWNER-ST-OPEN
4 CONSTANT RTAPT-OWNER-ST-DROP-QUEUED
5 CONSTANT RTAPT-OWNER-ST-DROPPING
6 CONSTANT RTAPT-OWNER-ST-TOMBSTONE
7 CONSTANT RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED
8 CONSTANT RTAPT-OWNER-ST-TOMBSTONE-DROPPING
9 CONSTANT RTAPT-OWNER-ST-QUARANTINED
10 CONSTANT RTAPT-OWNER-ST-DROP-RETRY-QUEUED
11 CONSTANT RTAPT-OWNER-ST-DROP-RETRY-DROPPING
12 CONSTANT RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED
13 CONSTANT RTAPT-OWNER-ST-TOMBSTONE-OPENING
\ An open owner asking the terminal for a larger reservation.  Its granted
\ quotas stay in force until the terminal answers.
14 CONSTANT RTAPT-OWNER-ST-RESIZE-QUEUED
15 CONSTANT RTAPT-OWNER-ST-RESIZING

\ The one job: a resource upload or drop, or a question of how many pixels
\ a cell rectangle covers.  The session allows each only while nothing else
\ is outstanding.  QUEUED waits for RTAPT-STEP to send its next frame,
\ AWAITING for that frame's completion or answer, and WANTS for the caller
\ to feed an upload's next chunk; DONE and FAILED hold its outcome until
\ RTAPT-JOB-CLEAR.
0 CONSTANT RTAPT-JOB-NONE
1 CONSTANT RTAPT-JOB-QUEUED
2 CONSTANT RTAPT-JOB-AWAITING
3 CONSTANT RTAPT-JOB-DONE
4 CONSTANT RTAPT-JOB-FAILED
5 CONSTANT RTAPT-JOB-WANTS
1 CONSTANT RTAPT-JOB-UPLOAD
2 CONSTANT RTAPT-JOB-DROP
3 CONSTANT RTAPT-JOB-PIXELS
\ The formats an upload's bytes may be in (APT-1-RETAINED-1 section 8): raw
\ RGBA8 pixels, or a QOI, PNG or JPEG file the terminal decodes.  Format N
\ is taken when bit N-1 of the limits' image formats is set.
1 CONSTANT RTAPT-PICTURE-RGBA8
2 CONSTANT RTAPT-PICTURE-QOI
3 CONSTANT RTAPT-PICTURE-PNG
4 CONSTANT RTAPT-PICTURE-JPEG
\ The frame a job sends next, or whose completion it awaits.
1 CONSTANT _RTAPT-JP-BEGIN
2 CONSTANT _RTAPT-JP-CHUNK
3 CONSTANT _RTAPT-JP-COMMIT
4 CONSTANT _RTAPT-JP-DROP
5 CONSTANT _RTAPT-JP-ABORT
6 CONSTANT _RTAPT-JP-PIXELS

0 CONSTANT RTAPT-UPDATE-IDLE
1 CONSTANT RTAPT-UPDATE-CAPTURING
2 CONSTANT RTAPT-UPDATE-SEALED
3 CONSTANT RTAPT-UPDATE-CELL-OPEN
4 CONSTANT RTAPT-UPDATE-AWAITING

0 CONSTANT RTAPT-COUPLING-NONE
1 CONSTANT RTAPT-COUPLING-CELL
2 CONSTANT RTAPT-COUPLING-RETAINED

\ Provider-local feature families and the typed capability snapshot returned
\ to the sole RTE bridge.  The 176-byte record is a fixed shape, not a
\ compiled product quota.  Its address is borrowed only for the synchronous
\ bridge call and never exposes PT's retained reply records.
1  CONSTANT RTAPT-F-CORE
2  CONSTANT RTAPT-F-VECTOR
4  CONSTANT RTAPT-F-IMAGE
8  CONSTANT RTAPT-F-INSTRUMENT
16 CONSTANT RTAPT-F-SERIES
32 CONSTANT RTAPT-F-CADENCE
64 CONSTANT RTAPT-F-CONTROLS
128 CONSTANT RTAPT-F-CONTROL-COLLECTIONS
256 CONSTANT RTAPT-F-CONTROL-ITEMS
0x2000 CONSTANT RTAPT-F-GRID-CELLS
0x400 CONSTANT RTAPT-F-STATUS-FIELDS
0x1000 CONSTANT RTAPT-F-FIELDS
0x4000 CONSTANT _RTAPT-PT-F-FIELDS
0x200 CONSTANT RTAPT-F-PANES
0x800 CONSTANT RTAPT-F-TASKBARS
0x4000 CONSTANT RTAPT-F-CONTROL-DOCUMENTS
\ Modal regions, dialogs and buttons.
0x8000 CONSTANT RTAPT-F-DIALOGS
\ Structural chrome: SCROLLBAR and DIVIDER statics.
0x10000 CONSTANT RTAPT-F-CHROME
\ Negotiated numeric layout metrics and multi-row STATUS_FIELD / TASKBAR.
0x20000 CONSTANT RTAPT-F-LAYOUT-METRICS
0x3FFFF CONSTANT _RTAPT-FEATURE-MASK
0x2000 CONSTANT _RTAPT-PT-F-TASKBARS
0x800 CONSTANT _RTAPT-PT-F-PANES
0x1000 CONSTANT _RTAPT-PT-F-STATUS-FIELDS

\ PT advertises RET_CONTROLS in raw retained bit 0x100.  That protocol value
\ deliberately does not leak through the neutral/provider-local capability
\ vocabulary above.
0x100 CONSTANT _RTAPT-PT-F-CONTROLS
0x200 CONSTANT _RTAPT-PT-F-CONTROL-COLLECTIONS
0x400 CONSTANT _RTAPT-PT-F-CONTROL-ITEMS
0x8000 CONSTANT _RTAPT-PT-F-GRID-CELLS
0x10000 CONSTANT _RTAPT-PT-F-CONTROL-DOCUMENTS
0x20000 CONSTANT _RTAPT-PT-F-DIALOGS
0x40000 CONSTANT _RTAPT-PT-F-CHROME
0x80000 CONSTANT _RTAPT-PT-F-LAYOUT-METRICS

: _RTAPT-L.FEATURES        ( l -- a )       ;
: _RTAPT-L.OWNER-RECORDS   ( l -- a )   8 + ;
: _RTAPT-L.LIVE-OWNERS     ( l -- a )  16 + ;
: _RTAPT-L.REGIONS         ( l -- a )  24 + ;
: _RTAPT-L.RESOURCES       ( l -- a )  32 + ;
: _RTAPT-L.OBJECTS         ( l -- a )  40 + ;
: _RTAPT-L.SERIES          ( l -- a )  48 + ;
: _RTAPT-L.OPS             ( l -- a )  56 + ;
: _RTAPT-L.UPDATE-BYTES    ( l -- a )  64 + ;
: _RTAPT-L.CHUNK-BYTES     ( l -- a )  72 + ;
: _RTAPT-L.RESOURCE-BYTES  ( l -- a )  80 + ;
: _RTAPT-L.IMAGE-WIDTH     ( l -- a )  88 + ;
: _RTAPT-L.IMAGE-HEIGHT    ( l -- a )  96 + ;
: _RTAPT-L.PATH-POINTS     ( l -- a ) 104 + ;
: _RTAPT-L.GLYPH-RUN-BYTES ( l -- a ) 112 + ;
: _RTAPT-L.UTF8-BYTES      ( l -- a ) 120 + ;
: _RTAPT-L.SAMPLES-APPEND  ( l -- a ) 128 + ;
: _RTAPT-L.SERIES-HISTORY  ( l -- a ) 136 + ;
: _RTAPT-L.SAMPLE-SLOTS    ( l -- a ) 144 + ;
: _RTAPT-L.MIN-INTERVAL-US ( l -- a ) 152 + ;
: _RTAPT-L.OUTBOUND-PAYLOAD ( l -- a ) 160 + ;
: _RTAPT-L.IMAGE-FORMATS   ( l -- a ) 168 + ;
: _RTAPT-L.TOTAL-PATH-POINTS ( l -- a ) 176 + ;

184 CONSTANT RTAPT-LIMITS-SIZE

: RTAPT-LIMITS-BYTES  ( -- bytes )  RTAPT-LIMITS-SIZE ;

\ Renderer-neutral CONTROL vocabulary.  These provider-local values are
\ mapped explicitly by the sole RTE bridge even though APT-1 currently
\ assigns the same compact scalar values.
1 CONSTANT RTAPT-CONTROL-MENUBAR
2 CONSTANT RTAPT-CONTROL-MENU
3 CONSTANT RTAPT-CONTROL-ITEM
4 CONSTANT RTAPT-CONTROL-SEPARATOR
5 CONSTANT RTAPT-CONTROL-TEXT-AREA
6 CONSTANT RTAPT-CONTROL-TEXT-GRID
7 CONSTANT RTAPT-CONTROL-TABSET
8 CONSTANT RTAPT-CONTROL-TAB
9 CONSTANT RTAPT-CONTROL-ITEM-VIEW
10 CONSTANT RTAPT-CONTROL-TASKBAR
11 CONSTANT RTAPT-CONTROL-TASK
12 CONSTANT RTAPT-CONTROL-LAUNCHER
13 CONSTANT RTAPT-CONTROL-FIELD
14 CONSTANT RTAPT-CONTROL-DOCUMENT
15 CONSTANT RTAPT-CONTROL-DIALOG
16 CONSTANT RTAPT-CONTROL-BUTTON

: _RTAPT-DIALOG-KIND?  ( kind -- flag )
    DUP RTAPT-CONTROL-DIALOG = SWAP RTAPT-CONTROL-BUTTON = OR ;

\ Renderer-neutral INSTRUMENT vocabulary.  The sole RTE bridge maps these
\ provider-local values explicitly even though APT-1 currently uses the same
\ compact scalar assignments.
1 CONSTANT RTAPT-STATIC-STATUS-FIELD

: _RTAPT-STATIC.OWNER              ( record -- a )       ;
: _RTAPT-STATIC.GENERATION         ( record -- a )   8 + ;
: _RTAPT-STATIC.ID                 ( record -- a )  16 + ;
: _RTAPT-STATIC.KIND               ( record -- a )  24 + ;
: _RTAPT-STATIC.VISIBLE            ( record -- a )  32 + ;
: _RTAPT-STATIC.Z                  ( record -- a )  40 + ;
: _RTAPT-STATIC.REGION             ( record -- a )  48 + ;
: _RTAPT-STATIC.PARENT             ( record -- a )  56 + ;
: _RTAPT-STATIC.ROW                ( record -- a )  64 + ;
: _RTAPT-STATIC.COL                ( record -- a )  72 + ;
: _RTAPT-STATIC.HEIGHT             ( record -- a )  80 + ;
: _RTAPT-STATIC.WIDTH              ( record -- a )  88 + ;
: _RTAPT-STATIC.ROOT-HEIGHT        ( record -- a )  96 + ;
: _RTAPT-STATIC.ROOT-WIDTH         ( record -- a ) 104 + ;
: _RTAPT-STATIC.LABEL-COLS         ( record -- a ) 112 + ;
: _RTAPT-STATIC.SEVERITY           ( record -- a ) 120 + ;
: _RTAPT-STATIC.EMPHASIZED         ( record -- a ) 128 + ;
: _RTAPT-STATIC.LABEL-A            ( record -- a ) 136 + ;
: _RTAPT-STATIC.LABEL-U            ( record -- a ) 144 + ;
: _RTAPT-STATIC.VALUE-A            ( record -- a ) 152 + ;
: _RTAPT-STATIC.VALUE-U            ( record -- a ) 160 + ;
: _RTAPT-STATIC.RESERVED           ( record -- a ) 168 + ;
\ The neutral record's IMAGE clip cells; a status field's are zero.
: _RTAPT-STATIC.CLIP-X             ( record -- a ) 176 + ;
: _RTAPT-STATIC.CLIP-Y             ( record -- a ) 184 + ;
: _RTAPT-STATIC.CLIP-COLS          ( record -- a ) 192 + ;
: _RTAPT-STATIC.CLIP-ROWS          ( record -- a ) 200 + ;

208 CONSTANT RTAPT-STATIC-SIZE
: RTAPT-STATIC-BYTES ( -- bytes ) RTAPT-STATIC-SIZE ;
3 CONSTANT RTAPT-STATIC-SCROLLBAR
4 CONSTANT RTAPT-STATIC-DIVIDER
1 CONSTANT RTAPT-CHROME-HORIZONTAL
2 CONSTANT RTAPT-CHROME-EMPHASIZED
: _RTAPT-STATIC.CHROME-FLAGS   ( record -- a ) 112 + ;
: _RTAPT-STATIC.SCROLL-TOTAL   ( record -- a ) 120 + ;
: _RTAPT-STATIC.SCROLL-OFFSET  ( record -- a ) 128 + ;
: _RTAPT-STATIC.SCROLL-VISIBLE ( record -- a ) 168 + ;

\ PANE is an independent object family. Its inner bounds are relative to the
\ outer rectangle; ROOT dimensions describe the ordinary logical region.
1 CONSTANT RTAPT-PANE-STANDARD
: _RTAPT-PANE.OWNER ( pane -- a ) ;
: _RTAPT-PANE.GENERATION ( pane -- a ) 8 + ;
: _RTAPT-PANE.ID ( pane -- a ) 16 + ;
: _RTAPT-PANE.KIND ( pane -- a ) 24 + ;
: _RTAPT-PANE.VISIBLE ( pane -- a ) 32 + ;
: _RTAPT-PANE.Z ( pane -- a ) 40 + ;
: _RTAPT-PANE.REGION ( pane -- a ) 48 + ;
: _RTAPT-PANE.PARENT ( pane -- a ) 56 + ;
: _RTAPT-PANE.ROW ( pane -- a ) 64 + ;
: _RTAPT-PANE.COL ( pane -- a ) 72 + ;
: _RTAPT-PANE.HEIGHT ( pane -- a ) 80 + ;
: _RTAPT-PANE.WIDTH ( pane -- a ) 88 + ;
: _RTAPT-PANE.ROOT-HEIGHT ( pane -- a ) 96 + ;
: _RTAPT-PANE.ROOT-WIDTH ( pane -- a ) 104 + ;
: _RTAPT-PANE.CONTENT-REGION ( pane -- a ) 112 + ;
: _RTAPT-PANE.CONTENT-ROW ( pane -- a ) 120 + ;
: _RTAPT-PANE.CONTENT-COL ( pane -- a ) 128 + ;
: _RTAPT-PANE.CONTENT-HEIGHT ( pane -- a ) 136 + ;
: _RTAPT-PANE.CONTENT-WIDTH ( pane -- a ) 144 + ;
: _RTAPT-PANE.FOCUSED ( pane -- a ) 152 + ;
: _RTAPT-PANE.TITLE-A ( pane -- a ) 160 + ;
: _RTAPT-PANE.TITLE-U ( pane -- a ) 168 + ;
: _RTAPT-PANE.RESERVED ( pane -- a ) 176 + ;
184 CONSTANT RTAPT-PANE-SIZE
: RTAPT-PANE-BYTES ( -- bytes ) RTAPT-PANE-SIZE ;

\ IMAGE shows one committed resource of its owner generation in a cell
\ rectangle of a region, scaled by FIT.  BACKDROP has the renderer paint its
\ own background under the whole rectangle first.  The sole RTE bridge maps
\ these provider-local values to APT-1's explicitly.
0 CONSTANT RTAPT-IMAGE-FIT-STRETCH
1 CONSTANT RTAPT-IMAGE-FIT-CONTAIN
2 CONSTANT RTAPT-IMAGE-FIT-COVER
: _RTAPT-IMAGE.OWNER ( image -- a ) ;
: _RTAPT-IMAGE.GENERATION ( image -- a ) 8 + ;
: _RTAPT-IMAGE.ID ( image -- a ) 16 + ;
: _RTAPT-IMAGE.VISIBLE ( image -- a ) 24 + ;
: _RTAPT-IMAGE.Z ( image -- a ) 32 + ;
: _RTAPT-IMAGE.REGION ( image -- a ) 40 + ;
: _RTAPT-IMAGE.PARENT ( image -- a ) 48 + ;
: _RTAPT-IMAGE.ROW ( image -- a ) 56 + ;
: _RTAPT-IMAGE.COL ( image -- a ) 64 + ;
: _RTAPT-IMAGE.HEIGHT ( image -- a ) 72 + ;
: _RTAPT-IMAGE.WIDTH ( image -- a ) 80 + ;
: _RTAPT-IMAGE.RESOURCE ( image -- a ) 88 + ;
: _RTAPT-IMAGE.FIT ( image -- a ) 96 + ;
: _RTAPT-IMAGE.OPACITY ( image -- a ) 104 + ;
: _RTAPT-IMAGE.BACKDROP ( image -- a ) 112 + ;
: _RTAPT-IMAGE.RESERVED ( image -- a ) 120 + ;
\ The part of its rectangle the IMAGE shows, in cells from its origin with
\ positive extents inside it, or all four zero for the whole.
: _RTAPT-IMAGE.CLIP-X ( image -- a ) 128 + ;
: _RTAPT-IMAGE.CLIP-Y ( image -- a ) 136 + ;
: _RTAPT-IMAGE.CLIP-COLS ( image -- a ) 144 + ;
: _RTAPT-IMAGE.CLIP-ROWS ( image -- a ) 152 + ;
160 CONSTANT RTAPT-IMAGE-SIZE
: RTAPT-IMAGE-BYTES ( -- bytes ) RTAPT-IMAGE-SIZE ;
1 CONSTANT RTAPT-INSTRUMENT-READOUT
2 CONSTANT RTAPT-INSTRUMENT-METER
3 CONSTANT RTAPT-INSTRUMENT-STATUS
4 CONSTANT RTAPT-INSTRUMENT-WAVEFORM
\ PLOT and POLYLINE copies keep the instrument layout: a PLOT as WAVEFORM
\ with COLOR-B its fill, and a POLYLINE with VALUE its stroke and its
\ points, native cell pairs, where a READOUT keeps its unit.
5 CONSTANT RTAPT-INSTRUMENT-PLOT
6 CONSTANT RTAPT-INSTRUMENT-POLYLINE
1 CONSTANT RTAPT-WAVEFORM-ZERO-LINE
1 CONSTANT RTAPT-PLOT-FILL
2 CONSTANT RTAPT-PLOT-POINTS
1 CONSTANT RTAPT-POLYLINE-CLOSED

0 CONSTANT RTAPT-READOUT-INTEGER
1 CONSTANT RTAPT-READOUT-FIXED
2 CONSTANT RTAPT-READOUT-PERCENT

0 CONSTANT RTAPT-METER-HORIZONTAL
1 CONSTANT RTAPT-METER-VERTICAL
1 CONSTANT RTAPT-METER-SHOW-VALUE

0 CONSTANT RTAPT-STATUS-CIRCLE
1 CONSTANT RTAPT-STATUS-SQUARE
2 CONSTANT RTAPT-STATUS-DIAMOND

1  CONSTANT RTAPT-CONTROL-F-VISIBLE
2  CONSTANT RTAPT-CONTROL-F-ENABLED
4  CONSTANT RTAPT-CONTROL-F-OPEN
8  CONSTANT RTAPT-CONTROL-F-SELECTED
16 CONSTANT RTAPT-CONTROL-F-CHECKED
32 CONSTANT RTAPT-CONTROL-F-MINIMIZED
0x3F CONSTANT _RTAPT-CONTROL-F-MASK

1 CONSTANT _RTAPT-REGION-F-VISIBLE
2 CONSTANT _RTAPT-REGION-F-CLIPPED
\ A modal region needs RTAPT-F-DIALOGS.  Only a family batch's catalog
\ charges it, so a hybrid or standalone plan's region is never modal.
4 CONSTANT _RTAPT-REGION-F-MODAL
8 CONSTANT _RTAPT-REGION-F-GROUND
_RTAPT-REGION-F-VISIBLE _RTAPT-REGION-F-CLIPPED OR _RTAPT-REGION-F-MODAL OR
    _RTAPT-REGION-F-GROUND OR CONSTANT _RTAPT-REGION-F-MASK
: _RTAPT-MODAL?  ( flags -- flag )  _RTAPT-REGION-F-MODAL AND 0<> ;
: _RTAPT-GROUND? ( flags -- flag )  _RTAPT-REGION-F-GROUND AND 0<> ;
: _RTAPT-BATCH-ONLY-REGION? ( flags -- flag )
    DUP _RTAPT-MODAL? SWAP _RTAPT-GROUND? OR ;

1 CONSTANT _RTAPT-OP-REGION-DEFINE
2 CONSTANT _RTAPT-OP-GLYPH-RUN-DEFINE
3 CONSTANT _RTAPT-OP-GLYPH-RUN-REPLACE
4 CONSTANT _RTAPT-OP-CONTROL-DEFINE
5 CONSTANT _RTAPT-OP-CONTROL-REPLACE
6 CONSTANT _RTAPT-OP-INSTRUMENT-DEFINE
7 CONSTANT _RTAPT-OP-INSTRUMENT-REPLACE
8 CONSTANT _RTAPT-OP-STATIC-DEFINE
9 CONSTANT _RTAPT-OP-STATIC-REPLACE
10 CONSTANT _RTAPT-OP-SERIES-DEFINE
11 CONSTANT _RTAPT-OP-SERIES-REPLACE
12 CONSTANT _RTAPT-OP-SERIES-APPEND
13 CONSTANT _RTAPT-OP-PANE-DEFINE
14 CONSTANT _RTAPT-OP-PANE-REPLACE
15 CONSTANT _RTAPT-OP-IMAGE-DEFINE
16 CONSTANT _RTAPT-OP-IMAGE-REPLACE
17 CONSTANT _RTAPT-OP-CONTROL-DROP
18 CONSTANT _RTAPT-OP-REGION-DROP
\ A drop's copy is the identity alone: owner, generation and the control or
\ region, as its 24-byte payload carries them after APT-1's 40-byte frame
\ header.  A region drop's copy keeps the region at +16, as a define's does.
24 CONSTANT _RTAPT-DROP-COPY-SIZE
64 CONSTANT _RTAPT-DROP-FRAME-BYTES
\ An IMAGE copy is the descriptor alone; its frame is APT-1's 40-byte header
\ and the 96-byte OBJECT payload.  Every IMAGE goes with CLIP, its whole
\ rectangle when it shows all of it, so each frame has one exact size and
\ the transaction's retained bytes follow from the IMAGE count alone.
96 CONSTANT _RTAPT-IMAGE-PAYLOAD-BYTES
136 CONSTANT _RTAPT-IMAGE-FRAME-BYTES
184 CONSTANT _RTAPT-PANE-COPY-FIXED
144 CONSTANT _RTAPT-PANE-FRAME-FIXED
48 CONSTANT _RTAPT-SERIES-COPY-FIXED
80 CONSTANT _RTAPT-SERIES-FRAME-FIXED
208 CONSTANT _RTAPT-STATIC-COPY-FIXED
136 CONSTANT _RTAPT-STATIC-FRAME-FIXED
88 CONSTANT _RTAPT-SCROLLBAR-PAYLOAD-BYTES
128 CONSTANT _RTAPT-SCROLLBAR-FRAME-BYTES
80 CONSTANT _RTAPT-DIVIDER-PAYLOAD-BYTES
120 CONSTANT _RTAPT-DIVIDER-FRAME-BYTES
0 CONSTANT _RTAPT-PF-CONTROL-PHASE-NONE
1 CONSTANT _RTAPT-PF-CONTROL-PHASE-BAR
2 CONSTANT _RTAPT-PF-CONTROL-PHASE-MENU
3 CONSTANT _RTAPT-PF-CONTROL-PHASE-ITEM
4 CONSTANT _RTAPT-PF-CONTROL-PHASE-COLLECTION
5 CONSTANT _RTAPT-PF-CONTROL-PHASE-TABSET
6 CONSTANT _RTAPT-PF-CONTROL-PHASE-TAB
104 CONSTANT _RTAPT-REGION-DEFINE-COPY-SIZE
104 CONSTANT _RTAPT-REGION-DEFINE-FRAME-BYTES
120 CONSTANT _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED
120 CONSTANT _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED
160 CONSTANT _RTAPT-CONTROL-COPY-FIXED
120 CONSTANT _RTAPT-CONTROL-FRAME-FIXED
216 CONSTANT _RTAPT-INSTRUMENT-COPY-FIXED
\ APT-1 adds its 40-byte frame header to the 104-byte READOUT fixed payload,
\ the 112-byte METER payload, and the 96-byte STATUS payload.  READOUT then
\ appends its raw unit bytes.
144 CONSTANT _RTAPT-READOUT-FRAME-FIXED
152 CONSTANT _RTAPT-METER-FRAME-BYTES
136 CONSTANT _RTAPT-STATUS-FRAME-BYTES
\ PLOT's payload is 104 bytes.  POLYLINE's is 80 then its points as u32
\ pairs, eight bytes each where its copy keeps sixteen.
144 CONSTANT _RTAPT-PLOT-FRAME-BYTES
120 CONSTANT _RTAPT-POLYLINE-FRAME-FIXED
160 CONSTANT _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES

: _RTAPT-SERIES-SAMPLE-OP? ( kind -- flag )
    DUP _RTAPT-OP-SERIES-REPLACE = SWAP _RTAPT-OP-SERIES-APPEND = OR ;
: _RTAPT-SERIES-OP? ( kind -- flag )
    DUP _RTAPT-OP-SERIES-DEFINE = SWAP _RTAPT-SERIES-SAMPLE-OP? OR ;

: _RTAPT-PANE-OP? ( kind -- flag )
    DUP _RTAPT-OP-PANE-DEFINE = SWAP _RTAPT-OP-PANE-REPLACE = OR ;

: _RTAPT-IMAGE-OP? ( kind -- flag )
    DUP _RTAPT-OP-IMAGE-DEFINE = SWAP _RTAPT-OP-IMAGE-REPLACE = OR ;

: _RTAPT-STATIC-OP? ( kind -- flag )
    DUP _RTAPT-OP-STATIC-DEFINE =
    SWAP _RTAPT-OP-STATIC-REPLACE = OR ;

: _RTAPT-STATIC-FEATURE  ( kind -- feature )
    RTAPT-STATIC-STATUS-FIELD = IF RTAPT-F-STATUS-FIELDS ELSE RTAPT-F-CHROME THEN ;

: _RTAPT-STATIC-FEATURE-OK?  ( features static -- flag )
    DUP _RTAPT-STATIC.KIND @ _RTAPT-STATIC-FEATURE
    SWAP DUP _RTAPT-STATIC.KIND @ RTAPT-STATIC-STATUS-FIELD =
    SWAP _RTAPT-STATIC.HEIGHT @ 1 > AND IF
        RTAPT-F-LAYOUT-METRICS OR
    THEN
    DUP >R AND R> = ;

: _RTAPT-GLYPH-RUN-OP?  ( kind -- flag )
    DUP _RTAPT-OP-GLYPH-RUN-DEFINE =
    SWAP _RTAPT-OP-GLYPH-RUN-REPLACE = OR ;

: _RTAPT-CONTROL-WRITE-OP?  ( kind -- flag )
    DUP _RTAPT-OP-CONTROL-DEFINE =
    SWAP _RTAPT-OP-CONTROL-REPLACE = OR ;

: _RTAPT-DROP-OP?  ( kind -- flag )
    DUP _RTAPT-OP-CONTROL-DROP =
    SWAP _RTAPT-OP-REGION-DROP = OR ;

: _RTAPT-INSTRUMENT-OP?  ( kind -- flag )
    DUP _RTAPT-OP-INSTRUMENT-DEFINE =
    SWAP _RTAPT-OP-INSTRUMENT-REPLACE = OR ;

\ One call-borrowed GLYPH-RUN plan describes one complete initial retained root.
\ These are record shapes, never product capacities.
144 CONSTANT RTAPT-GLYPH-RUN-PLAN-SIZE
120 CONSTANT RTAPT-GLYPH-RUN-PLAN-ITEM-SIZE
: _RTAPT-HA.STATIC-COUNT ( summary -- a ) 320 + ;
: _RTAPT-HA.STATIC-TEXT ( summary -- a ) 328 + ;
: _RTAPT-HA.STATIC-ALIGNED ( summary -- a ) 336 + ;
: _RTAPT-HA.STATIC-MAX ( summary -- a ) 344 + ;
: _RTAPT-HA.STATIC-LAST ( summary -- a ) 352 + ;
: _RTAPT-HA.STATIC-COPY ( summary -- a ) 360 + ;
: _RTAPT-HA.STATIC-OPS ( summary -- a ) 368 + ;

: _RTAPT-HA.FIELD-CONTROLS ( summary -- a ) 376 + ;

: _RTAPT-HA.SERIES-COUNT ( summary -- a ) 384 + ;
: _RTAPT-HA.SERIES-LAST ( summary -- a ) 392 + ;
: _RTAPT-HA.SERIES-SLOTS ( summary -- a ) 400 + ;
: _RTAPT-HA.SERIES-HISTORY-MAX ( summary -- a ) 408 + ;
: _RTAPT-HA.SERIES-SAMPLE-BYTES ( summary -- a ) 416 + ;
: _RTAPT-HA.SERIES-CHUNKS ( summary -- a ) 424 + ;
: _RTAPT-HA.SERIES-CHUNK-SAMPLES-MAX ( summary -- a ) 432 + ;
: _RTAPT-HA.SERIES-CHUNK-BYTES-MAX ( summary -- a ) 440 + ;
: _RTAPT-HA.WAVEFORM-COUNT ( summary -- a ) 448 + ;
\ How many of STATIC-COUNT are IMAGE statics.  The other STATIC fields
\ describe the status fields; an IMAGE's copy and frame are its own.
: _RTAPT-HA.STATIC-IMAGES ( summary -- a ) 456 + ;
: _RTAPT-HA.DOCUMENT-CONTROLS ( summary -- a ) 464 + ;
\ PLOT and POLYLINE instruments, the points of every line, and the most
\ in one line.
: _RTAPT-HA.PLOT-COUNT ( summary -- a ) 472 + ;
: _RTAPT-HA.POLYLINE-COUNT ( summary -- a ) 480 + ;
: _RTAPT-HA.PATH-POINTS ( summary -- a ) 488 + ;
: _RTAPT-HA.PATH-POINTS-MAX ( summary -- a ) 496 + ;
: _RTAPT-HA.STATIC-SCROLLBARS ( summary -- a ) 504 + ;
: _RTAPT-HA.STATIC-DIVIDERS ( summary -- a ) 512 + ;
520 CONSTANT RTAPT-HYBRID-ADMISSION-SIZE
216 CONSTANT RTAPT-INSTRUMENT-SIZE

\ The operation record stores a typed operation kind, an offset/length into
\ the separately bounded copy span, the exact owner slot proved at capture,
\ and an exact earlier dependency index plus one: REGION_DEFINE for visual
\ definitions, SERIES_DEFINE for private snapshot sample chunks.  No operation
\ or copy capacity is compiled into the engine.
40 CONSTANT RTAPT-OP-SIZE
\ Owner records append engine-private, transient publication-audit scratch.
\ The scratch scales exactly with the caller-provided owner bank and is always
\ scrubbed before the final audit returns.  Mutable-control aggregate cells
\ stage exact resulting DELTA target values rather than signed adjustments.
\ SERIES adds independent active/hidden/pending counts, declared sample-slot
\ capacities and monotonic identity high-water, followed by its audit totals.
\ Per-target control UTF-8 totals make the durable identity ledger exactly
\ reconcilable even though the older owner UTF-8 totals also include glyphs
\ and instruments.  Seven cells hold the quota set an open owner has asked
\ for while that request is queued or awaiting its answer.  The next three
\ hold the owner-wide resource store: committed resources, their bytes, and
\ the highest resource ID this generation has used.  The next six are the
\ line points the owner holds and asks for, its active, hidden and pending
\ usage of them, and their audit cell.  The last four count the controls and
\ the regions a DELTA drops, each with its audit cell.
712 CONSTANT RTAPT-OWNER-SIZE
\ One durable control ledger entry accounts for one CONTROL identity in the
\ active and/or hidden retained target.
\ Capacity remains entirely caller-selected.
64 CONSTANT RTAPT-CONTROL-LEDGER-SIZE
80 CONSTANT RTAPT-CONFIG-SIZE
728 CONSTANT RTAPT-ENGINE-SIZE

: RTAPT-CONFIG-BYTES  ( -- bytes )  RTAPT-CONFIG-SIZE ;
: RTAPT-ENGINE-BYTES  ( -- bytes )  RTAPT-ENGINE-SIZE ;
: RTAPT-OWNER-BYTES   ( -- bytes )  RTAPT-OWNER-SIZE ;
: RTAPT-OP-BYTES      ( -- bytes )  RTAPT-OP-SIZE ;
: RTAPT-CONTROL-LEDGER-BYTES  ( -- bytes )
    RTAPT-CONTROL-LEDGER-SIZE ;
: RTAPT-GLYPH-RUN-PLAN-BYTES  ( -- bytes )  RTAPT-GLYPH-RUN-PLAN-SIZE ;
: RTAPT-GLYPH-RUN-PLAN-ITEM-BYTES  ( -- bytes )
    RTAPT-GLYPH-RUN-PLAN-ITEM-SIZE ;
: RTAPT-HYBRID-ADMISSION-BYTES  ( -- bytes )
    RTAPT-HYBRID-ADMISSION-SIZE ;
: RTAPT-INSTRUMENT-BYTES  ( -- bytes )  RTAPT-INSTRUMENT-SIZE ;

0x5254415054434647 CONSTANT _RTAPT-CONFIG-MAGIC  \ "RTAPTCFG"
0x5254415054454E47 CONSTANT _RTAPT-ENGINE-MAGIC  \ "RTAPTENG"

\ =====================================================================
\  Caller-owned record layouts
\ =====================================================================

\ Configuration is a checked construction record.  This engine profile needs
\ at least one owner slot, one typed-operation slot, one byte in its copy
\ bank, and one control-ledger slot; their upper bounds come only from
\ the caller's nonempty spans.
\ RTAPT-INIT copies all fields, so configuration is not retained or discovered.
: _RTAPT-C.MAGIC      ( c -- a )       ;
: _RTAPT-C.SESSION    ( c -- a )   8 + ;
: _RTAPT-C.OWNERS-A   ( c -- a )  16 + ;
: _RTAPT-C.OWNERS-U   ( c -- a )  24 + ;
: _RTAPT-C.OPS-A      ( c -- a )  32 + ;
: _RTAPT-C.OPS-U      ( c -- a )  40 + ;
: _RTAPT-C.COPY-A     ( c -- a )  48 + ;
: _RTAPT-C.COPY-U     ( c -- a )  56 + ;
: _RTAPT-C.CONTROL-LEDGER-A ( c -- a ) 64 + ;
: _RTAPT-C.CONTROL-LEDGER-U ( c -- a ) 72 + ;

\ Mutation-free initial-GLYPH-RUN admission plan.  ITEMS-A/ITEMS-U are borrowed
\ only for RTAPT-GLYPH-RUN-PREFLIGHT's dynamic extent.
: _RTAPT-LP.OWNER        ( p -- a )       ;
: _RTAPT-LP.GENERATION   ( p -- a )   8 + ;
: _RTAPT-LP.SURFACE-COLS ( p -- a )  16 + ;
: _RTAPT-LP.SURFACE-ROWS ( p -- a )  24 + ;
: _RTAPT-LP.REGION-ID    ( p -- a )  32 + ;
: _RTAPT-LP.REGION-X     ( p -- a )  40 + ;
: _RTAPT-LP.REGION-Y     ( p -- a )  48 + ;
: _RTAPT-LP.REGION-COLS  ( p -- a )  56 + ;
: _RTAPT-LP.REGION-ROWS  ( p -- a )  64 + ;
: _RTAPT-LP.CLIP-X       ( p -- a )  72 + ;
: _RTAPT-LP.CLIP-Y       ( p -- a )  80 + ;
: _RTAPT-LP.CLIP-COLS    ( p -- a )  88 + ;
: _RTAPT-LP.CLIP-ROWS    ( p -- a )  96 + ;
: _RTAPT-LP.REGION-Z     ( p -- a ) 104 + ;
: _RTAPT-LP.REGION-FLAGS ( p -- a ) 112 + ;
: _RTAPT-LP.ITEMS-A      ( p -- a ) 120 + ;
: _RTAPT-LP.ITEMS-U      ( p -- a ) 128 + ;
: _RTAPT-LP.RESERVED     ( p -- a ) 136 + ;

: _RTAPT-LPI.OBJECT        ( i -- a )       ;
: _RTAPT-LPI.PARENT        ( i -- a )   8 + ;
: _RTAPT-LPI.ROW           ( i -- a )  16 + ;
: _RTAPT-LPI.COL           ( i -- a )  24 + ;
: _RTAPT-LPI.HEIGHT        ( i -- a )  32 + ;
: _RTAPT-LPI.WIDTH         ( i -- a )  40 + ;
: _RTAPT-LPI.ROOT-HEIGHT   ( i -- a )  48 + ;
: _RTAPT-LPI.ROOT-WIDTH    ( i -- a )  56 + ;
: _RTAPT-LPI.Z             ( i -- a )  64 + ;
: _RTAPT-LPI.VISIBLE       ( i -- a )  72 + ;
: _RTAPT-LPI.FG-RGBA       ( i -- a )  80 + ;
: _RTAPT-LPI.BG-RGBA       ( i -- a )  88 + ;
: _RTAPT-LPI.ATTRS         ( i -- a )  96 + ;
: _RTAPT-LPI.TEXT-CAPACITY ( i -- a ) 104 + ;
: _RTAPT-LPI.RESERVED      ( i -- a ) 112 + ;

\ Fixed neutral-checked hybrid admission summary.  This provider-local shape
\ is correlated explicitly by engine-apt1.f; it contains no caller bank or
\ text pointers and therefore cannot authorize a second candidate traversal.
: _RTAPT-HA.OWNER           ( s -- a )       ;
: _RTAPT-HA.GENERATION      ( s -- a )   8 + ;
: _RTAPT-HA.SURFACE-COLS    ( s -- a )  16 + ;
: _RTAPT-HA.SURFACE-ROWS    ( s -- a )  24 + ;
: _RTAPT-HA.REGION-ID       ( s -- a )  32 + ;
: _RTAPT-HA.REGION-X        ( s -- a )  40 + ;
: _RTAPT-HA.REGION-Y        ( s -- a )  48 + ;
: _RTAPT-HA.REGION-COLS     ( s -- a )  56 + ;
: _RTAPT-HA.REGION-ROWS     ( s -- a )  64 + ;
: _RTAPT-HA.CLIP-X          ( s -- a )  72 + ;
: _RTAPT-HA.CLIP-Y          ( s -- a )  80 + ;
: _RTAPT-HA.CLIP-COLS       ( s -- a )  88 + ;
: _RTAPT-HA.CLIP-ROWS       ( s -- a )  96 + ;
: _RTAPT-HA.REGION-Z        ( s -- a ) 104 + ;
: _RTAPT-HA.REGION-FLAGS    ( s -- a ) 112 + ;
: _RTAPT-HA.CONTROL-COUNT   ( s -- a ) 120 + ;
: _RTAPT-HA.CONTROL-BYTES   ( s -- a ) 128 + ;
: _RTAPT-HA.CONTROL-ALIGNED ( s -- a ) 136 + ;
: _RTAPT-HA.CONTROL-MAX     ( s -- a ) 144 + ;
: _RTAPT-HA.CONTROL-LAST    ( s -- a ) 152 + ;
: _RTAPT-HA.CONTROL-COLLECTIONS ( s -- a ) 160 + ;
: _RTAPT-HA.CONTROL-ITEMS   ( s -- a ) 168 + ;
: _RTAPT-HA.CONTROL-UTF8    ( s -- a ) 176 + ;
: _RTAPT-HA.GLYPH-COUNT     ( s -- a ) 184 + ;
: _RTAPT-HA.GLYPH-TEXT      ( s -- a ) 192 + ;
: _RTAPT-HA.GLYPH-ALIGNED   ( s -- a ) 200 + ;
: _RTAPT-HA.GLYPH-MAX       ( s -- a ) 208 + ;
: _RTAPT-HA.GLYPH-LAST      ( s -- a ) 216 + ;
: _RTAPT-HA.INSTRUMENT-REGION-COUNT ( s -- a ) 224 + ;
: _RTAPT-HA.INSTRUMENT-COUNT ( s -- a ) 232 + ;
: _RTAPT-HA.READOUT-COUNT   ( s -- a ) 240 + ;
: _RTAPT-HA.METER-COUNT     ( s -- a ) 248 + ;
: _RTAPT-HA.STATUS-COUNT    ( s -- a ) 256 + ;
: _RTAPT-HA.INSTRUMENT-UNIT-BYTES ( s -- a ) 264 + ;
: _RTAPT-HA.INSTRUMENT-UNIT-ALIGNED ( s -- a ) 272 + ;
: _RTAPT-HA.INSTRUMENT-UNIT-MAX ( s -- a ) 280 + ;
: _RTAPT-HA.INSTRUMENT-FORMATTED-BYTES ( s -- a ) 288 + ;
: _RTAPT-HA.INSTRUMENT-FORMATTED-MAX ( s -- a ) 296 + ;
: _RTAPT-HA.INSTRUMENT-LAST ( s -- a ) 304 + ;
: _RTAPT-HA.CONTROL-ITEM-VIEWS ( s -- a ) 312 + ;

\ Call-borrowed semantic INSTRUMENT descriptor.  This provider-local shape is
\ deliberately offset-identical to the neutral RTE record so the sole bridge
\ can prove ABI parity before forwarding it.  Captured retry records preserve
\ the signed ROW/COL origin and unsigned HEIGHT/WIDTH extent without clipping,
\ clear ROOT-HEIGHT/ROOT-WIDTH and UNIT-A, and append exact unit bytes.
\ Complete snapshot descriptor; sample pointers are borrowed only during capture.
88 CONSTANT RTAPT-SERIES-SIZE
0 CONSTANT RTAPT-SERIES-EXPLICIT
1 CONSTANT RTAPT-SERIES-UNIFORM
0 CONSTANT RTAPT-SERIES-TIMESTAMP-EXPLICIT
1 CONSTANT RTAPT-SERIES-TIMESTAMP-UNIFORM
: RTAPT-SERIES-BYTES ( -- bytes ) RTAPT-SERIES-SIZE ;
: _RTAPT-SERIES.OWNER ( series -- a ) 0 + ;
: _RTAPT-SERIES.GENERATION ( series -- a ) 8 + ;
: _RTAPT-SERIES.ID ( series -- a ) 16 + ;
: _RTAPT-SERIES.CAPACITY ( series -- a ) 24 + ;
: _RTAPT-SERIES.MODE ( series -- a ) 32 + ;
: _RTAPT-SERIES.INTERVAL-US ( series -- a ) 40 + ;
: _RTAPT-SERIES.FIRST-US ( series -- a ) 48 + ;
: _RTAPT-SERIES.SAMPLES-A ( series -- a ) 56 + ;
: _RTAPT-SERIES.SAMPLES-U ( series -- a ) 64 + ;
: _RTAPT-SERIES.CHUNK-SAMPLES ( series -- a ) 72 + ;
: _RTAPT-SERIES.RESERVED ( series -- a ) 80 + ;
: RTAPT-SERIES-OWNER@ ( series -- value ) _RTAPT-SERIES.OWNER @ ;
: RTAPT-SERIES-GENERATION@ ( series -- value ) _RTAPT-SERIES.GENERATION @ ;
: RTAPT-SERIES-ID@ ( series -- value ) _RTAPT-SERIES.ID @ ;
: RTAPT-SERIES-CAPACITY@ ( series -- value ) _RTAPT-SERIES.CAPACITY @ ;
: RTAPT-SERIES-MODE@ ( series -- value ) _RTAPT-SERIES.MODE @ ;
: RTAPT-SERIES-INTERVAL-US@ ( series -- value ) _RTAPT-SERIES.INTERVAL-US @ ;
: RTAPT-SERIES-FIRST-US@ ( series -- value ) _RTAPT-SERIES.FIRST-US @ ;
: RTAPT-SERIES-SAMPLES-A@ ( series -- value ) _RTAPT-SERIES.SAMPLES-A @ ;
: RTAPT-SERIES-SAMPLES-U@ ( series -- value ) _RTAPT-SERIES.SAMPLES-U @ ;
: RTAPT-SERIES-CHUNK-SAMPLES@ ( series -- value ) _RTAPT-SERIES.CHUNK-SAMPLES @ ;
: RTAPT-SERIES-RESERVED@ ( series -- value ) _RTAPT-SERIES.RESERVED @ ;

: _RTAPT-INSTRUMENT.OWNER       ( i -- a )        ;
: _RTAPT-INSTRUMENT.GENERATION  ( i -- a )    8 + ;
: _RTAPT-INSTRUMENT.ID          ( i -- a )   16 + ;
: _RTAPT-INSTRUMENT.KIND        ( i -- a )   24 + ;
: _RTAPT-INSTRUMENT.VISIBLE     ( i -- a )   32 + ;
: _RTAPT-INSTRUMENT.Z           ( i -- a )   40 + ;
: _RTAPT-INSTRUMENT.REGION      ( i -- a )   48 + ;
: _RTAPT-INSTRUMENT.PARENT      ( i -- a )   56 + ;
: _RTAPT-INSTRUMENT.ROW         ( i -- a )   64 + ;
: _RTAPT-INSTRUMENT.COL         ( i -- a )   72 + ;
: _RTAPT-INSTRUMENT.HEIGHT      ( i -- a )   80 + ;
: _RTAPT-INSTRUMENT.WIDTH       ( i -- a )   88 + ;
: _RTAPT-INSTRUMENT.ROOT-HEIGHT ( i -- a )   96 + ;
: _RTAPT-INSTRUMENT.ROOT-WIDTH  ( i -- a )  104 + ;
: _RTAPT-INSTRUMENT.COLOR-A     ( i -- a )  112 + ;
: _RTAPT-INSTRUMENT.COLOR-B     ( i -- a )  120 + ;
: _RTAPT-INSTRUMENT.MODE        ( i -- a )  128 + ;
: _RTAPT-INSTRUMENT.OPTIONS     ( i -- a )  136 + ;
: _RTAPT-INSTRUMENT.MINIMUM     ( i -- a )  144 + ;
: _RTAPT-INSTRUMENT.MAXIMUM     ( i -- a )  152 + ;
: _RTAPT-INSTRUMENT.VALUE       ( i -- a )  160 + ;
: _RTAPT-INSTRUMENT.SCALE       ( i -- a )  168 + ;
: _RTAPT-INSTRUMENT.UNIT-A      ( i -- a )  176 + ;
: _RTAPT-INSTRUMENT.UNIT-U      ( i -- a )  184 + ;
: _RTAPT-INSTRUMENT.FORMATTED-U ( i -- a )  192 + ;
: _RTAPT-INSTRUMENT.RESERVED    ( i -- a )  200 + ;
: _RTAPT-INSTRUMENT.SERIES-ID ( i -- a ) 208 + ;
: RTAPT-INSTRUMENT-SERIES-ID@ ( i -- id ) _RTAPT-INSTRUMENT.SERIES-ID @ ;

: RTAPT-INSTRUMENT-OWNER@       ( i -- u )
    _RTAPT-INSTRUMENT.OWNER @ ;
: RTAPT-INSTRUMENT-GENERATION@  ( i -- u )
    _RTAPT-INSTRUMENT.GENERATION @ ;
: RTAPT-INSTRUMENT-ID@          ( i -- u )
    _RTAPT-INSTRUMENT.ID @ ;
: RTAPT-INSTRUMENT-KIND@        ( i -- u )
    _RTAPT-INSTRUMENT.KIND @ ;
: RTAPT-INSTRUMENT-VISIBLE@     ( i -- flag )
    _RTAPT-INSTRUMENT.VISIBLE @ ;
: RTAPT-INSTRUMENT-Z@           ( i -- n )
    _RTAPT-INSTRUMENT.Z @ ;
: RTAPT-INSTRUMENT-REGION@      ( i -- u )
    _RTAPT-INSTRUMENT.REGION @ ;
: RTAPT-INSTRUMENT-PARENT@      ( i -- u )
    _RTAPT-INSTRUMENT.PARENT @ ;
: RTAPT-INSTRUMENT-ROW@         ( i -- n )
    _RTAPT-INSTRUMENT.ROW @ ;
: RTAPT-INSTRUMENT-COL@         ( i -- n )
    _RTAPT-INSTRUMENT.COL @ ;
: RTAPT-INSTRUMENT-HEIGHT@      ( i -- u )
    _RTAPT-INSTRUMENT.HEIGHT @ ;
: RTAPT-INSTRUMENT-WIDTH@       ( i -- u )
    _RTAPT-INSTRUMENT.WIDTH @ ;
: RTAPT-INSTRUMENT-ROOT-HEIGHT@ ( i -- u )
    _RTAPT-INSTRUMENT.ROOT-HEIGHT @ ;
: RTAPT-INSTRUMENT-ROOT-WIDTH@  ( i -- u )
    _RTAPT-INSTRUMENT.ROOT-WIDTH @ ;
: RTAPT-INSTRUMENT-COLOR-A@     ( i -- rgba )
    _RTAPT-INSTRUMENT.COLOR-A @ ;
: RTAPT-INSTRUMENT-COLOR-B@     ( i -- rgba )
    _RTAPT-INSTRUMENT.COLOR-B @ ;
: RTAPT-INSTRUMENT-MODE@        ( i -- u )
    _RTAPT-INSTRUMENT.MODE @ ;
: RTAPT-INSTRUMENT-OPTIONS@     ( i -- u )
    _RTAPT-INSTRUMENT.OPTIONS @ ;
: RTAPT-INSTRUMENT-MINIMUM@     ( i -- n )
    _RTAPT-INSTRUMENT.MINIMUM @ ;
: RTAPT-INSTRUMENT-MAXIMUM@     ( i -- n )
    _RTAPT-INSTRUMENT.MAXIMUM @ ;
: RTAPT-INSTRUMENT-VALUE@       ( i -- n )
    _RTAPT-INSTRUMENT.VALUE @ ;
: RTAPT-INSTRUMENT-SCALE@       ( i -- n )
    _RTAPT-INSTRUMENT.SCALE @ ;
: RTAPT-INSTRUMENT-UNIT@        ( i -- a u )
    DUP _RTAPT-INSTRUMENT.UNIT-A @
    SWAP _RTAPT-INSTRUMENT.UNIT-U @ ;
: RTAPT-INSTRUMENT-FORMATTED-BYTES@  ( i -- u )
    _RTAPT-INSTRUMENT.FORMATTED-U @ ;
: RTAPT-INSTRUMENT-RESERVED@    ( i -- u )
    _RTAPT-INSTRUMENT.RESERVED @ ;

\ Private pointer-free retry address for the copied unit.  Geometry remains in
\ the ordinary descriptor slots with its original renderer-neutral meaning.
: _RTAPT-IDC.UNIT    ( i -- a )  _RTAPT-INSTRUMENT-COPY-FIXED + ;

\ Owner entries are engine-private after initialization.  NEXT links a
\ caller-capacity-derived FIFO of exact lifecycle requests.  OWNER-USED counts
\ live bindings, in-flight candidates, tombstones, and quarantined evidence;
\ a successful drop releases quota fields but retains its exact tuple.
: _RTAPT-O.STATE      ( o -- a )       ;
: _RTAPT-O.OWNER      ( o -- a )   8 + ;
: _RTAPT-O.GENERATION ( o -- a )  16 + ;
: _RTAPT-O.REGIONS    ( o -- a )  24 + ;
: _RTAPT-O.RESOURCES  ( o -- a )  32 + ;
: _RTAPT-O.OBJECTS    ( o -- a )  40 + ;
: _RTAPT-O.SERIES     ( o -- a )  48 + ;
: _RTAPT-O.RES-BYTES  ( o -- a )  56 + ;
: _RTAPT-O.UTF8-BYTES ( o -- a )  64 + ;
: _RTAPT-O.SAMPLES    ( o -- a )  72 + ;
: _RTAPT-O.WIRE-STATUS ( o -- a ) 80 + ;
: _RTAPT-O.NEXT       ( o -- a )  88 + ;
: _RTAPT-O.PRIOR-GENERATION ( o -- a ) 96 + ;
: _RTAPT-O.ACTIVE-REGIONS ( o -- a ) 104 + ;
: _RTAPT-O.HIDDEN-REGIONS ( o -- a ) 112 + ;
: _RTAPT-O.REGION-HIGH ( o -- a ) 120 + ;
: _RTAPT-O.PENDING-REGIONS ( o -- a ) 128 + ;
: _RTAPT-O.PENDING-REGION-HIGH ( o -- a ) 136 + ;
: _RTAPT-O.ACTIVE-OBJECTS ( o -- a ) 144 + ;
: _RTAPT-O.HIDDEN-OBJECTS ( o -- a ) 152 + ;
: _RTAPT-O.OBJECT-HIGH ( o -- a ) 160 + ;
: _RTAPT-O.ACTIVE-UTF8 ( o -- a ) 168 + ;
: _RTAPT-O.HIDDEN-UTF8 ( o -- a ) 176 + ;
: _RTAPT-O.PENDING-OBJECTS ( o -- a ) 184 + ;
: _RTAPT-O.PENDING-OBJECT-HIGH ( o -- a ) 192 + ;
: _RTAPT-O.PENDING-UTF8 ( o -- a ) 200 + ;
: _RTAPT-O.ACTIVE-CONTROLS ( o -- a ) 208 + ;
: _RTAPT-O.HIDDEN-CONTROLS ( o -- a ) 216 + ;
: _RTAPT-O.CONTROL-HIGH ( o -- a ) 224 + ;
: _RTAPT-O.PENDING-CONTROLS ( o -- a ) 232 + ;
: _RTAPT-O.PENDING-CONTROL-HIGH ( o -- a ) 240 + ;

\ Semantic STX1 items consume shared object quota without becoming glyph
\ definitions or acquiring glyph-object IDs.  Keep their selected-target
\ ledgers separate so operation counts and identity high-water remain exact.
: _RTAPT-O.ACTIVE-CONTENT-ITEMS ( o -- a ) 248 + ;
: _RTAPT-O.HIDDEN-CONTENT-ITEMS ( o -- a ) 256 + ;
: _RTAPT-O.PENDING-CONTENT-ITEMS ( o -- a ) 264 + ;

272 CONSTANT _RTAPT-OWNER-AUDIT-OFF
152 CONSTANT _RTAPT-OWNER-AUDIT-SIZE
: _RTAPT-O.A-RCOUNT    ( o -- a ) 272 + ;
: _RTAPT-O.A-RHIGH     ( o -- a ) 280 + ;
: _RTAPT-O.A-OCOUNT    ( o -- a ) 288 + ;
: _RTAPT-O.A-OHIGH     ( o -- a ) 296 + ;
: _RTAPT-O.A-UTF8      ( o -- a ) 304 + ;
: _RTAPT-O.A-CCOUNT    ( o -- a ) 312 + ;
: _RTAPT-O.A-CHIGH     ( o -- a ) 320 + ;
: _RTAPT-O.A-CONTENT-ITEMS ( o -- a ) 328 + ;
: _RTAPT-O.A-CPHASE    ( o -- a ) 336 + ;
: _RTAPT-O.A-CBAR-COUNT ( o -- a ) 344 + ;
: _RTAPT-O.A-CROOT-ID  ( o -- a ) 352 + ;
: _RTAPT-O.A-CMENU-FIRST ( o -- a ) 360 + ;
: _RTAPT-O.A-CMENU-LAST ( o -- a ) 368 + ;
: _RTAPT-O.A-CPARENT   ( o -- a ) 376 + ;
: _RTAPT-O.A-CORDER    ( o -- a ) 384 + ;
: _RTAPT-O.A-COPEN-MENU ( o -- a ) 392 + ;
: _RTAPT-O.A-CSELECTED-ROOT-CHILD ( o -- a ) 400 + ;
: _RTAPT-O.A-CSELECTED-ITEM-PARENT ( o -- a ) 408 + ;
: _RTAPT-O.A-OPS       ( o -- a ) 416 + ;

\ Mutable-control replacements do not add identities.  These fields hold the
\ checked post-candidate target totals and the number of controls contributing
\ to them.  Zero replacements and zero drops require both target fields to be
\ zero.
: _RTAPT-O.PENDING-CONTROL-REPLACEMENTS ( o -- a ) 424 + ;
: _RTAPT-O.PENDING-CONTENT-TARGET ( o -- a ) 432 + ;
: _RTAPT-O.PENDING-UTF8-TARGET ( o -- a ) 440 + ;
: _RTAPT-O.ACTIVE-CONTROL-UTF8 ( o -- a ) 448 + ;
: _RTAPT-O.HIDDEN-CONTROL-UTF8 ( o -- a ) 456 + ;
: _RTAPT-O.ACTIVE-SERIES ( o -- a ) 464 + ;
: _RTAPT-O.HIDDEN-SERIES ( o -- a ) 472 + ;
: _RTAPT-O.PENDING-SERIES ( o -- a ) 480 + ;
: _RTAPT-O.SERIES-HIGH ( o -- a ) 488 + ;
: _RTAPT-O.PENDING-SERIES-HIGH ( o -- a ) 496 + ;
: _RTAPT-O.ACTIVE-SAMPLES ( o -- a ) 504 + ;
: _RTAPT-O.HIDDEN-SAMPLES ( o -- a ) 512 + ;
: _RTAPT-O.PENDING-SAMPLES ( o -- a ) 520 + ;
: _RTAPT-O.A-SERIES ( o -- a ) 528 + ;
: _RTAPT-O.A-SERIES-HIGH ( o -- a ) 536 + ;
: _RTAPT-O.A-SAMPLES ( o -- a ) 544 + ;
\ The quota set a RESIZE asks for, laid out like REGIONS..SAMPLES above.
\ Zero except while the request is queued or awaiting the terminal.
: _RTAPT-O.ASK-REGIONS ( o -- a ) 552 + ;
: _RTAPT-O.ASK-RESOURCES ( o -- a ) 560 + ;
: _RTAPT-O.ASK-OBJECTS ( o -- a ) 568 + ;
: _RTAPT-O.ASK-SERIES ( o -- a ) 576 + ;
: _RTAPT-O.ASK-RES-BYTES ( o -- a ) 584 + ;
: _RTAPT-O.ASK-UTF8-BYTES ( o -- a ) 592 + ;
: _RTAPT-O.ASK-SAMPLES ( o -- a ) 600 + ;
\ The owner-wide resource store (APT-1-RETAINED-1 section 8): resources
\ committed and not dropped, their bytes, and the highest resource ID this
\ generation has used.  Resource quotas bound these, not a scene target.
: _RTAPT-O.RES-COUNT ( o -- a ) 608 + ;
: _RTAPT-O.RES-USED-BYTES ( o -- a ) 616 + ;
: _RTAPT-O.RES-HIGH ( o -- a ) 624 + ;
\ Line points: the quota held, the quota a RESIZE asks for, and the points
\ of the POLYLINEs in each target, counted like series sample slots.
: _RTAPT-O.PATH-POINTS ( o -- a ) 632 + ;
: _RTAPT-O.ASK-PATH-POINTS ( o -- a ) 640 + ;
: _RTAPT-O.ACTIVE-PATH-POINTS ( o -- a ) 648 + ;
: _RTAPT-O.HIDDEN-PATH-POINTS ( o -- a ) 656 + ;
: _RTAPT-O.PENDING-PATH-POINTS ( o -- a ) 664 + ;
: _RTAPT-O.A-PATH-POINTS ( o -- a ) 672 + ;
\ The controls a DELTA drops, and their audit cell.  A drop, like a
\ replacement, stages the resulting content and UTF-8 targets above: the
\ dropped control's items and bytes leave them.
: _RTAPT-O.PENDING-CONTROL-DROPS ( o -- a ) 680 + ;
: _RTAPT-O.A-CDROPS ( o -- a ) 688 + ;
\ The regions a DELTA drops, and their audit cell.  A dropped region keeps
\ its identity: REGION-HIGH does not fall.
: _RTAPT-O.PENDING-REGION-DROPS ( o -- a ) 696 + ;
: _RTAPT-O.A-RDROPS ( o -- a ) 704 + ;
: _RTAPT-OWNER-AUDIT-CLEAR ( owner -- )
    DUP _RTAPT-OWNER-AUDIT-OFF + _RTAPT-OWNER-AUDIT-SIZE 0 FILL
    DUP _RTAPT-O.A-SERIES 24 0 FILL
    DUP _RTAPT-O.A-CDROPS OFF
    DUP _RTAPT-O.A-RDROPS OFF
    _RTAPT-O.A-PATH-POINTS OFF ;

\ Whether the owner's DELTA stages resulting control targets: it replaces
\ or drops a control.
: _RTAPT-CONTROL-TARGETS?  ( owner -- flag )
    DUP _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @
    SWAP _RTAPT-O.PENDING-CONTROL-DROPS @ OR 0<> ;

\ The active controls the owner's candidate keeps.
: _RTAPT-KEPT-CONTROLS  ( owner -- n )
    DUP _RTAPT-O.ACTIVE-CONTROLS @ SWAP _RTAPT-O.PENDING-CONTROL-DROPS @ - ;

\ The active regions the owner's candidate keeps.
: _RTAPT-KEPT-REGIONS  ( owner -- n )
    DUP _RTAPT-O.ACTIVE-REGIONS @ SWAP _RTAPT-O.PENDING-REGION-DROPS @ - ;


\ Captured operation records contain no borrowed caller pointer.  COPY-OFF is
\ relative to the engine's caller-owned copy bank and COPY-U is exact for the
\ typed operation kind.
: _RTAPT-P.KIND       ( p -- a )       ;
: _RTAPT-P.COPY-OFF   ( p -- a )   8 + ;
: _RTAPT-P.COPY-U     ( p -- a )  16 + ;
: _RTAPT-P.OWNER-SLOT ( p -- a )  24 + ;
: _RTAPT-P.REGION-OP  ( p -- a )  32 + ;

\ REGION_DEFINE is copied as thirteen native cells.  The PT typed writer performs
\ the normative wire packing; this record is private retry authority only.
: _RTAPT-RD.OWNER      ( r -- a )       ;
: _RTAPT-RD.GENERATION ( r -- a )   8 + ;
: _RTAPT-RD.REGION     ( r -- a )  16 + ;
: _RTAPT-RD.X          ( r -- a )  24 + ;
: _RTAPT-RD.Y          ( r -- a )  32 + ;
: _RTAPT-RD.COLS       ( r -- a )  40 + ;
: _RTAPT-RD.ROWS       ( r -- a )  48 + ;
: _RTAPT-RD.CLIP-X     ( r -- a )  56 + ;
: _RTAPT-RD.CLIP-Y     ( r -- a )  64 + ;
: _RTAPT-RD.CLIP-COLS  ( r -- a )  72 + ;
: _RTAPT-RD.CLIP-ROWS  ( r -- a )  80 + ;
: _RTAPT-RD.Z          ( r -- a )  88 + ;
: _RTAPT-RD.FLAGS      ( r -- a )  96 + ;

\ GLYPH_RUN retry authority stores renderer-neutral CELL_RECT32 geometry,
\ foreground
\ and background RGBA, and the admitted style mask.  The exact copied text
\ follows the fixed header;
\ no captured operation retains the caller's source pointer.
: _RTAPT-LD.OWNER      ( l -- a )       ;
: _RTAPT-LD.GENERATION ( l -- a )   8 + ;
: _RTAPT-LD.OBJECT     ( l -- a )  16 + ;
: _RTAPT-LD.REGION     ( l -- a )  24 + ;
: _RTAPT-LD.PARENT     ( l -- a )  32 + ;
: _RTAPT-LD.X          ( l -- a )  40 + ;
: _RTAPT-LD.Y          ( l -- a )  48 + ;
: _RTAPT-LD.COLS       ( l -- a )  56 + ;
: _RTAPT-LD.ROWS       ( l -- a )  64 + ;
: _RTAPT-LD.Z          ( l -- a )  72 + ;
: _RTAPT-LD.VISIBLE    ( l -- a )  80 + ;
: _RTAPT-LD.FG-RGBA    ( l -- a )  88 + ;
: _RTAPT-LD.BG-RGBA    ( l -- a )  96 + ;
: _RTAPT-LD.ATTRS      ( l -- a ) 104 + ;
: _RTAPT-LD.TEXT-U     ( l -- a ) 112 + ;
: _RTAPT-LD.TEXT       ( l -- a ) 120 + ;

\ CONTROL retry authority stores the neutral/provider-validated scalar tuple
\ and exact copied variable bytes.  Root geometry remains renderer-neutral
\ CELL_RECT32 while descendant geometry is canonical all-zero.  DEFINE and
\ REPLACE therefore share one 160-byte
\ fixed copy shape and retain no source pointer.
: _RTAPT-CD.OWNER      ( c -- a )       ;
: _RTAPT-CD.GENERATION ( c -- a )   8 + ;
: _RTAPT-CD.CONTROL    ( c -- a )  16 + ;
: _RTAPT-CD.KIND       ( c -- a )  24 + ;
: _RTAPT-CD.STATE      ( c -- a )  32 + ;
: _RTAPT-CD.Z          ( c -- a )  40 + ;
: _RTAPT-CD.REGION     ( c -- a )  48 + ;
: _RTAPT-CD.PARENT     ( c -- a )  56 + ;
: _RTAPT-CD.ORDER      ( c -- a )  64 + ;
: _RTAPT-CD.X          ( c -- a )  72 + ;
: _RTAPT-CD.Y          ( c -- a )  80 + ;
: _RTAPT-CD.COLS       ( c -- a )  88 + ;
: _RTAPT-CD.ROWS       ( c -- a )  96 + ;
: _RTAPT-CD.LABEL-U    ( c -- a ) 104 + ;
: _RTAPT-CD.SHORTCUT-U ( c -- a ) 112 + ;
: _RTAPT-CD.CONTENT-U  ( c -- a ) 120 + ;
: _RTAPT-CD.CONTENT-ITEMS ( c -- a ) 128 + ;
: _RTAPT-CD.CONTENT-UTF8 ( c -- a ) 136 + ;
: _RTAPT-CD.CONTENT-RUNS ( c -- a ) 144 + ;
: _RTAPT-CD.CONTENT-FIELDS ( c -- a ) 152 + ;
: _RTAPT-CD.TEXT       ( c -- a ) 160 + ;

\ A drop's copy: the owner, its generation, and the control or region.
: _RTAPT-XD.OWNER      ( d -- a )       ;
: _RTAPT-XD.GENERATION ( d -- a )   8 + ;
: _RTAPT-XD.ID         ( d -- a )  16 + ;

\ Durable provider accounting for controls whose complete wire record may
\ change in DELTA.  OWNER-SLOT is an exact pointer into the
\ caller-owned owner bank.  META contains the kind and active/hidden presence
\ flags.  Entries occupy a sorted used prefix, so uniqueness is auditable in
\ one linear pass without a product-sized hash table.
: _RTAPT-CL.OWNER-SLOT    ( l -- a )       ;
: _RTAPT-CL.GENERATION    ( l -- a )   8 + ;
: _RTAPT-CL.CONTROL       ( l -- a )  16 + ;
: _RTAPT-CL.META          ( l -- a )  24 + ;
: _RTAPT-CL.ACTIVE-ITEMS  ( l -- a )  32 + ;
: _RTAPT-CL.ACTIVE-UTF8   ( l -- a )  40 + ;
: _RTAPT-CL.HIDDEN-ITEMS  ( l -- a )  48 + ;
: _RTAPT-CL.HIDDEN-UTF8   ( l -- a )  56 + ;

0xFF CONSTANT _RTAPT-CL-KIND-MASK
0x100 CONSTANT _RTAPT-CL-ACTIVE
0x200 CONSTANT _RTAPT-CL-HIDDEN
_RTAPT-CL-KIND-MASK _RTAPT-CL-ACTIVE OR _RTAPT-CL-HIDDEN OR
    CONSTANT _RTAPT-CL-META-MASK

\ Fixed engine metadata is followed by one PT completion descriptor and one
\ typed limits snapshot.  Both are part of the engine span; neither exposes PT
\ authority or a raw discovery-record address.
: _RTAPT-E.MAGIC      ( e -- a )       ;
: _RTAPT-E.SESSION    ( e -- a )   8 + ;
: _RTAPT-E.OWNERS-A   ( e -- a )  16 + ;
: _RTAPT-E.OWNERS-U   ( e -- a )  24 + ;
: _RTAPT-E.OWNER-CAP  ( e -- a )  32 + ;
: _RTAPT-E.OWNER-USED ( e -- a )  40 + ;
: _RTAPT-E.OPS-A      ( e -- a )  48 + ;
: _RTAPT-E.OPS-U      ( e -- a )  56 + ;
: _RTAPT-E.OP-CAP     ( e -- a )  64 + ;
: _RTAPT-E.COPY-A     ( e -- a )  72 + ;
: _RTAPT-E.COPY-U     ( e -- a )  80 + ;
: _RTAPT-E.QUEUE-HEAD ( e -- a )  88 + ;
: _RTAPT-E.QUEUE-TAIL ( e -- a )  96 + ;
: _RTAPT-E.ACTIVE-O   ( e -- a ) 104 + ;
: _RTAPT-E.ACTIVE-KIND ( e -- a ) 112 + ;
: _RTAPT-E.UPDATE-STATE ( e -- a ) 120 + ;
: _RTAPT-E.COUPLING   ( e -- a ) 128 + ;
: _RTAPT-E.COLS       ( e -- a ) 136 + ;
: _RTAPT-E.ROWS       ( e -- a ) 144 + ;
: _RTAPT-E.CELL-SPANS ( e -- a ) 152 + ;
: _RTAPT-E.CELLS      ( e -- a ) 160 + ;
: _RTAPT-E.CELL-MODE  ( e -- a ) 168 + ;
: _RTAPT-E.RET-MODE   ( e -- a ) 176 + ;
: _RTAPT-E.DISPOSITION ( e -- a ) 184 + ;
: _RTAPT-E.OP-COUNT   ( e -- a ) 192 + ;
: _RTAPT-E.COPY-USED  ( e -- a ) 200 + ;
: _RTAPT-E.RET-BYTES  ( e -- a ) 208 + ;
: _RTAPT-E.SEND-INDEX ( e -- a ) 216 + ;
: _RTAPT-E.LAST-STATUS ( e -- a ) 224 + ;
: _RTAPT-E.LAST-WIRE  ( e -- a ) 232 + ;
: _RTAPT-E.LAST-DETAIL ( e -- a ) 240 + ;
: _RTAPT-E.LAST-REVISION ( e -- a ) 248 + ;
: _RTAPT-E.COMPLETION ( e -- a ) 256 + ;
: _RTAPT-E.LIMITS     ( e -- a ) 336 + ;
: _RTAPT-E.CONTROL-LEDGER-A ( e -- a ) 520 + ;
: _RTAPT-E.CONTROL-LEDGER-U ( e -- a ) 528 + ;
: _RTAPT-E.CONTROL-LEDGER-CAP ( e -- a ) 536 + ;
: _RTAPT-E.CONTROL-LEDGER-USED ( e -- a ) 544 + ;
\ The caller's memory source the operation, copy and control-ledger banks
\ came from and grow into (0: fixed banks), and which of the three banks it
\ owns (bits 1, 2 and 4), so they are given back when replaced.
: _RTAPT-E.MEMORY ( e -- a ) 552 + ;
: _RTAPT-E.MEMORY-OWNS ( e -- a ) 560 + ;
\ The one job.  RESOURCE is the resource an upload or drop names, or a
\ pixel question's query ID.  A borrowed upload's bytes are JOB-A/JOB-U, in
\ FORMAT, of a picture WIDTH by HEIGHT; a drop's JOB-U is the decoded size
\ it gives back.  OFFSET counts bytes the terminal has accepted and CHUNK
\ the bytes of the chunk whose completion is due.  RESULT is the job's
\ outcome once DONE or FAILED; WIRE the last wire status it received.  A
\ pixel question asks about the rectangle X Y COLS ROWS; once DONE, WIDTH
\ and HEIGHT hold the pixels it covers and GEOMETRY the terminal's geometry
\ generation.
: _RTAPT-E.JOB-STATE ( e -- a ) 568 + ;
: _RTAPT-E.JOB-KIND ( e -- a ) 576 + ;
: _RTAPT-E.JOB-PHASE ( e -- a ) 584 + ;
: _RTAPT-E.JOB-O ( e -- a ) 592 + ;
: _RTAPT-E.JOB-RESOURCE ( e -- a ) 600 + ;
: _RTAPT-E.JOB-WIDTH ( e -- a ) 608 + ;
: _RTAPT-E.JOB-HEIGHT ( e -- a ) 616 + ;
: _RTAPT-E.JOB-A ( e -- a ) 624 + ;
: _RTAPT-E.JOB-U ( e -- a ) 632 + ;
: _RTAPT-E.JOB-OFFSET ( e -- a ) 640 + ;
: _RTAPT-E.JOB-CHUNK ( e -- a ) 648 + ;
: _RTAPT-E.JOB-RESULT ( e -- a ) 656 + ;
: _RTAPT-E.JOB-WIRE ( e -- a ) 664 + ;
: _RTAPT-E.JOB-FORMAT ( e -- a ) 672 + ;
: _RTAPT-E.JOB-X ( e -- a ) 680 + ;
: _RTAPT-E.JOB-Y ( e -- a ) 688 + ;
: _RTAPT-E.JOB-COLS ( e -- a ) 696 + ;
: _RTAPT-E.JOB-ROWS ( e -- a ) 704 + ;
: _RTAPT-E.JOB-GEOMETRY ( e -- a ) 712 + ;
\ The job's cells, JOB-STATE through the end of JOB-GEOMETRY.
152 CONSTANT _RTAPT-JOB-BYTES
\ The last pixel query ID the engine chose; each question takes the next.
: _RTAPT-E.PIXELS-QUERY ( e -- a ) 720 + ;

0 CONSTANT _RTAPT-ACTIVE-NONE
1 CONSTANT _RTAPT-ACTIVE-OWNER-OPEN
2 CONSTANT _RTAPT-ACTIVE-OWNER-DROP
3 CONSTANT _RTAPT-ACTIVE-OUTPUT
4 CONSTANT _RTAPT-ACTIVE-QUARANTINED
5 CONSTANT _RTAPT-ACTIVE-OWNER-RESIZE
\ A resource job's frame is awaiting its completion; ACTIVE-O is its owner.
6 CONSTANT _RTAPT-ACTIVE-JOB

\ The lifecycle states a queued owner request can be in.
: _RTAPT-QUEUED-STATE?  ( owner-state -- flag )
    DUP RTAPT-OWNER-ST-OPEN-QUEUED =
    OVER RTAPT-OWNER-ST-DROP-QUEUED = OR
    OVER RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED = OR
    OVER RTAPT-OWNER-ST-DROP-RETRY-QUEUED = OR
    OVER RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED = OR
    SWAP RTAPT-OWNER-ST-RESIZE-QUEUED = OR ;

\ =====================================================================
\  Checked storage geometry
\ =====================================================================

: _RTAPT-ALIGNED?  ( a -- flag )  7 AND 0= ;

\ Every provider validator below borrows module-private scratch.  Hybrid
\ admission rejects its fixed summary and engine storage against this whole
\ mutable range before invoking any validator that can write it.
CREATE _RTAPT-HAF-OWNED-START

VARIABLE _RTAPT-CI-C
VARIABLE _RTAPT-CI-S
VARIABLE _RTAPT-CI-OA
VARIABLE _RTAPT-CI-OU
VARIABLE _RTAPT-CI-PA
VARIABLE _RTAPT-CI-PU
VARIABLE _RTAPT-CI-CA
VARIABLE _RTAPT-CI-CU
VARIABLE _RTAPT-CI-LA
VARIABLE _RTAPT-CI-LU

: _RTAPT-SPAN?  ( a u -- flag )
    OVER 0<> OVER 0> AND 0= IF 2DROP 0 EXIT THEN
    OVER _RTAPT-ALIGNED? 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RTAPT-CONFIG-RANGES?  ( -- flag )
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-S @ PT-SESSION-SIZE _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-PA @ _RTAPT-CI-PU @ _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-CA @ _RTAPT-CI-CU @ _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-LA @ _RTAPT-CI-LU @ _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CI-OU @ RTAPT-OWNER-SIZE MOD IF 0 EXIT THEN
    _RTAPT-CI-PU @ RTAPT-OP-SIZE MOD IF 0 EXIT THEN
    _RTAPT-CI-LU @ RTAPT-CONTROL-LEDGER-SIZE MOD IF 0 EXIT THEN

    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-CI-PA @ _RTAPT-CI-PU @ _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-CI-CA @ _RTAPT-CI-CU @ _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-CI-LA @ _RTAPT-CI-LU @ _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN

    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-S @ PT-SESSION-SIZE
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-OA @ _RTAPT-CI-OU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-PA @ _RTAPT-CI-PU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-CA @ _RTAPT-CI-CU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-S @ PT-SESSION-SIZE _RTAPT-CI-OA @ _RTAPT-CI-OU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-S @ PT-SESSION-SIZE _RTAPT-CI-PA @ _RTAPT-CI-PU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-S @ PT-SESSION-SIZE _RTAPT-CI-CA @ _RTAPT-CI-CU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-S @ PT-SESSION-SIZE _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ _RTAPT-CI-PA @ _RTAPT-CI-PU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ _RTAPT-CI-CA @ _RTAPT-CI-CU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-PA @ _RTAPT-CI-PU @ _RTAPT-CI-CA @ _RTAPT-CI-CU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-PA @ _RTAPT-CI-PU @ _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-CI-CA @ _RTAPT-CI-CU @ _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? 0= ;

: RTAPT-CONFIG-INIT  ( session owners-a owners-u ops-a ops-u copy-a copy-u ledger-a ledger-u config -- status )
    _RTAPT-CI-C ! _RTAPT-CI-LU ! _RTAPT-CI-LA !
    _RTAPT-CI-CU ! _RTAPT-CI-CA !
    _RTAPT-CI-PU ! _RTAPT-CI-PA ! _RTAPT-CI-OU ! _RTAPT-CI-OA ! _RTAPT-CI-S !
    _RTAPT-CONFIG-RANGES? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CI-C @ RTAPT-CONFIG-SIZE 0 FILL
    _RTAPT-CONFIG-MAGIC _RTAPT-CI-C @ _RTAPT-C.MAGIC !
    _RTAPT-CI-S @ _RTAPT-CI-C @ _RTAPT-C.SESSION !
    _RTAPT-CI-OA @ _RTAPT-CI-C @ _RTAPT-C.OWNERS-A !
    _RTAPT-CI-OU @ _RTAPT-CI-C @ _RTAPT-C.OWNERS-U !
    _RTAPT-CI-PA @ _RTAPT-CI-C @ _RTAPT-C.OPS-A !
    _RTAPT-CI-PU @ _RTAPT-CI-C @ _RTAPT-C.OPS-U !
    _RTAPT-CI-CA @ _RTAPT-CI-C @ _RTAPT-C.COPY-A !
    _RTAPT-CI-CU @ _RTAPT-CI-C @ _RTAPT-C.COPY-U !
    _RTAPT-CI-LA @ _RTAPT-CI-C @ _RTAPT-C.CONTROL-LEDGER-A !
    _RTAPT-CI-LU @ _RTAPT-CI-C @ _RTAPT-C.CONTROL-LEDGER-U !
    RTAPT-S-OK ;

: _RTAPT-CONFIG-VALID?  ( c -- flag )
    DUP RTAPT-CONFIG-SIZE _RTAPT-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-C.MAGIC @ _RTAPT-CONFIG-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RTAPT-C.SESSION @ _RTAPT-CI-S !
    DUP _RTAPT-C.OWNERS-A @ _RTAPT-CI-OA !
    DUP _RTAPT-C.OWNERS-U @ _RTAPT-CI-OU !
    DUP _RTAPT-C.OPS-A @ _RTAPT-CI-PA !
    DUP _RTAPT-C.OPS-U @ _RTAPT-CI-PU !
    DUP _RTAPT-C.COPY-A @ _RTAPT-CI-CA !
    DUP _RTAPT-C.COPY-U @ _RTAPT-CI-CU !
    DUP _RTAPT-C.CONTROL-LEDGER-A @ _RTAPT-CI-LA !
    DUP _RTAPT-C.CONTROL-LEDGER-U @ _RTAPT-CI-LU !
    _RTAPT-CI-C ! _RTAPT-CONFIG-RANGES? ;

VARIABLE _RTAPT-I-C
VARIABLE _RTAPT-I-E

: _RTAPT-ENGINE-DISJOINT?  ( -- flag )
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-S @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-I-C @ RTAPT-CONFIG-SIZE
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-S @ PT-SESSION-SIZE
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-OA @ _RTAPT-CI-OU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-PA @ _RTAPT-CI-PU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-CA @ _RTAPT-CI-CU @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE _RTAPT-CI-LA @ _RTAPT-CI-LU @
        MSPAN-OVERLAP? 0= ;

: _RTAPT-PT>STATUS  ( pt-status -- status )
    DUP PT-S-OK = IF DROP RTAPT-S-OK EXIT THEN
    DUP PT-S-WOULD-BLOCK = IF DROP RTAPT-S-WOULD-BLOCK EXIT THEN
    DUP PT-S-SESSION-LOST = IF DROP RTAPT-S-SESSION-LOST EXIT THEN
    DUP PT-S-INVALID = IF DROP RTAPT-S-INVALID EXIT THEN
    DUP PT-S-UNSUPPORTED = IF DROP RTAPT-S-UNSUPPORTED EXIT THEN
    DUP PT-S-TOO-LARGE = IF DROP RTAPT-S-TOO-LARGE EXIT THEN
    DROP RTAPT-S-SESSION-LOST ;

\ =====================================================================
\  Proven engine geometry
\ =====================================================================
\
\  _RTAPT-LAYOUT-PROOF? proves the engine record, its PT session record, and
\  its four banks: each nonempty, aligned, and nonwrapping; the banks whole
\  records that match their capacities; and none aliasing another or any
\  storage the session borrowed.  PT-STORAGE-DISJOINT? covers the session
\  record itself, so no separate session overlap is needed.  The proof is
\  stack-only, so an authority query can run it before any scratch is known
\  to be safe to write.
\
\  It reads only fields RTAPT-INIT writes and geometry PT-INIT fixes, so its
\  answer cannot change until one of them runs again.  _RTAPT-LAYOUT? keeps
\  one successful proof with an exact copy of every field it read and the
\  session's PT-LAYOUT-SERIAL@, and _RTAPT-LP-SAME? accepts that engine again
\  only while all of them are unchanged.  Any difference, including an
\  engine or session initialized again, proves again from scratch.

: _RTAPT-LAYOUT-PROOF?  ( engine -- flag )
    >R
    R@ RTAPT-ENGINE-SIZE _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.SESSION @ PT-SESSION-SIZE
        _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        _RTAPT-SPAN? 0= IF R> DROP 0 EXIT THEN

    R@ _RTAPT-E.OWNERS-U @ RTAPT-OWNER-SIZE MOD IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OPS-U @ RTAPT-OP-SIZE MOD IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.CONTROL-LEDGER-U @
        RTAPT-CONTROL-LEDGER-SIZE MOD IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNER-CAP @
        R@ _RTAPT-E.OWNERS-U @ RTAPT-OWNER-SIZE / <> IF
        R> DROP 0 EXIT
    THEN
    R@ _RTAPT-E.OP-CAP @
        R@ _RTAPT-E.OPS-U @ RTAPT-OP-SIZE / <> IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.CONTROL-LEDGER-CAP @
        R@ _RTAPT-E.CONTROL-LEDGER-U @
        RTAPT-CONTROL-LEDGER-SIZE / <> IF R> DROP 0 EXIT THEN

    R@ RTAPT-ENGINE-SIZE R@ _RTAPT-E.SESSION @
        PT-STORAGE-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF
        R> DROP 0 EXIT
    THEN

    R@ RTAPT-ENGINE-SIZE
        R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ RTAPT-ENGINE-SIZE
        R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ RTAPT-ENGINE-SIZE
        R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ RTAPT-ENGINE-SIZE
        R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        MSPAN-OVERLAP? IF R> DROP 0 EXIT THEN
    R@ RTAPT-ENGINE-SIZE _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R@ _RTAPT-E.CONTROL-LEDGER-A @ R@ _RTAPT-E.CONTROL-LEDGER-U @
        _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    _FDC1-OWNED-START _FDC1-OWNED-END _FDC1-OWNED-START -
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    _DLG1-OWNED-START _DLG1-OWNED-END _DLG1-OWNED-START -
        R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF R> DROP 0 EXIT THEN
    R> DROP -1 ;

\ The kept proof: the engine it holds for (0 for none), its session's layout
\ serial, and every field _RTAPT-LAYOUT-PROOF? read.
VARIABLE _RTAPT-LP-E
VARIABLE _RTAPT-LP-SERIAL
VARIABLE _RTAPT-LP-SESSION
VARIABLE _RTAPT-LP-OWNERS-A
VARIABLE _RTAPT-LP-OWNERS-U
VARIABLE _RTAPT-LP-OWNER-CAP
VARIABLE _RTAPT-LP-OPS-A
VARIABLE _RTAPT-LP-OPS-U
VARIABLE _RTAPT-LP-OP-CAP
VARIABLE _RTAPT-LP-COPY-A
VARIABLE _RTAPT-LP-COPY-U
VARIABLE _RTAPT-LP-LEDGER-A
VARIABLE _RTAPT-LP-LEDGER-U
VARIABLE _RTAPT-LP-LEDGER-CAP
0 _RTAPT-LP-E !

\ Does the kept proof hold for ENGINE as it is now?  It only reads.
: _RTAPT-LP-SAME?  ( engine -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-LP-E @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SESSION @ _RTAPT-LP-SESSION @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OWNERS-A @ _RTAPT-LP-OWNERS-A @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OWNERS-U @ _RTAPT-LP-OWNERS-U @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OWNER-CAP @ _RTAPT-LP-OWNER-CAP @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OPS-A @ _RTAPT-LP-OPS-A @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OPS-U @ _RTAPT-LP-OPS-U @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OP-CAP @ _RTAPT-LP-OP-CAP @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COPY-A @ _RTAPT-LP-COPY-A @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COPY-U @ _RTAPT-LP-COPY-U @ <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.CONTROL-LEDGER-A @ _RTAPT-LP-LEDGER-A @ <> IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.CONTROL-LEDGER-U @ _RTAPT-LP-LEDGER-U @ <> IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.CONTROL-LEDGER-CAP @ _RTAPT-LP-LEDGER-CAP @ <> IF
        DROP 0 EXIT
    THEN
    _RTAPT-E.SESSION @ PT-LAYOUT-SERIAL@
    DUP 0= IF DROP 0 EXIT THEN
    _RTAPT-LP-SERIAL @ = ;

\ Keep the proof just made for ENGINE.  The engine is recorded last, so a
\ copy is never matched before it is complete.
: _RTAPT-LP-KEEP  ( engine -- )
    0 _RTAPT-LP-E !
    DUP _RTAPT-E.SESSION @ PT-LAYOUT-SERIAL@
    DUP 0= IF 2DROP EXIT THEN _RTAPT-LP-SERIAL !
    DUP _RTAPT-E.SESSION @ _RTAPT-LP-SESSION !
    DUP _RTAPT-E.OWNERS-A @ _RTAPT-LP-OWNERS-A !
    DUP _RTAPT-E.OWNERS-U @ _RTAPT-LP-OWNERS-U !
    DUP _RTAPT-E.OWNER-CAP @ _RTAPT-LP-OWNER-CAP !
    DUP _RTAPT-E.OPS-A @ _RTAPT-LP-OPS-A !
    DUP _RTAPT-E.OPS-U @ _RTAPT-LP-OPS-U !
    DUP _RTAPT-E.OP-CAP @ _RTAPT-LP-OP-CAP !
    DUP _RTAPT-E.COPY-A @ _RTAPT-LP-COPY-A !
    DUP _RTAPT-E.COPY-U @ _RTAPT-LP-COPY-U !
    DUP _RTAPT-E.CONTROL-LEDGER-A @ _RTAPT-LP-LEDGER-A !
    DUP _RTAPT-E.CONTROL-LEDGER-U @ _RTAPT-LP-LEDGER-U !
    DUP _RTAPT-E.CONTROL-LEDGER-CAP @ _RTAPT-LP-LEDGER-CAP !
    _RTAPT-LP-E ! ;

\ Prove ENGINE's geometry, or accept it again unchanged.  Unlike the query
\ words above, this one writes: it keeps each successful proof.
: _RTAPT-LAYOUT?  ( engine -- flag )
    DUP _RTAPT-LP-SAME? IF DROP -1 EXIT THEN
    DUP _RTAPT-LAYOUT-PROOF? 0= IF DROP 0 EXIT THEN
    _RTAPT-LP-KEEP -1 ;

: _RTAPT-OWNER-POINTER?  ( owner-record engine -- flag )
    >R
    DUP R@ _RTAPT-E.OWNERS-A @ U< IF DROP R> DROP 0 EXIT THEN
    R@ _RTAPT-E.OWNERS-A @ - DUP R@ _RTAPT-E.OWNERS-U @ U< 0= IF
        DROP R> DROP 0 EXIT
    THEN
    RTAPT-OWNER-SIZE MOD 0= R> DROP ;

: _RTAPT-OWNER-POINTER-OR-ZERO?  ( owner-record|0 engine -- flag )
    OVER 0= IF 2DROP -1 EXIT THEN _RTAPT-OWNER-POINTER? ;

: _RTAPT-U32?  ( u -- flag )  0xFFFFFFFF U> 0= ;
: _RTAPT-U16?  ( u -- flag )  0xFFFF U> 0= ;

: _RTAPT-I32?  ( n -- flag )
    DUP -2147483648 < IF DROP 0 EXIT THEN 2147483647 > 0= ;

: _RTAPT-UADD?  ( a b -- sum flag )
    OVER + DUP ROT U< 0= ;

: _RTAPT-ALIGN8?  ( u -- aligned-u flag )
    7 _RTAPT-UADD? 0= IF DROP 0 0 EXIT THEN
    -8 AND -1 ;

: _RTAPT-ZERO-SPAN?  ( a u -- flag )
    0 ?DO
        DUP I + C@ IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: _RTAPT-UMUL?  ( a b -- product flag )
    UM* DUP IF 2DROP 0 0 EXIT THEN DROP -1 ;

\ A POLYLINE copy's point bytes: whole pairs, at least two.  The frame
\ follows from them.
: _RTAPT-POLYLINE-FRAME?  ( point-bytes -- frame-bytes true | false )
    DUP 15 AND OVER 32 U< OR IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    1 RSHIFT _RTAPT-POLYLINE-FRAME-FIXED + -1 ;

: _RTAPT-MUTABLE-CONTROL-KIND?  ( kind -- flag )
    DUP RTAPT-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP _RTAPT-DIALOG-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-TEXT-AREA = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-TEXT-GRID = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-ITEM-VIEW = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    RTAPT-CONTROL-TAB = ;

: _RTAPT-CONTROL-TASKBAR-KIND? ( kind -- flag )
    RTAPT-CONTROL-TASKBAR RTAPT-CONTROL-LAUNCHER 1+ WITHIN ;

: _RTAPT-CONTROL-KIND-SCALAR?  ( kind -- flag )
    DUP RTAPT-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP _RTAPT-DIALOG-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-MENUBAR U< IF DROP 0 EXIT THEN
    RTAPT-CONTROL-LAUNCHER U> 0= ;

\ Kinds whose content carries semantic items.
: _RTAPT-CONTROL-CONTENT-KIND-SCALAR?  ( kind -- flag )
    DUP RTAPT-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-TEXT-AREA =
    OVER RTAPT-CONTROL-TEXT-GRID = OR
    SWAP RTAPT-CONTROL-ITEM-VIEW = OR ;

: _RTAPT-CL-KIND@  ( ledger-entry -- kind )
    _RTAPT-CL.META @ _RTAPT-CL-KIND-MASK AND ;

: _RTAPT-CONTROL-LEDGER-NTH  ( index engine -- ledger-entry )
    _RTAPT-E.CONTROL-LEDGER-A @ SWAP
    RTAPT-CONTROL-LEDGER-SIZE * + ;

VARIABLE _RTAPT-CLV-E
VARIABLE _RTAPT-CLV-ENTRY
VARIABLE _RTAPT-CLV-META
VARIABLE _RTAPT-CLV-OWNER
VARIABLE _RTAPT-CLV-CONTROL
VARIABLE _RTAPT-CLV-PRIOR-OWNER
VARIABLE _RTAPT-CLV-PRIOR-CONTROL

: _RTAPT-CONTROL-LEDGER-VALID?  ( engine -- flag )
    _RTAPT-CLV-E !
    0 _RTAPT-CLV-PRIOR-OWNER ! 0 _RTAPT-CLV-PRIOR-CONTROL !
    _RTAPT-CLV-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLV-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLV-ENTRY !
        _RTAPT-CL.OWNER-SLOT @ DUP _RTAPT-CLV-OWNER !
            _RTAPT-CLV-E @ _RTAPT-OWNER-POINTER? 0= IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-CLV-OWNER @ _RTAPT-O.STATE @
            DUP RTAPT-OWNER-ST-FREE =
            SWAP RTAPT-OWNER-ST-TOMBSTONE = OR IF 0 UNLOOP EXIT THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.GENERATION @
            _RTAPT-CLV-OWNER @ _RTAPT-O.GENERATION @ <> IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.CONTROL @
            DUP _RTAPT-CLV-CONTROL ! 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-CLV-CONTROL @ _RTAPT-CLV-OWNER @
            _RTAPT-O.CONTROL-HIGH @ U> IF 0 UNLOOP EXIT THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.META @
            DUP _RTAPT-CLV-META ! DUP _RTAPT-CL-META-MASK INVERT AND IF
            DROP 0 UNLOOP EXIT
        THEN
        DUP _RTAPT-CL-KIND-MASK AND
            _RTAPT-CONTROL-KIND-SCALAR? 0= IF DROP 0 UNLOOP EXIT THEN
        _RTAPT-CL-ACTIVE _RTAPT-CL-HIDDEN OR AND 0= IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-CLV-META @ _RTAPT-CL-ACTIVE AND 0= IF
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS @
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 @ OR IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RTAPT-CLV-META @ _RTAPT-CL-HIDDEN AND 0= IF
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS @
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 @ OR IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS @ _RTAPT-U32? 0=
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS @ _RTAPT-U32? 0= OR IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 @ _RTAPT-U32? 0=
        _RTAPT-CLV-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 @ _RTAPT-U32? 0= OR IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-CLV-ENTRY @ _RTAPT-CL-KIND@
            _RTAPT-CONTROL-CONTENT-KIND-SCALAR? 0= IF
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS @
            _RTAPT-CLV-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS @ OR IF
                0 UNLOOP EXIT
            THEN
        THEN
        I IF
            _RTAPT-CLV-OWNER @ _RTAPT-CLV-PRIOR-OWNER @ U< IF
                0 UNLOOP EXIT
            THEN
            _RTAPT-CLV-OWNER @ _RTAPT-CLV-PRIOR-OWNER @ = IF
                _RTAPT-CLV-CONTROL @
                    _RTAPT-CLV-PRIOR-CONTROL @ U> 0= IF
                    0 UNLOOP EXIT
                THEN
            THEN
        THEN
        _RTAPT-CLV-OWNER @ _RTAPT-CLV-PRIOR-OWNER !
        _RTAPT-CLV-CONTROL @ _RTAPT-CLV-PRIOR-CONTROL !
    LOOP
    0 _RTAPT-CLV-E ! 0 _RTAPT-CLV-ENTRY ! 0 _RTAPT-CLV-META !
    0 _RTAPT-CLV-OWNER ! 0 _RTAPT-CLV-CONTROL !
    0 _RTAPT-CLV-PRIOR-OWNER ! 0 _RTAPT-CLV-PRIOR-CONTROL ! -1 ;

VARIABLE _RTAPT-CLQ-E
VARIABLE _RTAPT-CLQ-PLANNED
VARIABLE _RTAPT-CLQ-ACTIVE

\ REPLACE_START retires an older hidden target only after acknowledgement,
\ while its complete active target remains retained until reveal.  Admission
\ therefore reserves the active identity count plus the exact planned target.
: _RTAPT-CONTROL-LEDGER-TARGET-CAPACITY?  ( planned-controls engine -- flag )
    _RTAPT-CLQ-E ! _RTAPT-CLQ-PLANNED !
    0 _RTAPT-CLQ-ACTIVE !
    _RTAPT-CLQ-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLQ-E @ _RTAPT-CONTROL-LEDGER-NTH _RTAPT-CL.META @
            _RTAPT-CL-ACTIVE AND IF
            _RTAPT-CLQ-ACTIVE @ 1 _RTAPT-UADD?
                0= IF DROP 0 UNLOOP EXIT THEN _RTAPT-CLQ-ACTIVE !
        THEN
    LOOP
    _RTAPT-CLQ-ACTIVE @ _RTAPT-CLQ-PLANNED @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CLQ-E @ _RTAPT-E.CONTROL-LEDGER-CAP @ U> 0= ;

VARIABLE _RTAPT-CLF-E
VARIABLE _RTAPT-CLF-OWNER
VARIABLE _RTAPT-CLF-GEN
VARIABLE _RTAPT-CLF-CONTROL
VARIABLE _RTAPT-CLF-ENTRY

: _RTAPT-CONTROL-LEDGER-FIND
  ( owner-record generation control engine -- ledger-entry|0 )
    _RTAPT-CLF-E ! _RTAPT-CLF-CONTROL !
    _RTAPT-CLF-GEN ! _RTAPT-CLF-OWNER !
    _RTAPT-CLF-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLF-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLF-ENTRY !
        DUP _RTAPT-CL.OWNER-SLOT @ _RTAPT-CLF-OWNER @ U> IF
            DROP 0 UNLOOP EXIT
        THEN
        _RTAPT-CLF-ENTRY @ _RTAPT-CL.OWNER-SLOT @
            _RTAPT-CLF-OWNER @ = IF
            _RTAPT-CLF-ENTRY @ _RTAPT-CL.CONTROL @
                _RTAPT-CLF-CONTROL @ U> IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-CLF-ENTRY @ _RTAPT-CL.CONTROL @
                _RTAPT-CLF-CONTROL @ = IF
                _RTAPT-CLF-ENTRY @ _RTAPT-CL.GENERATION @
                    _RTAPT-CLF-GEN @ = IF
                    UNLOOP EXIT
                THEN
                DROP 0 UNLOOP EXIT
            THEN
        THEN
        DROP
    LOOP 0 ;

VARIABLE _RTAPT-CLO-E
VARIABLE _RTAPT-CLO-O
VARIABLE _RTAPT-CLO-ENTRY
VARIABLE _RTAPT-CLO-ACTIVE-CONTROLS
VARIABLE _RTAPT-CLO-HIDDEN-CONTROLS
VARIABLE _RTAPT-CLO-ACTIVE-ITEMS
VARIABLE _RTAPT-CLO-HIDDEN-ITEMS
VARIABLE _RTAPT-CLO-ACTIVE-UTF8
VARIABLE _RTAPT-CLO-HIDDEN-UTF8

: _RTAPT-CONTROL-LEDGER-OWNER?  ( owner-record engine -- flag )
    _RTAPT-CLO-E ! _RTAPT-CLO-O !
    0 _RTAPT-CLO-ACTIVE-CONTROLS ! 0 _RTAPT-CLO-HIDDEN-CONTROLS !
    0 _RTAPT-CLO-ACTIVE-ITEMS ! 0 _RTAPT-CLO-HIDDEN-ITEMS !
    0 _RTAPT-CLO-ACTIVE-UTF8 ! 0 _RTAPT-CLO-HIDDEN-UTF8 !
    _RTAPT-CLO-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLO-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLO-ENTRY !
        _RTAPT-CL.OWNER-SLOT @ DUP _RTAPT-CLO-O @ U> IF
            DROP LEAVE
        THEN
        _RTAPT-CLO-O @ <> IF
            \ Sorted owner keys make nonmatching earlier entries irrelevant.
        ELSE
            _RTAPT-CLO-ENTRY @ _RTAPT-CL.META @ _RTAPT-CL-ACTIVE AND IF
                _RTAPT-CLO-ACTIVE-CONTROLS @ 1 _RTAPT-UADD?
                    0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-ACTIVE-CONTROLS !
                _RTAPT-CLO-ACTIVE-ITEMS @
                _RTAPT-CLO-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-ACTIVE-ITEMS !
                _RTAPT-CLO-ACTIVE-UTF8 @
                _RTAPT-CLO-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-ACTIVE-UTF8 !
            THEN
            _RTAPT-CLO-ENTRY @ _RTAPT-CL.META @ _RTAPT-CL-HIDDEN AND IF
                _RTAPT-CLO-HIDDEN-CONTROLS @ 1 _RTAPT-UADD?
                    0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-HIDDEN-CONTROLS !
                _RTAPT-CLO-HIDDEN-ITEMS @
                _RTAPT-CLO-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-HIDDEN-ITEMS !
                _RTAPT-CLO-HIDDEN-UTF8 @
                _RTAPT-CLO-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-CLO-HIDDEN-UTF8 !
            THEN
        THEN
    LOOP
    _RTAPT-CLO-ACTIVE-CONTROLS @
        _RTAPT-CLO-O @ _RTAPT-O.ACTIVE-CONTROLS @ <> IF 0 EXIT THEN
    _RTAPT-CLO-HIDDEN-CONTROLS @
        _RTAPT-CLO-O @ _RTAPT-O.HIDDEN-CONTROLS @ <> IF 0 EXIT THEN
    _RTAPT-CLO-ACTIVE-ITEMS @
        _RTAPT-CLO-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @ <> IF 0 EXIT THEN
    _RTAPT-CLO-HIDDEN-ITEMS @
        _RTAPT-CLO-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @ <> IF 0 EXIT THEN
    _RTAPT-CLO-ACTIVE-UTF8 @
        _RTAPT-CLO-O @ _RTAPT-O.ACTIVE-CONTROL-UTF8 @ <> IF 0 EXIT THEN
    _RTAPT-CLO-HIDDEN-UTF8 @
        _RTAPT-CLO-O @ _RTAPT-O.HIDDEN-CONTROL-UTF8 @ <> IF 0 EXIT THEN
    _RTAPT-CLO-ACTIVE-UTF8 @
        _RTAPT-CLO-O @ _RTAPT-O.ACTIVE-UTF8 @ U> IF 0 EXIT THEN
    _RTAPT-CLO-HIDDEN-UTF8 @
        _RTAPT-CLO-O @ _RTAPT-O.HIDDEN-UTF8 @ U> IF 0 EXIT THEN
    0 _RTAPT-CLO-E ! 0 _RTAPT-CLO-O ! 0 _RTAPT-CLO-ENTRY ! -1 ;

0x31585453 CONSTANT _RTAPT-STX1-TAG
1 CONSTANT _RTAPT-STX1-VERSION

\ Canonical STX1 is a 72-byte header, 36 bytes per item, the items' UTF-8,
\ and 12 bytes per style run (SEMANTIC-CONTENT-1).
: _RTAPT-STX1-BYTES?  ( items utf8 runs -- bytes flag )
    12 _RTAPT-UMUL? 0= IF DROP 2DROP 0 0 EXIT THEN
    ROT 36 _RTAPT-UMUL? 0= IF DROP 2DROP 0 0 EXIT THEN
    _RTAPT-UADD? 0= IF 2DROP 0 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 0 EXIT THEN
    72 _RTAPT-UADD? ;

\ These readers are safe for the byte-aligned canonical content span and do
\ not assume native alignment or host byte order.
: _RTAPT-BYTE-LE16@  ( a -- u )
    DUP C@ SWAP 1+ C@ 8 LSHIFT OR ;

: _RTAPT-BYTE-LE32@  ( a -- u )
    DUP _RTAPT-BYTE-LE16@
    SWAP 2 + _RTAPT-BYTE-LE16@ 16 LSHIFT OR ;

: _RTAPT-STX1-HEADER?  ( a u items -- flag )
    >R
    DUP 72 U< IF 2DROP R> DROP 0 EXIT THEN
    OVER _RTAPT-BYTE-LE32@ _RTAPT-STX1-TAG <> IF
        2DROP R> DROP 0 EXIT
    THEN
    OVER 4 + _RTAPT-BYTE-LE16@ _RTAPT-STX1-VERSION <> IF
        2DROP R> DROP 0 EXIT
    THEN
    OVER 6 + _RTAPT-BYTE-LE16@
    2 PICK 44 + _RTAPT-BYTE-LE32@ 4 AND IF
        DUP 1 U< OVER 16 U> OR IF DROP 2DROP R> DROP 0 EXIT THEN DROP
    ELSE
        IF 2DROP R> DROP 0 EXIT THEN
    THEN
    OVER 40 + _RTAPT-BYTE-LE32@ R> = >R 2DROP R> ;

0x314D5449 CONSTANT _RTAPT-ITM1-TAG
1 CONSTANT _RTAPT-ITM1-VERSION

VARIABLE _RTAPT-IH-A
VARIABLE _RTAPT-IH-U
VARIABLE _RTAPT-IH-ITEMS
VARIABLE _RTAPT-IH-FIELDS
VARIABLE _RTAPT-IH-UTF8
VARIABLE _RTAPT-IH-RUNS
VARIABLE _RTAPT-IH-SUM

: _RTAPT-IH-ADD?  ( bytes -- flag )
    _RTAPT-IH-SUM @ _RTAPT-UADD? SWAP _RTAPT-IH-SUM ! ;

: _RTAPT-IH-TERM?  ( count size -- flag )
    _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN _RTAPT-IH-ADD? ;

\ Canonical ITM1 (SEMANTIC-CONTENT-1) is a 48-byte header naming version 1
\ and the carried item count, with its reserved fields zero, then 8 bytes
\ per column, 32 per item, 8 per field, the labels' and fields' UTF-8, and
\ 12 bytes per style run.  The header's column count with the aggregates
\ fixes the exact length.
: _RTAPT-ITM1-HEADER?  ( a u items fields utf8 runs -- flag )
    _RTAPT-IH-RUNS ! _RTAPT-IH-UTF8 ! _RTAPT-IH-FIELDS !
    _RTAPT-IH-ITEMS ! _RTAPT-IH-U ! _RTAPT-IH-A !
    _RTAPT-IH-U @ 56 U< IF 0 EXIT THEN
    _RTAPT-IH-A @ _RTAPT-BYTE-LE32@ _RTAPT-ITM1-TAG <> IF 0 EXIT THEN
    _RTAPT-IH-A @ 4 + _RTAPT-BYTE-LE16@ _RTAPT-ITM1-VERSION <> IF
        0 EXIT
    THEN
    _RTAPT-IH-A @ 6 + _RTAPT-BYTE-LE16@ IF 0 EXIT THEN
    _RTAPT-IH-A @ 36 + _RTAPT-BYTE-LE32@ _RTAPT-IH-ITEMS @ <> IF
        0 EXIT
    THEN
    _RTAPT-IH-A @ 18 + _RTAPT-BYTE-LE16@ 4 AND IF
        _RTAPT-IH-A @ 44 + _RTAPT-BYTE-LE32@ 0= IF 0 EXIT THEN
    ELSE
        _RTAPT-IH-A @ 44 + _RTAPT-BYTE-LE32@ IF 0 EXIT THEN
    THEN
    48 _RTAPT-IH-SUM !
    _RTAPT-IH-A @ 20 + _RTAPT-BYTE-LE32@ DUP 0= IF DROP 0 EXIT THEN
        8 _RTAPT-IH-TERM? 0= IF 0 EXIT THEN
    _RTAPT-IH-ITEMS @ 32 _RTAPT-IH-TERM? 0= IF 0 EXIT THEN
    _RTAPT-IH-FIELDS @ 8 _RTAPT-IH-TERM? 0= IF 0 EXIT THEN
    _RTAPT-IH-UTF8 @ _RTAPT-IH-ADD? 0= IF 0 EXIT THEN
    _RTAPT-IH-RUNS @ 12 _RTAPT-IH-TERM? 0= IF 0 EXIT THEN
    _RTAPT-IH-SUM @ _RTAPT-IH-U @ = ;

\ What an item view's scalars alone show: the 56-byte smallest ITM1 body
\ and at least one field per item.
: _RTAPT-ITEM-VIEW-SHAPE?  ( content-u items fields -- flag )
    SWAP U< IF DROP 0 EXIT THEN 56 U< 0= ;

0x31434F44 CONSTANT _RTAPT-DOC1-TAG
1 CONSTANT _RTAPT-DOC1-VERSION

\ Canonical DOC1 (SEMANTIC-CONTENT-1) is a 32-byte header, 32 bytes per
\ block, 8 per container, the blocks' UTF-8, and 12 bytes per style run, so
\ a document's scalars alone fix its exact length: blocks are its items and
\ containers its fields.
: _RTAPT-DOC1-SHAPE?  ( content-u blocks containers utf8 runs -- flag )
    _RTAPT-IH-RUNS ! _RTAPT-IH-UTF8 ! _RTAPT-IH-FIELDS ! _RTAPT-IH-ITEMS !
    DUP 32 U< IF DROP 0 EXIT THEN
    32 _RTAPT-IH-SUM !
    _RTAPT-IH-ITEMS @ 32 _RTAPT-IH-TERM? 0= IF DROP 0 EXIT THEN
    _RTAPT-IH-FIELDS @ 8 _RTAPT-IH-TERM? 0= IF DROP 0 EXIT THEN
    _RTAPT-IH-UTF8 @ _RTAPT-IH-ADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-IH-RUNS @ 12 _RTAPT-IH-TERM? 0= IF DROP 0 EXIT THEN
    _RTAPT-IH-SUM @ = ;

\ A document's header names version 1 and the carried block count, and its
\ reserved fields are zero.
: _RTAPT-DOC1-HEADER?  ( a u blocks -- flag )
    _RTAPT-IH-ITEMS ! _RTAPT-IH-U ! _RTAPT-IH-A !
    _RTAPT-IH-U @ 32 U< IF 0 EXIT THEN
    _RTAPT-IH-A @ _RTAPT-BYTE-LE32@ _RTAPT-DOC1-TAG <> IF 0 EXIT THEN
    _RTAPT-IH-A @ 4 + _RTAPT-BYTE-LE16@ _RTAPT-DOC1-VERSION <> IF
        0 EXIT
    THEN
    _RTAPT-IH-A @ 6 + _RTAPT-BYTE-LE16@ IF 0 EXIT THEN
    _RTAPT-IH-A @ 18 + _RTAPT-BYTE-LE16@ IF 0 EXIT THEN
    _RTAPT-IH-A @ 28 + _RTAPT-BYTE-LE32@ IF 0 EXIT THEN
    _RTAPT-IH-A @ 20 + _RTAPT-BYTE-LE32@ _RTAPT-IH-ITEMS @ = ;

: _RTAPT-CONTROL-COPY-CONTENT-A  ( control-copy -- content-a )
    DUP _RTAPT-CD.TEXT
    OVER _RTAPT-CD.LABEL-U @ +
    OVER _RTAPT-CD.SHORTCUT-U @ + NIP ;

\ Feature discovery is deliberately separate from canonical STX1 validation.
\ Only concrete borrowed/owned CONTROL content is visited; aggregate-only
\ preflight has no item authority and cannot discover roles.  The bounded
\ stack-only walker neither copies bytes nor updates quota/publication state.
: _RTAPT-GRID-CONTENT-STATUS  ( a u kind features -- status )
    >R
    DUP RTAPT-CONTROL-TEXT-GRID =
    OVER RTAPT-CONTROL-TEXT-AREA = OR 0= IF
        DROP 2DROP R> DROP RTAPT-S-OK EXIT
    THEN
    >R STX1R-ROLES? 0= IF
        DROP R> DROP R> DROP RTAPT-S-INVALID EXIT
    THEN
    IF
        R> RTAPT-CONTROL-TEXT-GRID <> IF
            R> DROP RTAPT-S-INVALID EXIT
        THEN
        R> RTAPT-F-GRID-CELLS AND IF RTAPT-S-OK
        ELSE RTAPT-S-UNSUPPORTED THEN
    ELSE
        R> DROP R> DROP RTAPT-S-OK
    THEN ;

\ Locate a copied content span only after proving the complete declared
\ payload fits COPY-U.  This is also used by replay, where a malformed tail
\ must not turn a capability check into a read outside the owned copy.
: _RTAPT-CONTROL-COPY-CONTENT-SPAN?
    ( copy copy-u -- content-a content-u kind valid? )
    DUP _RTAPT-CONTROL-COPY-FIXED U< 2 PICK 0= OR IF
        2DROP 0 0 0 0 EXIT
    THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 0 0 0 EXIT THEN
    OVER >R
    R@ _RTAPT-CD.LABEL-U @ _RTAPT-U32? 0=
    R@ _RTAPT-CD.SHORTCUT-U @ _RTAPT-U32? 0= OR
    R@ _RTAPT-CD.CONTENT-U @ _RTAPT-U32? 0= OR IF
        2DROP R> DROP 0 0 0 0 EXIT
    THEN
    R@ _RTAPT-CD.LABEL-U @ R@ _RTAPT-CD.SHORTCUT-U @ +
    DUP R@ _RTAPT-CD.CONTENT-U @ +
        _RTAPT-CONTROL-COPY-FIXED + 2 PICK U> IF
        2DROP DROP R> DROP 0 0 0 0 EXIT
    THEN
    NIP SWAP _RTAPT-CD.TEXT +
    R@ _RTAPT-CD.CONTENT-U @ R> _RTAPT-CD.KIND @ -1 ;

: _RTAPT-CONTROL-COPY-GRID-STATUS  ( copy copy-u features -- status )
    >R _RTAPT-CONTROL-COPY-CONTENT-SPAN? 0= IF
        2DROP DROP R> DROP RTAPT-S-INVALID EXIT
    THEN
    R> _RTAPT-GRID-CONTENT-STATUS ;

\ FDC1's framing: the 96-byte header and 16 bytes for each choice, or for a
\ TEXT field's edit record, then the UTF-8.  Only the header names the
\ kind, so the exact validation that follows it pins which.
: _RTAPT-FIELD-SHAPE?  ( content-u items utf8 -- flag )
    2DUP SWAP 16 * 96 + + 3 PICK = IF 2DROP DROP -1 EXIT THEN
    SWAP IF 2DROP 0 EXIT THEN
    112 + = ;

\ DLG1's framing: the 56-byte header, then the message's UTF-8, and
\ optional scroll / line-look trailers when the message is non-empty
\ (exact length proved by DLG1-VALIDATE).  A dialog carries no items.
: _RTAPT-DIALOG-SHAPE?  ( content-u items utf8 -- flag )
    SWAP IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP DLG1-HEADER-SIZE = EXIT THEN
    DLG1-HEADER-SIZE + U< 0= ;

\ BTN1 is exactly eight bytes, with no items or text.
: _RTAPT-BUTTON-SHAPE?  ( content-u items utf8 -- flag )
    OR IF DROP 0 EXIT THEN BTN1-SIZE = ;

\ Called only after the complete owned span and lengths are proved.
: _RTAPT-CONTROL-COPY-FIELD? ( copy -- flag )
    >R
    R@ _RTAPT-CONTROL-COPY-CONTENT-A R@ _RTAPT-CD.CONTENT-U @
    R@ _RTAPT-CD.LABEL-U @ DUP IF R@ _RTAPT-CD.TEXT SWAP ELSE DROP 0 0 THEN
    R@ _RTAPT-CD.COLS @ R@ _RTAPT-CD.ROWS @
        FDC1-VALIDATE 0= IF 2DROP R> DROP 0 EXIT THEN
    R@ _RTAPT-CD.CONTENT-UTF8 @ =
    SWAP R> _RTAPT-CD.CONTENT-ITEMS @ = AND ;

: _RTAPT-CONTROL-COPY-DIALOG? ( copy -- flag )
    >R
    R@ _RTAPT-CONTROL-COPY-CONTENT-A R@ _RTAPT-CD.CONTENT-U @
    R@ _RTAPT-CD.LABEL-U @ DUP IF R@ _RTAPT-CD.TEXT SWAP ELSE DROP 0 0 THEN
    R@ _RTAPT-CD.COLS @ R@ _RTAPT-CD.ROWS @
        DLG1-VALIDATE 0= IF DROP R> DROP 0 EXIT THEN
    R@ _RTAPT-CD.CONTENT-UTF8 @ =
    R> _RTAPT-CD.CONTENT-ITEMS @ 0= AND ;

: _RTAPT-CONTROL-COPY-BUTTON? ( copy -- flag )
    DUP _RTAPT-CONTROL-COPY-CONTENT-A SWAP _RTAPT-CD.CONTENT-U @ BTN1-VALIDATE ;

\ FIELD is independent of collections. This gate reads only bounded framing.
: _RTAPT-CONTROL-COPY-CONTENT-STATUS ( copy copy-u features -- status )
    >R OVER >R _RTAPT-CONTROL-COPY-CONTENT-SPAN? 0= IF
        2DROP DROP R> DROP R> DROP RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-CONTROL-TASKBAR-KIND? IF
        DROP 2DROP R> _RTAPT-CD.ROWS @ 1 >
        R> DUP RTAPT-F-TASKBARS AND 0= IF 2DROP RTAPT-S-UNSUPPORTED EXIT THEN
        SWAP IF RTAPT-F-LAYOUT-METRICS AND 0<> ELSE DROP -1 THEN
        IF RTAPT-S-OK ELSE RTAPT-S-UNSUPPORTED THEN EXIT
    THEN
    R> DROP
    DUP RTAPT-CONTROL-FIELD = IF
        DROP 2DROP R> RTAPT-F-FIELDS AND IF RTAPT-S-OK
        ELSE RTAPT-S-UNSUPPORTED THEN EXIT
    THEN
    DUP _RTAPT-DIALOG-KIND? IF
        DROP 2DROP R> RTAPT-F-DIALOGS AND IF RTAPT-S-OK
        ELSE RTAPT-S-UNSUPPORTED THEN EXIT
    THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF
        DROP 2DROP R> RTAPT-F-CONTROL-DOCUMENTS AND IF RTAPT-S-OK
        ELSE RTAPT-S-UNSUPPORTED THEN EXIT
    THEN
    R> _RTAPT-GRID-CONTENT-STATUS ;

: _RTAPT-CONTROL-COPY-CONTENT-HEADER?  ( control-copy -- flag )
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-FIELD = IF
        DUP _RTAPT-CD.CONTENT-U @ 96 U< IF DROP 0 EXIT THEN
        DUP _RTAPT-CONTROL-COPY-CONTENT-A
        DUP _FDC1-LE32@ 0x31434446 <> IF 2DROP 0 EXIT THEN
        DUP 4 + _FDC1-LE16@ 1 <> IF 2DROP 0 EXIT THEN
        DUP 6 + _FDC1-LE16@ DUP 1 U< SWAP 3 U> OR IF 2DROP 0 EXIT THEN
        DUP 8 + _FDC1-LE64@ 0= IF 2DROP 0 EXIT THEN
        \ Only TEXT carries the 16-byte edit record.
        DUP 6 + _FDC1-LE16@ 3 = IF
            OVER _RTAPT-CD.CONTENT-U @
            2 PICK _RTAPT-CD.CONTENT-UTF8 @ 112 + <> IF 2DROP 0 EXIT THEN
        ELSE
            OVER _RTAPT-CD.CONTENT-U @
            2 PICK _RTAPT-CD.CONTENT-ITEMS @ 16 * 96 +
            3 PICK _RTAPT-CD.CONTENT-UTF8 @ + <> IF 2DROP 0 EXIT THEN
        THEN
        88 + _FDC1-LE32@ SWAP _RTAPT-CD.CONTENT-ITEMS @ = EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-DIALOG = IF
        DUP _RTAPT-CD.CONTENT-U @ DLG1-HEADER-SIZE U< IF DROP 0 EXIT THEN
        DUP _RTAPT-CONTROL-COPY-CONTENT-A
        DUP _FDC1-LE32@ DLG1-TAG <> IF 2DROP 0 EXIT THEN
        DUP 4 + _FDC1-LE16@ 1 <> IF 2DROP 0 EXIT THEN
        20 + _FDC1-LE32@ SWAP _RTAPT-CD.CONTENT-UTF8 @ = EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-CONTROL-COPY-BUTTON? EXIT
    THEN
    DUP _RTAPT-CD.CONTENT-U @ 0= IF DROP -1 EXIT THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-DOCUMENT = IF
        DUP _RTAPT-CONTROL-COPY-CONTENT-A OVER _RTAPT-CD.CONTENT-U @
        ROT _RTAPT-CD.CONTENT-ITEMS @ _RTAPT-DOC1-HEADER? EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-ITEM-VIEW = IF
        DUP _RTAPT-CONTROL-COPY-CONTENT-A OVER _RTAPT-CD.CONTENT-U @
        2 PICK _RTAPT-CD.CONTENT-ITEMS @
        3 PICK _RTAPT-CD.CONTENT-FIELDS @
        4 PICK _RTAPT-CD.CONTENT-UTF8 @
        5 PICK _RTAPT-CD.CONTENT-RUNS @
            _RTAPT-ITM1-HEADER? NIP EXIT
    THEN
    DUP _RTAPT-CD.CONTENT-U @ >R
    DUP _RTAPT-CONTROL-COPY-CONTENT-A
    SWAP _RTAPT-CD.CONTENT-ITEMS @ R> SWAP _RTAPT-STX1-HEADER? ;

\ A copy's content scalars.  STX1's length follows from them; ITM1's also
\ needs the header's column count, which the header check reads once the
\ copy's extent is proved.
: _RTAPT-CONTROL-CONTENT-META?  ( control-copy -- flag )
    DUP _RTAPT-CD.CONTENT-U @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-ITEMS @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-RUNS @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-FIELDS @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-U @ 0= IF
        DUP _RTAPT-CD.CONTENT-ITEMS @
        OVER _RTAPT-CD.CONTENT-UTF8 @ OR
        OVER _RTAPT-CD.CONTENT-RUNS @ OR
        SWAP _RTAPT-CD.CONTENT-FIELDS @ OR 0= EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-FIELD = IF
        DUP _RTAPT-CD.CONTENT-RUNS @ OVER _RTAPT-CD.CONTENT-FIELDS @ OR IF
            DROP 0 EXIT
        THEN
        DUP _RTAPT-CD.CONTENT-U @ OVER _RTAPT-CD.CONTENT-ITEMS @
        ROT _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-FIELD-SHAPE? EXIT
    THEN
    DUP _RTAPT-CD.KIND @ _RTAPT-DIALOG-KIND? IF
        DUP _RTAPT-CD.CONTENT-RUNS @ OVER _RTAPT-CD.CONTENT-FIELDS @ OR IF
            DROP 0 EXIT
        THEN
        >R R@ _RTAPT-CD.CONTENT-U @ R@ _RTAPT-CD.CONTENT-ITEMS @
        R@ _RTAPT-CD.CONTENT-UTF8 @
        R> _RTAPT-CD.KIND @ RTAPT-CONTROL-DIALOG = IF
            _RTAPT-DIALOG-SHAPE?
        ELSE _RTAPT-BUTTON-SHAPE? THEN EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-ITEM-VIEW = IF
        DUP _RTAPT-CD.CONTENT-U @ OVER _RTAPT-CD.CONTENT-ITEMS @
        ROT _RTAPT-CD.CONTENT-FIELDS @ _RTAPT-ITEM-VIEW-SHAPE? EXIT
    THEN
    DUP _RTAPT-CD.KIND @ RTAPT-CONTROL-DOCUMENT = IF
        DUP _RTAPT-CD.CONTENT-U @ OVER _RTAPT-CD.CONTENT-ITEMS @
        2 PICK _RTAPT-CD.CONTENT-FIELDS @ 3 PICK _RTAPT-CD.CONTENT-UTF8 @
        4 PICK _RTAPT-CD.CONTENT-RUNS @ _RTAPT-DOC1-SHAPE? NIP EXIT
    THEN
    DUP _RTAPT-CD.CONTENT-FIELDS @ IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-U @ 72 U< IF DROP 0 EXIT THEN
    DUP _RTAPT-CD.CONTENT-ITEMS @
    OVER _RTAPT-CD.CONTENT-UTF8 @
    2 PICK _RTAPT-CD.CONTENT-RUNS @
        _RTAPT-STX1-BYTES? 0= IF 2DROP 0 EXIT THEN
    SWAP _RTAPT-CD.CONTENT-U @ = ;

: _RTAPT-OP-NTH  ( index engine -- op-record )
    _RTAPT-E.OPS-A @ SWAP RTAPT-OP-SIZE * + ;

VARIABLE _RTAPT-BV-E
VARIABLE _RTAPT-BV-STATE
VARIABLE _RTAPT-BV-OFF
VARIABLE _RTAPT-BV-NEXT
VARIABLE _RTAPT-BV-RET
VARIABLE _RTAPT-BV-P
VARIABLE _RTAPT-BV-COPY
VARIABLE _RTAPT-BV-COPY-U
VARIABLE _RTAPT-BV-FRAME
VARIABLE _RTAPT-BV-RAW-U
VARIABLE _RTAPT-BV-TEXT-U

VARIABLE _RTAPT-DRO-P
VARIABLE _RTAPT-DRO-I
VARIABLE _RTAPT-DRO-E

: _RTAPT-DEFINITION-REGION-OP-FINISH  ( flag -- flag )
    0 _RTAPT-DRO-P ! 0 _RTAPT-DRO-I ! 0 _RTAPT-DRO-E ! ;

\ Only a DELTA glyph definition may refer to an already active region
\ without a captured REGION-DEFINE.  Semantic publication separately proves
\ that active-region authority; all other definition backlinks stay exact.
\ Cheap framing only; publication separately proves samples, dependencies and
\ owner ledgers before any bytes are emitted.
VARIABLE _RTAPT-SF-K
VARIABLE _RTAPT-SF-A
VARIABLE _RTAPT-SF-U
: _RTAPT-SERIES-COPY-FRAME-BODY? ( -- frame flag )
    _RTAPT-SF-U @ 48 U< IF 0 0 EXIT THEN
    _RTAPT-SF-K @ _RTAPT-OP-SERIES-DEFINE = IF
        80 _RTAPT-SF-U @ 48 = EXIT
    THEN
    _RTAPT-SF-K @ _RTAPT-SERIES-SAMPLE-OP? 0= IF 0 0 EXIT THEN
    _RTAPT-SF-A @ 24 + @ 1 U> IF 0 0 EXIT THEN
    _RTAPT-SF-A @ 40 + @ DUP 0= OVER _RTAPT-U32? 0= OR IF DROP 0 0 EXIT THEN
    _RTAPT-SF-A @ 24 + @ IF 8 ELSE 16 THEN _RTAPT-UMUL? 0= IF DROP 0 0 EXIT THEN
    48 _RTAPT-UADD? 0= IF DROP 0 0 EXIT THEN
    _RTAPT-SF-U @ <> IF 0 0 EXIT THEN
    _RTAPT-SF-U @ 32 _RTAPT-UADD? ;
: _RTAPT-SERIES-COPY-FRAME? ( kind copy bytes -- frame flag )
    _RTAPT-SF-U ! _RTAPT-SF-A ! _RTAPT-SF-K !
    _RTAPT-SERIES-COPY-FRAME-BODY?
    0 _RTAPT-SF-U ! 0 _RTAPT-SF-A ! 0 _RTAPT-SF-K ! ;

: _RTAPT-PANE-COPY-FRAME? ( copy bytes -- frame flag )
    DUP RTAPT-PANE-SIZE U< IF 2DROP 0 0 EXIT THEN
    OVER _RTAPT-PANE.TITLE-A @ IF 2DROP 0 0 EXIT THEN
    OVER _RTAPT-PANE.TITLE-U @ DUP _RTAPT-U32? 0= IF DROP 2DROP 0 0 EXIT THEN
    DUP RTAPT-PANE-SIZE _RTAPT-UADD? 0= IF DROP DROP 2DROP 0 0 EXIT THEN
    _RTAPT-ALIGN8? 0= IF DROP DROP 2DROP 0 0 EXIT THEN
    2 PICK <> IF DROP 2DROP 0 0 EXIT THEN
    >R 2DROP R> _RTAPT-PANE-FRAME-FIXED _RTAPT-UADD? ;

: _RTAPT-DEFINITION-REGION-OP?  ( op index engine -- flag )
    _RTAPT-DRO-E ! _RTAPT-DRO-I ! _RTAPT-DRO-P !
    _RTAPT-DRO-P @ _RTAPT-P.KIND @ DUP
        _RTAPT-OP-GLYPH-RUN-DEFINE =
    OVER _RTAPT-OP-INSTRUMENT-DEFINE = OR
    OVER _RTAPT-OP-STATIC-DEFINE = OR
    OVER _RTAPT-OP-IMAGE-DEFINE = OR
    OVER _RTAPT-PANE-OP? OR
    SWAP _RTAPT-SERIES-SAMPLE-OP? OR IF
        _RTAPT-DRO-P @ _RTAPT-P.REGION-OP @ ?DUP IF
            1- _RTAPT-DRO-I @ U<
                _RTAPT-DEFINITION-REGION-OP-FINISH EXIT
        THEN
        _RTAPT-DRO-P @ _RTAPT-P.KIND @ _RTAPT-OP-GLYPH-RUN-DEFINE =
        _RTAPT-DRO-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA = AND
            _RTAPT-DEFINITION-REGION-OP-FINISH EXIT
    THEN
    _RTAPT-DRO-P @ _RTAPT-P.REGION-OP @ 0=
        _RTAPT-DEFINITION-REGION-OP-FINISH ;

: _RTAPT-CAPTURED-BANKS?  ( engine -- flag )
    DUP _RTAPT-BV-E !
    DUP _RTAPT-E.OP-COUNT @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OP-COUNT @ OVER _RTAPT-E.OP-CAP @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COPY-USED @ OVER _RTAPT-E.COPY-U @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ OVER _RTAPT-E.OP-COUNT @ U> IF DROP 0 EXIT THEN
    DROP
    0 _RTAPT-BV-OFF ! 0 _RTAPT-BV-RET !
    _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        \ Store the loop-local record outright.  Every read below reloads it,
        \ because retaining it leaks one pointer per captured operation.
        I _RTAPT-BV-E @ _RTAPT-OP-NTH _RTAPT-BV-P !
        _RTAPT-BV-P @ _RTAPT-P.OWNER-SLOT @
            _RTAPT-BV-E @ _RTAPT-E.OWNER-CAP @ U< 0= IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-BV-P @ I _RTAPT-BV-E @
            _RTAPT-DEFINITION-REGION-OP? 0= IF
            0 UNLOOP EXIT
        THEN
        _RTAPT-BV-P @ _RTAPT-P.COPY-OFF @ _RTAPT-BV-OFF @ <>
            IF 0 UNLOOP EXIT THEN
        _RTAPT-BV-P @ _RTAPT-P.COPY-U @ DUP 0= IF
            DROP 0 UNLOOP EXIT
        THEN _RTAPT-BV-COPY-U !
        _RTAPT-BV-OFF @ _RTAPT-BV-COPY-U @ _RTAPT-UADD?
            0= IF DROP 0 UNLOOP EXIT THEN DUP _RTAPT-BV-NEXT !
        _RTAPT-BV-E @ _RTAPT-E.COPY-USED @ U> IF 0 UNLOOP EXIT THEN
        _RTAPT-BV-NEXT @ _RTAPT-BV-E @ _RTAPT-E.COPY-U @ U>
            IF 0 UNLOOP EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.COPY-A @ _RTAPT-BV-OFF @ +
            _RTAPT-BV-COPY !
        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-DROP-OP? IF
            _RTAPT-BV-COPY-U @ _RTAPT-DROP-COPY-SIZE <>
                IF 0 UNLOOP EXIT THEN
            _RTAPT-DROP-FRAME-BYTES _RTAPT-BV-FRAME !
        ELSE
        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-IMAGE-OP? IF
            _RTAPT-BV-COPY-U @ RTAPT-IMAGE-SIZE <> IF 0 UNLOOP EXIT THEN
            _RTAPT-IMAGE-FRAME-BYTES _RTAPT-BV-FRAME !
        ELSE
        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-PANE-OP? IF
            _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @ _RTAPT-PANE-COPY-FRAME? 0= IF
                DROP 0 UNLOOP EXIT
            THEN _RTAPT-BV-FRAME !
        ELSE
        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-SERIES-OP? IF
            _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @
                _RTAPT-SERIES-COPY-FRAME? 0= IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-BV-FRAME !
        ELSE
        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
            _RTAPT-BV-COPY-U @ _RTAPT-REGION-DEFINE-COPY-SIZE <>
                IF 0 UNLOOP EXIT THEN
            _RTAPT-REGION-DEFINE-FRAME-BYTES _RTAPT-BV-FRAME !
        ELSE
            _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-GLYPH-RUN-OP? IF
                _RTAPT-BV-COPY-U @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED U<
                    IF 0 UNLOOP EXIT THEN
                _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @ _RTAPT-U32? 0=
                    IF 0 UNLOOP EXIT THEN
                _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @
                    _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED _RTAPT-UADD? 0= IF
                    DROP 0 UNLOOP EXIT
                THEN DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF
                    DROP 0 UNLOOP EXIT
                THEN _RTAPT-BV-COPY-U @ <> IF 0 UNLOOP EXIT THEN
                _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
                _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
                    _RTAPT-ZERO-SPAN? 0= IF 0 UNLOOP EXIT THEN
                _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @
                    _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED _RTAPT-UADD? 0= IF
                    DROP 0 UNLOOP EXIT
                THEN _RTAPT-BV-FRAME !
            ELSE
                _RTAPT-BV-P @ _RTAPT-P.KIND @
                    _RTAPT-CONTROL-WRITE-OP? IF
                    _RTAPT-BV-COPY-U @ _RTAPT-CONTROL-COPY-FIXED U<
                        IF 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @ _RTAPT-CD.LABEL-U @ _RTAPT-U32? 0=
                    _RTAPT-BV-COPY @ _RTAPT-CD.SHORTCUT-U @
                        _RTAPT-U32? 0= OR IF 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-U @ _RTAPT-U32? 0=
                    _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-ITEMS @
                        _RTAPT-U32? 0= OR
                    _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-UTF8 @
                        _RTAPT-U32? 0= OR IF 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @ _RTAPT-CONTROL-CONTENT-META? 0= IF
                        0 UNLOOP EXIT
                    THEN
                    _RTAPT-BV-COPY @ _RTAPT-CD.LABEL-U @
                    _RTAPT-BV-COPY @ _RTAPT-CD.SHORTCUT-U @
                        _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-U @
                        _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    DUP _RTAPT-BV-TEXT-U !
                    _RTAPT-CONTROL-COPY-FIXED _RTAPT-UADD? 0= IF
                        DROP 0 UNLOOP EXIT
                    THEN DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF
                        DROP 0 UNLOOP EXIT
                    THEN _RTAPT-BV-COPY-U @ <> IF 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
                    _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
                        _RTAPT-ZERO-SPAN? 0= IF 0 UNLOOP EXIT THEN
                    _RTAPT-BV-COPY @
                        _RTAPT-CONTROL-COPY-CONTENT-HEADER? 0= IF
                        0 UNLOOP EXIT
                    THEN
                    _RTAPT-BV-TEXT-U @ _RTAPT-CONTROL-FRAME-FIXED
                        _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-BV-FRAME !
                ELSE
                    _RTAPT-BV-P @ _RTAPT-P.KIND @
                        _RTAPT-INSTRUMENT-OP? IF
                        _RTAPT-BV-COPY-U @ _RTAPT-INSTRUMENT-COPY-FIXED U<
                            IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-A @ IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-U32? 0= IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @
                            _RTAPT-U32? 0= IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.RESERVED @ IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.ROOT-HEIGHT @
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.ROOT-WIDTH @ OR IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-INSTRUMENT-COPY-FIXED _RTAPT-UADD? 0= IF
                            DROP 0 UNLOOP EXIT
                        THEN DUP _RTAPT-BV-RAW-U !
                        _RTAPT-ALIGN8? 0= IF DROP 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY-U @ <> IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
                        _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
                            _RTAPT-ZERO-SPAN? 0= IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.KIND @ DUP
                            RTAPT-INSTRUMENT-READOUT = IF
                            DROP _RTAPT-BV-COPY @
                                _RTAPT-INSTRUMENT.UNIT-U @
                                _RTAPT-READOUT-FRAME-FIXED _RTAPT-UADD? 0= IF
                                DROP 0 UNLOOP EXIT
                            THEN _RTAPT-BV-FRAME !
                        ELSE DUP RTAPT-INSTRUMENT-METER = IF
                            DROP _RTAPT-BV-COPY @
                                _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-BV-COPY @
                                _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF
                                0 UNLOOP EXIT
                            THEN _RTAPT-METER-FRAME-BYTES _RTAPT-BV-FRAME !
                        ELSE DUP RTAPT-INSTRUMENT-WAVEFORM = IF
                            DROP _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @ 0= IF 0 UNLOOP EXIT THEN
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 UNLOOP EXIT THEN
                            152 _RTAPT-BV-FRAME !
                        ELSE DUP RTAPT-INSTRUMENT-PLOT = IF
                            DROP _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @ 0= IF 0 UNLOOP EXIT THEN
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 UNLOOP EXIT THEN
                            _RTAPT-PLOT-FRAME-BYTES _RTAPT-BV-FRAME !
                        ELSE DUP RTAPT-INSTRUMENT-POLYLINE = IF
                            DROP _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ IF 0 UNLOOP EXIT THEN
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                                _RTAPT-POLYLINE-FRAME? 0= IF 0 UNLOOP EXIT THEN
                            _RTAPT-BV-FRAME !
                        ELSE RTAPT-INSTRUMENT-STATUS <> IF
                            0 UNLOOP EXIT
                        THEN
                            _RTAPT-BV-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
                            _RTAPT-BV-COPY @
                                _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF
                                0 UNLOOP EXIT
                            THEN _RTAPT-STATUS-FRAME-BYTES _RTAPT-BV-FRAME !
                        THEN THEN THEN THEN THEN
                    ELSE
                        _RTAPT-BV-P @ _RTAPT-P.KIND @ _RTAPT-STATIC-OP? 0= IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY-U @ _RTAPT-STATIC-COPY-FIXED U< IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.LABEL-U @ _RTAPT-U32? 0=
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.VALUE-U @ _RTAPT-U32? 0= OR IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.LABEL-U @
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.VALUE-U @
                            _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                        DUP _RTAPT-BV-TEXT-U ! _RTAPT-STATIC-COPY-FIXED
                            _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                        DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF
                            DROP 0 UNLOOP EXIT
                        THEN _RTAPT-BV-COPY-U @ <> IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.LABEL-A @
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.VALUE-A @ OR IF
                            0 UNLOOP EXIT
                        THEN
                        _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
                        _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
                            _RTAPT-ZERO-SPAN? 0= IF 0 UNLOOP EXIT THEN
                        _RTAPT-BV-COPY @ _RTAPT-STATIC.KIND @
                        DUP RTAPT-STATIC-STATUS-FIELD = IF
                            DROP _RTAPT-BV-TEXT-U @ _RTAPT-STATIC-FRAME-FIXED
                                _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                        ELSE
                            _RTAPT-BV-TEXT-U @ IF DROP 0 UNLOOP EXIT THEN
                            DUP RTAPT-STATIC-SCROLLBAR = IF
                                DROP _RTAPT-SCROLLBAR-FRAME-BYTES
                            ELSE RTAPT-STATIC-DIVIDER = IF
                                _RTAPT-DIVIDER-FRAME-BYTES
                            ELSE 0 UNLOOP EXIT THEN THEN
                        THEN
                        _RTAPT-BV-FRAME !
                    THEN
                THEN
            THEN
        THEN
        THEN
        THEN
        THEN
        THEN
        _RTAPT-BV-NEXT @ _RTAPT-BV-OFF !
        _RTAPT-BV-RET @ _RTAPT-BV-FRAME @ _RTAPT-UADD?
            0= IF DROP 0 UNLOOP EXIT THEN _RTAPT-BV-RET !
    LOOP
    _RTAPT-BV-OFF @ _RTAPT-BV-E @ _RTAPT-E.COPY-USED @ =
    _RTAPT-BV-RET @ _RTAPT-BV-E @ _RTAPT-E.RET-BYTES @ = AND ;

: _RTAPT-MODE?  ( mode -- flag )
    DUP PT-RET-DELTA U< IF DROP 0 EXIT THEN
    PT-RET-LAYOUT-CONTINUE U> 0= ;

: _RTAPT-DISPOSITION?  ( disposition -- flag )
    DUP PT-COMMIT = SWAP PT-COMMIT-AND-REVEAL = OR ;

: _RTAPT-MODE-DISPOSITION?  ( mode disposition -- flag )
    DUP PT-COMMIT = IF 2DROP -1 EXIT THEN
    PT-COMMIT-AND-REVEAL <> IF DROP 0 EXIT THEN
    DUP PT-RET-REPLACE-CONTINUE =
    SWAP PT-RET-LAYOUT-CONTINUE = OR ;

: _RTAPT-CELL-MODE?  ( mode -- flag )
    DUP PT-CELL-DELTA = SWAP PT-CELL-REPLACE = OR ;

VARIABLE _RTAPT-CV-COLS
VARIABLE _RTAPT-CV-ROWS
VARIABLE _RTAPT-CV-SPANS
VARIABLE _RTAPT-CV-CELLS
VARIABLE _RTAPT-CV-MODE
VARIABLE _RTAPT-CV-MAX

: _RTAPT-CELL-COUNTS?  ( cols rows spans cells cell-mode -- flag )
    _RTAPT-CV-MODE ! _RTAPT-CV-CELLS ! _RTAPT-CV-SPANS !
    _RTAPT-CV-ROWS ! _RTAPT-CV-COLS !
    _RTAPT-CV-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-CV-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-CV-SPANS @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-CV-CELLS @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-CV-MODE @ PT-CELL-NONE = IF
        _RTAPT-CV-SPANS @ 0= _RTAPT-CV-CELLS @ 0= AND EXIT
    THEN
    _RTAPT-CV-MODE @ _RTAPT-CELL-MODE? 0= IF 0 EXIT THEN
    _RTAPT-CV-COLS @ _RTAPT-CV-ROWS @ _RTAPT-UMUL? 0= IF
        DROP 0 EXIT
    THEN DUP _RTAPT-CV-MAX !
    _RTAPT-CV-CELLS @ U< IF 0 EXIT THEN
    _RTAPT-CV-MODE @ PT-CELL-REPLACE = IF
        _RTAPT-CV-SPANS @ _RTAPT-CV-ROWS @ =
        _RTAPT-CV-CELLS @ _RTAPT-CV-MAX @ = AND EXIT
    THEN
    _RTAPT-CV-SPANS @ 0= IF _RTAPT-CV-CELLS @ 0= EXIT THEN
    _RTAPT-CV-CELLS @ _RTAPT-CV-SPANS @ U< IF 0 EXIT THEN
    _RTAPT-CV-SPANS @ _RTAPT-CV-COLS @ _RTAPT-UMUL? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-CV-CELLS @ U< 0= ;

: _RTAPT-ZERO-CELL-GEOMETRY?  ( engine -- flag )
    DUP _RTAPT-E.COLS @ 0=
    OVER _RTAPT-E.ROWS @ 0= AND
    OVER _RTAPT-E.CELL-SPANS @ 0= AND
    OVER _RTAPT-E.CELLS @ 0= AND
    SWAP _RTAPT-E.CELL-MODE @ PT-CELL-NONE = AND ;

: _RTAPT-UPDATE-COHERENT?  ( engine -- flag )
    DUP _RTAPT-BV-E ! _RTAPT-E.UPDATE-STATE @ DUP _RTAPT-BV-STATE !
    RTAPT-UPDATE-AWAITING U> IF 0 EXIT THEN
    _RTAPT-BV-E @ _RTAPT-CAPTURED-BANKS? 0= IF 0 EXIT THEN
    _RTAPT-BV-STATE @ RTAPT-UPDATE-IDLE = IF
        _RTAPT-BV-E @ _RTAPT-E.COUPLING @ RTAPT-COUPLING-NONE =
        _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0= AND
        _RTAPT-BV-E @ _RTAPT-E.COPY-USED @ 0= AND
        _RTAPT-BV-E @ _RTAPT-E.RET-BYTES @ 0= AND
        _RTAPT-BV-E @ _RTAPT-E.SEND-INDEX @ 0= AND
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ PT-RET-NONE = AND
        _RTAPT-BV-E @ _RTAPT-E.DISPOSITION @ PT-COMMIT = AND
        _RTAPT-BV-E @ _RTAPT-ZERO-CELL-GEOMETRY? AND EXIT
    THEN
    _RTAPT-BV-STATE @ DUP RTAPT-UPDATE-CAPTURING =
    SWAP RTAPT-UPDATE-SEALED = OR IF
        _RTAPT-BV-E @ _RTAPT-E.COUPLING @ RTAPT-COUPLING-NONE <>
            IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @
        _RTAPT-BV-E @ _RTAPT-E.DISPOSITION @
            _RTAPT-MODE-DISPOSITION? 0=
            IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.SEND-INDEX @ IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-ZERO-CELL-GEOMETRY? 0= IF 0 EXIT THEN
        _RTAPT-BV-STATE @ RTAPT-UPDATE-SEALED = IF
            _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
            _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0= AND IF 0 EXIT THEN
        THEN
        -1 EXIT
    THEN
    _RTAPT-BV-E @ _RTAPT-E.COLS @
    _RTAPT-BV-E @ _RTAPT-E.ROWS @
    _RTAPT-BV-E @ _RTAPT-E.CELL-SPANS @
    _RTAPT-BV-E @ _RTAPT-E.CELLS @
    _RTAPT-BV-E @ _RTAPT-E.CELL-MODE @ _RTAPT-CELL-COUNTS? 0=
        IF 0 EXIT THEN
    _RTAPT-BV-E @ _RTAPT-E.COUPLING @ RTAPT-COUPLING-CELL = IF
        _RTAPT-BV-E @ _RTAPT-E.CELL-MODE @ _RTAPT-CELL-MODE? 0=
            IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ PT-RET-NONE = IF
            _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0<> IF 0 EXIT THEN
            _RTAPT-BV-E @ _RTAPT-E.COPY-USED @
            _RTAPT-BV-E @ _RTAPT-E.RET-BYTES @ OR IF 0 EXIT THEN
            _RTAPT-BV-E @ _RTAPT-E.DISPOSITION @ PT-COMMIT <>
                IF 0 EXIT THEN
        ELSE
            _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0=
                IF 0 EXIT THEN
            _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
            _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0= AND IF 0 EXIT THEN
            _RTAPT-BV-E @ _RTAPT-E.RET-MODE @
            _RTAPT-BV-E @ _RTAPT-E.DISPOSITION @
                _RTAPT-MODE-DISPOSITION? 0=
                IF 0 EXIT THEN
        THEN
    ELSE
        _RTAPT-BV-E @ _RTAPT-E.COUPLING @ RTAPT-COUPLING-RETAINED <>
            IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.CELL-MODE @ PT-CELL-NONE <>
        _RTAPT-BV-E @ _RTAPT-E.CELL-SPANS @ OR
        _RTAPT-BV-E @ _RTAPT-E.CELLS @ OR IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
        _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ 0= AND IF 0 EXIT THEN
        _RTAPT-BV-E @ _RTAPT-E.RET-MODE @
        _RTAPT-BV-E @ _RTAPT-E.DISPOSITION @
            _RTAPT-MODE-DISPOSITION? 0=
            IF 0 EXIT THEN
    THEN
    _RTAPT-BV-STATE @ RTAPT-UPDATE-AWAITING = IF
        _RTAPT-BV-E @ _RTAPT-E.SEND-INDEX @
        _RTAPT-BV-E @ _RTAPT-E.OP-COUNT @ <> IF 0 EXIT THEN
    THEN
    -1 ;

VARIABLE _RTAPT-LV-E
VARIABLE _RTAPT-LV-PENDING
VARIABLE _RTAPT-LV-O
VARIABLE _RTAPT-LV-ACTIVE-SHARED
VARIABLE _RTAPT-LV-HIDDEN-SHARED
VARIABLE _RTAPT-LV-PENDING-SHARED
VARIABLE _RTAPT-LV-AUDIT
VARIABLE _RTAPT-LV-AUDIT-OPS
VARIABLE _RTAPT-AUDIT-SCRATCH-DIRTY

VARIABLE _RTAPT-TB-ACTIVE
VARIABLE _RTAPT-TB-HIDDEN
VARIABLE _RTAPT-TB-PENDING
VARIABLE _RTAPT-TB-QUOTA
VARIABLE _RTAPT-TB-E

: _RTAPT-TARGET-BASE  ( active hidden engine -- count )
    _RTAPT-TB-E ! _RTAPT-TB-HIDDEN ! _RTAPT-TB-ACTIVE !
    _RTAPT-TB-E @ _RTAPT-E.RET-MODE @ DUP PT-RET-DELTA =
    OVER PT-RET-LAYOUT-START = OR IF
        DROP _RTAPT-TB-ACTIVE @ EXIT
    THEN
    PT-RET-REPLACE-START = IF 0 EXIT THEN
    _RTAPT-TB-HIDDEN @ ;

: _RTAPT-TARGET-COUNT?  ( active hidden pending quota engine -- flag )
    _RTAPT-TB-E ! _RTAPT-TB-QUOTA ! _RTAPT-TB-PENDING !
    _RTAPT-TB-HIDDEN ! _RTAPT-TB-ACTIVE !
    _RTAPT-TB-ACTIVE @ _RTAPT-TB-QUOTA @ U>
    _RTAPT-TB-HIDDEN @ _RTAPT-TB-QUOTA @ U> OR
    _RTAPT-TB-PENDING @ _RTAPT-TB-QUOTA @ U> OR IF 0 EXIT THEN
    _RTAPT-TB-ACTIVE @ _RTAPT-TB-HIDDEN @ _RTAPT-TB-E @
        _RTAPT-TARGET-BASE
    _RTAPT-TB-PENDING @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-TB-QUOTA @ U> 0= ;

VARIABLE _RTAPT-LH-HIGH
VARIABLE _RTAPT-LH-PENDING
VARIABLE _RTAPT-LH-PENDING-HIGH

: _RTAPT-PENDING-HIGH?  ( high pending pending-high -- flag )
    _RTAPT-LH-PENDING-HIGH ! _RTAPT-LH-PENDING ! _RTAPT-LH-HIGH !
    _RTAPT-LH-PENDING @ 0= IF _RTAPT-LH-PENDING-HIGH @ 0= EXIT THEN
    _RTAPT-LH-PENDING-HIGH @ _RTAPT-LH-HIGH @ U> ;

: _RTAPT-OWNER-AUDIT-ZERO?  ( owner-record -- flag )
    DUP _RTAPT-OWNER-AUDIT-OFF + _RTAPT-OWNER-AUDIT-SIZE _RTAPT-ZERO-SPAN?
    OVER _RTAPT-O.A-PATH-POINTS @ 0= AND
    OVER _RTAPT-O.A-CDROPS @ 0= AND
    OVER _RTAPT-O.A-RDROPS @ 0= AND
    SWAP _RTAPT-O.A-SERIES 24 _RTAPT-ZERO-SPAN? AND ;

: _RTAPT-OWNER-AUDIT-MATCH?  ( -- flag )
    _RTAPT-LV-O @ _RTAPT-O.A-RCOUNT @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @ <> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.A-RCOUNT @ IF
        _RTAPT-LV-O @ _RTAPT-O.A-RHIGH @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-HIGH @ <> IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-O @ _RTAPT-O.A-RHIGH @
        _RTAPT-LV-O @ _RTAPT-O.REGION-HIGH @ <> IF 0 EXIT THEN
    THEN
    _RTAPT-LV-O @ _RTAPT-O.A-OCOUNT @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @ <> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.A-OCOUNT @ IF
        _RTAPT-LV-O @ _RTAPT-O.A-OHIGH @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ <> IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-O @ _RTAPT-O.A-OHIGH @
        _RTAPT-LV-O @ _RTAPT-O.OBJECT-HIGH @ <> IF 0 EXIT THEN
    THEN
    _RTAPT-LV-O @ _RTAPT-CONTROL-TARGETS? IF
        _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8-TARGET @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-UADD?
            0= IF DROP 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-UTF8 @ <> IF 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ _RTAPT-UADD?
            0= IF DROP 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-CONTENT-ITEMS @ <> IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-O @ _RTAPT-O.A-UTF8 @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @ <> IF 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-CONTENT-ITEMS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ <>
            IF 0 EXIT THEN
    THEN
    _RTAPT-LV-O @ _RTAPT-O.A-CCOUNT @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ <> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.A-CDROPS @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-DROPS @ <> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.A-RDROPS @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-DROPS @ <> IF 0 EXIT THEN
    _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA = IF
        _RTAPT-LV-O @ _RTAPT-O.A-CCOUNT @ IF
            _RTAPT-LV-O @ _RTAPT-O.A-CHIGH @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-HIGH @ <>
                IF 0 EXIT THEN
        ELSE
            _RTAPT-LV-O @ _RTAPT-O.A-CHIGH @
            _RTAPT-LV-O @ _RTAPT-O.CONTROL-HIGH @ <> IF 0 EXIT THEN
        THEN
        _RTAPT-LV-O @ _RTAPT-O.A-CBAR-COUNT @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @ <>
            IF 0 EXIT THEN
        \ DELTA carries only sparse mutations.  Its definition audit must not
        \ manufacture the complete-graph phase state used by REPLACE_START.
        \ A-CBAR-COUNT is the separately checked replacement ledger between
        \ these spans, so it must not be included in either zero proof.
        _RTAPT-LV-O @ _RTAPT-O.A-CPHASE
            8 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-CROOT-ID
            64 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-O @ _RTAPT-O.A-CCOUNT @ IF
            _RTAPT-LV-O @ _RTAPT-O.A-CHIGH @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-HIGH @ <>
                IF 0 EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.A-CBAR-COUNT @ IF
                _RTAPT-LV-O @ _RTAPT-O.A-CPHASE @
                    _RTAPT-PF-CONTROL-PHASE-NONE = IF 0 EXIT THEN
            THEN
        ELSE
            _RTAPT-LV-O @ _RTAPT-O.A-CHIGH @
            _RTAPT-LV-O @ _RTAPT-O.CONTROL-HIGH @ <> IF 0 EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @ IF
                _RTAPT-LV-O @ _RTAPT-O.A-CBAR-COUNT @
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @ <>
                    IF 0 EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.A-CPHASE
                    8 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.A-CROOT-ID
                    64 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
            ELSE
                _RTAPT-LV-O @ _RTAPT-O.A-CPHASE
                    80 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
            THEN
        THEN
    THEN
    _RTAPT-LV-AUDIT-OPS @ _RTAPT-LV-O @ _RTAPT-O.A-OPS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LV-AUDIT-OPS !
    _RTAPT-LV-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-QUARANTINED =
    _RTAPT-LV-E @ _RTAPT-E.ACTIVE-KIND @
        _RTAPT-ACTIVE-QUARANTINED = <> IF 0 EXIT THEN
    -1 ;

\ A line's points count in the target that holds it, within the owner's
\ path-point quota, as series sample slots do.
: _RTAPT-OWNER-PATH-LEDGER? ( -- flag )
    _RTAPT-LV-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-FREE = IF
        _RTAPT-LV-O @ _RTAPT-O.PATH-POINTS 48 _RTAPT-ZERO-SPAN? EXIT
    THEN
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-PATH-POINTS @
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-PATH-POINTS @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-PATH-POINTS @
    _RTAPT-LV-O @ _RTAPT-O.PATH-POINTS @ _RTAPT-LV-E @
        _RTAPT-TARGET-COUNT? 0= IF 0 EXIT THEN
    _RTAPT-LV-AUDIT @ IF
        _RTAPT-LV-O @ _RTAPT-O.A-PATH-POINTS @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-PATH-POINTS @ <> IF 0 EXIT THEN
    THEN -1 ;

: _RTAPT-OWNER-SERIES-LEDGER? ( -- flag )
    _RTAPT-LV-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-FREE = IF
        _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SERIES 88 _RTAPT-ZERO-SPAN? EXIT
    THEN
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.SERIES @ _RTAPT-LV-E @
        _RTAPT-TARGET-COUNT? 0= IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SAMPLES @
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SAMPLES @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SAMPLES @
    _RTAPT-LV-O @ _RTAPT-O.SAMPLES @ _RTAPT-LV-E @
        _RTAPT-TARGET-COUNT? 0= IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.SERIES-HIGH @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES-HIGH @
        _RTAPT-PENDING-HIGH? 0= IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SAMPLES @ U> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SAMPLES @ U> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SAMPLES @ U> IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SERIES @ 0=
    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-SAMPLES @ 0<> AND IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SERIES @ 0=
    _RTAPT-LV-O @ _RTAPT-O.HIDDEN-SAMPLES @ 0<> AND IF 0 EXIT THEN
    _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @ 0= IF
        _RTAPT-LV-O @ _RTAPT-O.PENDING-SAMPLES @ IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF 0 EXIT THEN
    THEN
    _RTAPT-LV-AUDIT @ IF
        _RTAPT-LV-O @ _RTAPT-O.A-SERIES @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @ <> IF 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-SAMPLES @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-SAMPLES @ <> IF 0 EXIT THEN
        _RTAPT-LV-O @ _RTAPT-O.A-SERIES-HIGH @
        _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @ IF
            _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES-HIGH @
        ELSE _RTAPT-LV-O @ _RTAPT-O.SERIES-HIGH @ THEN
        <> IF 0 EXIT THEN
    THEN -1 ;

\ The owner's committed resources fit what it holds, each with its own ID
\ up to the highest used.  A requested quota set exists only while its
\ RESIZE is queued or waiting, and never asks for less than the owner holds,
\ except the resource count and bytes (cells 1 and 4), which may drop to the
\ owner's committed usage.
: _RTAPT-OWNER-ASK?  ( owner -- flag )
    DUP _RTAPT-O.RES-COUNT @ OVER _RTAPT-O.RESOURCES @ U>
    OVER _RTAPT-O.RES-USED-BYTES @ 2 PICK _RTAPT-O.RES-BYTES @ U> OR
    OVER _RTAPT-O.RES-COUNT @ 2 PICK _RTAPT-O.RES-HIGH @ U> OR IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-O.STATE @ DUP RTAPT-OWNER-ST-RESIZE-QUEUED =
    SWAP RTAPT-OWNER-ST-RESIZING = OR 0= IF
        DUP _RTAPT-O.ASK-PATH-POINTS @ IF DROP 0 EXIT THEN
        _RTAPT-O.ASK-REGIONS 56 _RTAPT-ZERO-SPAN? EXIT
    THEN
    DUP _RTAPT-O.ASK-PATH-POINTS @ OVER _RTAPT-O.PATH-POINTS @ U< IF
        DROP 0 EXIT
    THEN
    7 0 DO
        DUP _RTAPT-O.ASK-REGIONS I 8 * + @
        I 1 = IF OVER _RTAPT-O.RES-COUNT @
        ELSE I 4 = IF OVER _RTAPT-O.RES-USED-BYTES @
        ELSE OVER _RTAPT-O.REGIONS I 8 * + @ THEN THEN
        U< IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: _RTAPT-OWNER-LEDGERS-FROM?  ( nondefinition-ops audit? engine -- flag )
    _RTAPT-LV-E ! _RTAPT-LV-AUDIT ! _RTAPT-LV-PENDING !
    0 _RTAPT-LV-AUDIT-OPS !
    _RTAPT-LV-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-LV-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        DUP _RTAPT-OWNER-ASK? 0= IF DROP 0 UNLOOP EXIT THEN
        DUP _RTAPT-LV-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-FREE = IF
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-REGIONS @ OR
            _RTAPT-LV-O @ _RTAPT-O.REGION-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-DROPS @ OR
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-OBJECTS @ OR
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-OBJECTS @ OR
            _RTAPT-LV-O @ _RTAPT-O.OBJECT-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-UTF8 @ OR
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-UTF8 @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @ OR IF
                0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTROLS @
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTROLS @ OR
            _RTAPT-LV-O @ _RTAPT-O.CONTROL-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-HIGH @ OR
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @ OR
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-DROPS @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-TARGET @ OR
            _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8-TARGET @ OR IF
                0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-OWNER-AUDIT-ZERO? 0= IF
                0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.RES-COUNT 24 _RTAPT-ZERO-SPAN? 0= IF
                0 UNLOOP EXIT
            THEN
        ELSE
            \ Only a DELTA drops regions, and only regions on screen.
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-DROPS @ ?DUP IF
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ U>
                _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> OR
                    IF 0 UNLOOP EXIT THEN
            THEN
            _RTAPT-LV-O @ _RTAPT-KEPT-REGIONS
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-REGIONS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @
            _RTAPT-LV-O @ _RTAPT-O.REGIONS @ _RTAPT-LV-E @
                _RTAPT-TARGET-COUNT? 0= IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.REGION-HIGH @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGION-HIGH @
                _RTAPT-PENDING-HIGH? 0= IF 0 UNLOOP EXIT THEN

            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-OBJECTS @
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTROLS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @
                _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-ACTIVE-SHARED !
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-OBJECTS @
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTROLS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @
                _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-HIDDEN-SHARED !
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
                _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-PENDING-SHARED !
            _RTAPT-LV-O @ _RTAPT-CONTROL-TARGETS? IF
                _RTAPT-LV-ACTIVE-SHARED @
                    _RTAPT-LV-O @ _RTAPT-O.OBJECTS @ U>
                _RTAPT-LV-HIDDEN-SHARED @
                    _RTAPT-LV-O @ _RTAPT-O.OBJECTS @ U> OR
                _RTAPT-LV-PENDING-SHARED @
                    _RTAPT-LV-O @ _RTAPT-O.OBJECTS @ U> OR IF
                    0 UNLOOP EXIT
                THEN
            ELSE
                _RTAPT-LV-ACTIVE-SHARED @
                _RTAPT-LV-HIDDEN-SHARED @
                _RTAPT-LV-PENDING-SHARED @
                _RTAPT-LV-O @ _RTAPT-O.OBJECTS @ _RTAPT-LV-E @
                    _RTAPT-TARGET-COUNT? 0= IF 0 UNLOOP EXIT THEN
            THEN
            _RTAPT-LV-O @ _RTAPT-O.OBJECT-HIGH @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECT-HIGH @
                _RTAPT-PENDING-HIGH? 0= IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.CONTROL-HIGH @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-HIGH @
                _RTAPT-PENDING-HIGH? 0= IF 0 UNLOOP EXIT THEN

            \ Every retained glyph object or control belongs to a region.
            \ Glyph definitions either carry an exact REGION_DEFINE backlink
            \ in this candidate or extend an acknowledged region in DELTA.
            \ The operation audit proves that exclusive choice; this aggregate
            \ ledger must allow the same active-region basis.  Sparse DELTA
            \ controls also extend an acknowledged region, while a complete
            \ REPLACE_START graph defines its pending region.  Semantic items
            \ inherit that proved basis from their pending control.
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-OBJECTS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-OBJECTS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @ 0<> AND IF
                _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <>
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ 0= OR
                    IF 0 UNLOOP EXIT THEN
            THEN
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTROLS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTROLS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ IF
                _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA = IF
                    _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ 0=
                        IF 0 UNLOOP EXIT THEN
                ELSE
                    _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @ 0=
                        IF 0 UNLOOP EXIT THEN
                THEN
            THEN
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-REGIONS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            \ Every semantic item is owned by one content-bearing CONTROL.
            \ The inverse need not hold because an empty canonical collection
            \ may contain no items.
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTROLS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTROLS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ 0=
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ 0<> AND
                IF 0 UNLOOP EXIT THEN

            \ A zero-text glyph/control contributes an identity but no UTF-8
            \ bytes.  The reverse state is impossible.
            _RTAPT-LV-ACTIVE-SHARED @ 0=
            _RTAPT-LV-O @ _RTAPT-O.ACTIVE-UTF8 @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-HIDDEN-SHARED @ 0=
            _RTAPT-LV-O @ _RTAPT-O.HIDDEN-UTF8 @ 0<> AND
                IF 0 UNLOOP EXIT THEN
            _RTAPT-LV-PENDING-SHARED @ 0=
            _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @ 0<> AND IF
                0 UNLOOP EXIT
            THEN

            _RTAPT-LV-O @ _RTAPT-CONTROL-TARGETS? IF
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-UTF8 @
                    _RTAPT-LV-O @ _RTAPT-O.UTF8-BYTES @ U>
                _RTAPT-LV-O @ _RTAPT-O.HIDDEN-UTF8 @
                    _RTAPT-LV-O @ _RTAPT-O.UTF8-BYTES @ U> OR
                _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @
                    _RTAPT-LV-O @ _RTAPT-O.UTF8-BYTES @ U> OR IF
                    0 UNLOOP EXIT
                THEN
            ELSE
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-UTF8 @
                _RTAPT-LV-O @ _RTAPT-O.HIDDEN-UTF8 @
                _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @
                _RTAPT-LV-O @ _RTAPT-O.UTF8-BYTES @ _RTAPT-LV-E @
                    _RTAPT-TARGET-COUNT? 0= IF 0 UNLOOP EXIT THEN
            THEN

            \ Mutable replacements and drops stage exact resulting
            \ DELTA-target totals, never unsigned additions.  Validate those
            \ totals independently from the ordinary definition ledgers
            \ above.  Each active control is replaced or dropped at most
            \ once, and the controls dropped leave the shared object count.
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @
                DUP _RTAPT-U32? 0= IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROL-DROPS @
                DUP _RTAPT-U32? 0= IF 2DROP 0 UNLOOP EXIT THEN
            +
            DUP 0= IF
                DROP
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
                _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8-TARGET @ OR IF
                    0 UNLOOP EXIT
                THEN
            ELSE
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-CONTROLS @ U> IF
                    0 UNLOOP EXIT
                THEN
                _RTAPT-LV-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <>
                    IF 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
                    _RTAPT-U32? 0= IF 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.ACTIVE-OBJECTS @
                _RTAPT-LV-O @ _RTAPT-KEPT-CONTROLS
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                _RTAPT-LV-O @ _RTAPT-O.OBJECTS @ U> IF
                    0 UNLOOP EXIT
                THEN
                _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8-TARGET @
                _RTAPT-LV-O @ _RTAPT-O.PENDING-UTF8 @
                    _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
                    _RTAPT-LV-O @ _RTAPT-O.UTF8-BYTES @ U> IF
                    0 UNLOOP EXIT
                THEN
            THEN

            _RTAPT-LV-AUDIT @ IF
                _RTAPT-OWNER-AUDIT-MATCH? 0= IF 0 UNLOOP EXIT THEN
            ELSE
                _RTAPT-LV-O @ _RTAPT-OWNER-AUDIT-ZERO? 0= IF
                    0 UNLOOP EXIT
                THEN
            THEN

            _RTAPT-LV-PENDING @
            _RTAPT-LV-O @ _RTAPT-O.PENDING-REGIONS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RTAPT-LV-O @ _RTAPT-O.PENDING-SERIES @ _RTAPT-UADD? 0= IF
                DROP 0 UNLOOP EXIT
            THEN _RTAPT-LV-PENDING !
        THEN
        _RTAPT-OWNER-SERIES-LEDGER? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-OWNER-PATH-LEDGER? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-LV-O @ _RTAPT-LV-E @
            _RTAPT-CONTROL-LEDGER-OWNER? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-LV-AUDIT @ IF
            _RTAPT-LV-O @ _RTAPT-OWNER-AUDIT-CLEAR
        THEN
    LOOP
    _RTAPT-LV-AUDIT @ IF 0 _RTAPT-AUDIT-SCRATCH-DIRTY ! THEN
    _RTAPT-LV-PENDING @ _RTAPT-LV-E @ _RTAPT-E.OP-COUNT @ =
    _RTAPT-LV-AUDIT @ IF
        _RTAPT-LV-AUDIT-OPS @ _RTAPT-LV-E @ _RTAPT-E.OP-COUNT @ = AND
    THEN ;

: _RTAPT-OWNER-LEDGERS?  ( engine -- flag )
    DUP _RTAPT-LV-E ! 0 _RTAPT-LV-PENDING !
    \ Replacement and drop operations consume transaction capacity but add no
    \ retained identities.  Count those typed records directly; definition
    \ additions remain cross-checked against their per-owner pending ledgers.
    _RTAPT-LV-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-LV-E @ _RTAPT-OP-NTH _RTAPT-P.KIND @
        DUP _RTAPT-OP-GLYPH-RUN-REPLACE =
        OVER _RTAPT-OP-CONTROL-REPLACE = OR
        OVER _RTAPT-DROP-OP? OR
        OVER _RTAPT-OP-INSTRUMENT-REPLACE = OR
        OVER _RTAPT-OP-STATIC-REPLACE = OR
        OVER _RTAPT-OP-PANE-REPLACE = OR
        OVER _RTAPT-OP-IMAGE-REPLACE = OR
        SWAP _RTAPT-SERIES-SAMPLE-OP? OR IF
            1 _RTAPT-LV-PENDING +!
        THEN
    LOOP
    DROP _RTAPT-LV-PENDING @ 0 _RTAPT-LV-E @
        _RTAPT-OWNER-LEDGERS-FROM? ;

VARIABLE _RTAPT-QV-E
VARIABLE _RTAPT-QV-EXPECT
VARIABLE _RTAPT-QV-OK

: _RTAPT-QUARANTINE-COHERENT?  ( engine -- flag )
    DUP _RTAPT-QV-E ! _RTAPT-E.ACTIVE-KIND @
        _RTAPT-ACTIVE-QUARANTINED = _RTAPT-QV-EXPECT !
    -1 _RTAPT-QV-OK !
    _RTAPT-QV-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-QV-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        _RTAPT-O.STATE @ DUP RTAPT-OWNER-ST-FREE = IF
            DROP
        ELSE
            RTAPT-OWNER-ST-QUARANTINED = _RTAPT-QV-EXPECT @ <> IF
                0 _RTAPT-QV-OK !
            THEN
        THEN
    LOOP
    _RTAPT-QV-OK @ ;

\ The resource job is in progress while it is QUEUED, AWAITING or WANTS.  No
\ owner request queues beside it, and its owner stays open.  Updates run
\ between its frames, while it is QUEUED or WANTS, but never while one of
\ its frames awaits its result (APT-1-RETAINED-1 section 8).  The two take
\ turns: STEP sends the job's next frame only while no update is open or
\ awaiting, at once in the step that takes an update's answer, and never in
\ the step that takes one of the job's own answers.
: _RTAPT-JOB-IN-PROGRESS?  ( engine -- flag )
    _RTAPT-E.JOB-STATE @ DUP RTAPT-JOB-QUEUED = OVER RTAPT-JOB-AWAITING = OR
    SWAP RTAPT-JOB-WANTS = OR ;

VARIABLE _RTAPT-JV-E
VARIABLE _RTAPT-JV-O

\ A chunk's fields by the job's state.  WANTS holds no chunk.  QUEUED holds
\ the caller's bytes, at most what is left.  AWAITING keeps only the length
\ sent, which the terminal's answer must account for.  A finished job holds
\ neither.
: _RTAPT-JOB-CHUNK-FIELDS?  ( -- flag )
    _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @
        _RTAPT-JV-E @ _RTAPT-E.JOB-U @ _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @ -
        U> IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ DUP RTAPT-JOB-QUEUED = IF
        DROP
        _RTAPT-JV-E @ _RTAPT-E.JOB-A @ 0=
        _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @ 0= OR IF 0 EXIT THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-A @ _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @
            MSPAN-NONWRAPPING? EXIT
    THEN
    RTAPT-JOB-AWAITING = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-A @ 0=
        _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @ 0<> AND EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-A @ _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @ OR 0= ;

\ An upload's shape: a defined format, raw bytes of exactly the picture's
\ RGBA8 size or a file's positive length, an offset within them that its
\ phase implies, and the caller's bytes only in a chunk fed and not yet sent.
: _RTAPT-JOB-UPLOAD-FIELDS?  ( -- flag )
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @
    DUP _RTAPT-JP-BEGIN = OVER _RTAPT-JP-CHUNK = OR
    OVER _RTAPT-JP-COMMIT = OR SWAP _RTAPT-JP-ABORT = OR 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-FORMAT @ 1- 4 U< 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR
        IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR
        IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-JV-E @ _RTAPT-E.JOB-HEIGHT @
        _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    4 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-FORMAT @ RTAPT-PICTURE-RGBA8 = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-U @ <> IF 0 EXIT THEN
    ELSE
        DROP _RTAPT-JV-E @ _RTAPT-E.JOB-U @ 0= IF 0 EXIT THEN
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @
        _RTAPT-JV-E @ _RTAPT-E.JOB-U @ U> IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-CHUNK = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @
            _RTAPT-JV-E @ _RTAPT-E.JOB-U @ U< 0= IF 0 EXIT THEN
        _RTAPT-JOB-CHUNK-FIELDS? EXIT
    THEN
    \ Only a chunk waits for the caller or names its bytes.
    _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-WANTS = IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-A @ _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @ OR IF
        0 EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-BEGIN = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @ 0= EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-COMMIT = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @
            _RTAPT-JV-E @ _RTAPT-E.JOB-U @ = EXIT
    THEN
    -1 ;

\ A pixel question's shape: its query ID, an i32 corner and positive u32
\ extents, and no upload fields; the answer cells stay zero until DONE.
: _RTAPT-JOB-PIXELS-FIELDS?  ( -- flag )
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-PIXELS <> IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-RESOURCE @
        _RTAPT-JV-E @ _RTAPT-E.PIXELS-QUERY @ <> IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-A 32 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-FORMAT @ IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-X @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-Y @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR
        IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR
        IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-DONE = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-U32?
        _RTAPT-JV-E @ _RTAPT-E.JOB-HEIGHT @ _RTAPT-U32? AND EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-JV-E @ _RTAPT-E.JOB-HEIGHT @ OR
    _RTAPT-JV-E @ _RTAPT-E.JOB-GEOMETRY @ OR 0= ;

\ The job's fields agree with its state.  NONE is all zero.  AWAITING is
\ exactly the JOB active kind, for the job's own owner, which a pixel
\ question has none of.  Only an upload WANTS.  A finished job keeps its
\ owner pointer and outcome until it is cleared.
: _RTAPT-JOB-COHERENT?  ( engine -- flag )
    _RTAPT-JV-E !
    _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ DUP RTAPT-JOB-WANTS U> IF
        DROP 0 EXIT
    THEN
    DUP RTAPT-JOB-WANTS =
    _RTAPT-JV-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-UPLOAD <> AND IF
        DROP 0 EXIT
    THEN
    RTAPT-JOB-NONE = IF
        _RTAPT-JV-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-JOB = IF
            0 EXIT
        THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-STATE
            _RTAPT-JOB-BYTES _RTAPT-ZERO-SPAN? EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-KIND @
    DUP RTAPT-JOB-UPLOAD < SWAP RTAPT-JOB-PIXELS > OR IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-RESOURCE @ 0= IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-PIXELS = IF
        _RTAPT-JV-E @ _RTAPT-E.JOB-O @ IF 0 EXIT THEN
        0 _RTAPT-JV-O !
    ELSE
        _RTAPT-JV-E @ _RTAPT-E.JOB-O @ DUP 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-JV-E @ _RTAPT-OWNER-POINTER? 0= IF DROP 0 EXIT THEN
        _RTAPT-JV-O !
        _RTAPT-JV-E @ _RTAPT-E.JOB-X 40 _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-JV-E @ _RTAPT-JOB-IN-PROGRESS? IF
        _RTAPT-JV-O @ IF
            _RTAPT-JV-E @ _RTAPT-E.JOB-RESOURCE @
                _RTAPT-JV-O @ _RTAPT-O.RES-HIGH @ U> IF 0 EXIT THEN
            _RTAPT-JV-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF
                0 EXIT
            THEN
        THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-AWAITING =
        _RTAPT-JV-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> AND IF
            0 EXIT
        THEN
        _RTAPT-JV-E @ _RTAPT-E.QUEUE-HEAD @ IF 0 EXIT THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-AWAITING =
        _RTAPT-JV-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-JOB =
            <> IF 0 EXIT THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-AWAITING = IF
            _RTAPT-JV-E @ _RTAPT-E.ACTIVE-O @ _RTAPT-JV-O @ <> IF 0 EXIT THEN
        THEN
    ELSE
        _RTAPT-JV-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-JOB = IF
            0 EXIT
        THEN
        _RTAPT-JV-E @ _RTAPT-E.JOB-RESULT @ 10 U< 0= IF 0 EXIT THEN
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-PIXELS = IF
        _RTAPT-JOB-PIXELS-FIELDS? EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-UPLOAD = IF
        _RTAPT-JOB-UPLOAD-FIELDS? EXIT
    THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-DROP <> IF 0 EXIT THEN
    _RTAPT-JV-E @ _RTAPT-E.JOB-A @ _RTAPT-JV-E @ _RTAPT-E.JOB-OFFSET @ OR
    _RTAPT-JV-E @ _RTAPT-E.JOB-CHUNK @ OR
    _RTAPT-JV-E @ _RTAPT-E.JOB-FORMAT @ OR 0= ;

\ The bounded mutable tails: every used count within its capacity.  Like the
\ geometry proof it is stack-only, and it runs on every check because the
\ counts change as the engine works.
: _RTAPT-TAILS?  ( e -- flag )
    DUP _RTAPT-E.CONTROL-LEDGER-USED @
        OVER _RTAPT-E.CONTROL-LEDGER-CAP @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OWNER-USED @ OVER _RTAPT-E.OWNER-CAP @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OP-COUNT @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OP-COUNT @ OVER _RTAPT-E.OP-CAP @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COPY-USED @ OVER _RTAPT-E.COPY-U @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ OVER _RTAPT-E.OP-COUNT @ U> IF DROP 0 EXIT THEN
    DROP -1 ;

\ Validate only the fixed engine geometry and the bounded mutable tails.  This
\ predicate is deliberately loop-free: capture/feed calls use it to prove that
\ their next write is safe, while the full validator below audits every
\ already-captured operation and owner ledger at lifecycle boundaries.  The
\ geometry is proved once and kept (see _RTAPT-LAYOUT?).
: _RTAPT-ENGINE-STORAGE?  ( e -- flag )
    DUP RTAPT-ENGINE-SIZE _RTAPT-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.MAGIC @ _RTAPT-ENGINE-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RTAPT-LAYOUT? 0= IF DROP 0 EXIT THEN
    _RTAPT-TAILS? ;

\ RICH-BEGIN establishes this exact quiescent construction phase.  Appenders
\ recheck its fixed state and bounded tails without rescanning the growing
\ prefix; the sole exhaustive audit runs at final publication COMMIT.
: _RTAPT-CAPTURE-READY?  ( e -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ IF DROP 0 EXIT THEN
    DUP _RTAPT-ZERO-CELL-GEOMETRY? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ OVER _RTAPT-E.DISPOSITION @
        _RTAPT-MODE-DISPOSITION? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-O @
    OVER _RTAPT-E.QUEUE-HEAD @ OR
    OVER _RTAPT-E.QUEUE-TAIL @ OR IF DROP 0 EXIT THEN
    DROP -1 ;

\ Appenders have admitted every captured record.  Queries and PRESENT-BEGIN
\ need only prove that the fixed descriptor still names the sealed, quiescent
\ candidate.  The retry banks remain caller-owned, so their sole exhaustive
\ mutation-safety audit is deliberately deferred to final COMMIT.
: _RTAPT-SEALED-READY?  ( e -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-SEALED <>
        IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ IF DROP 0 EXIT THEN
    DUP _RTAPT-ZERO-CELL-GEOMETRY? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ OVER _RTAPT-E.DISPOSITION @
        _RTAPT-MODE-DISPOSITION? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ PT-RET-DELTA =
    OVER _RTAPT-E.OP-COUNT @ 0= AND IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-O @
    OVER _RTAPT-E.QUEUE-HEAD @ OR
    OVER _RTAPT-E.QUEUE-TAIL @ OR IF DROP 0 EXIT THEN
    DROP -1 ;

\ The engine's state apart from its ledgers: its storage and layout, its
\ update, its quarantine and its job, and its queue and active owner.
: _RTAPT-ENGINE-STATE?  ( e -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-UPDATE-COHERENT? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-QUARANTINE-COHERENT? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-JOB-COHERENT? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.QUEUE-HEAD @ OVER _RTAPT-OWNER-POINTER-OR-ZERO? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.QUEUE-TAIL @ OVER _RTAPT-OWNER-POINTER-OR-ZERO? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.ACTIVE-O @ OVER _RTAPT-OWNER-POINTER-OR-ZERO? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.QUEUE-HEAD @ 0= OVER _RTAPT-E.QUEUE-TAIL @ 0= <> IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.QUEUE-HEAD @ ?DUP IF
        _RTAPT-O.STATE @ _RTAPT-QUEUED-STATE? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-E.QUEUE-TAIL @ ?DUP IF
        _RTAPT-O.STATE @ _RTAPT-QUEUED-STATE? 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-E.QUEUE-TAIL @ ?DUP IF _RTAPT-O.NEXT @ IF DROP 0 EXIT THEN THEN
    DUP _RTAPT-E.ACTIVE-KIND @ DUP _RTAPT-ACTIVE-JOB U> IF
        2DROP 0 EXIT
    THEN
    DUP _RTAPT-ACTIVE-NONE = IF
        DROP
        DUP _RTAPT-E.ACTIVE-O @ IF DROP 0 EXIT THEN
    ELSE DUP _RTAPT-ACTIVE-QUARANTINED = IF
        DROP
        DUP _RTAPT-E.ACTIVE-O @ IF DROP 0 EXIT THEN
        DUP _RTAPT-E.QUEUE-HEAD @ OVER _RTAPT-E.QUEUE-TAIL @ OR IF
            DROP 0 EXIT
        THEN
        DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF DROP 0 EXIT THEN
    ELSE DUP _RTAPT-ACTIVE-OUTPUT = IF
        DROP
        DUP _RTAPT-E.ACTIVE-O @ IF DROP 0 EXIT THEN
        DUP _RTAPT-E.QUEUE-HEAD @ OVER _RTAPT-E.QUEUE-TAIL @ OR IF
            DROP 0 EXIT
        THEN
    ELSE DUP _RTAPT-ACTIVE-JOB = IF
        \ The job's own proof above names its owner, or none for pixels.
        DROP
    ELSE
        DROP
        DUP _RTAPT-E.ACTIVE-O @ 0= IF DROP 0 EXIT THEN
    THEN THEN THEN THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-OWNER-OPEN = IF
        DUP _RTAPT-E.ACTIVE-O @ _RTAPT-O.STATE @ DUP
            RTAPT-OWNER-ST-OPENING =
        SWAP RTAPT-OWNER-ST-TOMBSTONE-OPENING = OR 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-OWNER-DROP = IF
        DUP _RTAPT-E.ACTIVE-O @ _RTAPT-O.STATE @ DUP
            RTAPT-OWNER-ST-DROPPING =
        OVER RTAPT-OWNER-ST-TOMBSTONE-DROPPING = OR
        SWAP RTAPT-OWNER-ST-DROP-RETRY-DROPPING = OR 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-OWNER-RESIZE = IF
        DUP _RTAPT-E.ACTIVE-O @ _RTAPT-O.STATE @
            RTAPT-OWNER-ST-RESIZING <> IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        DUP _RTAPT-E.QUEUE-HEAD @ OVER _RTAPT-E.QUEUE-TAIL @ OR IF
            DROP 0 EXIT
        THEN
        DUP _RTAPT-E.ACTIVE-KIND @ DUP _RTAPT-ACTIVE-NONE =
        SWAP _RTAPT-ACTIVE-OUTPUT = OR
        OVER _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = OR 0= IF
            DROP 0 EXIT
        THEN
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-AWAITING =
    OVER _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-OUTPUT = <> IF
        DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED <> IF
            DROP 0 EXIT
        THEN
    THEN
    DROP -1 ;

\ The control ledger and the owners' ledgers, which only the engine writes.
: _RTAPT-ENGINE-LEDGERS?  ( e -- flag )
    DUP _RTAPT-CONTROL-LEDGER-VALID? 0= IF DROP 0 EXIT THEN
    _RTAPT-OWNER-LEDGERS? ;

\ The exhaustive audit: the engine's state and both ledgers.
: _RTAPT-ENGINE-VALID?  ( e -- flag )
    DUP _RTAPT-ENGINE-STATE? 0= IF DROP 0 EXIT THEN
    _RTAPT-ENGINE-LEDGERS? ;

\ The calls every frame makes -- the limits query, BEGIN, the hybrid and
\ family preflights and the steps that wait for a frame's answer -- check
\ the engine's state.  They walk its ledgers too only with every-frame
\ checks on (check-mode.f), where a failed walk names the ledgers, or while
\ lifecycle work is queued: only the engine writes them, and lifecycle
\ entries, explicit VALID? and final publication keep their own audits.
: _RTAPT-ENGINE-FRAME?  ( e -- flag )
    DUP _RTAPT-ENGINE-STATE? 0= IF DROP 0 EXIT THEN
    CHK-EVERY-FRAME? IF
        _RTAPT-ENGINE-LEDGERS? S" the APT-1 engine's ledgers" CHK-NAME EXIT
    THEN
    DUP _RTAPT-E.QUEUE-HEAD @ IF _RTAPT-ENGINE-LEDGERS? EXIT THEN
    DROP -1 ;

: RTAPT-INIT  ( config engine -- status )
    _RTAPT-I-E ! _RTAPT-I-C !
    _RTAPT-I-C @ _RTAPT-CONFIG-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-ENGINE-DISJOINT? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-I-E @ _RTAPT-E.MAGIC @ _RTAPT-ENGINE-MAGIC = IF
        RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-CI-S @ PT-RETAINED-DISCOVER _RTAPT-PT>STATUS
    DUP RTAPT-S-OK <> IF EXIT THEN DROP

    \ Owner lookup scans capacity and needs an explicit FREE state.  Captured
    \ operations and copy bytes start with zero published lengths, and every
    \ append initializes its exact record and copy slice before advancing
    \ those lengths, so their unused caller-capacity tails are not engine
    \ state and need no eager construction pass.
    _RTAPT-CI-OA @ _RTAPT-CI-OU @ 0 FILL
    _RTAPT-CI-LA @ _RTAPT-CI-LU @ 0 FILL
    _RTAPT-I-E @ RTAPT-ENGINE-SIZE 0 FILL
    _RTAPT-CI-S @ _RTAPT-I-E @ _RTAPT-E.SESSION !
    _RTAPT-CI-OA @ _RTAPT-I-E @ _RTAPT-E.OWNERS-A !
    _RTAPT-CI-OU @ _RTAPT-I-E @ _RTAPT-E.OWNERS-U !
    _RTAPT-CI-OU @ RTAPT-OWNER-SIZE /
        _RTAPT-I-E @ _RTAPT-E.OWNER-CAP !
    _RTAPT-CI-PA @ _RTAPT-I-E @ _RTAPT-E.OPS-A !
    _RTAPT-CI-PU @ _RTAPT-I-E @ _RTAPT-E.OPS-U !
    _RTAPT-CI-PU @ RTAPT-OP-SIZE / _RTAPT-I-E @ _RTAPT-E.OP-CAP !
    _RTAPT-CI-CA @ _RTAPT-I-E @ _RTAPT-E.COPY-A !
    _RTAPT-CI-CU @ _RTAPT-I-E @ _RTAPT-E.COPY-U !
    _RTAPT-CI-LA @ _RTAPT-I-E @ _RTAPT-E.CONTROL-LEDGER-A !
    _RTAPT-CI-LU @ _RTAPT-I-E @ _RTAPT-E.CONTROL-LEDGER-U !
    _RTAPT-CI-LU @ RTAPT-CONTROL-LEDGER-SIZE /
        _RTAPT-I-E @ _RTAPT-E.CONTROL-LEDGER-CAP !
    RTAPT-UPDATE-IDLE _RTAPT-I-E @ _RTAPT-E.UPDATE-STATE !
    RTAPT-S-OK _RTAPT-I-E @ _RTAPT-E.LAST-STATUS !
    _RTAPT-ENGINE-MAGIC _RTAPT-I-E @ _RTAPT-E.MAGIC !
    RTAPT-S-OK ;

: RTAPT-STATUS  ( engine -- status )
    \ Observing the sticky status must not audit an unrelated captured bank.
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-E.LAST-STATUS @ ;

: RTAPT-VALID?  ( engine -- flag )
    _RTAPT-ENGINE-VALID? ;

VARIABLE _RTAPT-QA-E
VARIABLE _RTAPT-QA-STATUS
VARIABLE _RTAPT-QA-O

\ Preserve every committed tuple, quota, high-water, and target ledger while
\ making all bindings unusable.  Uncommitted update/pending authority is
\ discarded, and queue/active reachability is detached before publication of
\ the sticky engine state, so no quarantined request can later reach PT.
: _RTAPT-QUARANTINE-ALL  ( status engine -- status )
    _RTAPT-QA-E ! _RTAPT-QA-STATUS !
    _RTAPT-QA-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-QA-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        DUP _RTAPT-QA-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-FREE <> IF
            RTAPT-OWNER-ST-QUARANTINED _RTAPT-QA-O @ _RTAPT-O.STATE !
            0 _RTAPT-QA-O @ _RTAPT-O.NEXT !
            _RTAPT-QA-O @ _RTAPT-O.ASK-REGIONS 56 0 FILL
            _RTAPT-QA-O @ _RTAPT-O.ASK-PATH-POINTS OFF
            _RTAPT-QA-O @ _RTAPT-O.PENDING-PATH-POINTS OFF
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-SERIES !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-SERIES-HIGH !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-SAMPLES !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-REGIONS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-REGION-HIGH !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-REGION-DROPS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-OBJECTS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-UTF8 !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTROLS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTROL-HIGH !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTENT-ITEMS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTROL-DROPS !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-CONTENT-TARGET !
            0 _RTAPT-QA-O @ _RTAPT-O.PENDING-UTF8-TARGET !
        THEN
    LOOP
    _RTAPT-QA-E @ _RTAPT-JOB-IN-PROGRESS? IF
        _RTAPT-QA-STATUS @ _RTAPT-QA-E @ _RTAPT-E.JOB-RESULT !
        0 _RTAPT-QA-E @ _RTAPT-E.JOB-A !
        0 _RTAPT-QA-E @ _RTAPT-E.JOB-CHUNK !
        RTAPT-JOB-FAILED _RTAPT-QA-E @ _RTAPT-E.JOB-STATE !
    THEN
    0 _RTAPT-QA-E @ _RTAPT-E.QUEUE-HEAD !
    0 _RTAPT-QA-E @ _RTAPT-E.QUEUE-TAIL !
    0 _RTAPT-QA-E @ _RTAPT-E.ACTIVE-O !
    RTAPT-UPDATE-IDLE _RTAPT-QA-E @ _RTAPT-E.UPDATE-STATE !
    RTAPT-COUPLING-NONE _RTAPT-QA-E @ _RTAPT-E.COUPLING !
    0 _RTAPT-QA-E @ _RTAPT-E.COLS !
    0 _RTAPT-QA-E @ _RTAPT-E.ROWS !
    0 _RTAPT-QA-E @ _RTAPT-E.CELL-SPANS !
    0 _RTAPT-QA-E @ _RTAPT-E.CELLS !
    PT-CELL-NONE _RTAPT-QA-E @ _RTAPT-E.CELL-MODE !
    PT-RET-NONE _RTAPT-QA-E @ _RTAPT-E.RET-MODE !
    PT-COMMIT _RTAPT-QA-E @ _RTAPT-E.DISPOSITION !
    0 _RTAPT-QA-E @ _RTAPT-E.OP-COUNT !
    0 _RTAPT-QA-E @ _RTAPT-E.COPY-USED !
    0 _RTAPT-QA-E @ _RTAPT-E.RET-BYTES !
    0 _RTAPT-QA-E @ _RTAPT-E.SEND-INDEX !
    _RTAPT-ACTIVE-QUARANTINED _RTAPT-QA-E @ _RTAPT-E.ACTIVE-KIND !
    _RTAPT-QA-STATUS @ DUP _RTAPT-QA-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-SESSION-ENDED?  ( engine -- flag )
    _RTAPT-E.SESSION @ DUP PT-STATE@ PT-ST-ANSI =
    SWAP PT-OWNS? 0= AND ;

: _RTAPT-READY-STATUS  ( engine -- status )
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    DUP _RTAPT-E.SESSION @ PT-STATE@ PT-ST-LOST = IF
        RTAPT-S-SESSION-LOST SWAP _RTAPT-QUARANTINE-ALL EXIT
    THEN
    DUP _RTAPT-E.OWNER-USED @
    OVER _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> OR
    OVER _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-OUTPUT = OR IF
        DUP _RTAPT-SESSION-ENDED? IF
            RTAPT-S-SESSION-LOST SWAP _RTAPT-QUARANTINE-ALL EXIT
        THEN
    THEN
    _RTAPT-E.SESSION @ PT-RETAINED-STATE@
    DUP PT-RET-ST-AVAILABLE = IF DROP RTAPT-S-OK EXIT THEN
    PT-RET-ST-CELL-ONLY = IF RTAPT-S-UNSUPPORTED ELSE
        RTAPT-S-WOULD-BLOCK
    THEN ;

\ =====================================================================
\  Immutable negotiated-limit snapshot
\ =====================================================================

: _RTAPT-POSITIVE-EXACT?  ( value feature-present? -- flag )
    IF 0<> ELSE 0= THEN ;

VARIABLE _RTAPT-LV-L
VARIABLE _RTAPT-LV-FEATURES

: _RTAPT-LIMIT-FLOOR?  ( required limits -- flag )
    _RTAPT-L.UPDATE-BYTES @ U> 0= ;

: _RTAPT-LIMITS-VALID-BODY  ( limits -- flag )
    DUP RTAPT-LIMITS-SIZE _RTAPT-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-LV-L !
    _RTAPT-L.FEATURES @ DUP _RTAPT-LV-FEATURES !
    DUP _RTAPT-FEATURE-MASK INVERT AND IF DROP 0 EXIT THEN
    DUP RTAPT-F-CORE AND 0= IF DROP 0 EXIT THEN
    DUP RTAPT-F-SERIES AND SWAP RTAPT-F-INSTRUMENT AND 0= AND IF
        0 EXIT
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-ITEMS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND 0= AND IF
        0 EXIT
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-DOCUMENTS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND 0= AND IF
        0 EXIT
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-TASKBARS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-FIELDS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-DIALOGS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND 0= AND IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-GRID-CELLS AND
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND 0= AND IF
        0 EXIT
    THEN

    _RTAPT-LV-L @ _RTAPT-L.OWNER-RECORDS @ 0=
    _RTAPT-LV-L @ _RTAPT-L.LIVE-OWNERS @ 0= OR
    _RTAPT-LV-L @ _RTAPT-L.REGIONS @ 0= OR
    _RTAPT-LV-L @ _RTAPT-L.OPS @ 0= OR
    _RTAPT-LV-L @ _RTAPT-L.UPDATE-BYTES @ 264 U< OR IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.LIVE-OWNERS @
    _RTAPT-LV-L @ _RTAPT-L.OWNER-RECORDS @ U> IF 0 EXIT THEN

    _RTAPT-LV-L @ _RTAPT-L.RESOURCES @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.CHUNK-BYTES @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.RESOURCE-BYTES @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.IMAGE-WIDTH @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.IMAGE-HEIGHT @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    \ A terminal that shows pictures takes raw pixels, and perhaps files.
    _RTAPT-LV-L @ _RTAPT-L.IMAGE-FORMATS @
    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND IF
        DUP 15 INVERT AND SWAP 1 AND 0= OR IF 0 EXIT THEN
    ELSE
        IF 0 EXIT THEN
    THEN

    _RTAPT-LV-FEATURES @
        RTAPT-F-VECTOR RTAPT-F-IMAGE OR RTAPT-F-INSTRUMENT OR
        RTAPT-F-SERIES OR RTAPT-F-CONTROLS OR RTAPT-F-STATUS-FIELDS OR
        RTAPT-F-PANES OR RTAPT-F-CHROME OR AND IF
        _RTAPT-LV-L @ _RTAPT-L.OBJECTS @ 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-L @ _RTAPT-L.PATH-POINTS @
    _RTAPT-LV-FEATURES @ RTAPT-F-VECTOR AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.TOTAL-PATH-POINTS @
    _RTAPT-LV-FEATURES @ RTAPT-F-VECTOR AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.PATH-POINTS @
    _RTAPT-LV-L @ _RTAPT-L.TOTAL-PATH-POINTS @ U> IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.GLYPH-RUN-BYTES @ ?DUP IF
        _RTAPT-LV-L @ _RTAPT-L.OBJECTS @ 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-LV-L @ _RTAPT-L.UTF8-BYTES @ U> IF DROP 0 EXIT THEN
        280 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    ELSE
        _RTAPT-LV-FEATURES @ RTAPT-F-INSTRUMENT AND IF 0 EXIT THEN
        _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND
        _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND 0= AND IF
            _RTAPT-LV-L @ _RTAPT-L.UTF8-BYTES @ 0= IF 0 EXIT THEN
        ELSE
            _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS RTAPT-F-STATUS-FIELDS OR RTAPT-F-PANES OR AND 0= IF
                _RTAPT-LV-L @ _RTAPT-L.UTF8-BYTES @ IF 0 EXIT THEN
            THEN
        THEN
    THEN

    _RTAPT-LV-FEATURES @ RTAPT-F-PANES AND IF
        _RTAPT-LV-L @ _RTAPT-L.UTF8-BYTES @ 0= IF 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-L.REGIONS @ 2 U< IF 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 104 U< IF 0 EXIT THEN
        304 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-FIELDS AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 176 U< IF 0 EXIT THEN
        376 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    \ The smallest DIALOG: the CONTROL prefix and a 56-byte DLG1 header.
    _RTAPT-LV-FEATURES @ RTAPT-F-DIALOGS AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 136 U< IF 0 EXIT THEN
        336 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-STATUS-FIELDS AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 96 U< IF 0 EXIT THEN
        296 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CHROME AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 88 U< IF 0 EXIT THEN
        288 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-L @ _RTAPT-L.SERIES @
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.SAMPLES-APPEND @
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.SERIES-HISTORY @
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.SAMPLE-SLOTS @
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND IF
        _RTAPT-LV-L @ _RTAPT-L.SAMPLES-APPEND @
        _RTAPT-LV-L @ _RTAPT-L.SERIES-HISTORY @ U> IF 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-L.SERIES-HISTORY @
        _RTAPT-LV-L @ _RTAPT-L.SAMPLE-SLOTS @ U> IF 0 EXIT THEN
    THEN
    _RTAPT-LV-L @ _RTAPT-L.MIN-INTERVAL-US @
    _RTAPT-LV-FEATURES @ RTAPT-F-CADENCE AND 0<>
        _RTAPT-POSITIVE-EXACT? 0= IF 0 EXIT THEN
    _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 64 U< IF 0 EXIT THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROLS AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 80 U< IF 0 EXIT THEN
        280 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND IF
        _RTAPT-LV-L @ _RTAPT-L.OUTBOUND-PAYLOAD @ 152 U< IF 0 EXIT THEN
        352 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN

    _RTAPT-LV-FEATURES @ RTAPT-F-IMAGE AND IF
        _RTAPT-LV-L @ _RTAPT-L.IMAGE-WIDTH @
        _RTAPT-LV-L @ _RTAPT-L.IMAGE-HEIGHT @ _RTAPT-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        4 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-L.RESOURCE-BYTES @ U> IF 0 EXIT THEN
        280 _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-VECTOR AND IF
        _RTAPT-LV-L @ _RTAPT-L.PATH-POINTS @ 8 _RTAPT-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        280 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-INSTRUMENT AND IF
        _RTAPT-LV-L @ _RTAPT-L.GLYPH-RUN-BYTES @ 304 _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN
        312 MAX _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-LV-FEATURES @ RTAPT-F-SERIES AND IF
        _RTAPT-LV-L @ _RTAPT-L.SAMPLES-APPEND @ 16 _RTAPT-UMUL? 0= IF
            DROP 0 EXIT
        THEN
        240 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        312 MAX _RTAPT-LV-L @ _RTAPT-LIMIT-FLOOR? 0= IF 0 EXIT THEN
    THEN
    -1 ;

: RTAPT-LIMITS-VALID?  ( limits -- flag )
    DUP _RTAPT-LV-L !
    _RTAPT-LIMITS-VALID-BODY
    0 _RTAPT-LV-L !
    0 _RTAPT-LV-FEATURES ! ;

: _RTAPT-LE64@  ( a -- u )
    DUP L@ SWAP 4 + L@ 32 LSHIFT OR ;

VARIABLE _RTAPT-LS-E
VARIABLE _RTAPT-LS-CAPS-A
VARIABLE _RTAPT-LS-CAPS-U
VARIABLE _RTAPT-LS-FORMATS-A
VARIABLE _RTAPT-LS-FORMATS-U

: _RTAPT-LIMITS-SCRUB  ( -- )
    0 _RTAPT-LS-E !
    0 _RTAPT-LS-CAPS-A !
    0 _RTAPT-LS-CAPS-U !
    0 _RTAPT-LS-FORMATS-A !
    0 _RTAPT-LS-FORMATS-U ! ;

: _RTAPT-LIMITS-COPY  ( -- limits )
    _RTAPT-LS-E @ _RTAPT-E.LIMITS DUP RTAPT-LIMITS-SIZE 0 FILL
    _RTAPT-LS-CAPS-A @ 8 + _RTAPT-LE64@ DUP 0x3F AND SWAP
    DUP _RTAPT-PT-F-CONTROLS AND IF
        SWAP RTAPT-F-CONTROLS OR SWAP
    THEN
    DUP _RTAPT-PT-F-CONTROL-COLLECTIONS AND IF
        SWAP RTAPT-F-CONTROL-COLLECTIONS OR SWAP
    THEN
    DUP _RTAPT-PT-F-CONTROL-ITEMS AND IF
        SWAP RTAPT-F-CONTROL-ITEMS OR SWAP
    THEN
    DUP _RTAPT-PT-F-CONTROL-DOCUMENTS AND IF
        SWAP RTAPT-F-CONTROL-DOCUMENTS OR SWAP
    THEN
    DUP _RTAPT-PT-F-TASKBARS AND IF
        SWAP RTAPT-F-TASKBARS OR SWAP
    THEN
    DUP _RTAPT-PT-F-PANES AND IF
        SWAP RTAPT-F-PANES OR SWAP
    THEN
    DUP _RTAPT-PT-F-FIELDS AND IF
        SWAP RTAPT-F-FIELDS OR SWAP
    THEN
    DUP _RTAPT-PT-F-STATUS-FIELDS AND IF
        SWAP RTAPT-F-STATUS-FIELDS OR SWAP
    THEN
    DUP _RTAPT-PT-F-DIALOGS AND IF
        SWAP RTAPT-F-DIALOGS OR SWAP
    THEN
    DUP _RTAPT-PT-F-CHROME AND IF
        SWAP RTAPT-F-CHROME OR SWAP
    THEN
    DUP _RTAPT-PT-F-LAYOUT-METRICS AND IF
        SWAP RTAPT-F-LAYOUT-METRICS OR SWAP
    THEN
    _RTAPT-PT-F-GRID-CELLS AND IF
        RTAPT-F-GRID-CELLS OR
    THEN
        OVER _RTAPT-L.FEATURES !
    _RTAPT-LS-CAPS-A @ 16 + L@ OVER _RTAPT-L.OWNER-RECORDS !
    _RTAPT-LS-CAPS-A @ 20 + L@ OVER _RTAPT-L.LIVE-OWNERS !
    _RTAPT-LS-CAPS-A @ 24 + L@ OVER _RTAPT-L.REGIONS !
    _RTAPT-LS-CAPS-A @ 28 + L@ OVER _RTAPT-L.RESOURCES !
    _RTAPT-LS-CAPS-A @ 32 + L@ OVER _RTAPT-L.OBJECTS !
    _RTAPT-LS-CAPS-A @ 36 + L@ OVER _RTAPT-L.SERIES !
    _RTAPT-LS-CAPS-A @ 40 + L@ OVER _RTAPT-L.OPS !
    _RTAPT-LS-CAPS-A @ 48 + _RTAPT-LE64@
        OVER _RTAPT-L.UPDATE-BYTES !
    _RTAPT-LS-CAPS-A @ 44 + L@ OVER _RTAPT-L.CHUNK-BYTES !
    _RTAPT-LS-CAPS-A @ 56 + _RTAPT-LE64@
        OVER _RTAPT-L.RESOURCE-BYTES !
    _RTAPT-LS-FORMATS-A @ 8 + L@ OVER _RTAPT-L.IMAGE-FORMATS !
    _RTAPT-LS-FORMATS-A @ 12 + L@ OVER _RTAPT-L.IMAGE-WIDTH !
    _RTAPT-LS-FORMATS-A @ 16 + L@ OVER _RTAPT-L.IMAGE-HEIGHT !
    _RTAPT-LS-FORMATS-A @ 20 + L@ OVER _RTAPT-L.PATH-POINTS !
    _RTAPT-LS-FORMATS-A @ 24 + L@ OVER _RTAPT-L.GLYPH-RUN-BYTES !
    _RTAPT-LS-FORMATS-A @ 48 + _RTAPT-LE64@
        OVER _RTAPT-L.UTF8-BYTES !
    _RTAPT-LS-FORMATS-A @ 28 + L@ OVER _RTAPT-L.SAMPLES-APPEND !
    _RTAPT-LS-FORMATS-A @ 32 + L@ OVER _RTAPT-L.SERIES-HISTORY !
    _RTAPT-LS-FORMATS-A @ 40 + _RTAPT-LE64@
        OVER _RTAPT-L.SAMPLE-SLOTS !
    _RTAPT-LS-FORMATS-A @ 36 + L@ OVER _RTAPT-L.MIN-INTERVAL-US !
    _RTAPT-LS-FORMATS-A @ 56 + _RTAPT-LE64@
        OVER _RTAPT-L.TOTAL-PATH-POINTS !
    _RTAPT-LS-E @ _RTAPT-E.SESSION @ PT-OUTBOUND-MAX-PAYLOAD@
        OVER _RTAPT-L.OUTBOUND-PAYLOAD ! ;

\ Return one call-borrowed provider snapshot.  PT's raw reply addresses are
\ consumed synchronously, copied into the engine, and scrubbed before return.
\ Pending discovery is WOULD_BLOCK; the deterministic CELL-only result is
\ UNSUPPORTED; structural loss is SESSION_LOST.
: _RTAPT-LIMITS-AFTER-VALID@  ( engine -- limits status )
    _RTAPT-LS-E !
    _RTAPT-LS-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF
        0 SWAP _RTAPT-LIMITS-SCRUB EXIT
    THEN DROP
    _RTAPT-LS-E @ _RTAPT-E.SESSION @ PT-RETAINED-CAPS@
    _RTAPT-LS-CAPS-U ! _RTAPT-LS-CAPS-A !
    _RTAPT-LS-E @ _RTAPT-E.SESSION @ PT-RETAINED-FORMATS@
    _RTAPT-LS-FORMATS-U ! _RTAPT-LS-FORMATS-A !
    _RTAPT-LS-CAPS-A @ 0=
    _RTAPT-LS-FORMATS-A @ 0= OR
    _RTAPT-LS-CAPS-U @ 64 <> OR
    _RTAPT-LS-FORMATS-U @ 64 <> OR IF
        0 RTAPT-S-INVALID _RTAPT-LIMITS-SCRUB EXIT
    THEN
    _RTAPT-LIMITS-COPY
    DUP RTAPT-LIMITS-VALID? 0= IF
        RTAPT-LIMITS-SIZE 0 FILL
        0 RTAPT-S-INVALID _RTAPT-LIMITS-SCRUB EXIT
    THEN
    RTAPT-S-OK _RTAPT-LIMITS-SCRUB ;

: RTAPT-LIMITS@  ( engine -- limits status )
    DUP _RTAPT-ENGINE-FRAME? 0= IF
        DROP 0 RTAPT-S-INVALID _RTAPT-LIMITS-SCRUB EXIT
    THEN
    _RTAPT-LIMITS-AFTER-VALID@ ;

\ Give back a bank the engine's memory source owns (BIT in MEMORY-OWNS).
: _RTAPT-BANK-RELEASE  ( a u bit engine -- )
    DUP _RTAPT-E.MEMORY-OWNS @ ROT AND IF
        _RTAPT-E.MEMORY @ MSRC-FREE
    ELSE DROP 2DROP THEN ;

: RTAPT-FINI  ( engine -- status )
    DUP _RTAPT-ENGINE-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    \ Live PT ownership keeps exact tombstone/quarantine evidence resident.
    \ Only a synchronized ANSI boundary with this session unowned proves that
    \ all remote generations are gone and permits local record erasure.
    DUP _RTAPT-E.OWNER-USED @
    OVER _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> OR
    OVER _RTAPT-E.QUEUE-HEAD @ OR OVER _RTAPT-E.QUEUE-TAIL @ OR
    OVER _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> OR IF
        DUP _RTAPT-SESSION-ENDED? 0= IF DROP RTAPT-S-BUSY EXIT THEN
    THEN
    DUP _RTAPT-E.OWNERS-A @ OVER _RTAPT-E.OWNERS-U @ 0 FILL
    DUP _RTAPT-E.OPS-A @ OVER _RTAPT-E.OPS-U @ 0 FILL
    DUP _RTAPT-E.COPY-A @ OVER _RTAPT-E.COPY-U @ 0 FILL
    DUP _RTAPT-E.CONTROL-LEDGER-A @
        OVER _RTAPT-E.CONTROL-LEDGER-U @ 0 FILL
    \ Owned banks go back in the reverse of the order they are taken.
    DUP _RTAPT-E.MEMORY @ IF
        DUP _RTAPT-E.CONTROL-LEDGER-A @ OVER _RTAPT-E.CONTROL-LEDGER-U @
            4 3 PICK _RTAPT-BANK-RELEASE
        DUP _RTAPT-E.COPY-A @ OVER _RTAPT-E.COPY-U @ 2 3 PICK _RTAPT-BANK-RELEASE
        DUP _RTAPT-E.OPS-A @ OVER _RTAPT-E.OPS-U @ 1 3 PICK _RTAPT-BANK-RELEASE
    THEN
    RTAPT-ENGINE-SIZE 0 FILL RTAPT-S-OK ;

\ =====================================================================
\  Exact owner lifecycle queue
\ =====================================================================

: _RTAPT-OWNER-NTH  ( index engine -- owner-record )
    _RTAPT-E.OWNERS-A @ SWAP RTAPT-OWNER-SIZE * + ;

VARIABLE _RTAPT-OS-E

: _RTAPT-OWNER-SLOT  ( owner-record engine -- index )
    _RTAPT-OS-E !
    _RTAPT-OS-E @ _RTAPT-E.OWNERS-A @ - RTAPT-OWNER-SIZE / ;

VARIABLE _RTAPT-OF-E
VARIABLE _RTAPT-OF-OWNER
VARIABLE _RTAPT-OF-GEN
VARIABLE _RTAPT-OF-RESULT

: _RTAPT-OWNER-FIND  ( owner generation engine -- owner-record|0 )
    _RTAPT-OF-E ! _RTAPT-OF-GEN ! _RTAPT-OF-OWNER !
    0 _RTAPT-OF-RESULT !
    _RTAPT-OF-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        I _RTAPT-OF-E @ _RTAPT-OWNER-NTH DUP _RTAPT-O.STATE @
        RTAPT-OWNER-ST-FREE <> IF
            DUP _RTAPT-O.OWNER @ _RTAPT-OF-OWNER @ =
            OVER _RTAPT-O.GENERATION @ _RTAPT-OF-GEN @ = AND IF
                _RTAPT-OF-RESULT !
            ELSE DROP THEN
        ELSE DROP THEN
    LOOP
    _RTAPT-OF-RESULT @ ;

: _RTAPT-OWNER-ID-FIND  ( owner engine -- owner-record|0 )
    _RTAPT-OF-E ! _RTAPT-OF-OWNER ! 0 _RTAPT-OF-RESULT !
    _RTAPT-OF-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-OF-RESULT @ 0= IF
            I _RTAPT-OF-E @ _RTAPT-OWNER-NTH DUP _RTAPT-O.STATE @
            RTAPT-OWNER-ST-FREE <> IF
                DUP _RTAPT-O.OWNER @ _RTAPT-OF-OWNER @ = IF
                    _RTAPT-OF-RESULT !
                ELSE DROP THEN
            ELSE DROP THEN
        THEN
    LOOP
    _RTAPT-OF-RESULT @ ;

: _RTAPT-OWNER-FREE-SLOT  ( engine -- owner-record|0 )
    DUP _RTAPT-OF-E ! 0 _RTAPT-OF-RESULT !
    _RTAPT-OF-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-OF-RESULT @ 0= IF
            I _RTAPT-OF-E @ _RTAPT-OWNER-NTH DUP _RTAPT-O.STATE @
            RTAPT-OWNER-ST-FREE = IF _RTAPT-OF-RESULT ! ELSE DROP THEN
        THEN
    LOOP
    DROP _RTAPT-OF-RESULT @ ;

VARIABLE _RTAPT-Q-O
VARIABLE _RTAPT-Q-E

: _RTAPT-QUEUE-PUSH  ( owner-record engine -- )
    _RTAPT-Q-E ! _RTAPT-Q-O !
    0 _RTAPT-Q-O @ _RTAPT-O.NEXT !
    _RTAPT-Q-E @ _RTAPT-E.QUEUE-TAIL @ ?DUP IF
        _RTAPT-Q-O @ SWAP _RTAPT-O.NEXT !
    ELSE
        _RTAPT-Q-O @ _RTAPT-Q-E @ _RTAPT-E.QUEUE-HEAD !
    THEN
    _RTAPT-Q-O @ _RTAPT-Q-E @ _RTAPT-E.QUEUE-TAIL ! ;

: _RTAPT-QUEUE-POP  ( engine -- owner-record|0 )
    DUP _RTAPT-Q-E ! _RTAPT-E.QUEUE-HEAD @ DUP 0= IF EXIT THEN
    DUP _RTAPT-O.NEXT @ _RTAPT-Q-E @ _RTAPT-E.QUEUE-HEAD !
    _RTAPT-Q-E @ _RTAPT-E.QUEUE-HEAD @ 0= IF
        0 _RTAPT-Q-E @ _RTAPT-E.QUEUE-TAIL !
    THEN
    0 OVER _RTAPT-O.NEXT ! ;

VARIABLE _RTAPT-OO-E
VARIABLE _RTAPT-OO-O
VARIABLE _RTAPT-OO-OWNER
VARIABLE _RTAPT-OO-GEN
VARIABLE _RTAPT-OO-RQ
VARIABLE _RTAPT-OO-XQ
VARIABLE _RTAPT-OO-OQ
VARIABLE _RTAPT-OO-SQ
VARIABLE _RTAPT-OO-RBQ
VARIABLE _RTAPT-OO-UQ
VARIABLE _RTAPT-OO-SLQ
VARIABLE _RTAPT-OO-PPQ
VARIABLE _RTAPT-OO-REUSED
VARIABLE _RTAPT-OO-PRIOR-GEN

: RTAPT-OWNER-OPEN  ( owner generation region-q resource-q object-q series-q resource-byte-q utf8-byte-q sample-slot-q path-point-q engine -- status )
    _RTAPT-OO-E ! _RTAPT-OO-PPQ ! _RTAPT-OO-SLQ ! _RTAPT-OO-UQ ! _RTAPT-OO-RBQ !
    _RTAPT-OO-SQ ! _RTAPT-OO-OQ ! _RTAPT-OO-XQ ! _RTAPT-OO-RQ !
    _RTAPT-OO-GEN ! _RTAPT-OO-OWNER !
    _RTAPT-OO-E @ _RTAPT-ENGINE-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-OO-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-OO-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        RTAPT-S-BUSY EXIT
    THEN
    \ No owner request may overlap a resource upload.
    _RTAPT-OO-E @ _RTAPT-JOB-IN-PROGRESS? IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-OO-OWNER @ 0= _RTAPT-OO-GEN @ 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-OO-RQ @ 0xFFFFFFFF U>
    _RTAPT-OO-XQ @ 0xFFFFFFFF U> OR
    _RTAPT-OO-OQ @ 0xFFFFFFFF U> OR
    _RTAPT-OO-SQ @ 0xFFFFFFFF U> OR IF RTAPT-S-INVALID EXIT THEN
    0 _RTAPT-OO-REUSED !
    0 _RTAPT-OO-PRIOR-GEN !
    _RTAPT-OO-OWNER @ _RTAPT-OO-E @ _RTAPT-OWNER-ID-FIND ?DUP IF
        DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE <> IF
            DROP RTAPT-S-BUSY EXIT
        THEN
        DUP _RTAPT-O.GENERATION @ _RTAPT-OO-GEN @ U< 0= IF
            DROP RTAPT-S-BUSY EXIT
        THEN
        DUP _RTAPT-O.GENERATION @ _RTAPT-OO-PRIOR-GEN !
        _RTAPT-OO-O ! -1 _RTAPT-OO-REUSED !
    ELSE
        _RTAPT-OO-E @ _RTAPT-OWNER-FREE-SLOT DUP 0= IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN _RTAPT-OO-O !
    THEN
    _RTAPT-OO-O @ RTAPT-OWNER-SIZE 0 FILL
    _RTAPT-OO-OWNER @ _RTAPT-OO-O @ _RTAPT-O.OWNER !
    _RTAPT-OO-GEN @ _RTAPT-OO-O @ _RTAPT-O.GENERATION !
    _RTAPT-OO-RQ @ _RTAPT-OO-O @ _RTAPT-O.REGIONS !
    _RTAPT-OO-XQ @ _RTAPT-OO-O @ _RTAPT-O.RESOURCES !
    _RTAPT-OO-OQ @ _RTAPT-OO-O @ _RTAPT-O.OBJECTS !
    _RTAPT-OO-SQ @ _RTAPT-OO-O @ _RTAPT-O.SERIES !
    _RTAPT-OO-RBQ @ _RTAPT-OO-O @ _RTAPT-O.RES-BYTES !
    _RTAPT-OO-UQ @ _RTAPT-OO-O @ _RTAPT-O.UTF8-BYTES !
    _RTAPT-OO-SLQ @ _RTAPT-OO-O @ _RTAPT-O.SAMPLES !
    _RTAPT-OO-PPQ @ _RTAPT-OO-O @ _RTAPT-O.PATH-POINTS !
    _RTAPT-OO-PRIOR-GEN @ _RTAPT-OO-O @ _RTAPT-O.PRIOR-GENERATION !
    _RTAPT-OO-REUSED @ IF RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED
        ELSE RTAPT-OWNER-ST-OPEN-QUEUED THEN
    _RTAPT-OO-O @ _RTAPT-O.STATE !
    _RTAPT-OO-REUSED @ 0= IF 1 _RTAPT-OO-E @ _RTAPT-E.OWNER-USED +! THEN
    _RTAPT-OO-O @ _RTAPT-OO-E @ _RTAPT-QUEUE-PUSH
    RTAPT-S-OK _RTAPT-OO-E @ _RTAPT-E.LAST-STATUS !
    RTAPT-S-OK ;

\ RTAPT-OWNER-RESIZE asks the terminal to change an open owner's reservation
\ to the complete quota set given.  Every quota must be at least the one
\ held, except the resource count and bytes, which may drop to what the
\ owner's committed resources use, so it can give space back.  The request
\ is queued like OPEN; the owner keeps its granted quotas until the terminal
\ answers, then is OPEN again with the new set if it said yes and the old
\ one if it had no room.  Asking for what is already held changes nothing
\ and succeeds at once.
: _RTAPT-OO-ASK<HELD?  ( -- flag )
    _RTAPT-OO-RQ @ _RTAPT-OO-O @ _RTAPT-O.REGIONS @ U<
    _RTAPT-OO-XQ @ _RTAPT-OO-O @ _RTAPT-O.RES-COUNT @ U< OR
    _RTAPT-OO-OQ @ _RTAPT-OO-O @ _RTAPT-O.OBJECTS @ U< OR
    _RTAPT-OO-SQ @ _RTAPT-OO-O @ _RTAPT-O.SERIES @ U< OR
    _RTAPT-OO-RBQ @ _RTAPT-OO-O @ _RTAPT-O.RES-USED-BYTES @ U< OR
    _RTAPT-OO-UQ @ _RTAPT-OO-O @ _RTAPT-O.UTF8-BYTES @ U< OR
    _RTAPT-OO-SLQ @ _RTAPT-OO-O @ _RTAPT-O.SAMPLES @ U< OR
    _RTAPT-OO-PPQ @ _RTAPT-OO-O @ _RTAPT-O.PATH-POINTS @ U< OR ;

: _RTAPT-OO-ASK=HELD?  ( -- flag )
    _RTAPT-OO-RQ @ _RTAPT-OO-O @ _RTAPT-O.REGIONS @ =
    _RTAPT-OO-XQ @ _RTAPT-OO-O @ _RTAPT-O.RESOURCES @ = AND
    _RTAPT-OO-OQ @ _RTAPT-OO-O @ _RTAPT-O.OBJECTS @ = AND
    _RTAPT-OO-SQ @ _RTAPT-OO-O @ _RTAPT-O.SERIES @ = AND
    _RTAPT-OO-RBQ @ _RTAPT-OO-O @ _RTAPT-O.RES-BYTES @ = AND
    _RTAPT-OO-UQ @ _RTAPT-OO-O @ _RTAPT-O.UTF8-BYTES @ = AND
    _RTAPT-OO-SLQ @ _RTAPT-OO-O @ _RTAPT-O.SAMPLES @ = AND
    _RTAPT-OO-PPQ @ _RTAPT-OO-O @ _RTAPT-O.PATH-POINTS @ = AND ;

: RTAPT-OWNER-RESIZE  ( owner generation region-q resource-q object-q series-q resource-byte-q utf8-byte-q sample-slot-q path-point-q engine -- status )
    _RTAPT-OO-E ! _RTAPT-OO-PPQ ! _RTAPT-OO-SLQ ! _RTAPT-OO-UQ ! _RTAPT-OO-RBQ !
    _RTAPT-OO-SQ ! _RTAPT-OO-OQ ! _RTAPT-OO-XQ ! _RTAPT-OO-RQ !
    _RTAPT-OO-GEN ! _RTAPT-OO-OWNER !
    _RTAPT-OO-E @ _RTAPT-ENGINE-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-OO-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-OO-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        RTAPT-S-BUSY EXIT
    THEN
    \ No owner request may overlap a resource upload.
    _RTAPT-OO-E @ _RTAPT-JOB-IN-PROGRESS? IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-OO-RQ @ 0xFFFFFFFF U>
    _RTAPT-OO-XQ @ 0xFFFFFFFF U> OR
    _RTAPT-OO-OQ @ 0xFFFFFFFF U> OR
    _RTAPT-OO-SQ @ 0xFFFFFFFF U> OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-OO-OWNER @ _RTAPT-OO-GEN @ _RTAPT-OO-E @ _RTAPT-OWNER-FIND
        DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN _RTAPT-OO-O !
    _RTAPT-OO-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF
        RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-OO-ASK<HELD? IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-OO-ASK=HELD? IF RTAPT-S-OK EXIT THEN
    _RTAPT-OO-RQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-REGIONS !
    _RTAPT-OO-XQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-RESOURCES !
    _RTAPT-OO-OQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-OBJECTS !
    _RTAPT-OO-SQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-SERIES !
    _RTAPT-OO-RBQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-RES-BYTES !
    _RTAPT-OO-UQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-UTF8-BYTES !
    _RTAPT-OO-SLQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-SAMPLES !
    _RTAPT-OO-PPQ @ _RTAPT-OO-O @ _RTAPT-O.ASK-PATH-POINTS !
    RTAPT-OWNER-ST-RESIZE-QUEUED _RTAPT-OO-O @ _RTAPT-O.STATE !
    _RTAPT-OO-O @ _RTAPT-OO-E @ _RTAPT-QUEUE-PUSH
    RTAPT-S-OK _RTAPT-OO-E @ _RTAPT-E.LAST-STATUS !
    RTAPT-S-OK ;

\ RTAPT-OWNER-QUOTAS@ copies an owner's granted quotas, REGIONS through
\ SAMPLES and then PATH-POINTS, into a caller's eight-cell record.  A
\ RESIZE that is still waiting is not yet part of them.
: RTAPT-OWNER-QUOTAS@  ( quotas owner generation engine -- status )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF 2DROP 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-OWNER-FIND DUP 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-O.STATE @ DUP RTAPT-OWNER-ST-OPEN =
    OVER RTAPT-OWNER-ST-RESIZE-QUEUED = OR
    SWAP RTAPT-OWNER-ST-RESIZING = OR 0= IF
        2DROP RTAPT-S-BUSY EXIT
    THEN
    2DUP _RTAPT-O.PATH-POINTS @ SWAP 56 + !
    _RTAPT-O.REGIONS SWAP 56 MOVE RTAPT-S-OK ;

\ Once admission has counted them, it keeps the owner quotas its candidate
\ needs here, with the engine they belong to; it reserves nothing.  A
\ producer reads them to open an owner of the right size, or to ask for more
\ space when a frame no longer fits.
VARIABLE _RTAPT-NEED-E
VARIABLE _RTAPT-NEED-REGIONS
VARIABLE _RTAPT-NEED-OBJECTS
VARIABLE _RTAPT-NEED-SERIES
VARIABLE _RTAPT-NEED-UTF8
VARIABLE _RTAPT-NEED-SAMPLES
VARIABLE _RTAPT-NEED-PATH-POINTS
\ The engine working storage the same candidate needs: operation records,
\ copy bytes and the controls its target adds to the control ledger.
VARIABLE _RTAPT-NEED-OPS
VARIABLE _RTAPT-NEED-COPY
VARIABLE _RTAPT-NEED-CONTROLS

\ RTAPT-ADMISSION-NEEDS@ copies the owner quotas the latest admission on
\ this engine found its candidate needs into a caller's eight-cell record,
\ in the same order.  The candidate never needs resources.  UNSUPPORTED when
\ that admission stopped before counting them.
: RTAPT-ADMISSION-NEEDS@  ( quotas engine -- status )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-NEED-E @ <> IF DROP RTAPT-S-UNSUPPORTED EXIT THEN
    DUP 64 0 FILL
    _RTAPT-NEED-REGIONS @ OVER !
    _RTAPT-NEED-OBJECTS @ OVER 16 + !
    _RTAPT-NEED-SERIES @ OVER 24 + !
    _RTAPT-NEED-UTF8 @ OVER 40 + !
    _RTAPT-NEED-SAMPLES @ OVER 48 + !
    _RTAPT-NEED-PATH-POINTS @ SWAP 56 + !
    RTAPT-S-OK ;

\ =====================================================================
\  Working storage that grows
\ =====================================================================
\
\ The operation, copy and control-ledger banks hold one transaction at a
\ time and the controls retained in the terminal.  With a memory source
\ attached they start small and grow to what an admitted candidate needs;
\ nothing is sized for the largest frame there could be.

\ RTAPT-MEMORY! attaches the caller's memory source.  The operation, copy
\ and control-ledger banks the engine was configured with must have come
\ from it; from then on they grow into it and are given back to it.
: RTAPT-MEMORY!  ( memory engine -- status )
    DUP _RTAPT-ENGINE-VALID? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    OVER MSRC-VALID? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.MEMORY @ IF 2DROP RTAPT-S-BUSY EXIT THEN
    TUCK _RTAPT-E.MEMORY ! 7 SWAP _RTAPT-E.MEMORY-OWNS ! RTAPT-S-OK ;

VARIABLE _RTAPT-SG-E
VARIABLE _RTAPT-SG-ASKED
VARIABLE _RTAPT-SG-OPS      VARIABLE _RTAPT-SG-OPS-A
VARIABLE _RTAPT-SG-COPY     VARIABLE _RTAPT-SG-COPY-A
VARIABLE _RTAPT-SG-LEDGER   VARIABLE _RTAPT-SG-LEDGER-A
VARIABLE _RTAPT-SG-OLD-OPS-A    VARIABLE _RTAPT-SG-OLD-OPS-U
VARIABLE _RTAPT-SG-OLD-COPY-A   VARIABLE _RTAPT-SG-OLD-COPY-U
VARIABLE _RTAPT-SG-OLD-LEDGER-A VARIABLE _RTAPT-SG-OLD-LEDGER-U

: _RTAPT-SG-MEMORY  ( -- memory )  _RTAPT-SG-E @ _RTAPT-E.MEMORY @ ;

\ N records of SIZE bytes and half again, in bytes.
: _RTAPT-SG-ROOM  ( n size -- bytes )
    SWAP DUP 1 RSHIFT + 1 MAX * ;

: _RTAPT-SG-ACTIVE-CONTROLS  ( engine -- n )
    0 SWAP DUP _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I OVER _RTAPT-CONTROL-LEDGER-NTH _RTAPT-CL.META @
        _RTAPT-CL-ACTIVE AND IF SWAP 1+ SWAP THEN
    LOOP DROP ;

\ Allocate one replacement bank of BYTES into the cell at VAR; on a refusal
\ note how much was asked for.
: _RTAPT-SG-TAKE  ( bytes var -- flag )
    >R DUP _RTAPT-SG-MEMORY MSRC-ALLOC DUP R> !
    IF DROP -1 ELSE _RTAPT-SG-ASKED ! 0 THEN ;

\ Give back every replacement bank this call allocated.
\ Blocks go back in the reverse of the order they were taken, so a heap
\ that reuses its newest free block first hands the same blocks out again.
: _RTAPT-SG-UNDO  ( -- )
    _RTAPT-SG-LEDGER-A @ ?DUP IF
        _RTAPT-SG-LEDGER @ _RTAPT-SG-MEMORY MSRC-FREE
    THEN
    _RTAPT-SG-COPY-A @ ?DUP IF _RTAPT-SG-COPY @ _RTAPT-SG-MEMORY MSRC-FREE THEN
    _RTAPT-SG-OPS-A @ ?DUP IF _RTAPT-SG-OPS @ _RTAPT-SG-MEMORY MSRC-FREE THEN ;

: _RTAPT-SG-REFUSED  ( -- asked held status )
    _RTAPT-SG-UNDO
    _RTAPT-SG-ASKED @ _RTAPT-SG-MEMORY MSRC-HELD@ RTAPT-S-CAPACITY ;

: _RTAPT-SG-SAVE  ( -- )
    _RTAPT-SG-E @ >R
    R@ _RTAPT-E.OPS-A @ _RTAPT-SG-OLD-OPS-A !
    R@ _RTAPT-E.OPS-U @ _RTAPT-SG-OLD-OPS-U !
    R@ _RTAPT-E.COPY-A @ _RTAPT-SG-OLD-COPY-A !
    R@ _RTAPT-E.COPY-U @ _RTAPT-SG-OLD-COPY-U !
    R@ _RTAPT-E.CONTROL-LEDGER-A @ _RTAPT-SG-OLD-LEDGER-A !
    R> _RTAPT-E.CONTROL-LEDGER-U @ _RTAPT-SG-OLD-LEDGER-U ! ;

: _RTAPT-SG-BIND  ( a u kind -- )
    _RTAPT-SG-E @ >R
    CASE
        1 OF DUP R@ _RTAPT-E.OPS-U ! RTAPT-OP-SIZE / R@ _RTAPT-E.OP-CAP !
             R@ _RTAPT-E.OPS-A ! ENDOF
        2 OF R@ _RTAPT-E.COPY-U ! R@ _RTAPT-E.COPY-A ! ENDOF
        4 OF DUP R@ _RTAPT-E.CONTROL-LEDGER-U !
             RTAPT-CONTROL-LEDGER-SIZE / R@ _RTAPT-E.CONTROL-LEDGER-CAP !
             R@ _RTAPT-E.CONTROL-LEDGER-A ! ENDOF
        >R 2DROP R>                      \ no other kind binds storage
    ENDCASE R> DROP ;

: _RTAPT-SG-RESTORE  ( -- )
    _RTAPT-SG-OLD-OPS-A @ _RTAPT-SG-OLD-OPS-U @ 1 _RTAPT-SG-BIND
    _RTAPT-SG-OLD-COPY-A @ _RTAPT-SG-OLD-COPY-U @ 2 _RTAPT-SG-BIND
    _RTAPT-SG-OLD-LEDGER-A @ _RTAPT-SG-OLD-LEDGER-U @ 4 _RTAPT-SG-BIND ;

\ RTAPT-STORAGE-GROW ( engine -- asked held status )
\   Grow the operation, copy and control-ledger banks to what the latest
\   admission on this engine needed, with half again of room, from the
\   attached memory source, while nothing is captured or awaited.  The
\   ledger keeps its entries; the other banks are empty between
\   transactions.  OK when a bank grew; UNSUPPORTED when none needed to or
\   no memory source is attached; CAPACITY when the source refused, with
\   ASKED the block it refused and HELD what it already holds (else 0 0).
: RTAPT-STORAGE-GROW  ( engine -- asked held status )
    DUP _RTAPT-SG-E !
    DUP _RTAPT-ENGINE-VALID? 0= IF DROP 0 0 RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.MEMORY @ 0= IF DROP 0 0 RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-NEED-E @ <> IF 0 0 RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-SG-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <>
    _RTAPT-SG-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> OR
    _RTAPT-SG-E @ _RTAPT-E.OP-COUNT @ OR
    _RTAPT-SG-E @ _RTAPT-E.COPY-USED @ OR IF 0 0 RTAPT-S-BUSY EXIT THEN
    0 _RTAPT-SG-OPS ! 0 _RTAPT-SG-COPY ! 0 _RTAPT-SG-LEDGER !
    0 _RTAPT-SG-OPS-A ! 0 _RTAPT-SG-COPY-A ! 0 _RTAPT-SG-LEDGER-A !
    0 _RTAPT-SG-ASKED !
    _RTAPT-NEED-OPS @ _RTAPT-SG-E @ _RTAPT-E.OP-CAP @ U> IF
        _RTAPT-NEED-OPS @ RTAPT-OP-SIZE _RTAPT-SG-ROOM _RTAPT-SG-OPS !
    THEN
    _RTAPT-NEED-COPY @ _RTAPT-SG-E @ _RTAPT-E.COPY-U @ U> IF
        _RTAPT-NEED-COPY @ 1 _RTAPT-SG-ROOM 7 + -8 AND _RTAPT-SG-COPY !
    THEN
    _RTAPT-SG-E @ _RTAPT-SG-ACTIVE-CONTROLS _RTAPT-NEED-CONTROLS @ +
        _RTAPT-SG-E @ _RTAPT-E.CONTROL-LEDGER-USED @ MAX
    DUP _RTAPT-SG-E @ _RTAPT-E.CONTROL-LEDGER-CAP @ U> IF
        RTAPT-CONTROL-LEDGER-SIZE _RTAPT-SG-ROOM _RTAPT-SG-LEDGER !
    ELSE DROP THEN
    _RTAPT-SG-OPS @ _RTAPT-SG-COPY @ OR _RTAPT-SG-LEDGER @ OR 0= IF
        0 0 RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-SG-OPS @ ?DUP IF
        _RTAPT-SG-OPS-A _RTAPT-SG-TAKE 0= IF _RTAPT-SG-REFUSED EXIT THEN
    THEN
    _RTAPT-SG-COPY @ ?DUP IF
        _RTAPT-SG-COPY-A _RTAPT-SG-TAKE 0= IF _RTAPT-SG-REFUSED EXIT THEN
    THEN
    _RTAPT-SG-LEDGER @ ?DUP IF
        _RTAPT-SG-LEDGER-A _RTAPT-SG-TAKE 0= IF _RTAPT-SG-REFUSED EXIT THEN
    THEN
    _RTAPT-SG-SAVE
    _RTAPT-SG-LEDGER-A @ IF
        \ The ledger's entries name owner records, never ledger slots.
        _RTAPT-SG-OLD-LEDGER-A @ _RTAPT-SG-LEDGER-A @
        _RTAPT-SG-E @ _RTAPT-E.CONTROL-LEDGER-USED @
            RTAPT-CONTROL-LEDGER-SIZE * DUP >R MOVE
        _RTAPT-SG-LEDGER-A @ R@ + _RTAPT-SG-LEDGER @ R> - 0 FILL
        _RTAPT-SG-LEDGER-A @ _RTAPT-SG-LEDGER @ 4 _RTAPT-SG-BIND
    THEN
    _RTAPT-SG-OPS-A @ IF _RTAPT-SG-OPS-A @ _RTAPT-SG-OPS @ 1 _RTAPT-SG-BIND THEN
    _RTAPT-SG-COPY-A @ IF
        _RTAPT-SG-COPY-A @ _RTAPT-SG-COPY @ 2 _RTAPT-SG-BIND
    THEN
    _RTAPT-SG-E @ _RTAPT-LAYOUT? 0= IF
        _RTAPT-SG-RESTORE _RTAPT-SG-UNDO 0 0 RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-SG-LEDGER-A @ IF
        _RTAPT-SG-OLD-LEDGER-A @ _RTAPT-SG-OLD-LEDGER-U @ 4
            _RTAPT-SG-E @ _RTAPT-BANK-RELEASE
    THEN
    _RTAPT-SG-COPY-A @ IF
        _RTAPT-SG-OLD-COPY-A @ _RTAPT-SG-OLD-COPY-U @ 2
            _RTAPT-SG-E @ _RTAPT-BANK-RELEASE
    THEN
    _RTAPT-SG-OPS-A @ IF
        _RTAPT-SG-OLD-OPS-A @ _RTAPT-SG-OLD-OPS-U @ 1
            _RTAPT-SG-E @ _RTAPT-BANK-RELEASE
    THEN
    7 _RTAPT-SG-E @ _RTAPT-E.MEMORY-OWNS !
    0 0 RTAPT-S-OK ;

: RTAPT-OWNER-STATE@  ( owner generation engine -- owner-state status )
    DUP _RTAPT-ENGINE-VALID? 0= IF 2DROP DROP RTAPT-OWNER-ST-FREE
        RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-READY-STATUS DROP
    _RTAPT-OWNER-FIND DUP 0= IF
        DROP RTAPT-OWNER-ST-FREE
        _RTAPT-OF-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
            _RTAPT-OF-E @ _RTAPT-E.LAST-STATUS @
        ELSE RTAPT-S-OK THEN EXIT
    THEN
    _RTAPT-O.STATE @ DUP RTAPT-OWNER-ST-QUARANTINED = IF
        _RTAPT-OF-E @ _RTAPT-E.LAST-STATUS @
    ELSE RTAPT-S-OK THEN ;

VARIABLE _RTAPT-OD-E
VARIABLE _RTAPT-OD-O
VARIABLE _RTAPT-OD-STATE

: RTAPT-OWNER-DROP  ( owner generation engine -- status )
    DUP _RTAPT-OD-E !
    DUP _RTAPT-ENGINE-VALID? 0= IF 2DROP DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF
        >R 2DROP DROP R> EXIT
    THEN DROP
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        2DROP DROP RTAPT-S-BUSY EXIT
    THEN
    DUP _RTAPT-JOB-IN-PROGRESS? IF 2DROP DROP RTAPT-S-BUSY EXIT THEN
    _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-OD-O ! _RTAPT-O.STATE @ DUP _RTAPT-OD-STATE !
    DUP RTAPT-OWNER-ST-OPEN = IF
        DROP RTAPT-OWNER-ST-DROP-QUEUED
    ELSE DUP RTAPT-OWNER-ST-TOMBSTONE = IF
        DROP RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED
    ELSE RTAPT-OWNER-ST-DROPPING = IF
        _RTAPT-OD-O @ _RTAPT-O.WIRE-STATUS @ DUP PT-TX-RESULT-INVALID =
        SWAP PT-TX-RESULT-STALE = OR 0= IF RTAPT-S-BUSY EXIT THEN
        RTAPT-OWNER-ST-DROP-RETRY-QUEUED
    ELSE RTAPT-S-BUSY EXIT THEN THEN THEN
    _RTAPT-OD-O @ _RTAPT-O.STATE !
    _RTAPT-OD-O @ _RTAPT-OD-E @ _RTAPT-QUEUE-PUSH
    RTAPT-S-OK _RTAPT-OD-E @ _RTAPT-E.LAST-STATUS !
    RTAPT-S-OK ;

\ =====================================================================
\  Caller-bounded retained candidate capture
\ =====================================================================

VARIABLE _RTAPT-BC-E

: _RTAPT-PENDING-CLEAR  ( engine -- )
    DUP _RTAPT-BC-E !
    _RTAPT-BC-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-BC-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        DUP _RTAPT-O.PENDING-SERIES OFF
        DUP _RTAPT-O.PENDING-SERIES-HIGH OFF
        DUP _RTAPT-O.PENDING-SAMPLES OFF
        DUP _RTAPT-O.PENDING-PATH-POINTS OFF
        DUP _RTAPT-O.PENDING-REGIONS OFF
        DUP _RTAPT-O.PENDING-REGION-HIGH OFF
        DUP _RTAPT-O.PENDING-REGION-DROPS OFF
        DUP _RTAPT-O.PENDING-OBJECTS OFF
        DUP _RTAPT-O.PENDING-OBJECT-HIGH OFF
        DUP _RTAPT-O.PENDING-CONTROLS OFF
        DUP _RTAPT-O.PENDING-CONTROL-HIGH OFF
        DUP _RTAPT-O.PENDING-CONTENT-ITEMS OFF
        DUP _RTAPT-O.PENDING-UTF8 OFF
        DUP _RTAPT-O.PENDING-CONTROL-REPLACEMENTS OFF
        DUP _RTAPT-O.PENDING-CONTROL-DROPS OFF
        DUP _RTAPT-O.PENDING-CONTENT-TARGET OFF
        _RTAPT-O.PENDING-UTF8-TARGET OFF
    LOOP DROP ;

: _RTAPT-UPDATE-METADATA-CLEAR  ( engine -- )
    DUP _RTAPT-E.UPDATE-STATE OFF
    DUP _RTAPT-E.COUPLING OFF
    DUP _RTAPT-E.COLS OFF
    DUP _RTAPT-E.ROWS OFF
    DUP _RTAPT-E.CELL-SPANS OFF
    DUP _RTAPT-E.CELLS OFF
    DUP _RTAPT-E.CELL-MODE OFF
    DUP _RTAPT-E.RET-MODE OFF
    DUP _RTAPT-E.DISPOSITION OFF
    DUP _RTAPT-E.OP-COUNT OFF
    DUP _RTAPT-E.COPY-USED OFF
    DUP _RTAPT-E.RET-BYTES OFF
    _RTAPT-E.SEND-INDEX OFF ;

: _RTAPT-CANDIDATE-DISCARD  ( engine -- )
    DUP _RTAPT-BC-E !
    DUP _RTAPT-E.OPS-A @ OVER _RTAPT-E.OP-COUNT @ RTAPT-OP-SIZE * 0 FILL
    DUP _RTAPT-E.COPY-A @ OVER _RTAPT-E.COPY-USED @ 0 FILL
    DUP _RTAPT-PENDING-CLEAR
    _RTAPT-UPDATE-METADATA-CLEAR ;

: _RTAPT-WIRE-REWIND  ( engine -- )
    DUP _RTAPT-E.COUPLING OFF
    DUP _RTAPT-E.COLS OFF
    DUP _RTAPT-E.ROWS OFF
    DUP _RTAPT-E.CELL-SPANS OFF
    DUP _RTAPT-E.CELLS OFF
    DUP _RTAPT-E.CELL-MODE OFF
    DUP _RTAPT-E.SEND-INDEX OFF
    DUP _RTAPT-E.RET-MODE @ PT-RET-NONE = IF
        _RTAPT-CANDIDATE-DISCARD
    ELSE
        RTAPT-UPDATE-SEALED SWAP _RTAPT-E.UPDATE-STATE !
    THEN ;

: RTAPT-USES-SESSION?  ( session engine -- flag )
    \ Session identity depends only on checked fixed storage.  It must not
    \ rescan a sealed caller-owned candidate when an adapter checks binding.
    DUP _RTAPT-ENGINE-STORAGE? 0= IF 2DROP 0 EXIT THEN
    _RTAPT-E.SESSION @ = ;

: RTAPT-STORAGE-DISJOINT?  ( a u engine -- flag )
    >R
    \ This authority query is deliberately stack-only.  Hybrid admission can
    \ use it to reject aliases before any provider validator scratch is safe
    \ to write; the exhaustive semantic audit remains at lifecycle boundaries.
    \ It accepts a kept geometry proof but never keeps one, proving the
    \ geometry itself when none holds.
    R@ RTAPT-ENGINE-SIZE _RTAPT-SPAN? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _RTAPT-E.MAGIC @ _RTAPT-ENGINE-MAGIC <> IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _RTAPT-LP-SAME? 0= IF
        R@ _RTAPT-LAYOUT-PROOF? 0= IF 2DROP R> DROP 0 EXIT THEN
    THEN
    R@ _RTAPT-TAILS? 0= IF 2DROP R> DROP 0 EXIT THEN

    OVER 0= OVER 0= OR IF 2DROP R> DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _RTAPT-E.SESSION @ PT-STORAGE-DISJOINT? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP R@ RTAPT-ENGINE-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP R@ _RTAPT-E.OWNERS-A @ R@ _RTAPT-E.OWNERS-U @
        MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _RTAPT-E.OPS-A @ R@ _RTAPT-E.OPS-U @
        MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _RTAPT-E.COPY-A @ R@ _RTAPT-E.COPY-U @
        MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _RTAPT-E.CONTROL-LEDGER-A @
        R@ _RTAPT-E.CONTROL-LEDGER-U @
        MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    2DROP R> DROP -1 ;

VARIABLE _RTAPT-BSD-A
VARIABLE _RTAPT-BSD-U
VARIABLE _RTAPT-BSD-E

\ Borrowed text is a byte span, not a construction record.  The caller has
\ already proved ENGINE storage geometry before this private nonalias check.
: _RTAPT-BYTE-SPAN-DISJOINT?  ( a u engine -- flag )
    _RTAPT-BSD-E ! _RTAPT-BSD-U ! _RTAPT-BSD-A !
    _RTAPT-BSD-A @ 0= _RTAPT-BSD-U @ 0= OR IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @ MSPAN-NONWRAPPING? 0= IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @ _RTAPT-BSD-E @ _RTAPT-E.SESSION @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @ _RTAPT-BSD-E @ RTAPT-ENGINE-SIZE
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @
        _RTAPT-BSD-E @ _RTAPT-E.OWNERS-A @
        _RTAPT-BSD-E @ _RTAPT-E.OWNERS-U @ MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @
        _RTAPT-BSD-E @ _RTAPT-E.OPS-A @
        _RTAPT-BSD-E @ _RTAPT-E.OPS-U @ MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @
        _RTAPT-BSD-E @ _RTAPT-E.COPY-A @
        _RTAPT-BSD-E @ _RTAPT-E.COPY-U @ MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-BSD-A @ _RTAPT-BSD-U @
        _RTAPT-BSD-E @ _RTAPT-E.CONTROL-LEDGER-A @
        _RTAPT-BSD-E @ _RTAPT-E.CONTROL-LEDGER-U @ MSPAN-OVERLAP? 0= ;

\ =====================================================================
\  Mutation-free initial GLYPH-RUN-plan admission
\ =====================================================================
\
\ This check proves the complete declared representation before OWNER_OPEN.
\ It borrows the plan and item span, but neither reserves an owner nor touches
\ the operation/copy banks.  RTAPT-LIMITS@ may refresh only the engine's
\ designated negotiated-limits scratch; ordinary structural loss retains the
\ engine's existing quarantine semantics.  The strictly monotone item walk
\ leaves LAST-OBJECT as identity/order high-water only.  COUNT is the exact
\ logical object reservation; the operation reservation remains COUNT + 1.

VARIABLE _RTAPT-LPF-PLAN
VARIABLE _RTAPT-LPF-E
VARIABLE _RTAPT-LPF-LIMITS
VARIABLE _RTAPT-LPF-ITEMS-A
VARIABLE _RTAPT-LPF-ITEMS-U
VARIABLE _RTAPT-LPF-COUNT
VARIABLE _RTAPT-LPF-ITEM
VARIABLE _RTAPT-LPF-OWNER
VARIABLE _RTAPT-LPF-GEN
VARIABLE _RTAPT-LPF-SURFACE-COLS
VARIABLE _RTAPT-LPF-SURFACE-ROWS
VARIABLE _RTAPT-LPF-REGION-ID
VARIABLE _RTAPT-LPF-REGION-X
VARIABLE _RTAPT-LPF-REGION-Y
VARIABLE _RTAPT-LPF-REGION-COLS
VARIABLE _RTAPT-LPF-REGION-ROWS
VARIABLE _RTAPT-LPF-CLIP-X
VARIABLE _RTAPT-LPF-CLIP-Y
VARIABLE _RTAPT-LPF-CLIP-COLS
VARIABLE _RTAPT-LPF-CLIP-ROWS
VARIABLE _RTAPT-LPF-REGION-Z
VARIABLE _RTAPT-LPF-REGION-FLAGS
VARIABLE _RTAPT-LPF-REQUESTED-SERIES
VARIABLE _RTAPT-LPF-REQUESTED-SAMPLES
VARIABLE _RTAPT-LPF-REQUESTED-PATH-POINTS
VARIABLE _RTAPT-LPF-REQUESTED-REGIONS
VARIABLE _RTAPT-LPF-LAST-OBJECT
VARIABLE _RTAPT-LPF-OBJECT
VARIABLE _RTAPT-LPF-VISIBLE
VARIABLE _RTAPT-LPF-TEXT-CAP
VARIABLE _RTAPT-LPF-MAX-TEXT-CAP
VARIABLE _RTAPT-LPF-UTF8
VARIABLE _RTAPT-LPF-COPY-BYTES
VARIABLE _RTAPT-LPF-OPS
VARIABLE _RTAPT-LPF-TX-BYTES
VARIABLE _RTAPT-LPF-STATUS
VARIABLE _RTAPT-LPF-NEXT
VARIABLE _RTAPT-LPF-ROW-END
VARIABLE _RTAPT-LPF-COL-END
VARIABLE _RTAPT-LPF-SA
VARIABLE _RTAPT-LPF-SB
VARIABLE _RTAPT-LPF-SS

VARIABLE _RTAPT-LPF-OWNER-RECORD
VARIABLE _RTAPT-LPF-MATCH
VARIABLE _RTAPT-LPF-FREE
VARIABLE _RTAPT-LPF-REUSE
VARIABLE _RTAPT-LPF-OCCUPIED
VARIABLE _RTAPT-LPF-STATE
VARIABLE _RTAPT-LPF-LIVE
VARIABLE _RTAPT-LPF-AGG-REGIONS
VARIABLE _RTAPT-LPF-AGG-RESOURCES
VARIABLE _RTAPT-LPF-AGG-OBJECTS
VARIABLE _RTAPT-LPF-AGG-SERIES
VARIABLE _RTAPT-LPF-AGG-RES-BYTES
VARIABLE _RTAPT-LPF-AGG-UTF8
VARIABLE _RTAPT-LPF-AGG-SAMPLES
VARIABLE _RTAPT-LPF-AGG-PATH-POINTS

: _RTAPT-LPF-SCRUB  ( -- )
    0 _RTAPT-LPF-PLAN ! 0 _RTAPT-LPF-E ! 0 _RTAPT-LPF-LIMITS !
    0 _RTAPT-LPF-ITEMS-A ! 0 _RTAPT-LPF-ITEMS-U !
    0 _RTAPT-LPF-COUNT ! 0 _RTAPT-LPF-ITEM !
    0 _RTAPT-LPF-OWNER ! 0 _RTAPT-LPF-GEN !
    0 _RTAPT-LPF-SURFACE-COLS ! 0 _RTAPT-LPF-SURFACE-ROWS !
    0 _RTAPT-LPF-REGION-ID ! 0 _RTAPT-LPF-REGION-X !
    0 _RTAPT-LPF-REGION-Y ! 0 _RTAPT-LPF-REGION-COLS !
    0 _RTAPT-LPF-REGION-ROWS !
    0 _RTAPT-LPF-CLIP-X ! 0 _RTAPT-LPF-CLIP-Y !
    0 _RTAPT-LPF-CLIP-COLS ! 0 _RTAPT-LPF-CLIP-ROWS !
    0 _RTAPT-LPF-REGION-Z ! 0 _RTAPT-LPF-REGION-FLAGS !
    0 _RTAPT-LPF-REQUESTED-SERIES ! 0 _RTAPT-LPF-REQUESTED-SAMPLES !
    0 _RTAPT-LPF-REQUESTED-PATH-POINTS ! 0 _RTAPT-LPF-AGG-PATH-POINTS !
    0 _RTAPT-LPF-REQUESTED-REGIONS ! 0 _RTAPT-LPF-LAST-OBJECT !
    0 _RTAPT-LPF-OBJECT ! 0 _RTAPT-LPF-VISIBLE !
    0 _RTAPT-LPF-TEXT-CAP ! 0 _RTAPT-LPF-MAX-TEXT-CAP !
    0 _RTAPT-LPF-UTF8 ! 0 _RTAPT-LPF-COPY-BYTES !
    0 _RTAPT-LPF-OPS ! 0 _RTAPT-LPF-TX-BYTES ! 0 _RTAPT-LPF-STATUS !
    0 _RTAPT-LPF-NEXT ! 0 _RTAPT-LPF-ROW-END !
    0 _RTAPT-LPF-COL-END ! 0 _RTAPT-LPF-SA !
    0 _RTAPT-LPF-SB ! 0 _RTAPT-LPF-SS !
    0 _RTAPT-LPF-OWNER-RECORD ! 0 _RTAPT-LPF-MATCH !
    0 _RTAPT-LPF-FREE ! 0 _RTAPT-LPF-REUSE !
    0 _RTAPT-LPF-OCCUPIED ! 0 _RTAPT-LPF-STATE !
    0 _RTAPT-LPF-LIVE !
    0 _RTAPT-LPF-AGG-REGIONS ! 0 _RTAPT-LPF-AGG-RESOURCES !
    0 _RTAPT-LPF-AGG-OBJECTS ! 0 _RTAPT-LPF-AGG-SERIES !
    0 _RTAPT-LPF-AGG-RES-BYTES ! 0 _RTAPT-LPF-AGG-UTF8 !
    0 _RTAPT-LPF-AGG-SAMPLES !
    ;

: _RTAPT-LPF-BOOL?  ( value -- flag )
    DUP 0= SWAP -1 = OR ;

0x006F CONSTANT _RTAPT-GLYPH-RUN-ATTR-MASK

: _RTAPT-GLYPH-RUN-ATTRS?  ( attrs -- flag )
    DUP _RTAPT-U16? 0= IF DROP 0 EXIT THEN
    _RTAPT-GLYPH-RUN-ATTR-MASK INVERT AND 0= ;

: _RTAPT-LPF-CAPACITY-FAIL  ( -- flag )
    RTAPT-S-CAPACITY _RTAPT-LPF-STATUS ! 0 ;

\ Checked native signed addition without borrowing the return stack.  This is
\ used from a DO loop, where R is the loop counter.
: _RTAPT-LPF-SADD?  ( a b -- sum flag )
    _RTAPT-LPF-SB ! _RTAPT-LPF-SA !
    _RTAPT-LPF-SA @ _RTAPT-LPF-SB @ + DUP _RTAPT-LPF-SS ! DROP
    _RTAPT-LPF-SA @ _RTAPT-LPF-SS @ XOR
    _RTAPT-LPF-SB @ _RTAPT-LPF-SS @ XOR AND 0< IF
        0 0 EXIT
    THEN
    _RTAPT-LPF-SS @ -1 ;

\ Shared CELL_RECT32 REGION validation.  Every scalar is copied into private
\ scratch so callers may invoke this from capture/publication DO loops without
\ borrowing the return stack that owns the loop counter.
VARIABLE _RTAPT-RGV-X
VARIABLE _RTAPT-RGV-Y
VARIABLE _RTAPT-RGV-COLS
VARIABLE _RTAPT-RGV-ROWS
VARIABLE _RTAPT-RGV-CLIP-X
VARIABLE _RTAPT-RGV-CLIP-Y
VARIABLE _RTAPT-RGV-CLIP-COLS
VARIABLE _RTAPT-RGV-CLIP-ROWS
VARIABLE _RTAPT-RGV-FLAGS
VARIABLE _RTAPT-RGV-SURFACE-COLS
VARIABLE _RTAPT-RGV-SURFACE-ROWS
VARIABLE _RTAPT-RGV-X-END
VARIABLE _RTAPT-RGV-Y-END
VARIABLE _RTAPT-RGV-CLIP-X-END
VARIABLE _RTAPT-RGV-CLIP-Y-END

: _RTAPT-RGV-FINISH  ( flag -- flag )
    0 _RTAPT-RGV-X ! 0 _RTAPT-RGV-Y !
    0 _RTAPT-RGV-COLS ! 0 _RTAPT-RGV-ROWS !
    0 _RTAPT-RGV-CLIP-X ! 0 _RTAPT-RGV-CLIP-Y !
    0 _RTAPT-RGV-CLIP-COLS ! 0 _RTAPT-RGV-CLIP-ROWS !
    0 _RTAPT-RGV-FLAGS !
    0 _RTAPT-RGV-SURFACE-COLS ! 0 _RTAPT-RGV-SURFACE-ROWS !
    0 _RTAPT-RGV-X-END ! 0 _RTAPT-RGV-Y-END !
    0 _RTAPT-RGV-CLIP-X-END ! 0 _RTAPT-RGV-CLIP-Y-END ! ;

: _RTAPT-REGION-INTRINSIC-BODY?  ( -- flag )
    _RTAPT-RGV-X @ _RTAPT-I32? 0=
    _RTAPT-RGV-Y @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-RGV-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-RGV-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-X @ _RTAPT-U32? 0=
    _RTAPT-RGV-CLIP-Y @ _RTAPT-U32? 0= OR
    _RTAPT-RGV-CLIP-COLS @ _RTAPT-U32? 0= OR
    _RTAPT-RGV-CLIP-ROWS @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-RGV-FLAGS @ _RTAPT-REGION-F-MASK INVERT AND IF 0 EXIT THEN

    _RTAPT-RGV-X @ _RTAPT-RGV-COLS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-RGV-X-END !
    _RTAPT-RGV-Y @ _RTAPT-RGV-ROWS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-RGV-Y-END !

    _RTAPT-RGV-FLAGS @ _RTAPT-REGION-F-CLIPPED AND 0= IF
        _RTAPT-RGV-CLIP-X @ _RTAPT-RGV-CLIP-Y @ OR
        _RTAPT-RGV-CLIP-COLS @ OR _RTAPT-RGV-CLIP-ROWS @ OR 0= EXIT
    THEN
    _RTAPT-RGV-CLIP-X @ _RTAPT-RGV-CLIP-Y @ OR
    _RTAPT-RGV-CLIP-COLS @ OR _RTAPT-RGV-CLIP-ROWS @ OR 0= IF -1 EXIT THEN
    _RTAPT-RGV-CLIP-COLS @ 0= _RTAPT-RGV-CLIP-ROWS @ 0= OR IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-X @ _RTAPT-RGV-CLIP-COLS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP 0xFFFFFFFF U> IF DROP 0 EXIT THEN _RTAPT-RGV-CLIP-X-END !
    _RTAPT-RGV-CLIP-Y @ _RTAPT-RGV-CLIP-ROWS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP 0xFFFFFFFF U> IF DROP 0 EXIT THEN _RTAPT-RGV-CLIP-Y-END !
    _RTAPT-RGV-CLIP-X @ _RTAPT-RGV-X @ < IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-X-END @ _RTAPT-RGV-X-END @ > IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-Y @ _RTAPT-RGV-Y @ < IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-Y-END @ _RTAPT-RGV-Y-END @ > IF 0 EXIT THEN
    -1 ;

: _RTAPT-REGION-GEOMETRY-BODY?  ( -- flag )
    _RTAPT-RGV-SURFACE-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-RGV-SURFACE-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF
        0 EXIT
    THEN
    _RTAPT-REGION-INTRINSIC-BODY? 0= IF 0 EXIT THEN
    _RTAPT-RGV-FLAGS @ _RTAPT-REGION-F-CLIPPED AND 0= IF -1 EXIT THEN
    _RTAPT-RGV-CLIP-X @ _RTAPT-RGV-CLIP-Y @ OR
    _RTAPT-RGV-CLIP-COLS @ OR _RTAPT-RGV-CLIP-ROWS @ OR 0= IF -1 EXIT THEN
    _RTAPT-RGV-CLIP-X-END @ _RTAPT-RGV-SURFACE-COLS @ U> IF 0 EXIT THEN
    _RTAPT-RGV-CLIP-Y-END @ _RTAPT-RGV-SURFACE-ROWS @ U> 0= ;

: _RTAPT-REGION-INTRINSIC?
  ( x y cols rows clip-x clip-y clip-cols clip-rows flags -- flag )
    _RTAPT-RGV-FLAGS ! _RTAPT-RGV-CLIP-ROWS ! _RTAPT-RGV-CLIP-COLS !
    _RTAPT-RGV-CLIP-Y ! _RTAPT-RGV-CLIP-X !
    _RTAPT-RGV-ROWS ! _RTAPT-RGV-COLS ! _RTAPT-RGV-Y ! _RTAPT-RGV-X !
    _RTAPT-REGION-INTRINSIC-BODY? _RTAPT-RGV-FINISH ;

: _RTAPT-REGION-GEOMETRY?
  ( x y cols rows clip-x clip-y clip-cols clip-rows flags surface-cols surface-rows -- flag )
    _RTAPT-RGV-SURFACE-ROWS ! _RTAPT-RGV-SURFACE-COLS !
    _RTAPT-RGV-FLAGS ! _RTAPT-RGV-CLIP-ROWS ! _RTAPT-RGV-CLIP-COLS !
    _RTAPT-RGV-CLIP-Y ! _RTAPT-RGV-CLIP-X !
    _RTAPT-RGV-ROWS ! _RTAPT-RGV-COLS ! _RTAPT-RGV-Y ! _RTAPT-RGV-X !
    _RTAPT-REGION-GEOMETRY-BODY? _RTAPT-RGV-FINISH ;

: _RTAPT-LPF-HEADER?  ( -- flag )
    _RTAPT-LPF-PLAN @ RTAPT-GLYPH-RUN-PLAN-SIZE _RTAPT-SPAN? 0= IF
        0 EXIT
    THEN
    _RTAPT-LPF-PLAN @ _RTAPT-LP.OWNER @ _RTAPT-LPF-OWNER !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.GENERATION @ _RTAPT-LPF-GEN !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.SURFACE-COLS @
        _RTAPT-LPF-SURFACE-COLS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.SURFACE-ROWS @
        _RTAPT-LPF-SURFACE-ROWS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-ID @ _RTAPT-LPF-REGION-ID !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-X @ _RTAPT-LPF-REGION-X !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-Y @ _RTAPT-LPF-REGION-Y !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-COLS @ _RTAPT-LPF-REGION-COLS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-ROWS @ _RTAPT-LPF-REGION-ROWS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.CLIP-X @ _RTAPT-LPF-CLIP-X !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.CLIP-Y @ _RTAPT-LPF-CLIP-Y !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.CLIP-COLS @ _RTAPT-LPF-CLIP-COLS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.CLIP-ROWS @ _RTAPT-LPF-CLIP-ROWS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-Z @ _RTAPT-LPF-REGION-Z !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.REGION-FLAGS @
        _RTAPT-LPF-REGION-FLAGS !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.ITEMS-A @ _RTAPT-LPF-ITEMS-A !
    _RTAPT-LPF-PLAN @ _RTAPT-LP.ITEMS-U @ _RTAPT-LPF-ITEMS-U !

    _RTAPT-LPF-OWNER @ 0= _RTAPT-LPF-GEN @ 0= OR
    _RTAPT-LPF-REGION-ID @ 0= OR IF 0 EXIT THEN
    _RTAPT-LPF-REGION-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-PLAN @ _RTAPT-LP.RESERVED @ IF 0 EXIT THEN
    _RTAPT-LPF-REGION-X @ _RTAPT-LPF-REGION-Y @
    _RTAPT-LPF-REGION-COLS @ _RTAPT-LPF-REGION-ROWS @
    _RTAPT-LPF-CLIP-X @ _RTAPT-LPF-CLIP-Y @
    _RTAPT-LPF-CLIP-COLS @ _RTAPT-LPF-CLIP-ROWS @
    _RTAPT-LPF-REGION-FLAGS @
    _RTAPT-LPF-SURFACE-COLS @ _RTAPT-LPF-SURFACE-ROWS @
        _RTAPT-REGION-GEOMETRY? 0= IF 0 EXIT THEN
    _RTAPT-LPF-REGION-FLAGS @ _RTAPT-BATCH-ONLY-REGION? IF 0 EXIT THEN

    _RTAPT-LPF-ITEMS-A @ _RTAPT-LPF-ITEMS-U @ _RTAPT-SPAN? 0= IF
        0 EXIT
    THEN
    _RTAPT-LPF-ITEMS-U @ RTAPT-GLYPH-RUN-PLAN-ITEM-SIZE MOD IF 0 EXIT THEN
    _RTAPT-LPF-ITEMS-U @ RTAPT-GLYPH-RUN-PLAN-ITEM-SIZE /
        DUP _RTAPT-LPF-COUNT !
    DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-LPF-PLAN @ RTAPT-GLYPH-RUN-PLAN-SIZE
        _RTAPT-LPF-ITEMS-A @ _RTAPT-LPF-ITEMS-U @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RTAPT-LPF-PLAN @ RTAPT-GLYPH-RUN-PLAN-SIZE _RTAPT-LPF-E @
        RTAPT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEMS-A @ _RTAPT-LPF-ITEMS-U @ _RTAPT-LPF-E @
        RTAPT-STORAGE-DISJOINT? ;

: _RTAPT-LPF-ITEM?  ( item -- flag )
    _RTAPT-LPF-ITEM !
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.OBJECT @ DUP _RTAPT-LPF-OBJECT !
    DUP 0= SWAP _RTAPT-LPF-LAST-OBJECT @ U> 0= OR IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.PARENT @ IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.ROW @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.COL @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.HEIGHT @ DUP 0=
        SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.WIDTH @ DUP 0=
        SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.ROOT-HEIGHT @
        _RTAPT-LPF-REGION-ROWS @ <> IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.ROOT-WIDTH @
        _RTAPT-LPF-REGION-COLS @ <> IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.VISIBLE @ DUP
        _RTAPT-LPF-VISIBLE ! _RTAPT-LPF-BOOL? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.FG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.BG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.ATTRS @
        _RTAPT-GLYPH-RUN-ATTRS? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.TEXT-CAPACITY @ DUP
        _RTAPT-LPF-TEXT-CAP ! _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.RESERVED @ IF 0 EXIT THEN

    _RTAPT-LPF-ITEM @ _RTAPT-LPI.ROW @
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.HEIGHT @
        _RTAPT-LPF-SADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-LPF-ROW-END !
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.COL @
    _RTAPT-LPF-ITEM @ _RTAPT-LPI.WIDTH @
        _RTAPT-LPF-SADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-LPF-COL-END !
    _RTAPT-LPF-VISIBLE @ IF
        _RTAPT-LPF-ITEM @ _RTAPT-LPI.ROW @
            _RTAPT-LPF-REGION-ROWS @ < 0=
        _RTAPT-LPF-ROW-END @ 0> 0= OR
        _RTAPT-LPF-ITEM @ _RTAPT-LPI.COL @
            _RTAPT-LPF-REGION-COLS @ < 0= OR
        _RTAPT-LPF-COL-END @ 0> 0= OR IF 0 EXIT THEN
    THEN

    _RTAPT-LPF-UTF8 @ _RTAPT-LPF-TEXT-CAP @
        _RTAPT-UADD? 0= IF
        DROP _RTAPT-LPF-CAPACITY-FAIL EXIT
    THEN _RTAPT-LPF-NEXT !
    _RTAPT-LPF-TEXT-CAP @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED
        _RTAPT-UADD? 0= IF
        DROP _RTAPT-LPF-CAPACITY-FAIL EXIT
    THEN
    _RTAPT-ALIGN8? 0= IF DROP _RTAPT-LPF-CAPACITY-FAIL EXIT THEN
    _RTAPT-LPF-COPY-BYTES @ SWAP _RTAPT-UADD? 0= IF
        DROP _RTAPT-LPF-CAPACITY-FAIL EXIT
    THEN
    _RTAPT-LPF-COPY-BYTES !
    _RTAPT-LPF-NEXT @ _RTAPT-LPF-UTF8 !
    _RTAPT-LPF-TEXT-CAP @ _RTAPT-LPF-MAX-TEXT-CAP @ U> IF
        _RTAPT-LPF-TEXT-CAP @ _RTAPT-LPF-MAX-TEXT-CAP !
    THEN
    _RTAPT-LPF-OBJECT @ _RTAPT-LPF-LAST-OBJECT !
    -1 ;

: _RTAPT-LPF-ARITHMETIC?  ( -- flag )
    RTAPT-S-INVALID _RTAPT-LPF-STATUS !
    0 _RTAPT-LPF-LAST-OBJECT ! 0 _RTAPT-LPF-MAX-TEXT-CAP !
    0 _RTAPT-LPF-UTF8 !
    _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-LPF-COPY-BYTES !
    _RTAPT-LPF-COUNT @ 0 ?DO
        _RTAPT-LPF-ITEMS-A @ I RTAPT-GLYPH-RUN-PLAN-ITEM-SIZE * +
            _RTAPT-LPF-ITEM? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    _RTAPT-LPF-COUNT @ 1 _RTAPT-UADD? 0= IF
        DROP _RTAPT-LPF-CAPACITY-FAIL EXIT
    THEN
    DUP _RTAPT-U32? 0= IF DROP _RTAPT-LPF-CAPACITY-FAIL EXIT THEN
    _RTAPT-LPF-OPS !
    _RTAPT-LPF-COUNT @ _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP _RTAPT-LPF-CAPACITY-FAIL EXIT THEN
    _RTAPT-LPF-UTF8 @ _RTAPT-UADD? 0= IF
        DROP _RTAPT-LPF-CAPACITY-FAIL EXIT
    THEN
    _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-REGION-DEFINE-FRAME-BYTES +
        _RTAPT-UADD? 0= IF DROP _RTAPT-LPF-CAPACITY-FAIL EXIT THEN
    _RTAPT-LPF-TX-BYTES !
    -1 ;

\ These states still carry or may have reserved live-owner quotas.  Stable
\ TOMBSTONE records do not; in-flight tombstone drop also carries no quotas.
: _RTAPT-LPF-RESERVATION?  ( owner-state -- flag )
    DUP RTAPT-OWNER-ST-OPEN-QUEUED =
    OVER RTAPT-OWNER-ST-OPENING = OR
    OVER RTAPT-OWNER-ST-OPEN = OR
    OVER RTAPT-OWNER-ST-DROP-QUEUED = OR
    OVER RTAPT-OWNER-ST-DROPPING = OR
    OVER RTAPT-OWNER-ST-DROP-RETRY-QUEUED = OR
    OVER RTAPT-OWNER-ST-DROP-RETRY-DROPPING = OR
    OVER RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED = OR
    OVER RTAPT-OWNER-ST-TOMBSTONE-OPENING = OR
    OVER RTAPT-OWNER-ST-RESIZE-QUEUED = OR
    OVER RTAPT-OWNER-ST-RESIZING = OR
    SWAP RTAPT-OWNER-ST-QUARANTINED = OR ;

: _RTAPT-LPF-OWNER-STATE?  ( owner-state -- flag )
    RTAPT-OWNER-ST-RESIZING U> 0= ;

\ The caller reaches owner admission only after proving the lifecycle queue
\ empty and ACTIVE-KIND none.  At that stable boundary, a non-FREE record can
\ only be OPEN or a settled TOMBSTONE; any queued/opening/dropping state would
\ be orphaned from the lifecycle authority which must drive it.
: _RTAPT-LPF-ADMISSION-STATE?  ( owner-state -- flag )
    DUP RTAPT-OWNER-ST-FREE =
    OVER RTAPT-OWNER-ST-OPEN = OR
    SWAP RTAPT-OWNER-ST-TOMBSTONE = OR ;

: _RTAPT-LPF-OWNER-QUOTAS?  ( -- flag )
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.REGIONS @ _RTAPT-U32?
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.RESOURCES @ _RTAPT-U32? AND
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.OBJECTS @ _RTAPT-U32? AND
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.SERIES @ _RTAPT-U32? AND ;

: _RTAPT-LPF-OWNER-QUOTAS-ZERO?  ( -- flag )
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.REGIONS @
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.RESOURCES @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.OBJECTS @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.SERIES @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.RES-BYTES @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.UTF8-BYTES @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.SAMPLES @ OR
    _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.PATH-POINTS @ OR 0= ;

: _RTAPT-LPF-ADD-OWNER-QUOTAS  ( -- flag )
    _RTAPT-LPF-LIVE @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-LPF-LIVE !
    _RTAPT-LPF-AGG-REGIONS @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.REGIONS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-REGIONS !
    _RTAPT-LPF-AGG-RESOURCES @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.RESOURCES @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-RESOURCES !
    _RTAPT-LPF-AGG-OBJECTS @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.OBJECTS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-OBJECTS !
    _RTAPT-LPF-AGG-SERIES @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.SERIES @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-SERIES !
    _RTAPT-LPF-AGG-RES-BYTES @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.RES-BYTES @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-RES-BYTES !
    _RTAPT-LPF-AGG-UTF8 @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.UTF8-BYTES @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-UTF8 !
    _RTAPT-LPF-AGG-SAMPLES @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.SAMPLES @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-SAMPLES !
    _RTAPT-LPF-AGG-PATH-POINTS @
        _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.PATH-POINTS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-LPF-AGG-PATH-POINTS !
    -1 ;

: _RTAPT-LPF-OWNER-ADMISSION  ( -- status )
    0 _RTAPT-LPF-MATCH ! 0 _RTAPT-LPF-FREE ! 0 _RTAPT-LPF-REUSE !
    0 _RTAPT-LPF-OCCUPIED !
    0 _RTAPT-LPF-LIVE ! 0 _RTAPT-LPF-AGG-REGIONS !
    0 _RTAPT-LPF-AGG-RESOURCES ! 0 _RTAPT-LPF-AGG-OBJECTS !
    0 _RTAPT-LPF-AGG-SERIES ! 0 _RTAPT-LPF-AGG-RES-BYTES !
    0 _RTAPT-LPF-AGG-UTF8 ! 0 _RTAPT-LPF-AGG-SAMPLES !
    0 _RTAPT-LPF-AGG-PATH-POINTS !
    _RTAPT-LPF-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        I _RTAPT-LPF-E @ _RTAPT-OWNER-NTH DUP
            _RTAPT-LPF-OWNER-RECORD !
        _RTAPT-O.STATE @ DUP _RTAPT-LPF-STATE !
        _RTAPT-LPF-STATE @ _RTAPT-LPF-OWNER-STATE? 0= IF
            DROP RTAPT-S-INVALID UNLOOP EXIT
        THEN
        _RTAPT-LPF-STATE @ _RTAPT-LPF-ADMISSION-STATE? 0= IF
            DROP RTAPT-S-INVALID UNLOOP EXIT
        THEN
        RTAPT-OWNER-ST-FREE = IF
            -1 _RTAPT-LPF-FREE !
        ELSE
            _RTAPT-LPF-OCCUPIED @ 1 _RTAPT-UADD? 0= IF
                DROP RTAPT-S-INVALID UNLOOP EXIT
            THEN
            _RTAPT-LPF-OCCUPIED !
            _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.OWNER @ 0=
            _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.GENERATION @ 0= OR
            _RTAPT-LPF-OWNER-QUOTAS? 0= OR IF
                RTAPT-S-INVALID UNLOOP EXIT
            THEN
            _RTAPT-LPF-OWNER-RECORD @ _RTAPT-O.OWNER @
                _RTAPT-LPF-OWNER @ = IF
                _RTAPT-LPF-MATCH @ IF RTAPT-S-INVALID UNLOOP EXIT THEN
                _RTAPT-LPF-OWNER-RECORD @ _RTAPT-LPF-MATCH !
            THEN
            _RTAPT-LPF-STATE @ _RTAPT-LPF-RESERVATION? IF
                _RTAPT-LPF-ADD-OWNER-QUOTAS 0= IF
                    RTAPT-S-CAPACITY UNLOOP EXIT
                THEN
            ELSE
                \ Every valid non-reserving state is a tombstone phase; a
                \ settled drop has already released all quota authority.
                _RTAPT-LPF-OWNER-QUOTAS-ZERO? 0= IF
                    RTAPT-S-INVALID UNLOOP EXIT
                THEN
            THEN
        THEN
    LOOP

    \ OWNER-USED is authoritative bookkeeping, but admission must also prove
    \ it still exactly describes the concrete record bank before relying on
    \ either the recorded capacity or a free-slot observation.
    _RTAPT-LPF-OCCUPIED @
        _RTAPT-LPF-E @ _RTAPT-E.OWNER-USED @ <> IF
        RTAPT-S-INVALID EXIT
    THEN

    _RTAPT-LPF-MATCH @ ?DUP IF
        DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE <> IF
            DROP RTAPT-S-BUSY EXIT
        THEN
        _RTAPT-O.GENERATION @ _RTAPT-LPF-GEN @ U< 0= IF
            RTAPT-S-BUSY EXIT
        THEN
        -1 _RTAPT-LPF-REUSE !
    ELSE
        _RTAPT-LPF-FREE @ 0= IF RTAPT-S-CAPACITY EXIT THEN
    THEN

    _RTAPT-LPF-OCCUPIED @
    _RTAPT-LPF-REUSE @ IF 0 ELSE 1 THEN
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-LPF-E @ _RTAPT-E.OWNER-CAP @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-LIMITS @ _RTAPT-L.OWNER-RECORDS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-LIVE @ 1 _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-LIMITS @ _RTAPT-L.LIVE-OWNERS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-REGIONS @ _RTAPT-LPF-REQUESTED-REGIONS @
        _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-LIMITS @ _RTAPT-L.REGIONS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    \ OWNER_OPEN reserves the exact shared glyph-object/control count.  Sparse
    \ IDs remain namespace identity and do not inflate the reservation.
    _RTAPT-LPF-AGG-OBJECTS @ _RTAPT-LPF-COUNT @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LPF-LIMITS @ _RTAPT-L.OBJECTS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-UTF8 @ _RTAPT-LPF-UTF8 @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LPF-LIMITS @ _RTAPT-L.UTF8-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-RESOURCES @
        _RTAPT-LPF-LIMITS @ _RTAPT-L.RESOURCES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-SERIES @ _RTAPT-LPF-REQUESTED-SERIES @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-LPF-LIMITS @ _RTAPT-L.SERIES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-RES-BYTES @
        _RTAPT-LPF-LIMITS @ _RTAPT-L.RESOURCE-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-SAMPLES @ _RTAPT-LPF-REQUESTED-SAMPLES @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-LPF-LIMITS @ _RTAPT-L.SAMPLE-SLOTS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-AGG-PATH-POINTS @ _RTAPT-LPF-REQUESTED-PATH-POINTS @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-LPF-LIMITS @ _RTAPT-L.TOTAL-PATH-POINTS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    RTAPT-S-OK ;

: _RTAPT-GLYPH-RUN-PREFLIGHT-BODY  ( -- status )
    _RTAPT-LPF-E @ _RTAPT-ENGINE-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LPF-HEADER? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LPF-ARITHMETIC? 0= IF _RTAPT-LPF-STATUS @ EXIT THEN

    _RTAPT-LPF-E @ RTAPT-LIMITS@ DUP RTAPT-S-OK <> IF NIP EXIT THEN
    DROP _RTAPT-LPF-LIMITS !
    _RTAPT-LPF-LIMITS @ _RTAPT-L.GLYPH-RUN-BYTES @ 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-LPF-MAX-TEXT-CAP @
        _RTAPT-LPF-LIMITS @ _RTAPT-L.GLYPH-RUN-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-OPS @ _RTAPT-LPF-LIMITS @ _RTAPT-L.OPS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-OPS @ _RTAPT-LPF-E @ _RTAPT-E.OP-CAP @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-COPY-BYTES @ _RTAPT-LPF-E @ _RTAPT-E.COPY-U @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-TX-BYTES @
        _RTAPT-LPF-LIMITS @ _RTAPT-L.UPDATE-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LPF-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <>
    _RTAPT-LPF-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> OR
    _RTAPT-LPF-E @ _RTAPT-E.QUEUE-HEAD @ OR
    _RTAPT-LPF-E @ _RTAPT-E.QUEUE-TAIL @ OR IF RTAPT-S-BUSY EXIT THEN
    1 _RTAPT-LPF-REQUESTED-REGIONS !
    _RTAPT-LPF-OWNER-ADMISSION ;

: RTAPT-GLYPH-RUN-PREFLIGHT  ( plan engine -- status )
    _RTAPT-LPF-E ! _RTAPT-LPF-PLAN !
    ['] _RTAPT-GLYPH-RUN-PREFLIGHT-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-LPF-SCRUB ;

\ =====================================================================
\  Aggregate-only initial CONTROL admission
\ =====================================================================
\
\ The neutral layer performs the one authoritative parent-first plan walk.
\ This provider consumes only its checked aggregates, so capability and owner
\ admission remain O(1) and never borrow or rescan the caller's control bank.

VARIABLE _RTAPT-CPF-OWNER
VARIABLE _RTAPT-CPF-GEN
VARIABLE _RTAPT-CPF-SURFACE-COLS
VARIABLE _RTAPT-CPF-SURFACE-ROWS
VARIABLE _RTAPT-CPF-REGION-ID
VARIABLE _RTAPT-CPF-REGION-X
VARIABLE _RTAPT-CPF-REGION-Y
VARIABLE _RTAPT-CPF-REGION-COLS
VARIABLE _RTAPT-CPF-REGION-ROWS
VARIABLE _RTAPT-CPF-CLIP-X
VARIABLE _RTAPT-CPF-CLIP-Y
VARIABLE _RTAPT-CPF-CLIP-COLS
VARIABLE _RTAPT-CPF-CLIP-ROWS
VARIABLE _RTAPT-CPF-REGION-Z
VARIABLE _RTAPT-CPF-REGION-FLAGS
VARIABLE _RTAPT-CPF-COUNT
VARIABLE _RTAPT-CPF-TEXT
VARIABLE _RTAPT-CPF-ALIGNED-TEXT
VARIABLE _RTAPT-CPF-MAX-ITEM-TEXT
VARIABLE _RTAPT-CPF-LAST-ID
VARIABLE _RTAPT-CPF-COLLECTIONS
VARIABLE _RTAPT-CPF-ITEM-VIEWS
VARIABLE _RTAPT-CPF-FIELDS
VARIABLE _RTAPT-CPF-DOCUMENTS
VARIABLE _RTAPT-CPF-CONTENT-ITEMS
VARIABLE _RTAPT-CPF-UTF8
VARIABLE _RTAPT-CPF-SHARED
VARIABLE _RTAPT-CPF-E
VARIABLE _RTAPT-CPF-COPY
VARIABLE _RTAPT-CPF-OPS
VARIABLE _RTAPT-CPF-TX

: _RTAPT-CONTROL-PREFLIGHT-SCRUB  ( -- )
    0 _RTAPT-CPF-OWNER ! 0 _RTAPT-CPF-GEN !
    0 _RTAPT-CPF-SURFACE-COLS ! 0 _RTAPT-CPF-SURFACE-ROWS !
    0 _RTAPT-CPF-REGION-ID ! 0 _RTAPT-CPF-REGION-X !
    0 _RTAPT-CPF-REGION-Y ! 0 _RTAPT-CPF-REGION-COLS !
    0 _RTAPT-CPF-REGION-ROWS !
    0 _RTAPT-CPF-CLIP-X ! 0 _RTAPT-CPF-CLIP-Y !
    0 _RTAPT-CPF-CLIP-COLS ! 0 _RTAPT-CPF-CLIP-ROWS !
    0 _RTAPT-CPF-REGION-Z !
    0 _RTAPT-CPF-REGION-FLAGS ! 0 _RTAPT-CPF-COUNT !
    0 _RTAPT-CPF-TEXT ! 0 _RTAPT-CPF-ALIGNED-TEXT !
    0 _RTAPT-CPF-MAX-ITEM-TEXT ! 0 _RTAPT-CPF-LAST-ID !
    0 _RTAPT-CPF-COLLECTIONS ! 0 _RTAPT-CPF-ITEM-VIEWS !
    0 _RTAPT-CPF-CONTENT-ITEMS ! 0 _RTAPT-CPF-FIELDS !
    0 _RTAPT-CPF-DOCUMENTS !
    0 _RTAPT-CPF-UTF8 ! 0 _RTAPT-CPF-SHARED !
    0 _RTAPT-CPF-E ! 0 _RTAPT-CPF-COPY !
    0 _RTAPT-CPF-OPS ! 0 _RTAPT-CPF-TX !
    _RTAPT-LPF-SCRUB ;

: _RTAPT-CONTROL-PREFLIGHT-FIELDS?  ( -- flag )
    _RTAPT-CPF-OWNER @ 0= _RTAPT-CPF-GEN @ 0= OR
    _RTAPT-CPF-REGION-ID @ 0= OR IF 0 EXIT THEN
    _RTAPT-CPF-REGION-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-CPF-REGION-X @ _RTAPT-CPF-REGION-Y @
    _RTAPT-CPF-REGION-COLS @ _RTAPT-CPF-REGION-ROWS @
    _RTAPT-CPF-CLIP-X @ _RTAPT-CPF-CLIP-Y @
    _RTAPT-CPF-CLIP-COLS @ _RTAPT-CPF-CLIP-ROWS @
    _RTAPT-CPF-REGION-FLAGS @
    _RTAPT-CPF-SURFACE-COLS @ _RTAPT-CPF-SURFACE-ROWS @
        _RTAPT-REGION-GEOMETRY? 0= IF 0 EXIT THEN
    _RTAPT-CPF-REGION-FLAGS @ _RTAPT-BATCH-ONLY-REGION? IF 0 EXIT THEN
    _RTAPT-CPF-COUNT @ DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-CPF-TEXT @ 0< _RTAPT-CPF-ALIGNED-TEXT @ 0< OR
    _RTAPT-CPF-MAX-ITEM-TEXT @ 0< OR IF 0 EXIT THEN
    _RTAPT-CPF-ALIGNED-TEXT @ 7 AND IF 0 EXIT THEN
    _RTAPT-CPF-TEXT @ _RTAPT-CPF-ALIGNED-TEXT @ U> IF 0 EXIT THEN
    _RTAPT-CPF-MAX-ITEM-TEXT @ _RTAPT-CPF-TEXT @ U> IF 0 EXIT THEN
    _RTAPT-CPF-UTF8 @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-CPF-TEXT @ U> IF 0 EXIT THEN
    _RTAPT-CPF-COLLECTIONS @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-CPF-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-CPF-ITEM-VIEWS @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-CPF-COLLECTIONS @ U> IF 0 EXIT THEN
    _RTAPT-CPF-DOCUMENTS @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-CPF-COLLECTIONS @ _RTAPT-CPF-ITEM-VIEWS @ - U> IF 0 EXIT THEN
    _RTAPT-CPF-CONTENT-ITEMS @ 0< IF 0 EXIT THEN
    _RTAPT-CPF-FIELDS @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-CPF-FIELDS @ _RTAPT-CPF-COLLECTIONS @ +
        _RTAPT-CPF-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-CPF-COLLECTIONS @ _RTAPT-CPF-FIELDS @ OR 0=
    _RTAPT-CPF-CONTENT-ITEMS @ 0<> AND IF 0 EXIT THEN
    _RTAPT-CPF-COUNT @ 7 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-CPF-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-CPF-ALIGNED-TEXT @ U< IF 0 EXIT THEN
    _RTAPT-CPF-LAST-ID @ DUP 0= SWAP _RTAPT-CPF-COUNT @ U< OR 0= ;

: _RTAPT-CONTROL-PREFLIGHT-ARITHMETIC?  ( -- flag )
    _RTAPT-CPF-COUNT @ _RTAPT-CPF-CONTENT-ITEMS @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN _RTAPT-CPF-SHARED !
    _RTAPT-CPF-COUNT @ _RTAPT-CONTROL-COPY-FIXED _RTAPT-UMUL?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CPF-ALIGNED-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-CPF-COPY !
    _RTAPT-CPF-COUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN _RTAPT-CPF-OPS !
    _RTAPT-CPF-COUNT @ _RTAPT-CONTROL-FRAME-FIXED _RTAPT-UMUL?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CPF-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-REGION-DEFINE-FRAME-BYTES + _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-CPF-TX !
    -1 ;

: _RTAPT-CONTROL-PREFLIGHT-BODY  ( -- status )
    _RTAPT-CPF-E @ _RTAPT-ENGINE-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-PREFLIGHT-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-PREFLIGHT-ARITHMETIC? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CPF-E @ RTAPT-LIMITS@ DUP RTAPT-S-OK <> IF NIP EXIT THEN
    DROP _RTAPT-LPF-LIMITS !
    _RTAPT-LPF-LIMITS @ _RTAPT-L.FEATURES @ RTAPT-F-CONTROLS AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CPF-COLLECTIONS @ IF
        _RTAPT-LPF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-COLLECTIONS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CPF-FIELDS @ IF
        _RTAPT-LPF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-FIELDS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-CPF-ITEM-VIEWS @ IF
        _RTAPT-LPF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-ITEMS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CPF-DOCUMENTS @ IF
        _RTAPT-LPF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-DOCUMENTS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CPF-MAX-ITEM-TEXT @ 80 _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-LPF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-OPS @ _RTAPT-LPF-LIMITS @ _RTAPT-L.OPS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-OPS @ _RTAPT-CPF-E @ _RTAPT-E.OP-CAP @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-COPY @ _RTAPT-CPF-E @ _RTAPT-E.COPY-U @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-COUNT @ _RTAPT-CPF-E @
        _RTAPT-CONTROL-LEDGER-TARGET-CAPACITY? 0= IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-TX @ _RTAPT-LPF-LIMITS @ _RTAPT-L.UPDATE-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-UTF8 @ _RTAPT-LPF-LIMITS @ _RTAPT-L.UTF8-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CPF-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <>
    _RTAPT-CPF-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> OR
    _RTAPT-CPF-E @ _RTAPT-E.QUEUE-HEAD @ OR
    _RTAPT-CPF-E @ _RTAPT-E.QUEUE-TAIL @ OR IF RTAPT-S-BUSY EXIT THEN

    \ Reuse the established owner-admission authority with the control plan's
    \ exact shared object and UTF-8 reservations.  LAST-ID is identity only.
    _RTAPT-CPF-OWNER @ _RTAPT-LPF-OWNER !
    _RTAPT-CPF-GEN @ _RTAPT-LPF-GEN !
    _RTAPT-CPF-SHARED @ _RTAPT-LPF-COUNT !
    _RTAPT-CPF-UTF8 @ _RTAPT-LPF-UTF8 !
    _RTAPT-CPF-E @ _RTAPT-LPF-E !
    1 _RTAPT-LPF-REQUESTED-REGIONS !
    _RTAPT-LPF-OWNER-ADMISSION ;

\ Stack: owner generation surface-cols surface-rows region-id region-x region-y
\        region-cols region-rows clip-x clip-y clip-cols clip-rows
\        region-z region-flags control-count
\        variable-bytes aligned-variable-bytes max-item-variable last-id
\        collection-count item-view-count
\        content-item-count utf8-bytes field-controls document-controls
\        engine -- status
: RTAPT-CONTROL-PREFLIGHT  ( aggregate scalars engine -- status )
    _RTAPT-CPF-E ! _RTAPT-CPF-DOCUMENTS ! _RTAPT-CPF-FIELDS !
    _RTAPT-CPF-UTF8 ! _RTAPT-CPF-CONTENT-ITEMS !
    _RTAPT-CPF-ITEM-VIEWS !
    _RTAPT-CPF-COLLECTIONS ! _RTAPT-CPF-LAST-ID !
    _RTAPT-CPF-MAX-ITEM-TEXT !
    _RTAPT-CPF-ALIGNED-TEXT ! _RTAPT-CPF-TEXT ! _RTAPT-CPF-COUNT !
    _RTAPT-CPF-REGION-FLAGS ! _RTAPT-CPF-REGION-Z !
    _RTAPT-CPF-CLIP-ROWS ! _RTAPT-CPF-CLIP-COLS !
    _RTAPT-CPF-CLIP-Y ! _RTAPT-CPF-CLIP-X !
    _RTAPT-CPF-REGION-ROWS ! _RTAPT-CPF-REGION-COLS !
    _RTAPT-CPF-REGION-Y ! _RTAPT-CPF-REGION-X !
    _RTAPT-CPF-REGION-ID ! _RTAPT-CPF-SURFACE-ROWS !
    _RTAPT-CPF-SURFACE-COLS ! _RTAPT-CPF-GEN ! _RTAPT-CPF-OWNER !
    ['] _RTAPT-CONTROL-PREFLIGHT-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-CONTROL-PREFLIGHT-SCRUB ;

\ =====================================================================
\  Aggregate-only admission for one complete hybrid retained scene
\ =====================================================================
\
\ The neutral layer has already made the sole pass over each present caller
\ bank.  This provider sees only a fixed, pointer-free summary and combines
\ all present families before either initial owner admission or an
\ exact-open-owner replacement check against the existing reservation.

VARIABLE _RTAPT-HAF-SUMMARY
VARIABLE _RTAPT-HAF-E
VARIABLE _RTAPT-HAF-LIMITS
VARIABLE _RTAPT-HAF-OWNER
VARIABLE _RTAPT-HAF-GEN
VARIABLE _RTAPT-HAF-SURFACE-COLS
VARIABLE _RTAPT-HAF-SURFACE-ROWS
VARIABLE _RTAPT-HAF-REGION-ID
VARIABLE _RTAPT-HAF-REGION-X
VARIABLE _RTAPT-HAF-REGION-Y
VARIABLE _RTAPT-HAF-REGION-COLS
VARIABLE _RTAPT-HAF-REGION-ROWS
VARIABLE _RTAPT-HAF-CLIP-X
VARIABLE _RTAPT-HAF-CLIP-Y
VARIABLE _RTAPT-HAF-CLIP-COLS
VARIABLE _RTAPT-HAF-CLIP-ROWS
VARIABLE _RTAPT-HAF-REGION-Z
VARIABLE _RTAPT-HAF-REGION-FLAGS
VARIABLE _RTAPT-HAF-BASE-PRESENT
VARIABLE _RTAPT-HAF-CONTROL-COUNT
VARIABLE _RTAPT-HAF-CONTROL-BYTES
VARIABLE _RTAPT-HAF-CONTROL-ALIGNED
VARIABLE _RTAPT-HAF-CONTROL-MAX
VARIABLE _RTAPT-HAF-CONTROL-LAST
VARIABLE _RTAPT-HAF-CONTROL-COLLECTIONS
VARIABLE _RTAPT-HAF-CONTROL-ITEM-VIEWS
VARIABLE _RTAPT-HAF-FIELD-CONTROLS
VARIABLE _RTAPT-HAF-DOCUMENT-CONTROLS
VARIABLE _RTAPT-HAF-CONTROL-ITEMS
VARIABLE _RTAPT-HAF-CONTROL-UTF8
VARIABLE _RTAPT-HAF-GLYPH-COUNT
VARIABLE _RTAPT-HAF-GLYPH-TEXT
VARIABLE _RTAPT-HAF-GLYPH-ALIGNED
VARIABLE _RTAPT-HAF-GLYPH-MAX
VARIABLE _RTAPT-HAF-GLYPH-LAST
VARIABLE _RTAPT-HAF-INSTRUMENT-REGION-COUNT
VARIABLE _RTAPT-HAF-INSTRUMENT-COUNT
VARIABLE _RTAPT-HAF-READOUT-COUNT
VARIABLE _RTAPT-HAF-METER-COUNT
VARIABLE _RTAPT-HAF-STATUS-COUNT
VARIABLE _RTAPT-HAF-INSTRUMENT-UNIT-BYTES
VARIABLE _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED
VARIABLE _RTAPT-HAF-INSTRUMENT-UNIT-MAX
VARIABLE _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES
VARIABLE _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX
VARIABLE _RTAPT-HAF-INSTRUMENT-LAST
VARIABLE _RTAPT-HAF-STATIC-COUNT
VARIABLE _RTAPT-HAF-STATIC-TEXT
VARIABLE _RTAPT-HAF-STATIC-ALIGNED
VARIABLE _RTAPT-HAF-STATIC-MAX
VARIABLE _RTAPT-HAF-STATIC-LAST
VARIABLE _RTAPT-HAF-STATIC-COPY
VARIABLE _RTAPT-HAF-STATIC-OPS
VARIABLE _RTAPT-HAF-STATIC-IMAGES
VARIABLE _RTAPT-HAF-STATIC-SCROLLBARS
VARIABLE _RTAPT-HAF-STATIC-DIVIDERS

VARIABLE _RTAPT-HAF-SERIES-COUNT
VARIABLE _RTAPT-HAF-SERIES-LAST
VARIABLE _RTAPT-HAF-SERIES-SLOTS
\ The candidate's PLOTs and POLYLINEs, the points of its lines, which its
\ owner's path-point quota must hold, and the most in one line.
VARIABLE _RTAPT-HAF-PLOT-COUNT
VARIABLE _RTAPT-HAF-POLYLINE-COUNT
VARIABLE _RTAPT-HAF-PATH-POINTS
VARIABLE _RTAPT-HAF-PATH-MAX
VARIABLE _RTAPT-HAF-SERIES-HISTORY-MAX
VARIABLE _RTAPT-HAF-SERIES-SAMPLE-BYTES
VARIABLE _RTAPT-HAF-SERIES-CHUNKS
VARIABLE _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX
VARIABLE _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX
VARIABLE _RTAPT-HAF-WAVEFORM-COUNT
VARIABLE _RTAPT-HAF-SERIES-OPS
VARIABLE _RTAPT-HAF-FAMILY-COUNT
VARIABLE _RTAPT-HAF-FAMILY-TEXT
VARIABLE _RTAPT-HAF-FAMILY-ALIGNED
VARIABLE _RTAPT-HAF-FAMILY-MAX
VARIABLE _RTAPT-HAF-FAMILY-LAST
VARIABLE _RTAPT-HAF-OBJECTS
VARIABLE _RTAPT-HAF-REGIONS
VARIABLE _RTAPT-HAF-UTF8
VARIABLE _RTAPT-HAF-COPY
VARIABLE _RTAPT-HAF-OPS
VARIABLE _RTAPT-HAF-TX

\ INSTRUMENT define/canonical-format scratch lives inside the same owned range
\ used by the provider's call-borrowed authority gates.  No descriptor or unit
\ source may alias this mutable state.
VARIABLE _RTAPT-ID-I
VARIABLE _RTAPT-ID-E
VARIABLE _RTAPT-ID-O
VARIABLE _RTAPT-ID-P
VARIABLE _RTAPT-ID-COPY
VARIABLE _RTAPT-ID-DIRTY-P
VARIABLE _RTAPT-ID-DIRTY-COPY
VARIABLE _RTAPT-ID-DIRTY-COPY-U
VARIABLE _RTAPT-ID-OWNER
VARIABLE _RTAPT-ID-GEN
VARIABLE _RTAPT-ID-OBJECT
VARIABLE _RTAPT-ID-KIND
VARIABLE _RTAPT-ID-VISIBLE
VARIABLE _RTAPT-ID-Z
VARIABLE _RTAPT-ID-REGION
VARIABLE _RTAPT-ID-PARENT
VARIABLE _RTAPT-ID-ROW
VARIABLE _RTAPT-ID-COL
VARIABLE _RTAPT-ID-HEIGHT
VARIABLE _RTAPT-ID-WIDTH
VARIABLE _RTAPT-ID-ROOT-H
VARIABLE _RTAPT-ID-ROOT-W
VARIABLE _RTAPT-ID-COLOR-A
VARIABLE _RTAPT-ID-COLOR-B
VARIABLE _RTAPT-ID-MODE
VARIABLE _RTAPT-ID-OPTIONS
VARIABLE _RTAPT-ID-MINIMUM
VARIABLE _RTAPT-ID-MAXIMUM
VARIABLE _RTAPT-ID-VALUE
VARIABLE _RTAPT-ID-SCALE
VARIABLE _RTAPT-ID-UNIT-A
VARIABLE _RTAPT-ID-UNIT-U
VARIABLE _RTAPT-ID-FORMATTED-U
VARIABLE _RTAPT-ID-SERIES-ID
VARIABLE _RTAPT-ID-RESERVED
VARIABLE _RTAPT-ID-OP-KIND
VARIABLE _RTAPT-ID-COPY-U
VARIABLE _RTAPT-ID-NEXT-COPY
VARIABLE _RTAPT-ID-NEXT-RET
VARIABLE _RTAPT-ID-NEXT-OBJECTS
VARIABLE _RTAPT-ID-NEXT-UTF8
VARIABLE _RTAPT-ID-NEXT-PATH
VARIABLE _RTAPT-ID-QUOTA-UTF8
VARIABLE _RTAPT-ID-REGION-OP
VARIABLE _RTAPT-ID-FRAME-U
VARIABLE _RTAPT-ID-PAYLOAD-U
VARIABLE _RTAPT-ID-SCAN-P
VARIABLE _RTAPT-ID-SCAN-OFF
VARIABLE _RTAPT-ID-SCAN-NEXT
VARIABLE _RTAPT-ID-U8-I
VARIABLE _RTAPT-ID-U8-B0
VARIABLE _RTAPT-ID-U8-B1

VARIABLE _RTAPT-IRF-SCALE
VARIABLE _RTAPT-IRF-REM
VARIABLE _RTAPT-IRF-QUOT
VARIABLE _RTAPT-IRF-FORMAT
VARIABLE _RTAPT-IRF-DECIMALS
VARIABLE _RTAPT-IRF-VALUE
VARIABLE _RTAPT-IRF-UNIT-U
VARIABLE _RTAPT-IRF-PROD-LO
VARIABLE _RTAPT-IRF-PROD-HI
VARIABLE _RTAPT-IRF-EXTRA
VARIABLE _RTAPT-IRF-Q-LO
VARIABLE _RTAPT-IRF-Q-HI
VARIABLE _RTAPT-IRF-POW10
VARIABLE _RTAPT-IRF-T-LO
VARIABLE _RTAPT-IRF-T-HI
VARIABLE _RTAPT-IRF-DIGITS
VARIABLE _RTAPT-IRF-LENGTH
VARIABLE _RTAPT-STD-I
VARIABLE _RTAPT-STD-E
VARIABLE _RTAPT-STD-O
VARIABLE _RTAPT-STD-P
VARIABLE _RTAPT-STD-COPY
VARIABLE _RTAPT-STD-DIRTY-P
VARIABLE _RTAPT-STD-DIRTY-COPY
VARIABLE _RTAPT-STD-DIRTY-COPY-U
VARIABLE _RTAPT-STD-OWNER
VARIABLE _RTAPT-STD-GEN
VARIABLE _RTAPT-STD-OBJECT
VARIABLE _RTAPT-STD-REGION
VARIABLE _RTAPT-STD-PARENT
VARIABLE _RTAPT-STD-ROW
VARIABLE _RTAPT-STD-COL
VARIABLE _RTAPT-STD-HEIGHT
VARIABLE _RTAPT-STD-WIDTH
VARIABLE _RTAPT-STD-ROOT-H
VARIABLE _RTAPT-STD-ROOT-W
VARIABLE _RTAPT-STD-LABEL-A
VARIABLE _RTAPT-STD-LABEL-U
VARIABLE _RTAPT-STD-VALUE-A
VARIABLE _RTAPT-STD-VALUE-U
VARIABLE _RTAPT-STD-TEXT-U
VARIABLE _RTAPT-STD-OP-KIND
VARIABLE _RTAPT-STD-COPY-U
VARIABLE _RTAPT-STD-NEXT-COPY
VARIABLE _RTAPT-STD-NEXT-RET
VARIABLE _RTAPT-STD-NEXT-OBJECTS
VARIABLE _RTAPT-STD-NEXT-UTF8
VARIABLE _RTAPT-STD-QUOTA-UTF8
VARIABLE _RTAPT-STD-REGION-OP
VARIABLE _RTAPT-STD-FRAME-U
VARIABLE _RTAPT-STD-PAYLOAD-U
VARIABLE _RTAPT-STD-SCAN-P
VARIABLE _RTAPT-STD-SCAN-OFF
VARIABLE _RTAPT-STD-SCAN-NEXT

CREATE _RTAPT-SD-START
VARIABLE _RTAPT-SD-I
VARIABLE _RTAPT-SD-E
VARIABLE _RTAPT-SD-O
VARIABLE _RTAPT-SD-P
VARIABLE _RTAPT-SD-COPY
VARIABLE _RTAPT-SD-OWNER
VARIABLE _RTAPT-SD-GEN
VARIABLE _RTAPT-SD-ID
VARIABLE _RTAPT-SD-CAPACITY
VARIABLE _RTAPT-SD-MODE
VARIABLE _RTAPT-SD-INTERVAL
VARIABLE _RTAPT-SD-FIRST
VARIABLE _RTAPT-SD-A
VARIABLE _RTAPT-SD-U
VARIABLE _RTAPT-SD-CHUNK
VARIABLE _RTAPT-SD-STRIDE
VARIABLE _RTAPT-SD-COUNT
VARIABLE _RTAPT-SD-CHUNKS
VARIABLE _RTAPT-SD-OPS
VARIABLE _RTAPT-SD-COPY-U
VARIABLE _RTAPT-SD-RET-U
VARIABLE _RTAPT-SD-NEXT-COPY
VARIABLE _RTAPT-SD-NEXT-RET
VARIABLE _RTAPT-SD-NEXT-OPS
VARIABLE _RTAPT-SD-NEXT-SERIES
VARIABLE _RTAPT-SD-NEXT-SLOTS
VARIABLE _RTAPT-SD-INDEX
VARIABLE _RTAPT-SD-TAKE
VARIABLE _RTAPT-SD-OFF
VARIABLE _RTAPT-SD-LINK
VARIABLE _RTAPT-SD-LIMITS
VARIABLE _RTAPT-SD-DIRTY-P
VARIABLE _RTAPT-SD-DIRTY-P-U
VARIABLE _RTAPT-SD-DIRTY-COPY
VARIABLE _RTAPT-SD-DIRTY-COPY-U
VARIABLE _RTAPT-SD-LAST
VARIABLE _RTAPT-SD-SCAN-P
VARIABLE _RTAPT-SD-SCAN-COPY
CREATE _RTAPT-SD-END
VARIABLE _RTAPT-SA-DEFINE
VARIABLE _RTAPT-SA-COUNT
VARIABLE _RTAPT-SA-LAST
VARIABLE _RTAPT-SA-PREV
VARIABLE _RTAPT-SA-MODE
VARIABLE _RTAPT-SA-FIRST
VARIABLE _RTAPT-SA-N
VARIABLE _RTAPT-SA-STRIDE
VARIABLE _RTAPT-SA-P
VARIABLE _RTAPT-SA-C
VARIABLE _RTAPT-WS-OWNER
VARIABLE _RTAPT-WS-GEN
VARIABLE _RTAPT-WS-ID
VARIABLE _RTAPT-WS-COUNT
VARIABLE _RTAPT-WS-E
VARIABLE _RTAPT-WS-P
VARIABLE _RTAPT-WS-C


VARIABLE _RTAPT-PND-I
VARIABLE _RTAPT-PND-E
VARIABLE _RTAPT-PND-O
VARIABLE _RTAPT-PND-P
VARIABLE _RTAPT-PND-COPY
VARIABLE _RTAPT-PND-DIRTY-P
VARIABLE _RTAPT-PND-DIRTY-COPY
VARIABLE _RTAPT-PND-DIRTY-COPY-U
VARIABLE _RTAPT-PND-OWNER
VARIABLE _RTAPT-PND-GEN
VARIABLE _RTAPT-PND-OBJECT
VARIABLE _RTAPT-PND-REGION
VARIABLE _RTAPT-PND-PARENT
VARIABLE _RTAPT-PND-ROW
VARIABLE _RTAPT-PND-COL
VARIABLE _RTAPT-PND-HEIGHT
VARIABLE _RTAPT-PND-WIDTH
VARIABLE _RTAPT-PND-ROOT-H
VARIABLE _RTAPT-PND-ROOT-W
VARIABLE _RTAPT-PND-TITLE-A
VARIABLE _RTAPT-PND-TITLE-U
VARIABLE _RTAPT-PND-TEXT-U
VARIABLE _RTAPT-PND-OP-KIND
VARIABLE _RTAPT-PND-COPY-U
VARIABLE _RTAPT-PND-NEXT-COPY
VARIABLE _RTAPT-PND-NEXT-RET
VARIABLE _RTAPT-PND-NEXT-OBJECTS
VARIABLE _RTAPT-PND-NEXT-UTF8
VARIABLE _RTAPT-PND-QUOTA-UTF8
VARIABLE _RTAPT-PND-REGION-OP
VARIABLE _RTAPT-PND-FRAME-U
VARIABLE _RTAPT-PND-PAYLOAD-U
VARIABLE _RTAPT-PND-SCAN-P
VARIABLE _RTAPT-PND-SCAN-OFF
VARIABLE _RTAPT-PND-SCAN-NEXT
VARIABLE _RTAPT-PG-I
VARIABLE _RTAPT-PG-E
VARIABLE _RTAPT-PG-N
VARIABLE _RTAPT-PG-P
VARIABLE _RTAPT-PG-C
VARIABLE _RTAPT-PG-CHROME
VARIABLE _RTAPT-PG-CONTENT
VARIABLE _RTAPT-PG-CHROME-OP
VARIABLE _RTAPT-PG-PRIOR
VARIABLE _RTAPT-PG-REPLACE
VARIABLE _RTAPT-PG-LEFT
VARIABLE _RTAPT-PG-TOP

VARIABLE _RTAPT-TG-OWNER
VARIABLE _RTAPT-TG-GEN
VARIABLE _RTAPT-TG-ID
VARIABLE _RTAPT-TG-KIND
VARIABLE _RTAPT-TG-STATE
VARIABLE _RTAPT-TG-REGION
VARIABLE _RTAPT-TG-PARENT
VARIABLE _RTAPT-TG-ORDER
VARIABLE _RTAPT-TG-X
VARIABLE _RTAPT-TG-WIDTH
VARIABLE _RTAPT-TG-N
VARIABLE _RTAPT-TG-E
VARIABLE _RTAPT-TG-P
VARIABLE _RTAPT-TG-C
VARIABLE _RTAPT-TG-ROOT
VARIABLE _RTAPT-TG-REGION-FOUND
CREATE _RTAPT-HAF-OWNED-END

: _RTAPT-HAF-OWNED-DISJOINT?  ( a u -- flag )
    2DUP _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP _RTAPT-HAF-OWNED-START
        _RTAPT-HAF-OWNED-END _RTAPT-HAF-OWNED-START -
        MSPAN-OVERLAP? 0= NIP NIP ;

: _RTAPT-HAF-AUTHORITY?  ( summary engine -- flag )
    OVER RTAPT-HYBRID-ADMISSION-SIZE _RTAPT-SPAN? 0= IF
        2DROP 0 EXIT
    THEN
    OVER RTAPT-HYBRID-ADMISSION-SIZE
        _RTAPT-HAF-OWNED-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-HAF-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-HYBRID-ADMISSION-SIZE 2 PICK
        RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DROP -1 ;

: _RTAPT-HAF-COPY-SUMMARY  ( -- )
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.OWNER @ _RTAPT-HAF-OWNER !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GENERATION @ _RTAPT-HAF-GEN !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SURFACE-COLS @
        _RTAPT-HAF-SURFACE-COLS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SURFACE-ROWS @
        _RTAPT-HAF-SURFACE-ROWS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-ID @ _RTAPT-HAF-REGION-ID !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-X @ _RTAPT-HAF-REGION-X !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-Y @ _RTAPT-HAF-REGION-Y !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-COLS @ _RTAPT-HAF-REGION-COLS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-ROWS @ _RTAPT-HAF-REGION-ROWS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CLIP-X @ _RTAPT-HAF-CLIP-X !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CLIP-Y @ _RTAPT-HAF-CLIP-Y !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CLIP-COLS @ _RTAPT-HAF-CLIP-COLS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CLIP-ROWS @ _RTAPT-HAF-CLIP-ROWS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-Z @ _RTAPT-HAF-REGION-Z !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.REGION-FLAGS @
        _RTAPT-HAF-REGION-FLAGS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-COUNT @
        _RTAPT-HAF-CONTROL-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-BYTES @
        _RTAPT-HAF-CONTROL-BYTES !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-ALIGNED @
        _RTAPT-HAF-CONTROL-ALIGNED !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-MAX @
        _RTAPT-HAF-CONTROL-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-LAST @
        _RTAPT-HAF-CONTROL-LAST !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-COLLECTIONS @
        _RTAPT-HAF-CONTROL-COLLECTIONS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-ITEM-VIEWS @
        _RTAPT-HAF-CONTROL-ITEM-VIEWS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-ITEMS @
        _RTAPT-HAF-CONTROL-ITEMS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.CONTROL-UTF8 @
        _RTAPT-HAF-CONTROL-UTF8 !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GLYPH-COUNT @
        _RTAPT-HAF-GLYPH-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GLYPH-TEXT @
        _RTAPT-HAF-GLYPH-TEXT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GLYPH-ALIGNED @
        _RTAPT-HAF-GLYPH-ALIGNED !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GLYPH-MAX @
        _RTAPT-HAF-GLYPH-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.GLYPH-LAST @
        _RTAPT-HAF-GLYPH-LAST !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-REGION-COUNT @
        _RTAPT-HAF-INSTRUMENT-REGION-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-COUNT @
        _RTAPT-HAF-INSTRUMENT-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.READOUT-COUNT @
        _RTAPT-HAF-READOUT-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.METER-COUNT @
        _RTAPT-HAF-METER-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATUS-COUNT @
        _RTAPT-HAF-STATUS-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-UNIT-BYTES @
        _RTAPT-HAF-INSTRUMENT-UNIT-BYTES !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-UNIT-ALIGNED @
        _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-UNIT-MAX @
        _RTAPT-HAF-INSTRUMENT-UNIT-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-FORMATTED-BYTES @
        _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-FORMATTED-MAX @
        _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.INSTRUMENT-LAST @
        _RTAPT-HAF-INSTRUMENT-LAST !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-COUNT @ _RTAPT-HAF-STATIC-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-TEXT @ _RTAPT-HAF-STATIC-TEXT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-ALIGNED @ _RTAPT-HAF-STATIC-ALIGNED !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-MAX @ _RTAPT-HAF-STATIC-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-LAST @ _RTAPT-HAF-STATIC-LAST !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-COPY @ _RTAPT-HAF-STATIC-COPY !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-OPS @ _RTAPT-HAF-STATIC-OPS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-IMAGES @ _RTAPT-HAF-STATIC-IMAGES !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-SCROLLBARS @ _RTAPT-HAF-STATIC-SCROLLBARS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.STATIC-DIVIDERS @ _RTAPT-HAF-STATIC-DIVIDERS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.FIELD-CONTROLS @ _RTAPT-HAF-FIELD-CONTROLS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.DOCUMENT-CONTROLS @
        _RTAPT-HAF-DOCUMENT-CONTROLS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-COUNT @ _RTAPT-HAF-SERIES-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-LAST @ _RTAPT-HAF-SERIES-LAST !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-SLOTS @ _RTAPT-HAF-SERIES-SLOTS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-HISTORY-MAX @ _RTAPT-HAF-SERIES-HISTORY-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-SAMPLE-BYTES @ _RTAPT-HAF-SERIES-SAMPLE-BYTES !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-CHUNKS @ _RTAPT-HAF-SERIES-CHUNKS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-CHUNK-SAMPLES-MAX @ _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.SERIES-CHUNK-BYTES-MAX @ _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.WAVEFORM-COUNT @ _RTAPT-HAF-WAVEFORM-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.PLOT-COUNT @ _RTAPT-HAF-PLOT-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.POLYLINE-COUNT @ _RTAPT-HAF-POLYLINE-COUNT !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.PATH-POINTS @ _RTAPT-HAF-PATH-POINTS !
    _RTAPT-HAF-SUMMARY @ _RTAPT-HA.PATH-POINTS-MAX @ _RTAPT-HAF-PATH-MAX !
    ;

: _RTAPT-HAF-HEADER?  ( -- flag )
    0 _RTAPT-HAF-BASE-PRESENT !
    _RTAPT-HAF-OWNER @ 0= _RTAPT-HAF-GEN @ 0= OR IF 0 EXIT THEN
    _RTAPT-HAF-SURFACE-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-HAF-SURFACE-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF
        0 EXIT
    THEN
    _RTAPT-HAF-REGION-ID @ 0= IF
        _RTAPT-HAF-REGION-X @ _RTAPT-HAF-REGION-Y @ OR
        _RTAPT-HAF-REGION-COLS @ OR _RTAPT-HAF-REGION-ROWS @ OR
        _RTAPT-HAF-CLIP-X @ OR _RTAPT-HAF-CLIP-Y @ OR
        _RTAPT-HAF-CLIP-COLS @ OR _RTAPT-HAF-CLIP-ROWS @ OR
        _RTAPT-HAF-REGION-Z @ OR _RTAPT-HAF-REGION-FLAGS @ OR 0= EXIT
    THEN
    -1 _RTAPT-HAF-BASE-PRESENT !
    _RTAPT-HAF-REGION-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-REGION-FLAGS @ _RTAPT-BATCH-ONLY-REGION? IF 0 EXIT THEN
    _RTAPT-HAF-REGION-X @ _RTAPT-HAF-REGION-Y @
    _RTAPT-HAF-REGION-COLS @ _RTAPT-HAF-REGION-ROWS @
    _RTAPT-HAF-CLIP-X @ _RTAPT-HAF-CLIP-Y @
    _RTAPT-HAF-CLIP-COLS @ _RTAPT-HAF-CLIP-ROWS @
    _RTAPT-HAF-REGION-FLAGS @
    _RTAPT-HAF-SURFACE-COLS @ _RTAPT-HAF-SURFACE-ROWS @
        _RTAPT-REGION-GEOMETRY? ;

: _RTAPT-HAF-FAMILY?  ( count text aligned max last -- flag )
    _RTAPT-HAF-FAMILY-LAST ! _RTAPT-HAF-FAMILY-MAX !
    _RTAPT-HAF-FAMILY-ALIGNED ! _RTAPT-HAF-FAMILY-TEXT !
    _RTAPT-HAF-FAMILY-COUNT !
    _RTAPT-HAF-FAMILY-COUNT @ 0= IF
        _RTAPT-HAF-FAMILY-TEXT @ _RTAPT-HAF-FAMILY-ALIGNED @ OR
        _RTAPT-HAF-FAMILY-MAX @ OR _RTAPT-HAF-FAMILY-LAST @ OR 0= EXIT
    THEN
    _RTAPT-HAF-FAMILY-COUNT @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-FAMILY-TEXT @ 0<
    _RTAPT-HAF-FAMILY-ALIGNED @ 0< OR
    _RTAPT-HAF-FAMILY-MAX @ 0< OR IF 0 EXIT THEN
    _RTAPT-HAF-FAMILY-ALIGNED @ 7 AND IF 0 EXIT THEN
    _RTAPT-HAF-FAMILY-TEXT @ _RTAPT-HAF-FAMILY-ALIGNED @ U> IF
        0 EXIT
    THEN
    _RTAPT-HAF-FAMILY-MAX @ _RTAPT-HAF-FAMILY-TEXT @ U> IF 0 EXIT THEN
    _RTAPT-HAF-FAMILY-COUNT @ 7 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-FAMILY-ALIGNED @ _RTAPT-HAF-FAMILY-TEXT @ -
        SWAP U> IF 0 EXIT THEN
    _RTAPT-HAF-FAMILY-LAST @ DUP 0=
    SWAP _RTAPT-HAF-FAMILY-COUNT @ U< OR 0= ;

\ A line keeps its points where a readout keeps its unit, sixteen bytes a
\ point, so the readouts' unit text is the rest of UNIT-BYTES.  UNIT-MAX
\ is the longest unit text and PATH-MAX the most points in one line.
: _RTAPT-HAF-UNIT-TEXT  ( -- bytes )
    _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @ _RTAPT-HAF-PATH-POINTS @ 4 LSHIFT - ;

: _RTAPT-HAF-PATHS?  ( -- flag )
    _RTAPT-HAF-PLOT-COUNT @ _RTAPT-U32? 0=
    _RTAPT-HAF-POLYLINE-COUNT @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-PATH-POINTS @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-PATH-MAX @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-HAF-POLYLINE-COUNT @ 0= IF
        _RTAPT-HAF-PATH-POINTS @ _RTAPT-HAF-PATH-MAX @ OR 0= EXIT
    THEN
    _RTAPT-HAF-PATH-MAX @ 2 U< IF 0 EXIT THEN
    _RTAPT-HAF-PATH-MAX @ _RTAPT-HAF-PATH-POINTS @ U> IF 0 EXIT THEN
    _RTAPT-HAF-POLYLINE-COUNT @ 2* _RTAPT-HAF-PATH-POINTS @ U> IF 0 EXIT THEN
    _RTAPT-HAF-POLYLINE-COUNT @ _RTAPT-HAF-PATH-MAX @ *
        _RTAPT-HAF-PATH-POINTS @ U< 0= ;

: _RTAPT-HAF-INSTRUMENT?  ( -- flag )
    _RTAPT-HAF-PATHS? 0= IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ 0= IF
        _RTAPT-HAF-INSTRUMENT-REGION-COUNT @
        _RTAPT-HAF-READOUT-COUNT @ OR _RTAPT-HAF-METER-COUNT @ OR
        _RTAPT-HAF-STATUS-COUNT @ OR _RTAPT-HAF-WAVEFORM-COUNT @ OR
        _RTAPT-HAF-PLOT-COUNT @ OR _RTAPT-HAF-POLYLINE-COUNT @ OR
        _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @ OR
        _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @ OR
        _RTAPT-HAF-INSTRUMENT-UNIT-MAX @ OR
        _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @ OR
        _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX @ OR
        _RTAPT-HAF-INSTRUMENT-LAST @ OR 0= EXIT
    THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-REGION-COUNT @ DUP 0=
        SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-REGION-COUNT @
        _RTAPT-HAF-INSTRUMENT-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-HAF-READOUT-COUNT @ _RTAPT-U32? 0=
    _RTAPT-HAF-METER-COUNT @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-STATUS-COUNT @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-WAVEFORM-COUNT @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-HAF-READOUT-COUNT @ _RTAPT-HAF-METER-COUNT @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATUS-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-WAVEFORM-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-PLOT-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-POLYLINE-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ <> IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @ _RTAPT-U32? 0=
    _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-INSTRUMENT-UNIT-MAX @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX @ _RTAPT-U32? 0= OR IF
        0 EXIT
    THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @ 7 AND IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @
        _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @ U> IF 0 EXIT THEN
    _RTAPT-HAF-PATH-POINTS @ 4 LSHIFT
        _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @ U> IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-MAX @ _RTAPT-HAF-UNIT-TEXT U> IF 0 EXIT THEN
    _RTAPT-HAF-READOUT-COUNT @ 7 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @
        _RTAPT-HAF-INSTRUMENT-UNIT-BYTES @ - SWAP U> IF 0 EXIT THEN
    _RTAPT-HAF-READOUT-COUNT @ 0= IF
        _RTAPT-HAF-UNIT-TEXT
        _RTAPT-HAF-INSTRUMENT-UNIT-MAX @ OR
        _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @ OR
        _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX @ OR IF 0 EXIT THEN
    ELSE
        _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @
            _RTAPT-HAF-READOUT-COUNT @ U< IF 0 EXIT THEN
        _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX @ DUP 0= IF
            DROP 0 EXIT
        THEN
        _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @ U> IF 0 EXIT THEN
    THEN
    _RTAPT-HAF-INSTRUMENT-LAST @ DUP 0=
    SWAP _RTAPT-HAF-INSTRUMENT-COUNT @ U< OR 0= ;

: _RTAPT-HAF-STATIC-CHROME  ( -- count )
    _RTAPT-HAF-STATIC-SCROLLBARS @ _RTAPT-HAF-STATIC-DIVIDERS @ + ;

: _RTAPT-HAF-STATIC-NON-IMAGE  ( -- count )
    _RTAPT-HAF-STATIC-COUNT @ _RTAPT-HAF-STATIC-IMAGES @ - ;

: _RTAPT-HAF-STATUS-FIELDS  ( -- count )
    _RTAPT-HAF-STATIC-NON-IMAGE _RTAPT-HAF-STATIC-CHROME - ;

: _RTAPT-HAF-STATIC? ( -- flag )
    _RTAPT-HAF-STATIC-COUNT @ _RTAPT-HAF-STATIC-TEXT @
    _RTAPT-HAF-STATIC-ALIGNED @ _RTAPT-HAF-STATIC-MAX @
    _RTAPT-HAF-STATIC-LAST @ _RTAPT-HAF-FAMILY? 0= IF 0 EXIT THEN
    _RTAPT-HAF-STATIC-COUNT @ _RTAPT-HAF-STATIC-OPS @ <> IF 0 EXIT THEN
    _RTAPT-HAF-STATIC-IMAGES @ _RTAPT-U32? 0=
    _RTAPT-HAF-STATIC-SCROLLBARS @ _RTAPT-U32? 0= OR
    _RTAPT-HAF-STATIC-DIVIDERS @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-HAF-STATIC-IMAGES @ _RTAPT-HAF-STATIC-SCROLLBARS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-DIVIDERS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-HAF-STATUS-FIELDS 0= IF
        _RTAPT-HAF-STATIC-TEXT @ _RTAPT-HAF-STATIC-ALIGNED @ OR
        _RTAPT-HAF-STATIC-MAX @ OR IF 0 EXIT THEN
    THEN
    _RTAPT-HAF-STATIC-NON-IMAGE _RTAPT-STATIC-COPY-FIXED
        _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-ALIGNED @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-COPY @ = ;

\ Aggregate facts were checked by the neutral plan pass; independently reject
\ impossible combinations without walking any borrowed descriptor/sample bank.
: _RTAPT-HAF-SERIES? ( -- flag )
    _RTAPT-HAF-SERIES-COUNT @ 0= IF
        _RTAPT-HAF-SERIES-LAST @ _RTAPT-HAF-SERIES-SLOTS @ OR
        _RTAPT-HAF-SERIES-HISTORY-MAX @ OR _RTAPT-HAF-SERIES-SAMPLE-BYTES @ OR
        _RTAPT-HAF-SERIES-CHUNKS @ OR _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ OR
        _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ OR _RTAPT-HAF-WAVEFORM-COUNT @ OR
        _RTAPT-HAF-PLOT-COUNT @ OR 0= EXIT
    THEN
    _RTAPT-HAF-SERIES-COUNT @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-LAST @ _RTAPT-HAF-SERIES-COUNT @ U< IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-SLOTS @ _RTAPT-HAF-SERIES-COUNT @ U< IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-HISTORY-MAX @ DUP 0= OVER _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-SLOTS @ U> IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNKS @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-SAMPLE-BYTES @ 7 AND IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ 7 AND IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-SAMPLE-BYTES @ 0= IF
        _RTAPT-HAF-SERIES-CHUNKS @ _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ OR
        _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ OR 0= EXIT
    THEN
    _RTAPT-HAF-SERIES-CHUNKS @ 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ DUP 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-SAMPLE-BYTES @ U> IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ 16 *
        _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ U< IF 0 EXIT THEN
    _RTAPT-HAF-SERIES-SLOTS @ 16 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
        _RTAPT-HAF-SERIES-SAMPLE-BYTES @ U< IF 0 EXIT THEN
    -1 ;

: _RTAPT-HAF-FIELDS?  ( -- flag )
    _RTAPT-HAF-COPY-SUMMARY
    _RTAPT-HAF-HEADER? 0= IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-CONTROL-BYTES @
    _RTAPT-HAF-CONTROL-ALIGNED @ _RTAPT-HAF-CONTROL-MAX @
    _RTAPT-HAF-CONTROL-LAST @ _RTAPT-HAF-FAMILY? 0= IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COLLECTIONS @ DUP 0< IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-ITEM-VIEWS @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COLLECTIONS @ U> IF 0 EXIT THEN
    _RTAPT-HAF-DOCUMENT-CONTROLS @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COLLECTIONS @ _RTAPT-HAF-CONTROL-ITEM-VIEWS @ -
        U> IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-ITEMS @ DUP 0< IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COLLECTIONS @ _RTAPT-HAF-FIELD-CONTROLS @ OR
        0= SWAP 0<> AND IF 0 EXIT THEN
    _RTAPT-HAF-FIELD-CONTROLS @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-HAF-FIELD-CONTROLS @ _RTAPT-HAF-CONTROL-COLLECTIONS @ +
        _RTAPT-HAF-CONTROL-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-UTF8 @ DUP 0< IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-BYTES @ U> IF 0 EXIT THEN
    _RTAPT-HAF-GLYPH-COUNT @ _RTAPT-HAF-GLYPH-TEXT @
    _RTAPT-HAF-GLYPH-ALIGNED @ _RTAPT-HAF-GLYPH-MAX @
    _RTAPT-HAF-GLYPH-LAST @ _RTAPT-HAF-FAMILY? 0= IF 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT? 0= IF 0 EXIT THEN
    _RTAPT-HAF-STATIC? 0= IF 0 EXIT THEN
    _RTAPT-HAF-SERIES? 0= IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-GLYPH-COUNT @ OR
    _RTAPT-HAF-INSTRUMENT-COUNT @ OR
    _RTAPT-HAF-STATIC-COUNT @ OR _RTAPT-HAF-SERIES-COUNT @ OR 0= IF 0 EXIT THEN
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-GLYPH-COUNT @ OR
    _RTAPT-HAF-STATIC-COUNT @ OR 0<>
    _RTAPT-HAF-BASE-PRESENT @ 0<> = ;

\ Shared scalar totals after the caller supplies the exact region count.
\ Legacy hybrid obtains that count from its one base plus instrument regions;
\ explicit family admission obtains it from the unique catalog once.
: _RTAPT-HAF-COUNTS-ARITHMETIC? ( -- flag )
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-GLYPH-COUNT @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-OPS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-REGIONS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-COUNT @ _RTAPT-HAF-SERIES-CHUNKS @
        _RTAPT-UADD? 0= IF DROP DROP 0 EXIT THEN
    DUP _RTAPT-HAF-SERIES-OPS ! _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN _RTAPT-HAF-OPS !

    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-CONTROL-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-GLYPH-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN _RTAPT-HAF-OBJECTS !

    _RTAPT-HAF-CONTROL-UTF8 @ _RTAPT-HAF-GLYPH-TEXT @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-HAF-STATIC-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-UTF8 !

    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-CONTROL-COPY-FIXED
        _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-ALIGNED @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-GLYPH-COUNT @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-GLYPH-ALIGNED @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-COUNT @ _RTAPT-INSTRUMENT-COPY-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-REGIONS @ _RTAPT-REGION-DEFINE-COPY-SIZE
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-COPY @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-IMAGES @ RTAPT-IMAGE-SIZE
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-OPS @ 48 _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-SAMPLE-BYTES @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-COPY !

    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-CONTROL-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-CONTROL-BYTES @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-GLYPH-COUNT @ _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-GLYPH-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-READOUT-COUNT @ _RTAPT-READOUT-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-UNIT-TEXT _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-PLOT-COUNT @ _RTAPT-PLOT-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-POLYLINE-COUNT @ _RTAPT-POLYLINE-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-PATH-POINTS @ 3 LSHIFT _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-METER-COUNT @ _RTAPT-METER-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATUS-COUNT @ _RTAPT-STATUS-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-REGIONS @ _RTAPT-REGION-DEFINE-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATUS-FIELDS _RTAPT-STATIC-FRAME-FIXED
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-TEXT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-SCROLLBARS @ _RTAPT-SCROLLBAR-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-DIVIDERS @ _RTAPT-DIVIDER-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-STATIC-IMAGES @ _RTAPT-IMAGE-FRAME-BYTES
        _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-HAF-WAVEFORM-COUNT @ 152 _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-OPS @ 80 _RTAPT-UMUL? 0= IF DROP DROP 0 EXIT THEN
    _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-SERIES-SAMPLE-BYTES @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-TX !
    -1 ;

: _RTAPT-HAF-ARITHMETIC? ( -- flag )
    _RTAPT-HAF-BASE-PRESENT @ IF 1 ELSE 0 THEN
    _RTAPT-HAF-INSTRUMENT-REGION-COUNT @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    _RTAPT-HAF-REGIONS !

    _RTAPT-HAF-COUNTS-ARITHMETIC? ;

: _RTAPT-HAF-EXISTING-ADMISSION  ( owner-record -- status )
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF
        DROP RTAPT-S-BUSY EXIT
    THEN
    DUP _RTAPT-O.REGIONS @ _RTAPT-HAF-REGIONS @ U< IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    DUP _RTAPT-O.OBJECTS @ _RTAPT-HAF-OBJECTS @ U< IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    DUP _RTAPT-O.UTF8-BYTES @ _RTAPT-HAF-UTF8 @ U< IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    DUP _RTAPT-O.SERIES @ _RTAPT-HAF-SERIES-COUNT @ U< IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-O.SAMPLES @ _RTAPT-HAF-SERIES-SLOTS @ U< IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-O.PATH-POINTS @ _RTAPT-HAF-PATH-POINTS @ U< IF DROP RTAPT-S-CAPACITY EXIT THEN
    DROP RTAPT-S-OK ;

\ A complete REPLACE_START consumes one target within quotas already held by
\ its exact open owner.  It must not reserve the same owner or global quota a
\ second time.  An absent exact generation retains the initial admission path,
\ which also preserves owner-ID collision and tombstone-reuse policy.
: _RTAPT-HAF-OWNER-ADMISSION  ( -- status )
    _RTAPT-HAF-OWNER @ _RTAPT-HAF-GEN @ _RTAPT-HAF-E @
        _RTAPT-OWNER-FIND ?DUP IF
        _RTAPT-HAF-EXISTING-ADMISSION EXIT
    THEN
    _RTAPT-LPF-OWNER-ADMISSION ;

\ Admission leaves the engine record untouched; the needs it counts are
\ kept in the variables above RTAPT-ADMISSION-NEEDS@.
: _RTAPT-HAF-NEED-CLEAR  ( -- )  0 _RTAPT-NEED-E ! ;

: _RTAPT-HAF-NEED!  ( -- )
    _RTAPT-HAF-OPS @ _RTAPT-NEED-OPS !
    _RTAPT-HAF-COPY @ _RTAPT-NEED-COPY !
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-NEED-CONTROLS !
    _RTAPT-HAF-REGIONS @ _RTAPT-NEED-REGIONS !
    _RTAPT-HAF-OBJECTS @ _RTAPT-NEED-OBJECTS !
    _RTAPT-HAF-SERIES-COUNT @ _RTAPT-NEED-SERIES !
    _RTAPT-HAF-UTF8 @ _RTAPT-NEED-UTF8 !
    _RTAPT-HAF-SERIES-SLOTS @ _RTAPT-NEED-SAMPLES !
    _RTAPT-HAF-PATH-POINTS @ _RTAPT-NEED-PATH-POINTS !
    _RTAPT-HAF-E @ _RTAPT-NEED-E ! ;

: _RTAPT-HYBRID-PREFLIGHT-BODY  ( -- status )
    _RTAPT-HAF-E @ _RTAPT-ENGINE-FRAME? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-HAF-NEED-CLEAR
    _RTAPT-HAF-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-HAF-E @ _RTAPT-LIMITS-AFTER-VALID@
        DUP RTAPT-S-OK <> IF NIP EXIT THEN
    DROP DUP _RTAPT-HAF-LIMITS ! _RTAPT-LPF-LIMITS !

    _RTAPT-HAF-CONTROL-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROLS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-CONTROL-COLLECTIONS @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-COLLECTIONS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-HAF-FIELD-CONTROLS @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-FIELDS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-CONTROL-ITEM-VIEWS @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-ITEMS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-HAF-DOCUMENT-CONTROLS @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CONTROL-DOCUMENTS AND 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-HAF-GLYPH-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.GLYPH-RUN-BYTES @ 0= IF
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    \ Lines are the vector family's; every other kind is an instrument.
    _RTAPT-HAF-INSTRUMENT-COUNT @ _RTAPT-HAF-POLYLINE-COUNT @ <> IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-INSTRUMENT AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-POLYLINE-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-VECTOR AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
        _RTAPT-HAF-PATH-MAX @
            _RTAPT-HAF-LIMITS @ _RTAPT-L.PATH-POINTS @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
        _RTAPT-HAF-PATH-MAX @ 3 LSHIFT 80 +
            _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN

    _RTAPT-HAF-STATUS-FIELDS IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-STATUS-FIELDS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-STATIC-IMAGES @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-IMAGE AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-STATIC-CHROME IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @
            RTAPT-F-CHROME AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-HAF-SERIES-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
        _RTAPT-HAF-SERIES-COUNT @ _RTAPT-HAF-LIMITS @ _RTAPT-L.SERIES @ U> IF RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-HAF-SERIES-SLOTS @ _RTAPT-HAF-LIMITS @ _RTAPT-L.SAMPLE-SLOTS @ U> IF RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-HAF-SERIES-HISTORY-MAX @ _RTAPT-HAF-LIMITS @ _RTAPT-L.SERIES-HISTORY @ U> IF RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX @ _RTAPT-HAF-LIMITS @ _RTAPT-L.SAMPLES-APPEND @ U> IF RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX @ 40 _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF RTAPT-S-CAPACITY EXIT THEN
    THEN
    _RTAPT-HAF-WAVEFORM-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ 112 U< IF RTAPT-S-CAPACITY EXIT THEN
    THEN
    _RTAPT-HAF-PLOT-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ 104 U< IF RTAPT-S-CAPACITY EXIT THEN
    THEN
    _RTAPT-HAF-ARITHMETIC? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-HAF-NEED!
    _RTAPT-HAF-STATUS-FIELDS IF
        _RTAPT-HAF-STATIC-MAX @ 96 _RTAPT-UADD? 0= IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-STATIC-IMAGES @ IF
        _RTAPT-IMAGE-PAYLOAD-BYTES
            _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-STATIC-SCROLLBARS @ IF
        _RTAPT-SCROLLBAR-PAYLOAD-BYTES
            _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-STATIC-DIVIDERS @ IF
        _RTAPT-DIVIDER-PAYLOAD-BYTES
            _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN

    _RTAPT-HAF-CONTROL-COUNT @ IF
        _RTAPT-HAF-CONTROL-MAX @ 80 _RTAPT-UADD? 0= IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-GLYPH-COUNT @ IF
        _RTAPT-HAF-GLYPH-MAX @
            _RTAPT-HAF-LIMITS @ _RTAPT-L.GLYPH-RUN-BYTES @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-READOUT-COUNT @ IF
        _RTAPT-HAF-INSTRUMENT-UNIT-MAX @ 104 _RTAPT-UADD? 0= IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
        _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX @
            _RTAPT-HAF-LIMITS @ _RTAPT-L.GLYPH-RUN-BYTES @ U> IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-METER-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ 112 U< IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-STATUS-COUNT @ IF
        _RTAPT-HAF-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ 96 U< IF
            RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-HAF-OPS @ _RTAPT-HAF-LIMITS @ _RTAPT-L.OPS @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-OPS @ _RTAPT-HAF-E @ _RTAPT-E.OP-CAP @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-COPY @ _RTAPT-HAF-E @ _RTAPT-E.COPY-U @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-CONTROL-COUNT @ _RTAPT-HAF-E @
        _RTAPT-CONTROL-LEDGER-TARGET-CAPACITY? 0= IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-TX @ _RTAPT-HAF-LIMITS @ _RTAPT-L.UPDATE-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-UTF8 @ _RTAPT-HAF-LIMITS @ _RTAPT-L.UTF8-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-HAF-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <>
    _RTAPT-HAF-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> OR
    _RTAPT-HAF-E @ _RTAPT-E.QUEUE-HEAD @ OR
    _RTAPT-HAF-E @ _RTAPT-E.QUEUE-TAIL @ OR IF RTAPT-S-BUSY EXIT THEN

    _RTAPT-HAF-OWNER @ _RTAPT-LPF-OWNER !
    _RTAPT-HAF-GEN @ _RTAPT-LPF-GEN !
    _RTAPT-HAF-OBJECTS @ _RTAPT-LPF-COUNT !
    _RTAPT-HAF-UTF8 @ _RTAPT-LPF-UTF8 !
    _RTAPT-HAF-E @ _RTAPT-LPF-E !
    _RTAPT-HAF-REGIONS @ _RTAPT-LPF-REQUESTED-REGIONS !
    _RTAPT-HAF-SERIES-COUNT @ _RTAPT-LPF-REQUESTED-SERIES !
    _RTAPT-HAF-SERIES-SLOTS @ _RTAPT-LPF-REQUESTED-SAMPLES !
    _RTAPT-HAF-PATH-POINTS @ _RTAPT-LPF-REQUESTED-PATH-POINTS !
    _RTAPT-HAF-OWNER-ADMISSION ;

: _RTAPT-HAF-SCRUB  ( status -- status )
    0 _RTAPT-HAF-SERIES-COUNT !
    0 _RTAPT-HAF-SERIES-LAST !
    0 _RTAPT-HAF-SERIES-SLOTS !
    0 _RTAPT-HAF-PLOT-COUNT ! 0 _RTAPT-HAF-POLYLINE-COUNT !
    0 _RTAPT-HAF-PATH-POINTS ! 0 _RTAPT-HAF-PATH-MAX !
    0 _RTAPT-HAF-SERIES-HISTORY-MAX !
    0 _RTAPT-HAF-SERIES-SAMPLE-BYTES !
    0 _RTAPT-HAF-SERIES-CHUNKS !
    0 _RTAPT-HAF-SERIES-CHUNK-SAMPLES-MAX !
    0 _RTAPT-HAF-SERIES-CHUNK-BYTES-MAX !
    0 _RTAPT-HAF-WAVEFORM-COUNT !
    0 _RTAPT-HAF-SERIES-OPS !
    0 _RTAPT-HAF-STATIC-COUNT !
    0 _RTAPT-HAF-STATIC-TEXT !
    0 _RTAPT-HAF-STATIC-ALIGNED !
    0 _RTAPT-HAF-STATIC-MAX !
    0 _RTAPT-HAF-STATIC-LAST !
    0 _RTAPT-HAF-STATIC-COPY !
    0 _RTAPT-HAF-STATIC-OPS !
    0 _RTAPT-HAF-STATIC-IMAGES !
    0 _RTAPT-HAF-STATIC-SCROLLBARS !
    0 _RTAPT-HAF-STATIC-DIVIDERS !
    0 _RTAPT-HAF-SUMMARY ! 0 _RTAPT-HAF-E ! 0 _RTAPT-HAF-LIMITS !
    0 _RTAPT-HAF-OWNER ! 0 _RTAPT-HAF-GEN !
    0 _RTAPT-HAF-SURFACE-COLS ! 0 _RTAPT-HAF-SURFACE-ROWS !
    0 _RTAPT-HAF-REGION-ID ! 0 _RTAPT-HAF-REGION-X !
    0 _RTAPT-HAF-REGION-Y ! 0 _RTAPT-HAF-REGION-COLS !
    0 _RTAPT-HAF-REGION-ROWS !
    0 _RTAPT-HAF-CLIP-X ! 0 _RTAPT-HAF-CLIP-Y !
    0 _RTAPT-HAF-CLIP-COLS ! 0 _RTAPT-HAF-CLIP-ROWS !
    0 _RTAPT-HAF-REGION-Z ! 0 _RTAPT-HAF-REGION-FLAGS !
    0 _RTAPT-HAF-BASE-PRESENT !
    0 _RTAPT-HAF-CONTROL-COUNT ! 0 _RTAPT-HAF-CONTROL-BYTES !
    0 _RTAPT-HAF-CONTROL-ALIGNED ! 0 _RTAPT-HAF-CONTROL-MAX !
    0 _RTAPT-HAF-CONTROL-LAST !
    0 _RTAPT-HAF-CONTROL-COLLECTIONS ! 0 _RTAPT-HAF-CONTROL-ITEM-VIEWS !
    0 _RTAPT-HAF-FIELD-CONTROLS ! 0 _RTAPT-HAF-DOCUMENT-CONTROLS !
    0 _RTAPT-HAF-CONTROL-ITEMS ! 0 _RTAPT-HAF-CONTROL-UTF8 !
    0 _RTAPT-HAF-GLYPH-COUNT !
    0 _RTAPT-HAF-GLYPH-TEXT ! 0 _RTAPT-HAF-GLYPH-ALIGNED !
    0 _RTAPT-HAF-GLYPH-MAX ! 0 _RTAPT-HAF-GLYPH-LAST !
    0 _RTAPT-HAF-INSTRUMENT-REGION-COUNT !
    0 _RTAPT-HAF-INSTRUMENT-COUNT !
    0 _RTAPT-HAF-READOUT-COUNT ! 0 _RTAPT-HAF-METER-COUNT !
    0 _RTAPT-HAF-STATUS-COUNT !
    0 _RTAPT-HAF-INSTRUMENT-UNIT-BYTES !
    0 _RTAPT-HAF-INSTRUMENT-UNIT-ALIGNED !
    0 _RTAPT-HAF-INSTRUMENT-UNIT-MAX !
    0 _RTAPT-HAF-INSTRUMENT-FORMATTED-BYTES !
    0 _RTAPT-HAF-INSTRUMENT-FORMATTED-MAX !
    0 _RTAPT-HAF-INSTRUMENT-LAST !
    0 _RTAPT-HAF-FAMILY-COUNT ! 0 _RTAPT-HAF-FAMILY-TEXT !
    0 _RTAPT-HAF-FAMILY-ALIGNED ! 0 _RTAPT-HAF-FAMILY-MAX !
    0 _RTAPT-HAF-FAMILY-LAST ! 0 _RTAPT-HAF-OBJECTS !
    0 _RTAPT-HAF-REGIONS !
    0 _RTAPT-HAF-UTF8 ! 0 _RTAPT-HAF-COPY !
    0 _RTAPT-HAF-OPS ! 0 _RTAPT-HAF-TX !
    _RTAPT-LPF-SCRUB ;

: RTAPT-HYBRID-PREFLIGHT  ( checked-summary engine -- status )
    2DUP _RTAPT-HAF-AUTHORITY? 0= IF
        2DROP RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-HAF-E ! _RTAPT-HAF-SUMMARY !
    ['] _RTAPT-HYBRID-PREFLIGHT-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-HAF-SCRUB ;

: RTAPT-UPDATE-STATE@  ( engine -- update-state status )
    \ This is a phase observation, not a publication boundary.  Polling a
    \ sealed candidate must remain constant-time; its sole exhaustive audit
    \ runs immediately before serialization.
    DUP _RTAPT-ENGINE-STORAGE? 0= IF
        DROP RTAPT-UPDATE-IDLE RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ DUP RTAPT-UPDATE-AWAITING U> IF
        2DROP RTAPT-UPDATE-IDLE RTAPT-S-INVALID EXIT
    THEN
    SWAP _RTAPT-E.LAST-STATUS @ ;

\ Return the immutable presentation tuple only while the caller-owned
\ retained candidate is sealed.  This query exposes no capture storage and
\ cannot advance, cancel, or publish the candidate.
: RTAPT-SEALED-PRESENTATION@
  ( engine -- retained-mode disposition status )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF
        DROP 0 0 RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-SEALED <> IF
        DROP 0 0 RTAPT-S-BUSY EXIT
    THEN
    DUP _RTAPT-SEALED-READY? 0= IF
        DROP 0 0 RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-E.RET-MODE @ SWAP _RTAPT-E.DISPOSITION @
    RTAPT-S-OK ;

VARIABLE _RTAPT-RB-E
VARIABLE _RTAPT-RB-MODE

: RTAPT-RICH-BEGIN  ( retained-mode engine -- status )
    _RTAPT-RB-E ! _RTAPT-RB-MODE !
    _RTAPT-RB-E @ _RTAPT-ENGINE-FRAME? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RB-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RB-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RB-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <>
    _RTAPT-RB-E @ _RTAPT-E.QUEUE-HEAD @ OR
    _RTAPT-RB-E @ _RTAPT-E.QUEUE-TAIL @ OR IF RTAPT-S-BUSY EXIT THEN
    \ A job between its frames does not hold the transaction slot; one whose
    \ frame awaits its result is the active kind above.
    _RTAPT-RB-MODE @ _RTAPT-MODE? 0= IF RTAPT-S-INVALID EXIT THEN
    \ Discovery is immutable for this session.  Refresh its engine-owned
    \ snapshot once per candidate instead of rediscovering and fully auditing
    \ the growing captured prefix for every retained definition.  The engine
    \ was fully audited above and a ready status leaves it unchanged, so the
    \ refresh does not audit it again.
    _RTAPT-RB-E @ _RTAPT-LIMITS-AFTER-VALID@
        DUP RTAPT-S-OK <> IF NIP EXIT THEN 2DROP
    _RTAPT-RB-MODE @ _RTAPT-RB-E @ _RTAPT-E.RET-MODE !
    PT-COMMIT _RTAPT-RB-E @ _RTAPT-E.DISPOSITION !
    RTAPT-UPDATE-CAPTURING _RTAPT-RB-E @ _RTAPT-E.UPDATE-STATE !
    RTAPT-S-OK DUP _RTAPT-RB-E @ _RTAPT-E.LAST-STATUS ! ;

VARIABLE _RTAPT-RD-E
VARIABLE _RTAPT-RD-O
VARIABLE _RTAPT-RD-P
VARIABLE _RTAPT-RD-COPY
VARIABLE _RTAPT-RD-OWNER
VARIABLE _RTAPT-RD-GEN
VARIABLE _RTAPT-RD-ID
VARIABLE _RTAPT-RD-X
VARIABLE _RTAPT-RD-Y
VARIABLE _RTAPT-RD-COLS
VARIABLE _RTAPT-RD-ROWS
VARIABLE _RTAPT-RD-CLIP-X
VARIABLE _RTAPT-RD-CLIP-Y
VARIABLE _RTAPT-RD-CLIP-COLS
VARIABLE _RTAPT-RD-CLIP-ROWS
VARIABLE _RTAPT-RD-Z
VARIABLE _RTAPT-RD-FLAGS
VARIABLE _RTAPT-RD-NEXT-COPY
VARIABLE _RTAPT-RD-NEXT-RET
VARIABLE _RTAPT-RD-NEXT-PENDING
VARIABLE _RTAPT-RD-BASE

: _RTAPT-REGION-BASE  ( owner-record engine -- count )
    _RTAPT-RD-E ! _RTAPT-RD-O !
    _RTAPT-RD-E @ _RTAPT-E.RET-MODE @ DUP PT-RET-DELTA =
    OVER PT-RET-LAYOUT-START = OR IF
        DROP _RTAPT-RD-O @ _RTAPT-KEPT-REGIONS EXIT
    THEN
    PT-RET-REPLACE-START = IF 0 EXIT THEN
    _RTAPT-RD-O @ _RTAPT-O.HIDDEN-REGIONS @ ;

: RTAPT-REGION-DEFINE  ( owner generation region x y cols rows clip-x clip-y clip-cols clip-rows z flags engine -- status )
    _RTAPT-RD-E ! _RTAPT-RD-FLAGS ! _RTAPT-RD-Z !
    _RTAPT-RD-CLIP-ROWS ! _RTAPT-RD-CLIP-COLS !
    _RTAPT-RD-CLIP-Y ! _RTAPT-RD-CLIP-X ! _RTAPT-RD-ROWS !
    _RTAPT-RD-COLS ! _RTAPT-RD-Y ! _RTAPT-RD-X ! _RTAPT-RD-ID !
    _RTAPT-RD-GEN ! _RTAPT-RD-OWNER !
    _RTAPT-RD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-OWNER @ 0= _RTAPT-RD-GEN @ 0= OR
    _RTAPT-RD-ID @ 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-Z @ _RTAPT-I32? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-X @ _RTAPT-RD-Y @ _RTAPT-RD-COLS @ _RTAPT-RD-ROWS @
    _RTAPT-RD-CLIP-X @ _RTAPT-RD-CLIP-Y @
    _RTAPT-RD-CLIP-COLS @ _RTAPT-RD-CLIP-ROWS @ _RTAPT-RD-FLAGS @
        _RTAPT-REGION-INTRINSIC? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-FLAGS @ _RTAPT-MODAL? IF
        _RTAPT-RD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            RTAPT-F-DIALOGS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-RD-FLAGS @ _RTAPT-GROUND? IF
        _RTAPT-RD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            RTAPT-F-CHROME AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-RD-OWNER @ _RTAPT-RD-GEN @ _RTAPT-RD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-RD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RD-ID @ _RTAPT-RD-O @ _RTAPT-O.REGION-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-ID @ _RTAPT-RD-O @ _RTAPT-O.PENDING-REGION-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RD-O @ _RTAPT-RD-E @ _RTAPT-REGION-BASE _RTAPT-RD-BASE !
    _RTAPT-RD-BASE @ _RTAPT-RD-O @ _RTAPT-O.PENDING-REGIONS @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-RD-NEXT-PENDING !
    _RTAPT-RD-O @ _RTAPT-O.REGIONS @ U> IF RTAPT-S-CAPACITY EXIT THEN
    \ PRESENT_BEGIN carries retained-op-count as an exact u32 wire field.
    _RTAPT-RD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0=
        IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-RD-E @ _RTAPT-E.OP-CAP @ U< 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RD-E @ _RTAPT-E.COPY-U @
        _RTAPT-RD-E @ _RTAPT-E.COPY-USED @ -
        _RTAPT-REGION-DEFINE-COPY-SIZE U< IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-RD-NEXT-COPY !
    _RTAPT-RD-E @ _RTAPT-E.RET-BYTES @
        _RTAPT-REGION-DEFINE-FRAME-BYTES _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-RD-NEXT-RET !
    _RTAPT-RD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-RD-E @ _RTAPT-OP-NTH
        _RTAPT-RD-P !
    _RTAPT-RD-E @ _RTAPT-E.COPY-A @
        _RTAPT-RD-E @ _RTAPT-E.COPY-USED @ + _RTAPT-RD-COPY !
    _RTAPT-RD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-OP-REGION-DEFINE _RTAPT-RD-P @ _RTAPT-P.KIND !
    _RTAPT-RD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-RD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-RD-P @ _RTAPT-P.COPY-U !
    _RTAPT-RD-O @ _RTAPT-RD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-RD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-RD-OWNER @ _RTAPT-RD-COPY @ _RTAPT-RD.OWNER !
    _RTAPT-RD-GEN @ _RTAPT-RD-COPY @ _RTAPT-RD.GENERATION !
    _RTAPT-RD-ID @ _RTAPT-RD-COPY @ _RTAPT-RD.REGION !
    _RTAPT-RD-X @ _RTAPT-RD-COPY @ _RTAPT-RD.X !
    _RTAPT-RD-Y @ _RTAPT-RD-COPY @ _RTAPT-RD.Y !
    _RTAPT-RD-COLS @ _RTAPT-RD-COPY @ _RTAPT-RD.COLS !
    _RTAPT-RD-ROWS @ _RTAPT-RD-COPY @ _RTAPT-RD.ROWS !
    _RTAPT-RD-CLIP-X @ _RTAPT-RD-COPY @ _RTAPT-RD.CLIP-X !
    _RTAPT-RD-CLIP-Y @ _RTAPT-RD-COPY @ _RTAPT-RD.CLIP-Y !
    _RTAPT-RD-CLIP-COLS @ _RTAPT-RD-COPY @ _RTAPT-RD.CLIP-COLS !
    _RTAPT-RD-CLIP-ROWS @ _RTAPT-RD-COPY @ _RTAPT-RD.CLIP-ROWS !
    _RTAPT-RD-Z @ _RTAPT-RD-COPY @ _RTAPT-RD.Z !
    _RTAPT-RD-FLAGS @ _RTAPT-RD-COPY @ _RTAPT-RD.FLAGS !
    _RTAPT-RD-O @ _RTAPT-O.PENDING-REGIONS @ 1+
        _RTAPT-RD-O @ _RTAPT-O.PENDING-REGIONS !
    _RTAPT-RD-ID @ _RTAPT-RD-O @ _RTAPT-O.PENDING-REGION-HIGH !
    _RTAPT-RD-NEXT-COPY @ _RTAPT-RD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-RD-NEXT-RET @ _RTAPT-RD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-RD-E @ _RTAPT-E.OP-COUNT +!
    RTAPT-S-OK DUP _RTAPT-RD-E @ _RTAPT-E.LAST-STATUS ! ;

\ =====================================================================
\  Neutral GLYPH-RUN capture
\ =====================================================================

VARIABLE _RTAPT-LD-E
VARIABLE _RTAPT-LD-O
VARIABLE _RTAPT-LD-P
VARIABLE _RTAPT-LD-COPY
VARIABLE _RTAPT-LD-OWNER
VARIABLE _RTAPT-LD-GEN
VARIABLE _RTAPT-LD-OBJECT
VARIABLE _RTAPT-LD-REGION
VARIABLE _RTAPT-LD-PARENT
VARIABLE _RTAPT-LD-ROW
VARIABLE _RTAPT-LD-COL
VARIABLE _RTAPT-LD-HEIGHT
VARIABLE _RTAPT-LD-WIDTH
VARIABLE _RTAPT-LD-ROOT-H
VARIABLE _RTAPT-LD-ROOT-W
VARIABLE _RTAPT-LD-Z
VARIABLE _RTAPT-LD-VISIBLE
VARIABLE _RTAPT-LD-FG-RGBA
VARIABLE _RTAPT-LD-BG-RGBA
VARIABLE _RTAPT-LD-ATTRS
VARIABLE _RTAPT-LD-TEXT-A
VARIABLE _RTAPT-LD-TEXT-U
VARIABLE _RTAPT-LD-ROW-END
VARIABLE _RTAPT-LD-COL-END
VARIABLE _RTAPT-LD-NEXT-COPY
VARIABLE _RTAPT-LD-NEXT-RET
VARIABLE _RTAPT-LD-NEXT-OBJECTS
VARIABLE _RTAPT-LD-NEXT-UTF8
VARIABLE _RTAPT-LD-COPY-U
VARIABLE _RTAPT-LD-REGION-OP

: _RTAPT-CANONICAL-FLAG?  ( flag -- valid? )
    DUP 0= SWAP -1 = OR ;

: _RTAPT-GLYPH-RUN-GEOMETRY?  ( -- flag )
    _RTAPT-LD-ROW @ _RTAPT-I32? 0=
    _RTAPT-LD-COL @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-LD-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-LD-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-LD-ROOT-H @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-LD-ROOT-W @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-LD-ROW @ _RTAPT-LD-HEIGHT @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-LD-ROW-END !
    _RTAPT-LD-COL @ _RTAPT-LD-WIDTH @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-LD-COL-END !
    _RTAPT-LD-VISIBLE @ IF
        _RTAPT-LD-ROW @ _RTAPT-LD-ROOT-H @ < 0=
        _RTAPT-LD-ROW-END @ 0> 0= OR
        _RTAPT-LD-COL @ _RTAPT-LD-ROOT-W @ < 0= OR
        _RTAPT-LD-COL-END @ 0> 0= OR IF 0 EXIT THEN
    THEN
    -1 ;

: _RTAPT-GLYPH-RUN-FORBIDDEN-BYTE?  ( byte -- flag )
    DUP 0= OVER 10 = OR SWAP 13 = OR ;

VARIABLE _RTAPT-LU-I
VARIABLE _RTAPT-LU-B0
VARIABLE _RTAPT-LU-B1
VARIABLE _RTAPT-LU-A
VARIABLE _RTAPT-LU-U

: _RTAPT-LUTF8-FINISH  ( flag -- flag )
    0 _RTAPT-LU-I ! 0 _RTAPT-LU-B0 ! 0 _RTAPT-LU-B1 !
    0 _RTAPT-LU-A ! 0 _RTAPT-LU-U ! ;

: _RTAPT-LUTF8-CONT?  ( relative-index -- flag )
    _RTAPT-LU-I @ + DUP _RTAPT-LU-U @ U< 0= IF DROP 0 EXIT THEN
    _RTAPT-LU-A @ + C@ 0xC0 AND 0x80 = ;

\ Validate scalar UTF-8 and the APT GLYPH-RUN control exclusions without leaving
\ the borrowed source in another module's validator scratch.
: _RTAPT-GLYPH-RUN-UTF8?  ( a u -- flag )
    _RTAPT-LU-U ! _RTAPT-LU-A !
    0 _RTAPT-LU-I !
    BEGIN _RTAPT-LU-I @ _RTAPT-LU-U @ U< WHILE
        _RTAPT-LU-A @ _RTAPT-LU-I @ + C@ DUP _RTAPT-LU-B0 !
        DUP _RTAPT-GLYPH-RUN-FORBIDDEN-BYTE? IF
            DROP 0 _RTAPT-LUTF8-FINISH EXIT
        THEN
        0x80 U< IF
            1 _RTAPT-LU-I +!
        ELSE
            _RTAPT-LU-B0 @ 0xC2 >= _RTAPT-LU-B0 @ 0xDF <= AND IF
                1 _RTAPT-LUTF8-CONT? 0= IF
                    0 _RTAPT-LUTF8-FINISH EXIT
                THEN
                2 _RTAPT-LU-I +!
            ELSE
                _RTAPT-LU-B0 @ 0xE0 >= _RTAPT-LU-B0 @ 0xEF <= AND IF
                    _RTAPT-LU-U @ _RTAPT-LU-I @ - 3 U< IF
                        0 _RTAPT-LUTF8-FINISH EXIT
                    THEN
                    _RTAPT-LU-A @ _RTAPT-LU-I @ + 1+ C@
                        _RTAPT-LU-B1 !
                    _RTAPT-LU-B0 @ 0xE0 = IF
                        _RTAPT-LU-B1 @ 0xA0 >=
                        _RTAPT-LU-B1 @ 0xBF <= AND
                    ELSE
                        _RTAPT-LU-B0 @ 0xED = IF
                            _RTAPT-LU-B1 @ 0x80 >=
                            _RTAPT-LU-B1 @ 0x9F <= AND
                        ELSE
                            _RTAPT-LU-B1 @ 0xC0 AND 0x80 =
                        THEN
                    THEN
                    2 _RTAPT-LUTF8-CONT? AND 0= IF
                        0 _RTAPT-LUTF8-FINISH EXIT
                    THEN
                    3 _RTAPT-LU-I +!
                ELSE
                    _RTAPT-LU-B0 @ 0xF0 >=
                    _RTAPT-LU-B0 @ 0xF4 <= AND IF
                        _RTAPT-LU-U @ _RTAPT-LU-I @ - 4 U< IF
                            0 _RTAPT-LUTF8-FINISH EXIT
                        THEN
                        _RTAPT-LU-A @ _RTAPT-LU-I @ + 1+ C@
                            _RTAPT-LU-B1 !
                        _RTAPT-LU-B0 @ 0xF0 = IF
                            _RTAPT-LU-B1 @ 0x90 >=
                            _RTAPT-LU-B1 @ 0xBF <= AND
                        ELSE
                            _RTAPT-LU-B0 @ 0xF4 = IF
                                _RTAPT-LU-B1 @ 0x80 >=
                                _RTAPT-LU-B1 @ 0x8F <= AND
                            ELSE
                                _RTAPT-LU-B1 @ 0xC0 AND 0x80 =
                            THEN
                        THEN
                        2 _RTAPT-LUTF8-CONT? AND
                        3 _RTAPT-LUTF8-CONT? AND 0= IF
                            0 _RTAPT-LUTF8-FINISH EXIT
                        THEN
                        4 _RTAPT-LU-I +!
                    ELSE
                        0 _RTAPT-LUTF8-FINISH EXIT
                    THEN
                THEN
            THEN
        THEN
    REPEAT
    -1 _RTAPT-LUTF8-FINISH ;

: _RTAPT-GLYPH-RUN-TEXT-SPAN?  ( -- flag )
    _RTAPT-LD-TEXT-U @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LD-TEXT-U @ 0= IF _RTAPT-LD-TEXT-A @ 0= EXIT THEN
    _RTAPT-LD-TEXT-A @ _RTAPT-LD-TEXT-U @ _RTAPT-LD-E @
        _RTAPT-BYTE-SPAN-DISJOINT? ;

VARIABLE _RTAPT-SOB-O
VARIABLE _RTAPT-SOB-E
VARIABLE _RTAPT-SOB-ACTIVE
VARIABLE _RTAPT-SOB-HIDDEN

: _RTAPT-SHARED-OBJECT-BASE?  ( owner-record engine -- count flag )
    _RTAPT-SOB-E ! _RTAPT-SOB-O !
    _RTAPT-SOB-O @ _RTAPT-O.ACTIVE-OBJECTS @
    _RTAPT-SOB-O @ _RTAPT-KEPT-CONTROLS _RTAPT-UADD? 0= IF
        DROP 0 0 EXIT
    THEN
    _RTAPT-SOB-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
    _RTAPT-SOB-O @ _RTAPT-CONTROL-TARGETS? AND IF
        _RTAPT-SOB-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
    ELSE
        _RTAPT-SOB-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @
    THEN _RTAPT-UADD? 0= IF DROP 0 0 EXIT THEN _RTAPT-SOB-ACTIVE !
    _RTAPT-SOB-O @ _RTAPT-O.HIDDEN-OBJECTS @
    _RTAPT-SOB-O @ _RTAPT-O.HIDDEN-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP 0 0 EXIT
    THEN
    _RTAPT-SOB-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @ _RTAPT-UADD? 0= IF
        DROP 0 0 EXIT
    THEN _RTAPT-SOB-HIDDEN !
    _RTAPT-SOB-ACTIVE @ _RTAPT-SOB-HIDDEN @ _RTAPT-SOB-E @
        _RTAPT-TARGET-BASE -1 ;

: _RTAPT-UTF8-BASE  ( owner-record engine -- bytes )
    _RTAPT-SOB-E ! _RTAPT-SOB-O !
    _RTAPT-SOB-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
    _RTAPT-SOB-O @ _RTAPT-CONTROL-TARGETS? AND IF
        _RTAPT-SOB-O @ _RTAPT-O.PENDING-UTF8-TARGET @
    ELSE
        _RTAPT-SOB-O @ _RTAPT-O.ACTIVE-UTF8 @
    THEN
    _RTAPT-SOB-O @ _RTAPT-O.HIDDEN-UTF8 @ _RTAPT-SOB-E @
        _RTAPT-TARGET-BASE ;

VARIABLE _RTAPT-GT-OBJECT
VARIABLE _RTAPT-GT-REGION
VARIABLE _RTAPT-GT-O
VARIABLE _RTAPT-GT-E
VARIABLE _RTAPT-GRP-P
VARIABLE _RTAPT-GRP-OFF
VARIABLE _RTAPT-GRP-NEXT

\ Replacement is not an addition: it must name the already-selected active
\ or hidden target.  The compact engine deliberately keeps aggregate ledgers,
\ not a product-sized identity table.  Counts and global high-water marks can
\ reject an impossible target here; the physical retained model remains the
\ exact authority for sparse-ID existence and object kind.
: _RTAPT-GLYPH-RUN-TARGET?  ( object region owner-record engine -- flag )
    _RTAPT-GT-E ! _RTAPT-GT-O !
    _RTAPT-GT-REGION ! _RTAPT-GT-OBJECT !
    _RTAPT-GT-O @ _RTAPT-O.ACTIVE-OBJECTS @
    _RTAPT-GT-O @ _RTAPT-O.HIDDEN-OBJECTS @
    _RTAPT-GT-E @ _RTAPT-TARGET-BASE 0= IF 0 EXIT THEN
    _RTAPT-GT-OBJECT @ _RTAPT-GT-O @ _RTAPT-O.OBJECT-HIGH @ U> IF
        0 EXIT
    THEN
    _RTAPT-GT-O @ _RTAPT-O.ACTIVE-REGIONS @
    _RTAPT-GT-O @ _RTAPT-O.HIDDEN-REGIONS @
    _RTAPT-GT-E @ _RTAPT-TARGET-BASE 0= IF 0 EXIT THEN
    _RTAPT-GT-REGION @ _RTAPT-GT-O @ _RTAPT-O.REGION-HIGH @ U> 0= ;


\ Find an exact REGION_DEFINE captured earlier in this candidate.  START
\ definitions require that backlink; DELTA may instead use the acknowledged
\ active-region route below.  Root parenting remains the only supported
\ parent form until GROUP and exact object-type identity are added together.
: _RTAPT-GLYPH-RUN-REGION-COPY  ( op-record -- copy-record|0 )
    _RTAPT-GRP-P !
    _RTAPT-GRP-P @ _RTAPT-P.COPY-U @
        _RTAPT-REGION-DEFINE-COPY-SIZE <> IF 0 EXIT THEN
    _RTAPT-GRP-P @ _RTAPT-P.COPY-OFF @ DUP _RTAPT-GRP-OFF !
    DUP 7 AND IF DROP 0 EXIT THEN
    _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-GRP-NEXT !
    _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ U> IF 0 EXIT THEN
    _RTAPT-GRP-NEXT @ _RTAPT-LD-E @ _RTAPT-E.COPY-U @ U> IF 0 EXIT THEN
    _RTAPT-LD-E @ _RTAPT-E.COPY-A @ _RTAPT-GRP-OFF @ + ;

: _RTAPT-GLYPH-RUN-REGION-OP  ( -- region-op+1|0 )
    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-LD-E @ _RTAPT-OP-NTH
        DUP _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
            _RTAPT-GLYPH-RUN-REGION-COPY ?DUP 0= IF
                0 UNLOOP EXIT
            THEN
            DUP _RTAPT-RD.OWNER @ _RTAPT-LD-OWNER @ =
            OVER _RTAPT-RD.GENERATION @ _RTAPT-LD-GEN @ = AND
            OVER _RTAPT-RD.REGION @ _RTAPT-LD-REGION @ = AND
            SWAP DROP IF I 1+ UNLOOP EXIT THEN
        ELSE
            DROP
        THEN
    LOOP
    0 ;

\ Like replacement and CONTROL DELTA admission, this aggregate proof does
\ not invent an exact sparse region ledger.  The retained model validates
\ the named region in the acknowledged owner at atomic commit.
: _RTAPT-GLYPH-RUN-ACTIVE-REGION?  ( region owner-record -- flag )
    DUP _RTAPT-O.ACTIVE-REGIONS @ 0= IF 2DROP 0 EXIT THEN
    _RTAPT-O.REGION-HIGH @ U> 0= ;

: _RTAPT-GLYPH-RUN-DEFINE-REGION?  ( -- flag )
    _RTAPT-GLYPH-RUN-REGION-OP DUP _RTAPT-LD-REGION-OP ! IF
        -1 EXIT
    THEN
    _RTAPT-LD-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF 0 EXIT THEN
    _RTAPT-LD-REGION @ _RTAPT-LD-O @ _RTAPT-GLYPH-RUN-ACTIVE-REGION? ;

: _RTAPT-GLYPH-RUN-FIELDS?  ( -- flag )
    _RTAPT-LD-OWNER @ 0= _RTAPT-LD-GEN @ 0= OR
    _RTAPT-LD-OBJECT @ 0= OR _RTAPT-LD-REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-LD-PARENT @ IF 0 EXIT THEN
    _RTAPT-LD-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-LD-VISIBLE @ _RTAPT-CANONICAL-FLAG? 0= IF 0 EXIT THEN
    _RTAPT-LD-FG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LD-BG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-LD-ATTRS @ _RTAPT-GLYPH-RUN-ATTRS? 0= IF 0 EXIT THEN
    _RTAPT-GLYPH-RUN-GEOMETRY? ;

: _RTAPT-GLYPH-RUN-LIMITS  ( -- status )
    _RTAPT-LD-E @ _RTAPT-E.LIMITS
    DUP RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-L.GLYPH-RUN-BYTES @ 0= IF
        DROP RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-LD-TEXT-U @ SWAP _RTAPT-L.GLYPH-RUN-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    RTAPT-S-OK ;

: _RTAPT-GLYPH-RUN-DEFINE-BODY  ( -- status )
    _RTAPT-LD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    \ Prove the borrowed span before READY may mutate engine state.  The
    \ candidate's immutable negotiated-limit snapshot was established once by
    \ RICH-BEGIN.
    _RTAPT-GLYPH-RUN-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-GLYPH-RUN-TEXT-SPAN? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-LD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-LD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-GLYPH-RUN-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-LD-TEXT-A @ _RTAPT-LD-TEXT-U @ _RTAPT-GLYPH-RUN-UTF8? 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-LD-OWNER @ _RTAPT-LD-GEN @ _RTAPT-LD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-LD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-GLYPH-RUN-DEFINE-REGION? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LD-OBJECT @ _RTAPT-LD-O @ _RTAPT-O.OBJECT-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LD-OBJECT @ _RTAPT-LD-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN

    \ PENDING-OBJECTS remains the glyph-only definition ledger.  Admission,
    \ however, is symmetric across append order: the selected committed target
    \ and both pending definition families consume the shared OBJECT quota.
    _RTAPT-LD-O @ _RTAPT-O.PENDING-OBJECTS @ 1 _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-LD-NEXT-OBJECTS !
    _RTAPT-LD-O @ _RTAPT-LD-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-O @ _RTAPT-O.OBJECTS @ U> IF RTAPT-S-CAPACITY EXIT THEN

    _RTAPT-LD-O @ _RTAPT-LD-E @ _RTAPT-UTF8-BASE
    _RTAPT-LD-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-TEXT-U @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    DUP _RTAPT-LD-NEXT-UTF8 !
    _RTAPT-LD-O @ _RTAPT-O.UTF8-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN

    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0=
        IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-LD-E @ _RTAPT-E.OP-CAP @ U< 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-TEXT-U @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-ALIGN8? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-LD-COPY-U !
    _RTAPT-LD-E @ _RTAPT-E.COPY-U @
        _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ - U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ _RTAPT-LD-COPY-U @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-NEXT-COPY !
    _RTAPT-LD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-LD-TEXT-U @
        _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED _RTAPT-UADD? 0= IF
        2DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-NEXT-RET !

    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-LD-E @ _RTAPT-OP-NTH
        _RTAPT-LD-P !
    _RTAPT-LD-E @ _RTAPT-E.COPY-A @
        _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ + _RTAPT-LD-COPY !
    _RTAPT-LD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-LD-COPY @ _RTAPT-LD-COPY-U @ 0 FILL
    _RTAPT-OP-GLYPH-RUN-DEFINE _RTAPT-LD-P @ _RTAPT-P.KIND !
    _RTAPT-LD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-LD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-LD-COPY-U @ _RTAPT-LD-P @ _RTAPT-P.COPY-U !
    _RTAPT-LD-O @ _RTAPT-LD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-LD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-LD-REGION-OP @ _RTAPT-LD-P @ _RTAPT-P.REGION-OP !
    _RTAPT-LD-OWNER @ _RTAPT-LD-COPY @ _RTAPT-LD.OWNER !
    _RTAPT-LD-GEN @ _RTAPT-LD-COPY @ _RTAPT-LD.GENERATION !
    _RTAPT-LD-OBJECT @ _RTAPT-LD-COPY @ _RTAPT-LD.OBJECT !
    _RTAPT-LD-REGION @ _RTAPT-LD-COPY @ _RTAPT-LD.REGION !
    _RTAPT-LD-PARENT @ _RTAPT-LD-COPY @ _RTAPT-LD.PARENT !
    _RTAPT-LD-COL @ _RTAPT-LD-COPY @ _RTAPT-LD.X !
    _RTAPT-LD-ROW @ _RTAPT-LD-COPY @ _RTAPT-LD.Y !
    _RTAPT-LD-WIDTH @ _RTAPT-LD-COPY @ _RTAPT-LD.COLS !
    _RTAPT-LD-HEIGHT @ _RTAPT-LD-COPY @ _RTAPT-LD.ROWS !
    _RTAPT-LD-Z @ _RTAPT-LD-COPY @ _RTAPT-LD.Z !
    _RTAPT-LD-VISIBLE @ IF 1 ELSE 0 THEN
        _RTAPT-LD-COPY @ _RTAPT-LD.VISIBLE !
    _RTAPT-LD-FG-RGBA @ _RTAPT-LD-COPY @ _RTAPT-LD.FG-RGBA !
    _RTAPT-LD-BG-RGBA @ _RTAPT-LD-COPY @ _RTAPT-LD.BG-RGBA !
    _RTAPT-LD-ATTRS @ _RTAPT-LD-COPY @ _RTAPT-LD.ATTRS !
    _RTAPT-LD-TEXT-U @ _RTAPT-LD-COPY @ _RTAPT-LD.TEXT-U !
    _RTAPT-LD-TEXT-U @ IF
        _RTAPT-LD-TEXT-A @ _RTAPT-LD-COPY @ _RTAPT-LD.TEXT
        _RTAPT-LD-TEXT-U @ MOVE
    THEN
    _RTAPT-LD-NEXT-OBJECTS @ _RTAPT-LD-O @ _RTAPT-O.PENDING-OBJECTS !
    _RTAPT-LD-OBJECT @ _RTAPT-LD-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
    _RTAPT-LD-TEXT-U @ _RTAPT-LD-O @ _RTAPT-O.PENDING-UTF8 +!
    _RTAPT-LD-NEXT-COPY @ _RTAPT-LD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-LD-NEXT-RET @ _RTAPT-LD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-LD-E @ _RTAPT-E.OP-COUNT +!
    RTAPT-S-OK DUP _RTAPT-LD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-GLYPH-RUN-REPLACE-BODY  ( -- status )
    _RTAPT-LD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    \ The borrowed record is proved before discovery/state reads may mutate
    \ engine-local snapshots.  Replacement uses the same neutral geometry,
    \ style, text, retry-copy, and exact wire-byte rules as definition.
    _RTAPT-GLYPH-RUN-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-GLYPH-RUN-TEXT-SPAN? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-LD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-LD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-LD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-GLYPH-RUN-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-LD-TEXT-A @ _RTAPT-LD-TEXT-U @ _RTAPT-GLYPH-RUN-UTF8? 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-LD-OWNER @ _RTAPT-LD-GEN @ _RTAPT-LD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-LD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-LD-OBJECT @ _RTAPT-LD-REGION @
    _RTAPT-LD-O @ _RTAPT-LD-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        RTAPT-S-INVALID EXIT
    THEN

    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0=
        IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-LD-E @ _RTAPT-E.OP-CAP @ U< 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-TEXT-U @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-ALIGN8? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP _RTAPT-LD-COPY-U !
    _RTAPT-LD-E @ _RTAPT-E.COPY-U @
        _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ - U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ _RTAPT-LD-COPY-U @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-NEXT-COPY !
    _RTAPT-LD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-LD-TEXT-U @
        _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED _RTAPT-UADD? 0= IF
        2DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-LD-NEXT-RET !

    _RTAPT-LD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-LD-E @ _RTAPT-OP-NTH
        _RTAPT-LD-P !
    _RTAPT-LD-E @ _RTAPT-E.COPY-A @
        _RTAPT-LD-E @ _RTAPT-E.COPY-USED @ + _RTAPT-LD-COPY !
    _RTAPT-LD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-LD-COPY @ _RTAPT-LD-COPY-U @ 0 FILL
    _RTAPT-OP-GLYPH-RUN-REPLACE _RTAPT-LD-P @ _RTAPT-P.KIND !
    _RTAPT-LD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-LD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-LD-COPY-U @ _RTAPT-LD-P @ _RTAPT-P.COPY-U !
    _RTAPT-LD-O @ _RTAPT-LD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-LD-P @ _RTAPT-P.OWNER-SLOT !
    0 _RTAPT-LD-P @ _RTAPT-P.REGION-OP !
    _RTAPT-LD-OWNER @ _RTAPT-LD-COPY @ _RTAPT-LD.OWNER !
    _RTAPT-LD-GEN @ _RTAPT-LD-COPY @ _RTAPT-LD.GENERATION !
    _RTAPT-LD-OBJECT @ _RTAPT-LD-COPY @ _RTAPT-LD.OBJECT !
    _RTAPT-LD-REGION @ _RTAPT-LD-COPY @ _RTAPT-LD.REGION !
    _RTAPT-LD-PARENT @ _RTAPT-LD-COPY @ _RTAPT-LD.PARENT !
    _RTAPT-LD-COL @ _RTAPT-LD-COPY @ _RTAPT-LD.X !
    _RTAPT-LD-ROW @ _RTAPT-LD-COPY @ _RTAPT-LD.Y !
    _RTAPT-LD-WIDTH @ _RTAPT-LD-COPY @ _RTAPT-LD.COLS !
    _RTAPT-LD-HEIGHT @ _RTAPT-LD-COPY @ _RTAPT-LD.ROWS !
    _RTAPT-LD-Z @ _RTAPT-LD-COPY @ _RTAPT-LD.Z !
    _RTAPT-LD-VISIBLE @ IF 1 ELSE 0 THEN
        _RTAPT-LD-COPY @ _RTAPT-LD.VISIBLE !
    _RTAPT-LD-FG-RGBA @ _RTAPT-LD-COPY @ _RTAPT-LD.FG-RGBA !
    _RTAPT-LD-BG-RGBA @ _RTAPT-LD-COPY @ _RTAPT-LD.BG-RGBA !
    _RTAPT-LD-ATTRS @ _RTAPT-LD-COPY @ _RTAPT-LD.ATTRS !
    _RTAPT-LD-TEXT-U @ _RTAPT-LD-COPY @ _RTAPT-LD.TEXT-U !
    _RTAPT-LD-TEXT-U @ IF
        _RTAPT-LD-TEXT-A @ _RTAPT-LD-COPY @ _RTAPT-LD.TEXT
        _RTAPT-LD-TEXT-U @ MOVE
    THEN
    \ Replacement consumes operation/copy/wire capacity but does not add an
    \ object or UTF-8 reservation.  The physical model validates exact sparse
    \ identity and recomputes the candidate's actual UTF-8 usage atomically.
    _RTAPT-LD-NEXT-COPY @ _RTAPT-LD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-LD-NEXT-RET @ _RTAPT-LD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-LD-E @ _RTAPT-E.OP-COUNT +!
    RTAPT-S-OK DUP _RTAPT-LD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-GLYPH-RUN-SCRUB  ( -- )
    0 _RTAPT-LD-E ! 0 _RTAPT-LD-O ! 0 _RTAPT-LD-P ! 0 _RTAPT-LD-COPY !
    0 _RTAPT-LD-OWNER ! 0 _RTAPT-LD-GEN ! 0 _RTAPT-LD-OBJECT !
    0 _RTAPT-LD-REGION ! 0 _RTAPT-LD-PARENT !
    0 _RTAPT-LD-ROW ! 0 _RTAPT-LD-COL !
    0 _RTAPT-LD-HEIGHT ! 0 _RTAPT-LD-WIDTH !
    0 _RTAPT-LD-ROOT-H ! 0 _RTAPT-LD-ROOT-W ! 0 _RTAPT-LD-Z !
    0 _RTAPT-LD-VISIBLE !
    0 _RTAPT-LD-FG-RGBA ! 0 _RTAPT-LD-BG-RGBA ! 0 _RTAPT-LD-ATTRS !
    0 _RTAPT-LD-TEXT-A ! 0 _RTAPT-LD-TEXT-U !
    0 _RTAPT-LD-ROW-END ! 0 _RTAPT-LD-COL-END !
    0 _RTAPT-LD-NEXT-COPY ! 0 _RTAPT-LD-NEXT-RET !
    0 _RTAPT-LD-NEXT-OBJECTS ! 0 _RTAPT-LD-NEXT-UTF8 !
    0 _RTAPT-LD-COPY-U ! 0 _RTAPT-LD-REGION-OP !
    0 _RTAPT-LU-I ! 0 _RTAPT-LU-B0 ! 0 _RTAPT-LU-B1 !
    0 _RTAPT-LU-A ! 0 _RTAPT-LU-U !
    0 _RTAPT-GRP-P ! 0 _RTAPT-GRP-OFF ! 0 _RTAPT-GRP-NEXT !
    0 _RTAPT-BSD-A ! 0 _RTAPT-BSD-U ! 0 _RTAPT-BSD-E ! ;

: RTAPT-GLYPH-RUN-DEFINE  ( owner generation object region parent row col height width root-height root-width z visible fg-rgba bg-rgba attrs text-a text-u engine -- status )
    _RTAPT-LD-E ! _RTAPT-LD-TEXT-U ! _RTAPT-LD-TEXT-A !
    _RTAPT-LD-ATTRS ! _RTAPT-LD-BG-RGBA ! _RTAPT-LD-FG-RGBA !
    _RTAPT-LD-VISIBLE ! _RTAPT-LD-Z !
    _RTAPT-LD-ROOT-W ! _RTAPT-LD-ROOT-H !
    _RTAPT-LD-WIDTH ! _RTAPT-LD-HEIGHT !
    _RTAPT-LD-COL ! _RTAPT-LD-ROW ! _RTAPT-LD-PARENT !
    _RTAPT-LD-REGION ! _RTAPT-LD-OBJECT ! _RTAPT-LD-GEN !
    _RTAPT-LD-OWNER !
    ['] _RTAPT-GLYPH-RUN-DEFINE-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-GLYPH-RUN-SCRUB ;

: RTAPT-GLYPH-RUN-REPLACE  ( owner generation object region parent row col height width root-height root-width z visible fg-rgba bg-rgba attrs text-a text-u engine -- status )
    _RTAPT-LD-E ! _RTAPT-LD-TEXT-U ! _RTAPT-LD-TEXT-A !
    _RTAPT-LD-ATTRS ! _RTAPT-LD-BG-RGBA ! _RTAPT-LD-FG-RGBA !
    _RTAPT-LD-VISIBLE ! _RTAPT-LD-Z !
    _RTAPT-LD-ROOT-W ! _RTAPT-LD-ROOT-H !
    _RTAPT-LD-WIDTH ! _RTAPT-LD-HEIGHT !
    _RTAPT-LD-COL ! _RTAPT-LD-ROW ! _RTAPT-LD-PARENT !
    _RTAPT-LD-REGION ! _RTAPT-LD-OBJECT ! _RTAPT-LD-GEN !
    _RTAPT-LD-OWNER !
    ['] _RTAPT-GLYPH-RUN-REPLACE-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-GLYPH-RUN-SCRUB ;

\ =====================================================================
\  Neutral semantic CONTROL capture
\ =====================================================================

VARIABLE _RTAPT-CD-E
VARIABLE _RTAPT-CD-O
VARIABLE _RTAPT-CD-P
VARIABLE _RTAPT-CD-COPY
VARIABLE _RTAPT-CD-OWNER
VARIABLE _RTAPT-CD-GEN
VARIABLE _RTAPT-CD-ID
VARIABLE _RTAPT-CD-KIND
VARIABLE _RTAPT-CD-STATE
VARIABLE _RTAPT-CD-Z
VARIABLE _RTAPT-CD-REGION
VARIABLE _RTAPT-CD-PARENT
VARIABLE _RTAPT-CD-ORDER
VARIABLE _RTAPT-CD-ROW
VARIABLE _RTAPT-CD-COL
VARIABLE _RTAPT-CD-HEIGHT
VARIABLE _RTAPT-CD-WIDTH
VARIABLE _RTAPT-CD-ROOT-H
VARIABLE _RTAPT-CD-ROOT-W
VARIABLE _RTAPT-CD-LABEL-A
VARIABLE _RTAPT-CD-LABEL-U
VARIABLE _RTAPT-CD-SHORTCUT-A
VARIABLE _RTAPT-CD-SHORTCUT-U
VARIABLE _RTAPT-CD-CONTENT-A
VARIABLE _RTAPT-CD-CONTENT-U
VARIABLE _RTAPT-CD-CONTENT-ITEMS
VARIABLE _RTAPT-CD-CONTENT-UTF8
VARIABLE _RTAPT-CD-CONTENT-RUNS
VARIABLE _RTAPT-CD-CONTENT-FIELDS
VARIABLE _RTAPT-CD-TEXT-U
VARIABLE _RTAPT-CD-QUOTA-UTF8
VARIABLE _RTAPT-CD-ROW-END
VARIABLE _RTAPT-CD-COL-END
VARIABLE _RTAPT-CD-COPY-U
VARIABLE _RTAPT-CD-NEXT-COPY
VARIABLE _RTAPT-CD-NEXT-RET
VARIABLE _RTAPT-CD-NEXT-CONTROLS
VARIABLE _RTAPT-CD-NEXT-CONTENT-ITEMS
VARIABLE _RTAPT-CD-NEXT-UTF8
VARIABLE _RTAPT-CD-LEDGER
VARIABLE _RTAPT-CD-NEXT-REPLACEMENTS
VARIABLE _RTAPT-CD-NEXT-CONTENT-TARGET
VARIABLE _RTAPT-CD-NEXT-UTF8-TARGET
VARIABLE _RTAPT-CD-BASE-CONTENT
VARIABLE _RTAPT-CD-BASE-UTF8
VARIABLE _RTAPT-CD-DIRTY-P
VARIABLE _RTAPT-CD-DIRTY-COPY
VARIABLE _RTAPT-CD-DIRTY-COPY-U

: _RTAPT-CONTROL-TEXT?  ( a u -- flag )
    2DUP _RTAPT-GLYPH-RUN-UTF8? 0= IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ DUP 32 U< SWAP 127 = OR IF
            DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

: _RTAPT-CONTROL-ONE-TEXT-SPAN?  ( a u -- flag )
    2DUP _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    _RTAPT-CD-E @ _RTAPT-BYTE-SPAN-DISJOINT? ;

: _RTAPT-CONTROL-TEXT-SPANS?  ( -- flag )
    _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CONTROL-ONE-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CD-SHORTCUT-A @ _RTAPT-CD-SHORTCUT-U @
        _RTAPT-CONTROL-ONE-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
        _RTAPT-CONTROL-ONE-TEXT-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-SHORTCUT-U @ AND IF
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CD-SHORTCUT-A @ _RTAPT-CD-SHORTCUT-U @
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-CONTENT-U @ AND IF
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    _RTAPT-CD-SHORTCUT-U @ _RTAPT-CD-CONTENT-U @ AND IF
        _RTAPT-CD-SHORTCUT-A @ _RTAPT-CD-SHORTCUT-U @
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    -1 ;

: _RTAPT-CONTROL-TEXT-COLLECTION-KIND?  ( kind -- flag )
    DUP RTAPT-CONTROL-TEXT-AREA =
    SWAP RTAPT-CONTROL-TEXT-GRID = OR ;

: _RTAPT-CONTROL-COLLECTION-KIND?  ( kind -- flag )
    DUP _RTAPT-CONTROL-TEXT-COLLECTION-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-ITEM-VIEW = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-TABSET =
    SWAP RTAPT-CONTROL-TAB = OR ;

\ A collection whose content stands alone as one root.
: _RTAPT-CONTROL-CONTENT-ROOT-KIND?  ( kind -- flag )
    DUP _RTAPT-CONTROL-TEXT-COLLECTION-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF DROP -1 EXIT THEN
    RTAPT-CONTROL-ITEM-VIEW = ;

: _RTAPT-CONTROL-ROOT-KIND?  ( kind -- flag )
    DUP RTAPT-CONTROL-TASKBAR = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP _RTAPT-DIALOG-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-MENUBAR = IF DROP -1 EXIT THEN
    DUP _RTAPT-CONTROL-CONTENT-ROOT-KIND? IF DROP -1 EXIT THEN
    RTAPT-CONTROL-TABSET = ;

: _RTAPT-CONTROL-KIND?  ( kind -- flag )
    DUP _RTAPT-CONTROL-TASKBAR-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-FIELD = IF DROP -1 EXIT THEN
    DUP _RTAPT-DIALOG-KIND? IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-MENUBAR = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-MENU = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-ITEM = IF DROP -1 EXIT THEN
    DUP RTAPT-CONTROL-SEPARATOR = IF DROP -1 EXIT THEN
    _RTAPT-CONTROL-COLLECTION-KIND? ;

: _RTAPT-CONTROL-CONTENT-SHAPE?  ( -- flag )
    _RTAPT-CD-CONTENT-U @ _RTAPT-U32? 0=
    _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-U32? 0= OR
    _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-U32? 0= OR
    _RTAPT-CD-CONTENT-RUNS @ _RTAPT-U32? 0= OR
    _RTAPT-CD-CONTENT-FIELDS @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-CD-CONTENT-RUNS @ _RTAPT-CD-CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-FIELD-SHAPE? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DIALOG = IF
        _RTAPT-CD-CONTENT-RUNS @ _RTAPT-CD-CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-DIALOG-SHAPE? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-CD-CONTENT-RUNS @ _RTAPT-CD-CONTENT-FIELDS @ OR IF 0 EXIT THEN
        _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-BUTTON-SHAPE? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-ITEM-VIEW = IF
        _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-CONTENT-FIELDS @ _RTAPT-ITEM-VIEW-SHAPE? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DOCUMENT = IF
        _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-CONTENT-FIELDS @ _RTAPT-CD-CONTENT-UTF8 @
        _RTAPT-CD-CONTENT-RUNS @ _RTAPT-DOC1-SHAPE? EXIT
    THEN
    _RTAPT-CD-CONTENT-FIELDS @ IF 0 EXIT THEN
    _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-CD-CONTENT-UTF8 @
    _RTAPT-CD-CONTENT-RUNS @ _RTAPT-STX1-BYTES? 0= IF DROP 0 EXIT THEN
    _RTAPT-CD-CONTENT-U @ = ;

: _RTAPT-CONTROL-CONTENT-HEADER?  ( -- flag )
    _RTAPT-CD-KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CD-WIDTH @ _RTAPT-CD-HEIGHT @ FDC1-VALIDATE 0= IF
            2DROP 0 EXIT
        THEN
        _RTAPT-CD-CONTENT-UTF8 @ =
        SWAP _RTAPT-CD-CONTENT-ITEMS @ = AND EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DIALOG = IF
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CD-WIDTH @ _RTAPT-CD-HEIGHT @ DLG1-VALIDATE 0= IF
            DROP 0 EXIT
        THEN
        _RTAPT-CD-CONTENT-UTF8 @ = _RTAPT-CD-CONTENT-ITEMS @ 0= AND EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @ BTN1-VALIDATE EXIT
    THEN
    _RTAPT-CD-CONTENT-U @ 0= IF -1 EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-ITEM-VIEW = IF
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
        _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-CD-CONTENT-FIELDS @
        _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-CD-CONTENT-RUNS @
            _RTAPT-ITM1-HEADER? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DOCUMENT = IF
        _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
        _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-DOC1-HEADER? EXIT
    THEN
    _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
    _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-STX1-HEADER? ;

: _RTAPT-CONTROL-ROOT-GEOMETRY?  ( -- flag )
    _RTAPT-CD-ROW @ _RTAPT-I32? 0=
    _RTAPT-CD-COL @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-CD-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-CD-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-CD-ROOT-H @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-CD-ROOT-W @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-CD-ROW @ _RTAPT-CD-HEIGHT @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-CD-ROW-END !
    _RTAPT-CD-COL @ _RTAPT-CD-WIDTH @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-CD-COL-END !
    _RTAPT-CD-STATE @ RTAPT-CONTROL-F-VISIBLE AND IF
        _RTAPT-CD-ROW @ _RTAPT-CD-ROOT-H @ < 0=
        _RTAPT-CD-ROW-END @ 0> 0= OR
        _RTAPT-CD-COL @ _RTAPT-CD-ROOT-W @ < 0= OR
        _RTAPT-CD-COL-END @ 0> 0= OR IF 0 EXIT THEN
    THEN
    -1 ;

: _RTAPT-CONTROL-DESCENDANT-GEOMETRY?  ( -- flag )
    _RTAPT-CD-ROW @ _RTAPT-CD-COL @ OR
    _RTAPT-CD-HEIGHT @ OR _RTAPT-CD-WIDTH @ OR
    _RTAPT-CD-Z @ OR IF 0 EXIT THEN
    _RTAPT-CD-ROOT-H @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-CD-ROOT-W @ DUP 0= SWAP _RTAPT-U32? 0= OR OR 0= ;

: _RTAPT-CONTROL-STATE-DEPENDENCIES?  ( -- flag )
    _RTAPT-CD-STATE @
        RTAPT-CONTROL-F-OPEN RTAPT-CONTROL-F-SELECTED OR AND IF
        _RTAPT-CD-STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR AND
        RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR = EXIT
    THEN
    -1 ;

: _RTAPT-CONTROL-SHAPE?  ( -- flag )
    _RTAPT-CD-OWNER @ 0= _RTAPT-CD-GEN @ 0= OR
    _RTAPT-CD-ID @ 0= OR _RTAPT-CD-REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-KIND? 0= IF 0 EXIT THEN
    _RTAPT-CD-STATE @ _RTAPT-U16? 0=
    _RTAPT-CD-STATE @ _RTAPT-CONTROL-F-MASK INVERT AND 0<> OR IF
        0 EXIT
    THEN
    _RTAPT-CD-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-CD-ORDER @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-CD-LABEL-U @ _RTAPT-U32? 0=
    _RTAPT-CD-SHORTCUT-U @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-CONTROL-STATE-DEPENDENCIES? 0= IF 0 EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-CONTROL-CONTENT-SHAPE? 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    \ A dialog permits only VISIBLE and has no shortcut; a button has a
    \ label and permits VISIBLE, ENABLED and SELECTED.
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DIALOG = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-CONTROL-CONTENT-SHAPE? 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ RTAPT-CONTROL-F-VISIBLE INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR IF 0 EXIT THEN
        _RTAPT-CD-LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-CONTROL-CONTENT-SHAPE? 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-CONTENT-ROOT-KIND? IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-LABEL-U @ OR _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        \ STX1's smallest body; ITM1 and DOC1 have their own.
        _RTAPT-CD-KIND @ _RTAPT-CONTROL-TEXT-COLLECTION-KIND? IF
            _RTAPT-CD-CONTENT-U @ 72 U< IF 0 EXIT THEN
        THEN
        _RTAPT-CONTROL-CONTENT-SHAPE? 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-CONTENT-U @ _RTAPT-CD-CONTENT-ITEMS @ OR
    _RTAPT-CD-CONTENT-UTF8 @ OR _RTAPT-CD-CONTENT-RUNS @ OR
    _RTAPT-CD-CONTENT-FIELDS @ OR IF 0 EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-TASKBAR = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-LABEL-U @ OR _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-CD-HEIGHT @ DUP 1 < SWAP 8 > OR IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x03 INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-TASK =
    _RTAPT-CD-KIND @ RTAPT-CONTROL-LAUNCHER = OR IF
        _RTAPT-CD-PARENT @ 0= _RTAPT-CD-Z @ 0<> OR
        _RTAPT-CD-ROW @ 0<> OR _RTAPT-CD-COL @ 0< OR
        _RTAPT-CD-HEIGHT @ DUP 1 < SWAP 8 > OR OR _RTAPT-CD-LABEL-U @ 0= OR IF 0 EXIT THEN
        _RTAPT-CD-KIND @ RTAPT-CONTROL-TASK = IF
            _RTAPT-CD-STATE @ 0x2B INVERT AND IF 0 EXIT THEN
            _RTAPT-CD-STATE @ RTAPT-CONTROL-F-SELECTED AND
            _RTAPT-CD-STATE @ RTAPT-CONTROL-F-MINIMIZED AND 0<> AND IF 0 EXIT THEN
        ELSE _RTAPT-CD-STATE @ 0x03 INVERT AND IF 0 EXIT THEN THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN

    _RTAPT-CD-KIND @ RTAPT-CONTROL-TABSET = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-LABEL-U @ OR _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-CD-STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR
            INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-MENUBAR = IF
        _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @ OR
        _RTAPT-CD-LABEL-U @ OR _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-CD-STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR
            INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-ROOT-GEOMETRY? EXIT
    THEN
    _RTAPT-CD-PARENT @ 0= IF 0 EXIT THEN
    _RTAPT-CONTROL-DESCENDANT-GEOMETRY? 0= IF 0 EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-MENU = IF
        _RTAPT-CD-LABEL-U @ 0= _RTAPT-CD-SHORTCUT-U @ 0<> OR IF
            0 EXIT
        THEN
        _RTAPT-CD-STATE @ 0x0F INVERT AND 0= EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-ITEM = IF
        _RTAPT-CD-LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x1B INVERT AND 0= EXIT
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-TAB = IF
        _RTAPT-CD-LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-CD-STATE @ 0x0B INVERT AND 0= EXIT
    THEN
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-SHORTCUT-U @ OR IF 0 EXIT THEN
    _RTAPT-CD-STATE @ RTAPT-CONTROL-F-VISIBLE INVERT AND 0= ;

: _RTAPT-CONTROL-LIMITS  ( -- status )
    _RTAPT-CD-E @ _RTAPT-E.LIMITS DUP
        RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-L.FEATURES @ RTAPT-F-CONTROLS AND 0= IF
        DROP RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-COLLECTION-KIND? IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-CONTROL-COLLECTIONS AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-TASKBAR-KIND? IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-TASKBARS AND 0= IF DROP RTAPT-S-UNSUPPORTED EXIT THEN
        _RTAPT-CD-HEIGHT @ 1 > IF
            DUP _RTAPT-L.FEATURES @ RTAPT-F-LAYOUT-METRICS AND 0= IF
                DROP RTAPT-S-UNSUPPORTED EXIT
            THEN
        THEN
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-FIELD = IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-FIELDS AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-ITEM-VIEW = IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-CONTROL-ITEMS AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-DOCUMENT = IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-CONTROL-DOCUMENTS AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CD-KIND @ _RTAPT-DIALOG-KIND? IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-DIALOGS AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CD-CONTENT-A @ _RTAPT-CD-CONTENT-U @
    _RTAPT-CD-KIND @ 3 PICK _RTAPT-L.FEATURES @
        _RTAPT-GRID-CONTENT-STATUS
    DUP RTAPT-S-OK <> IF NIP EXIT THEN DROP
    _RTAPT-CD-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CD-TEXT-U @ 80 _RTAPT-UADD? 0= IF
        DROP DROP RTAPT-S-CAPACITY EXIT
    THEN OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CD-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP DROP RTAPT-S-CAPACITY EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> IF
        RTAPT-S-CAPACITY EXIT
    THEN
    RTAPT-S-OK ;

: _RTAPT-CONTROL-PARENT-PRIOR?  ( -- flag )
    _RTAPT-CD-PARENT @ 0= IF
        _RTAPT-CD-KIND @ _RTAPT-CONTROL-ROOT-KIND? EXIT
    THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-ROOT-KIND? IF 0 EXIT THEN
    _RTAPT-CD-PARENT @ _RTAPT-CD-ID @ U< 0= IF 0 EXIT THEN
    _RTAPT-CD-PARENT @ _RTAPT-CD-O @ _RTAPT-O.CONTROL-HIGH @ U> IF
        _RTAPT-CD-PARENT @
        _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-HIGH @ U> 0= EXIT
    THEN
    -1 ;

: _RTAPT-CONTROL-REGION?  ( definition? -- flag )
    IF
        _RTAPT-CD-O @ _RTAPT-O.PENDING-REGIONS @ 0= IF 0 EXIT THEN
        _RTAPT-CD-REGION @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-REGION-HIGH @ U> 0= EXIT
    THEN
    _RTAPT-CD-O @ _RTAPT-O.ACTIVE-REGIONS @ 0= IF 0 EXIT THEN
    _RTAPT-CD-REGION @ _RTAPT-CD-O @ _RTAPT-O.REGION-HIGH @ U> 0= ;

\ A DELTA's definition goes into a region on screen, or into one this
\ capture defined before it, above the regions on screen.
: _RTAPT-CONTROL-DELTA-REGION?  ( -- flag )
    _RTAPT-CD-REGION @ _RTAPT-CD-O @ _RTAPT-O.REGION-HIGH @ U>
        _RTAPT-CONTROL-REGION? ;

: _RTAPT-CONTROL-SHARED-QUOTA?  ( addition -- flag )
    >R
    _RTAPT-CD-O @ _RTAPT-CD-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP R> DROP 0 EXIT THEN
    R> _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.OBJECTS @ U> 0= ;

: _RTAPT-CONTROL-UTF8-QUOTA?  ( include-new-text? -- flag )
    >R
    _RTAPT-CD-O @ _RTAPT-CD-E @ _RTAPT-UTF8-BASE
    _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-UADD? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R> IF
        _RTAPT-CD-QUOTA-UTF8 @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    THEN
    _RTAPT-CD-O @ _RTAPT-O.UTF8-BYTES @ U> 0= ;

: _RTAPT-CONTROL-CAPACITY?  ( -- flag )
    _RTAPT-CD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-CD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-CD-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-CD-E @ _RTAPT-E.COPY-U @
        _RTAPT-CD-E @ _RTAPT-E.COPY-USED @ -
        _RTAPT-CD-COPY-U @ U< IF 0 EXIT THEN
    _RTAPT-CD-E @ _RTAPT-E.COPY-USED @ _RTAPT-CD-COPY-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-CD-NEXT-COPY !
    _RTAPT-CD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-CD-TEXT-U @
        _RTAPT-CONTROL-FRAME-FIXED _RTAPT-UADD? 0= IF 2DROP 0 EXIT THEN
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-CD-NEXT-RET !
    -1 ;

: _RTAPT-CONTROL-COPY-TEXT?  ( -- flag )
    _RTAPT-CD-COPY @ _RTAPT-CD.TEXT
    _RTAPT-CD-LABEL-U @ _RTAPT-CONTROL-TEXT? 0= IF 0 EXIT THEN
    _RTAPT-CD-COPY @ _RTAPT-CD.TEXT _RTAPT-CD-LABEL-U @ +
    _RTAPT-CD-SHORTCUT-U @ _RTAPT-CONTROL-TEXT? ;

: _RTAPT-CONTROL-CAPTURE  ( op-kind -- status )
    _RTAPT-CD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-CD-E @ _RTAPT-OP-NTH
        DUP _RTAPT-CD-P ! _RTAPT-CD-DIRTY-P !
    _RTAPT-CD-E @ _RTAPT-E.COPY-A @
        _RTAPT-CD-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-CD-COPY ! _RTAPT-CD-DIRTY-COPY !
    _RTAPT-CD-COPY-U @ _RTAPT-CD-DIRTY-COPY-U !
    _RTAPT-CD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-CD-COPY @ _RTAPT-CD-COPY-U @ 0 FILL
    DUP _RTAPT-CD-P @ _RTAPT-P.KIND !
    _RTAPT-CD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-CD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-CD-COPY-U @ _RTAPT-CD-P @ _RTAPT-P.COPY-U !
    _RTAPT-CD-O @ _RTAPT-CD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-CD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-CD-OWNER @ _RTAPT-CD-COPY @ _RTAPT-CD.OWNER !
    _RTAPT-CD-GEN @ _RTAPT-CD-COPY @ _RTAPT-CD.GENERATION !
    _RTAPT-CD-ID @ _RTAPT-CD-COPY @ _RTAPT-CD.CONTROL !
    _RTAPT-CD-KIND @ _RTAPT-CD-COPY @ _RTAPT-CD.KIND !
    _RTAPT-CD-STATE @ _RTAPT-CD-COPY @ _RTAPT-CD.STATE !
    _RTAPT-CD-Z @ _RTAPT-CD-COPY @ _RTAPT-CD.Z !
    _RTAPT-CD-REGION @ _RTAPT-CD-COPY @ _RTAPT-CD.REGION !
    _RTAPT-CD-PARENT @ _RTAPT-CD-COPY @ _RTAPT-CD.PARENT !
    _RTAPT-CD-ORDER @ _RTAPT-CD-COPY @ _RTAPT-CD.ORDER !
    _RTAPT-CD-COL @ _RTAPT-CD-COPY @ _RTAPT-CD.X !
    _RTAPT-CD-ROW @ _RTAPT-CD-COPY @ _RTAPT-CD.Y !
    _RTAPT-CD-WIDTH @ _RTAPT-CD-COPY @ _RTAPT-CD.COLS !
    _RTAPT-CD-HEIGHT @ _RTAPT-CD-COPY @ _RTAPT-CD.ROWS !
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-COPY @ _RTAPT-CD.LABEL-U !
    _RTAPT-CD-SHORTCUT-U @ _RTAPT-CD-COPY @ _RTAPT-CD.SHORTCUT-U !
    _RTAPT-CD-CONTENT-U @ _RTAPT-CD-COPY @ _RTAPT-CD.CONTENT-U !
    _RTAPT-CD-CONTENT-ITEMS @
        _RTAPT-CD-COPY @ _RTAPT-CD.CONTENT-ITEMS !
    _RTAPT-CD-CONTENT-UTF8 @
        _RTAPT-CD-COPY @ _RTAPT-CD.CONTENT-UTF8 !
    _RTAPT-CD-CONTENT-RUNS @
        _RTAPT-CD-COPY @ _RTAPT-CD.CONTENT-RUNS !
    _RTAPT-CD-CONTENT-FIELDS @
        _RTAPT-CD-COPY @ _RTAPT-CD.CONTENT-FIELDS !
    _RTAPT-CD-LABEL-U @ IF
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-COPY @ _RTAPT-CD.TEXT
        _RTAPT-CD-LABEL-U @ MOVE
    THEN
    _RTAPT-CD-SHORTCUT-U @ IF
        _RTAPT-CD-SHORTCUT-A @
        _RTAPT-CD-COPY @ _RTAPT-CD.TEXT _RTAPT-CD-LABEL-U @ +
        _RTAPT-CD-SHORTCUT-U @ MOVE
    THEN
    _RTAPT-CD-CONTENT-U @ IF
        _RTAPT-CD-CONTENT-A @
        _RTAPT-CD-COPY @ _RTAPT-CD.TEXT _RTAPT-CD-LABEL-U @ +
            _RTAPT-CD-SHORTCUT-U @ +
        _RTAPT-CD-CONTENT-U @ MOVE
    THEN
    _RTAPT-CD-COPY @ _RTAPT-CONTROL-COPY-CONTENT-HEADER? 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CONTROL-COPY-TEXT? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DROP
    _RTAPT-CD-NEXT-COPY @ _RTAPT-CD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-CD-NEXT-RET @ _RTAPT-CD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-CD-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-CD-DIRTY-P ! 0 _RTAPT-CD-DIRTY-COPY !
    0 _RTAPT-CD-DIRTY-COPY-U !
    RTAPT-S-OK DUP _RTAPT-CD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-CONTROL-COMMON?  ( -- status|0 )
    _RTAPT-CD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-SHAPE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-TEXT-SPANS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-CD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            RTAPT-F-FIELDS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    ELSE _RTAPT-CD-KIND @ _RTAPT-DIALOG-KIND? IF
        _RTAPT-CD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            RTAPT-F-DIALOGS AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    ELSE
        _RTAPT-CONTROL-CONTENT-HEADER? 0= IF RTAPT-S-INVALID EXIT THEN
    THEN THEN
    _RTAPT-CD-KIND @ DUP _RTAPT-CONTROL-TASKBAR-KIND?
        SWAP RTAPT-CONTROL-BUTTON = OR IF
        _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @ FDC1-TEXT? 0= IF RTAPT-S-INVALID EXIT THEN
        _RTAPT-CD-SHORTCUT-A @ _RTAPT-CD-SHORTCUT-U @ FDC1-TEXT? 0= IF RTAPT-S-INVALID EXIT THEN
    THEN
    _RTAPT-CD-LABEL-A @ _RTAPT-CD-LABEL-U @
        _RTAPT-CONTROL-TEXT? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-SHORTCUT-A @ _RTAPT-CD-SHORTCUT-U @
        _RTAPT-CONTROL-TEXT? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-SHORTCUT-U @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CD-CONTENT-U @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
        _RTAPT-CD-TEXT-U !
    _RTAPT-CD-LABEL-U @ _RTAPT-CD-SHORTCUT-U @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CD-CONTENT-UTF8 @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-CD-QUOTA-UTF8 !
    _RTAPT-CD-QUOTA-UTF8 @ _RTAPT-U32? 0= IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CD-TEXT-U @ _RTAPT-CONTROL-COPY-FIXED _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-ALIGN8? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-CD-COPY-U !
    _RTAPT-CD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-CD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-CAPACITY? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CONTROL-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-CD-KIND @ DUP RTAPT-CONTROL-FIELD = SWAP _RTAPT-DIALOG-KIND? OR IF
        _RTAPT-CONTROL-CONTENT-HEADER? 0= IF RTAPT-S-INVALID EXIT THEN
    THEN
    _RTAPT-CD-OWNER @ _RTAPT-CD-GEN @ _RTAPT-CD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-CD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CONTROL-PARENT-PRIOR? 0= IF RTAPT-S-INVALID EXIT THEN
    0 ;

VARIABLE _RTAPT-CLC-PENDING

: _RTAPT-CONTROL-LEDGER-DEFINE-CAPACITY?  ( -- flag )
    0 _RTAPT-CLC-PENDING !
    _RTAPT-CD-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        I _RTAPT-CD-E @ _RTAPT-OWNER-NTH _RTAPT-O.PENDING-CONTROLS @
        _RTAPT-CLC-PENDING @ SWAP _RTAPT-UADD?
            0= IF DROP 0 UNLOOP EXIT THEN _RTAPT-CLC-PENDING !
    LOOP
    _RTAPT-CLC-PENDING @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-CD-E @ _RTAPT-CONTROL-LEDGER-TARGET-CAPACITY? ;

VARIABLE _RTAPT-CRP-E
VARIABLE _RTAPT-CRP-O-SLOT
VARIABLE _RTAPT-CRP-CONTROL
VARIABLE _RTAPT-CRP-P
VARIABLE _RTAPT-CRP-MIN

: _RTAPT-CONTROL-REPLACE-TARGETS?  ( -- flag )
    _RTAPT-CD-O @ _RTAPT-CONTROL-TARGETS? IF
        _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
            _RTAPT-CD-BASE-CONTENT !
        _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8-TARGET @
            _RTAPT-CD-BASE-UTF8 !
    ELSE
        _RTAPT-CD-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @
            _RTAPT-CD-BASE-CONTENT !
        _RTAPT-CD-O @ _RTAPT-O.ACTIVE-UTF8 @
            _RTAPT-CD-BASE-UTF8 !
    THEN
    _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
        _RTAPT-CD-BASE-UTF8 @ U> IF 0 EXIT THEN
    _RTAPT-CD-BASE-UTF8 @
    _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @ -
    _RTAPT-CD-QUOTA-UTF8 @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-CD-NEXT-UTF8-TARGET !
    _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
        _RTAPT-CD-BASE-CONTENT @ U> IF 0 EXIT THEN
    _RTAPT-CD-BASE-CONTENT @
    _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @ -
    _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-CD-NEXT-CONTENT-TARGET !
    \ Each control on screen is replaced or dropped at most once.
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @
        1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-DROPS @ _RTAPT-UADD?
        0= IF 2DROP 0 EXIT THEN
        _RTAPT-CD-O @ _RTAPT-O.ACTIVE-CONTROLS @ U> IF DROP 0 EXIT THEN
        _RTAPT-CD-NEXT-REPLACEMENTS !
    -1 ;

: _RTAPT-CONTROL-REPLACE-QUOTA?  ( -- flag )
    _RTAPT-CD-O @ _RTAPT-O.ACTIVE-OBJECTS @
    _RTAPT-CD-O @ _RTAPT-KEPT-CONTROLS _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-NEXT-CONTENT-TARGET @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.OBJECTS @ U> IF 0 EXIT THEN
    _RTAPT-CD-NEXT-UTF8-TARGET @
    _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.UTF8-BYTES @ U> 0= ;

\ Recording reads the control ledger but does not rescan it.  RICH-BEGIN
\ audits it with the complete engine check before capture starts, and while
\ the engine is capturing nothing writes it: completion, owner lifecycle work,
\ and quarantine each need an idle engine or an active transaction.  The
\ publication audit at COMMIT scans it again and checks every recorded control
\ change against it before anything reaches PT.
\ Constant-time framing for a previously captured record. Prefix scans must
\ not infer source ownership from CAPTURE-READY's fixed-tail check.
: _RTAPT-PRIOR-COPY? ( op minimum engine -- copy flag )
    >R
    R@ _RTAPT-E.COPY-USED @ R@ _RTAPT-E.COPY-U @ U> IF 2DROP R> DROP 0 0 EXIT THEN
    OVER _RTAPT-P.COPY-U @ OVER U< IF 2DROP R> DROP 0 0 EXIT THEN
    DROP
    DUP _RTAPT-P.COPY-U @ 7 AND IF DROP R> DROP 0 0 EXIT THEN
    DUP _RTAPT-P.COPY-OFF @ DUP 7 AND IF 2DROP R> DROP 0 0 EXIT THEN
    DUP R@ _RTAPT-E.COPY-USED @ U> IF 2DROP R> DROP 0 0 EXIT THEN
    OVER _RTAPT-P.COPY-U @ R@ _RTAPT-E.COPY-USED @ 2 PICK - U> IF
        2DROP R> DROP 0 0 EXIT
    THEN NIP R> _RTAPT-E.COPY-A @ + -1 ;

\ Whether an earlier operation of this capture replaces or drops the same
\ control of the same owner: each control on screen changes at most once.
\ A replacement's copy and a drop's both keep the control at +16.  A record
\ whose framing does not hold counts as a change, so it refuses the call.
: _RTAPT-CONTROL-CHANGED?  ( owner-slot control engine -- flag )
    _RTAPT-CRP-E ! _RTAPT-CRP-CONTROL ! _RTAPT-CRP-O-SLOT !
    _RTAPT-CRP-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-CRP-E @ _RTAPT-OP-NTH DUP _RTAPT-CRP-P !
        _RTAPT-P.KIND @ DUP _RTAPT-OP-CONTROL-REPLACE = IF
            DROP _RTAPT-CONTROL-COPY-FIXED
        ELSE _RTAPT-OP-CONTROL-DROP = IF
            _RTAPT-DROP-COPY-SIZE
        ELSE 0 THEN THEN
        _RTAPT-CRP-MIN !
        _RTAPT-CRP-MIN @ IF
            _RTAPT-CRP-P @ _RTAPT-P.OWNER-SLOT @ _RTAPT-CRP-O-SLOT @ = IF
                _RTAPT-CRP-P @ _RTAPT-CRP-MIN @ _RTAPT-CRP-E @
                    _RTAPT-PRIOR-COPY? 0= IF DROP -1 UNLOOP EXIT THEN
                _RTAPT-CD.CONTROL @ _RTAPT-CRP-CONTROL @ = IF
                    -1 UNLOOP EXIT
                THEN
            THEN
        THEN
    LOOP 0 ;

\ TASKBAR graph authority is the complete captured candidate only. All
\ sibling slots are compared exactly; authored gaps are retained as gaps.
: _RTAPT-TASKBAR-GRAPH-FINISH ( flag -- flag )
    0 _RTAPT-TG-OWNER !
    0 _RTAPT-TG-GEN !
    0 _RTAPT-TG-ID !
    0 _RTAPT-TG-KIND !
    0 _RTAPT-TG-STATE !
    0 _RTAPT-TG-REGION !
    0 _RTAPT-TG-PARENT !
    0 _RTAPT-TG-ORDER !
    0 _RTAPT-TG-X !
    0 _RTAPT-TG-WIDTH !
    0 _RTAPT-TG-N !
    0 _RTAPT-TG-E !
    0 _RTAPT-TG-P !
    0 _RTAPT-TG-C !
    0 _RTAPT-TG-ROOT !
    0 _RTAPT-TG-REGION-FOUND !
    ;
: _RTAPT-TASKBAR-GRAPH-BODY? ( -- flag )
    _RTAPT-TG-N @ _RTAPT-TG-E @ _RTAPT-E.OP-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-TG-N @ 0 ?DO
        I _RTAPT-TG-E @ _RTAPT-OP-NTH _RTAPT-TG-P !
        _RTAPT-TG-P @ _RTAPT-P.KIND @ DUP _RTAPT-OP-REGION-DEFINE = IF
            DROP _RTAPT-REGION-DEFINE-COPY-SIZE
        ELSE _RTAPT-OP-CONTROL-DEFINE = IF _RTAPT-CONTROL-COPY-FIXED ELSE 0 THEN THEN
        ?DUP IF
            _RTAPT-TG-P @ SWAP _RTAPT-TG-E @ _RTAPT-PRIOR-COPY? 0= IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-TG-C !
        _RTAPT-TG-C @ @ _RTAPT-TG-OWNER @ =
        _RTAPT-TG-C @ 8 + @ _RTAPT-TG-GEN @ = AND IF
            _RTAPT-TG-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
                _RTAPT-TG-C @ _RTAPT-RD.REGION @ _RTAPT-TG-REGION @ = IF
                    -1 _RTAPT-TG-REGION-FOUND !
                THEN
            THEN
            _RTAPT-TG-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DEFINE =
            _RTAPT-TG-PARENT @ 0<> AND IF
                _RTAPT-TG-C @ _RTAPT-CD.CONTROL @ _RTAPT-TG-PARENT @ = IF
                    _RTAPT-TG-C @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TASKBAR <> IF 0 UNLOOP EXIT THEN
                    _RTAPT-TG-C @ _RTAPT-CD.REGION @ _RTAPT-TG-REGION @ <> IF 0 UNLOOP EXIT THEN
                    _RTAPT-TG-X @ _RTAPT-TG-WIDTH @ + _RTAPT-TG-C @ _RTAPT-CD.COLS @ > IF 0 UNLOOP EXIT THEN
                    -1 _RTAPT-TG-ROOT !
                THEN
                _RTAPT-TG-C @ _RTAPT-CD.PARENT @ _RTAPT-TG-PARENT @ = IF
                    _RTAPT-TG-C @ _RTAPT-CD.KIND @ DUP RTAPT-CONTROL-TASK = SWAP RTAPT-CONTROL-LAUNCHER = OR 0= IF 0 UNLOOP EXIT THEN
                    _RTAPT-TG-C @ _RTAPT-CD.ORDER @ _RTAPT-TG-ORDER @ = IF 0 UNLOOP EXIT THEN
                    _RTAPT-TG-C @ _RTAPT-CD.X @ _RTAPT-TG-C @ _RTAPT-CD.COLS @ + _RTAPT-TG-X @ >
                    _RTAPT-TG-X @ _RTAPT-TG-WIDTH @ + _RTAPT-TG-C @ _RTAPT-CD.X @ > AND IF 0 UNLOOP EXIT THEN
                    _RTAPT-TG-C @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-SELECTED AND
                    _RTAPT-TG-STATE @ RTAPT-CONTROL-F-SELECTED AND AND IF 0 UNLOOP EXIT THEN
                THEN
            THEN
        THEN
        THEN
    LOOP
    _RTAPT-TG-REGION-FOUND @ 0= IF 0 EXIT THEN
    _RTAPT-TG-PARENT @ IF _RTAPT-TG-ROOT @ ELSE -1 THEN ;
: _RTAPT-TASKBAR-GRAPH? ( owner gen id kind state region parent order x width count engine -- flag )
    0 _RTAPT-TASKBAR-GRAPH-FINISH DROP
    _RTAPT-TG-E ! _RTAPT-TG-N ! _RTAPT-TG-WIDTH ! _RTAPT-TG-X !
    _RTAPT-TG-ORDER ! _RTAPT-TG-PARENT ! _RTAPT-TG-REGION !
    _RTAPT-TG-STATE ! _RTAPT-TG-KIND ! _RTAPT-TG-ID ! _RTAPT-TG-GEN ! _RTAPT-TG-OWNER !
    _RTAPT-TASKBAR-GRAPH-BODY? _RTAPT-TASKBAR-GRAPH-FINISH ;

: _RTAPT-CONTROL-DEFINE-BODY  ( -- status )
    _RTAPT-CONTROL-COMMON? ?DUP IF EXIT THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-TASKBAR-KIND? IF
        _RTAPT-CD-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF RTAPT-S-UNSUPPORTED EXIT THEN
        _RTAPT-CD-OWNER @ _RTAPT-CD-GEN @ _RTAPT-CD-ID @ _RTAPT-CD-KIND @
        _RTAPT-CD-STATE @ _RTAPT-CD-REGION @ _RTAPT-CD-PARENT @ _RTAPT-CD-ORDER @
        _RTAPT-CD-COL @ _RTAPT-CD-WIDTH @ _RTAPT-CD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-CD-E @
            _RTAPT-TASKBAR-GRAPH? 0= IF RTAPT-S-INVALID EXIT THEN
    THEN
    _RTAPT-CD-E @ _RTAPT-E.RET-MODE @ DUP PT-RET-REPLACE-START =
    SWAP PT-RET-DELTA = OR 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CONTROL-LEDGER-DEFINE-CAPACITY? 0= IF
        RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-CD-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA = IF
        _RTAPT-CONTROL-DELTA-REGION?
    ELSE -1 _RTAPT-CONTROL-REGION? THEN 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-ID @ _RTAPT-CD-O @ _RTAPT-O.CONTROL-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-ID @ _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-HIGH @ U> 0=
        IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-CONTENT-ITEMS @ 1 _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN DUP _RTAPT-CONTROL-SHARED-QUOTA? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN DROP
    -1 _RTAPT-CONTROL-UTF8-QUOTA? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROLS @ 1 _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-CD-NEXT-CONTROLS !
    _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
    _RTAPT-CD-CONTENT-ITEMS @ _RTAPT-UADD? 0= IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN _RTAPT-CD-NEXT-CONTENT-ITEMS !
    _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-CD-QUOTA-UTF8 @
        _RTAPT-UADD? 0= IF DROP RTAPT-S-CAPACITY EXIT THEN
        _RTAPT-CD-NEXT-UTF8 !
    _RTAPT-OP-CONTROL-DEFINE _RTAPT-CONTROL-CAPTURE
    DUP RTAPT-S-OK = IF
        _RTAPT-CD-NEXT-CONTROLS @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROLS !
        _RTAPT-CD-ID @ _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-HIGH !
        _RTAPT-CD-NEXT-CONTENT-ITEMS @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS !
        _RTAPT-CD-NEXT-UTF8 @ _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8 !
    THEN ;

: _RTAPT-CONTROL-REPLACE-BODY  ( -- status )
    _RTAPT-CONTROL-COMMON? ?DUP IF EXIT THEN
    _RTAPT-CD-KIND @ _RTAPT-CONTROL-TASKBAR-KIND? IF RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-CD-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    0 _RTAPT-CONTROL-REGION? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-O @ _RTAPT-CD-GEN @ _RTAPT-CD-ID @ _RTAPT-CD-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN DUP _RTAPT-CD-LEDGER ! _RTAPT-CL.META @
        DUP _RTAPT-CL-ACTIVE AND 0= IF DROP RTAPT-S-INVALID EXIT THEN
        _RTAPT-CL-KIND-MASK AND _RTAPT-CD-KIND @ <> IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CD-O @ _RTAPT-CD-E @ _RTAPT-OWNER-SLOT _RTAPT-CD-ID @
        _RTAPT-CD-E @ _RTAPT-CONTROL-CHANGED? IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CD-KIND @ _RTAPT-MUTABLE-CONTROL-KIND? 0= IF
        _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
            _RTAPT-CD-CONTENT-ITEMS @ <>
        _RTAPT-CD-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
            _RTAPT-CD-QUOTA-UTF8 @ <> OR IF
            \ Menu and TABSET replacements remain state-only.  PT is the
            \ exact retained tuple authority; this local equality prevents a
            \ caller from fabricating quota recovery before that verdict.
            RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-CONTROL-REPLACE-TARGETS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-REPLACE-QUOTA? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-OP-CONTROL-REPLACE _RTAPT-CONTROL-CAPTURE
    DUP RTAPT-S-OK = IF
        _RTAPT-CD-NEXT-REPLACEMENTS @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS !
        _RTAPT-CD-NEXT-CONTENT-TARGET @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-CONTENT-TARGET !
        _RTAPT-CD-NEXT-UTF8-TARGET @
            _RTAPT-CD-O @ _RTAPT-O.PENDING-UTF8-TARGET !
    THEN ;

: _RTAPT-CONTROL-SCRUB  ( -- )
    0 _RTAPT-TASKBAR-GRAPH-FINISH DROP
    _RTAPT-CD-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-CD-DIRTY-COPY @ ?DUP IF
        _RTAPT-CD-DIRTY-COPY-U @ 0 FILL
    THEN
    0 _RTAPT-CD-E ! 0 _RTAPT-CD-O ! 0 _RTAPT-CD-P !
    0 _RTAPT-CD-COPY ! 0 _RTAPT-CD-OWNER ! 0 _RTAPT-CD-GEN !
    0 _RTAPT-CD-ID ! 0 _RTAPT-CD-KIND ! 0 _RTAPT-CD-STATE !
    0 _RTAPT-CD-Z ! 0 _RTAPT-CD-REGION ! 0 _RTAPT-CD-PARENT !
    0 _RTAPT-CD-ORDER ! 0 _RTAPT-CD-ROW ! 0 _RTAPT-CD-COL !
    0 _RTAPT-CD-HEIGHT ! 0 _RTAPT-CD-WIDTH !
    0 _RTAPT-CD-ROOT-H ! 0 _RTAPT-CD-ROOT-W !
    0 _RTAPT-CD-LABEL-A ! 0 _RTAPT-CD-LABEL-U !
    0 _RTAPT-CD-SHORTCUT-A ! 0 _RTAPT-CD-SHORTCUT-U !
    0 _RTAPT-CD-CONTENT-A ! 0 _RTAPT-CD-CONTENT-U !
    0 _RTAPT-CD-CONTENT-ITEMS ! 0 _RTAPT-CD-CONTENT-UTF8 !
    0 _RTAPT-CD-CONTENT-RUNS ! 0 _RTAPT-CD-CONTENT-FIELDS !
    0 _RTAPT-CD-TEXT-U ! 0 _RTAPT-CD-QUOTA-UTF8 !
    0 _RTAPT-CD-ROW-END ! 0 _RTAPT-CD-COL-END !
    0 _RTAPT-CD-COPY-U ! 0 _RTAPT-CD-NEXT-COPY !
    0 _RTAPT-CD-NEXT-RET ! 0 _RTAPT-CD-NEXT-CONTROLS !
    0 _RTAPT-CD-NEXT-CONTENT-ITEMS !
    0 _RTAPT-CD-NEXT-UTF8 ! 0 _RTAPT-CD-LEDGER !
    0 _RTAPT-CD-NEXT-REPLACEMENTS !
    0 _RTAPT-CD-NEXT-CONTENT-TARGET !
    0 _RTAPT-CD-NEXT-UTF8-TARGET !
    0 _RTAPT-CD-BASE-CONTENT ! 0 _RTAPT-CD-BASE-UTF8 !
    0 _RTAPT-CD-DIRTY-P !
    0 _RTAPT-CD-DIRTY-COPY ! 0 _RTAPT-CD-DIRTY-COPY-U !
    0 _RTAPT-LPF-SA ! 0 _RTAPT-LPF-SB ! 0 _RTAPT-LPF-SS !
    0 _RTAPT-BSD-A ! 0 _RTAPT-BSD-U ! 0 _RTAPT-BSD-E ! ;

: _RTAPT-CONTROL-ARGS!  ( owner generation control kind state z region parent order row col height width root-height root-width label-a label-u shortcut-a shortcut-u content-a content-u content-items content-utf8 content-runs content-fields engine -- )
    _RTAPT-CD-E ! _RTAPT-CD-CONTENT-FIELDS !
    _RTAPT-CD-CONTENT-RUNS ! _RTAPT-CD-CONTENT-UTF8 !
    _RTAPT-CD-CONTENT-ITEMS ! _RTAPT-CD-CONTENT-U !
    _RTAPT-CD-CONTENT-A !
    _RTAPT-CD-SHORTCUT-U ! _RTAPT-CD-SHORTCUT-A !
    _RTAPT-CD-LABEL-U ! _RTAPT-CD-LABEL-A !
    _RTAPT-CD-ROOT-W ! _RTAPT-CD-ROOT-H !
    _RTAPT-CD-WIDTH ! _RTAPT-CD-HEIGHT !
    _RTAPT-CD-COL ! _RTAPT-CD-ROW ! _RTAPT-CD-ORDER !
    _RTAPT-CD-PARENT ! _RTAPT-CD-REGION ! _RTAPT-CD-Z !
    _RTAPT-CD-STATE ! _RTAPT-CD-KIND ! _RTAPT-CD-ID !
    _RTAPT-CD-GEN ! _RTAPT-CD-OWNER ! ;

\ Stack: owner generation control kind state z region parent order row col
\        height width root-height root-width label-a label-u shortcut-a
\        shortcut-u content-a content-u content-items content-utf8
\        content-runs content-fields engine -- status
CREATE _RTAPT-TASKBAR-OWNED-END
: _RTAPT-TASKBAR-TEXT-AUTHORITY? ( a u -- flag )
    2DUP _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    _RTAPT-HAF-OWNED-START _RTAPT-TASKBAR-OWNED-END _RTAPT-HAF-OWNED-START -
        MSPAN-OVERLAP? 0= ;
: _RTAPT-TASKBAR-ARGS-AUTHORITY? ( control scalars engine -- control scalars engine flag )
    22 PICK _RTAPT-CONTROL-TASKBAR-KIND? 0= IF -1 EXIT THEN
    10 PICK 10 PICK _RTAPT-TASKBAR-TEXT-AUTHORITY? 0= IF 0 EXIT THEN
    8 PICK 8 PICK _RTAPT-TASKBAR-TEXT-AUTHORITY? ;

: RTAPT-CONTROL-DEFINE  ( control scalars engine -- status )
    _RTAPT-TASKBAR-ARGS-AUTHORITY? 0= IF 26 0 DO DROP LOOP RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-ARGS!
    ['] _RTAPT-CONTROL-DEFINE-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-CONTROL-SCRUB ;

\ Stack: owner generation control kind state z region parent order row col
\        height width root-height root-width label-a label-u shortcut-a
\        shortcut-u content-a content-u content-items content-utf8
\        content-runs content-fields engine -- status
: RTAPT-CONTROL-REPLACE  ( control scalars engine -- status )
    _RTAPT-TASKBAR-ARGS-AUTHORITY? 0= IF 26 0 DO DROP LOOP RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-ARGS!
    ['] _RTAPT-CONTROL-REPLACE-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-CONTROL-SCRUB ;

\ =====================================================================
\  Drops
\ =====================================================================

\ CONTROL_REPLACE, CONTROL_DROP and REGION_DROP are DELTA-only; replacement
\ and layout construction accept definitions only.  Owner DROP removes that
\ owner's complete ledger.  Every drop records the same 24-byte identity and
\ sends a 64-byte frame.

VARIABLE _RTAPT-DX-E
VARIABLE _RTAPT-DX-NEXT-RET
VARIABLE _RTAPT-DX-DIRTY-P
VARIABLE _RTAPT-DX-DIRTY-COPY

\ Room for one more drop in ENGINE's banks, within the terminal's limits.
: _RTAPT-DROP-ROOM?  ( engine -- flag )
    _RTAPT-DX-E !
    _RTAPT-DX-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-DX-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-DX-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-DX-E @ _RTAPT-E.COPY-U @ _RTAPT-DX-E @ _RTAPT-E.COPY-USED @ -
        _RTAPT-DROP-COPY-SIZE U< IF 0 EXIT THEN
    _RTAPT-DX-E @ _RTAPT-E.LIMITS
    _RTAPT-DX-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP 0 EXIT THEN
    _RTAPT-DROP-COPY-SIZE
        OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF DROP 0 EXIT THEN
    _RTAPT-DX-E @ _RTAPT-E.RET-BYTES @ _RTAPT-DROP-FRAME-BYTES
        _RTAPT-UADD? 0= IF 2DROP 0 EXIT THEN DUP _RTAPT-DX-NEXT-RET !
    _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES _RTAPT-UADD? 0= IF 2DROP 0 EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> 0= ;

\ Record the drop of ID, of op KIND, by the owner in OWNER-RECORD, in the
\ engine _RTAPT-DROP-ROOM? last found room in.
: _RTAPT-DROP-CAPTURE  ( owner generation id kind owner-record -- )
    _RTAPT-DX-E @ _RTAPT-OWNER-SLOT >R
    _RTAPT-DX-E @ _RTAPT-E.OP-COUNT @ _RTAPT-DX-E @ _RTAPT-OP-NTH
        DUP _RTAPT-DX-DIRTY-P ! RTAPT-OP-SIZE 0 FILL
    _RTAPT-DX-E @ _RTAPT-E.COPY-A @ _RTAPT-DX-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-DX-DIRTY-COPY ! _RTAPT-DROP-COPY-SIZE 0 FILL
    _RTAPT-DX-DIRTY-P @ _RTAPT-P.KIND !
    _RTAPT-DX-E @ _RTAPT-E.COPY-USED @
        _RTAPT-DX-DIRTY-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-DROP-COPY-SIZE _RTAPT-DX-DIRTY-P @ _RTAPT-P.COPY-U !
    R> _RTAPT-DX-DIRTY-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-DX-DIRTY-COPY @ _RTAPT-XD.ID !
    _RTAPT-DX-DIRTY-COPY @ _RTAPT-XD.GENERATION !
    _RTAPT-DX-DIRTY-COPY @ _RTAPT-XD.OWNER !
    _RTAPT-DROP-COPY-SIZE _RTAPT-DX-E @ _RTAPT-E.COPY-USED +!
    _RTAPT-DX-NEXT-RET @ _RTAPT-DX-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-DX-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-DX-DIRTY-P ! 0 _RTAPT-DX-DIRTY-COPY ! ;

: _RTAPT-DROP-SCRUB  ( -- )
    _RTAPT-DX-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-DX-DIRTY-COPY @ ?DUP IF _RTAPT-DROP-COPY-SIZE 0 FILL THEN
    0 _RTAPT-DX-E ! 0 _RTAPT-DX-NEXT-RET !
    0 _RTAPT-DX-DIRTY-P ! 0 _RTAPT-DX-DIRTY-COPY ! ;

VARIABLE _RTAPT-CX-E
VARIABLE _RTAPT-CX-OWNER
VARIABLE _RTAPT-CX-GEN
VARIABLE _RTAPT-CX-ID
VARIABLE _RTAPT-CX-O
VARIABLE _RTAPT-CX-LEDGER
VARIABLE _RTAPT-CX-CONTENT
VARIABLE _RTAPT-CX-UTF8

\ The resulting targets without the dropped control's items and bytes, and
\ whether the owner's active controls cover every control this capture
\ replaces or drops.
: _RTAPT-CONTROL-DROP-TARGETS?  ( -- flag )
    _RTAPT-CX-O @ _RTAPT-CONTROL-TARGETS? IF
        _RTAPT-CX-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
        _RTAPT-CX-O @ _RTAPT-O.PENDING-UTF8-TARGET @
    ELSE
        _RTAPT-CX-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @
        _RTAPT-CX-O @ _RTAPT-O.ACTIVE-UTF8 @
    THEN
    _RTAPT-CX-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
        2DUP U< IF 2DROP DROP 0 EXIT THEN - _RTAPT-CX-UTF8 !
    _RTAPT-CX-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
        2DUP U< IF 2DROP 0 EXIT THEN - _RTAPT-CX-CONTENT !
    _RTAPT-CX-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS @
    _RTAPT-CX-O @ _RTAPT-O.PENDING-CONTROL-DROPS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-CX-O @ _RTAPT-O.ACTIVE-CONTROLS @ U> 0= ;

\ A drop names an active control of an open owner, in a DELTA, that no
\ earlier operation of this capture replaced or dropped.  Its content items
\ and UTF-8 bytes leave the owner's resulting targets, as a replacement
\ stages them, and its identity leaves the shared object count, so the room
\ it held is free for the definitions after it.  The identity stays used: a
\ control defined later takes a higher one.  The ledger entry goes when the
\ terminal accepts the transaction; a cancel keeps it.
: _RTAPT-CONTROL-DROP-BODY  ( -- status )
    _RTAPT-CX-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CX-OWNER @ 0= _RTAPT-CX-GEN @ 0= OR
    _RTAPT-CX-ID @ 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CX-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-CX-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CX-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CX-E @ _RTAPT-E.LIMITS DUP RTAPT-LIMITS-VALID? 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-L.FEATURES @ RTAPT-F-CONTROLS AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CX-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CX-OWNER @ _RTAPT-CX-GEN @ _RTAPT-CX-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-CX-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CX-O @ _RTAPT-CX-GEN @ _RTAPT-CX-ID @ _RTAPT-CX-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-CX-LEDGER ! _RTAPT-CL.META @ _RTAPT-CL-ACTIVE AND 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    \ Each REPLACE_START sends a TASKBAR graph whole, as for a replacement.
    _RTAPT-CX-LEDGER @ _RTAPT-CL-KIND@ _RTAPT-CONTROL-TASKBAR-KIND? IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CX-O @ _RTAPT-CX-E @ _RTAPT-OWNER-SLOT _RTAPT-CX-ID @
        _RTAPT-CX-E @ _RTAPT-CONTROL-CHANGED? IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CONTROL-DROP-TARGETS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CX-E @ _RTAPT-DROP-ROOM? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-CX-OWNER @ _RTAPT-CX-GEN @ _RTAPT-CX-ID @
        _RTAPT-OP-CONTROL-DROP _RTAPT-CX-O @ _RTAPT-DROP-CAPTURE
    _RTAPT-CX-CONTENT @ _RTAPT-CX-O @ _RTAPT-O.PENDING-CONTENT-TARGET !
    _RTAPT-CX-UTF8 @ _RTAPT-CX-O @ _RTAPT-O.PENDING-UTF8-TARGET !
    1 _RTAPT-CX-O @ _RTAPT-O.PENDING-CONTROL-DROPS +!
    RTAPT-S-OK DUP _RTAPT-CX-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-CONTROL-DROP-SCRUB  ( -- )
    _RTAPT-DROP-SCRUB
    0 _RTAPT-CX-E ! 0 _RTAPT-CX-OWNER ! 0 _RTAPT-CX-GEN !
    0 _RTAPT-CX-ID ! 0 _RTAPT-CX-O ! 0 _RTAPT-CX-LEDGER !
    0 _RTAPT-CX-CONTENT ! 0 _RTAPT-CX-UTF8 ! ;

: RTAPT-CONTROL-DROP  ( owner generation control engine -- status )
    _RTAPT-CX-E ! _RTAPT-CX-ID ! _RTAPT-CX-GEN ! _RTAPT-CX-OWNER !
    ['] _RTAPT-CONTROL-DROP-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-CONTROL-DROP-SCRUB ;

VARIABLE _RTAPT-RX-E
VARIABLE _RTAPT-RX-OWNER
VARIABLE _RTAPT-RX-GEN
VARIABLE _RTAPT-RX-ID
VARIABLE _RTAPT-RX-O
VARIABLE _RTAPT-RX-SLOT
VARIABLE _RTAPT-RX-P

\ Whether an earlier operation of this capture drops the same region of the
\ same owner.  A record whose framing does not hold counts as a drop, so it
\ refuses the call.
: _RTAPT-REGION-DROPPED?  ( -- flag )
    _RTAPT-RX-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-RX-E @ _RTAPT-OP-NTH DUP _RTAPT-RX-P !
        DUP _RTAPT-P.KIND @ _RTAPT-OP-REGION-DROP =
        SWAP _RTAPT-P.OWNER-SLOT @ _RTAPT-RX-SLOT @ = AND IF
            _RTAPT-RX-P @ _RTAPT-DROP-COPY-SIZE _RTAPT-RX-E @
                _RTAPT-PRIOR-COPY? 0= IF DROP -1 UNLOOP EXIT THEN
            _RTAPT-XD.ID @ _RTAPT-RX-ID @ = IF -1 UNLOOP EXIT THEN
        THEN
    LOOP 0 ;

\ A region drop names a region on screen of an open owner, in a DELTA, that
\ no earlier operation of this capture dropped.  Its identity stays used,
\ and the room it held is free for a region defined after it.  The engine
\ counts regions without a ledger of them, so the terminal, which holds
\ each one with what lies in it, is the authority for its existence; the
\ commit's audit refuses a drop of a region this capture writes into.
: _RTAPT-REGION-DROP-BODY  ( -- status )
    _RTAPT-RX-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RX-OWNER @ 0= _RTAPT-RX-GEN @ 0= OR
    _RTAPT-RX-ID @ 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RX-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RX-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RX-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RX-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-RX-OWNER @ _RTAPT-RX-GEN @ _RTAPT-RX-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-RX-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    \ A region on screen, while the candidate still keeps one.
    _RTAPT-RX-ID @ _RTAPT-RX-O @ _RTAPT-O.REGION-HIGH @ U> IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-RX-O @ _RTAPT-KEPT-REGIONS 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RX-O @ _RTAPT-RX-E @ _RTAPT-OWNER-SLOT _RTAPT-RX-SLOT !
    _RTAPT-REGION-DROPPED? IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RX-E @ _RTAPT-DROP-ROOM? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RX-OWNER @ _RTAPT-RX-GEN @ _RTAPT-RX-ID @
        _RTAPT-OP-REGION-DROP _RTAPT-RX-O @ _RTAPT-DROP-CAPTURE
    1 _RTAPT-RX-O @ _RTAPT-O.PENDING-REGION-DROPS +!
    RTAPT-S-OK DUP _RTAPT-RX-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-REGION-DROP-SCRUB  ( -- )
    _RTAPT-DROP-SCRUB
    0 _RTAPT-RX-E ! 0 _RTAPT-RX-OWNER ! 0 _RTAPT-RX-GEN !
    0 _RTAPT-RX-ID ! 0 _RTAPT-RX-O ! 0 _RTAPT-RX-SLOT ! 0 _RTAPT-RX-P ! ;

: RTAPT-REGION-DROP  ( owner generation region engine -- status )
    _RTAPT-RX-E ! _RTAPT-RX-ID ! _RTAPT-RX-GEN ! _RTAPT-RX-OWNER !
    ['] _RTAPT-REGION-DROP-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-REGION-DROP-SCRUB ;

\ =====================================================================
\  Neutral semantic INSTRUMENT capture
\ =====================================================================

\ This gate is stack-only: it runs before writing provider scratch, so a
\ hostile descriptor cannot alias the very variables used to inspect it.
: _RTAPT-INSTRUMENT-AUTHORITY?  ( instrument engine -- flag )
    OVER RTAPT-INSTRUMENT-SIZE _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-INSTRUMENT-SIZE _RTAPT-HAF-OWNED-DISJOINT? 0= IF
        2DROP 0 EXIT
    THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-HAF-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-INSTRUMENT-SIZE 2 PICK
        RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DROP -1 ;

: _RTAPT-INSTRUMENT-LOAD  ( -- )
    _RTAPT-ID-I @ DUP _RTAPT-INSTRUMENT.OWNER @ _RTAPT-ID-OWNER !
    DUP _RTAPT-INSTRUMENT.GENERATION @ _RTAPT-ID-GEN !
    DUP _RTAPT-INSTRUMENT.ID @ _RTAPT-ID-OBJECT !
    DUP _RTAPT-INSTRUMENT.KIND @ _RTAPT-ID-KIND !
    DUP _RTAPT-INSTRUMENT.VISIBLE @ _RTAPT-ID-VISIBLE !
    DUP _RTAPT-INSTRUMENT.Z @ _RTAPT-ID-Z !
    DUP _RTAPT-INSTRUMENT.REGION @ _RTAPT-ID-REGION !
    DUP _RTAPT-INSTRUMENT.PARENT @ _RTAPT-ID-PARENT !
    DUP _RTAPT-INSTRUMENT.ROW @ _RTAPT-ID-ROW !
    DUP _RTAPT-INSTRUMENT.COL @ _RTAPT-ID-COL !
    DUP _RTAPT-INSTRUMENT.HEIGHT @ _RTAPT-ID-HEIGHT !
    DUP _RTAPT-INSTRUMENT.WIDTH @ _RTAPT-ID-WIDTH !
    DUP _RTAPT-INSTRUMENT.ROOT-HEIGHT @ _RTAPT-ID-ROOT-H !
    DUP _RTAPT-INSTRUMENT.ROOT-WIDTH @ _RTAPT-ID-ROOT-W !
    DUP _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-ID-COLOR-A !
    DUP _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-ID-COLOR-B !
    DUP _RTAPT-INSTRUMENT.MODE @ _RTAPT-ID-MODE !
    DUP _RTAPT-INSTRUMENT.OPTIONS @ _RTAPT-ID-OPTIONS !
    DUP _RTAPT-INSTRUMENT.MINIMUM @ _RTAPT-ID-MINIMUM !
    DUP _RTAPT-INSTRUMENT.MAXIMUM @ _RTAPT-ID-MAXIMUM !
    DUP _RTAPT-INSTRUMENT.VALUE @ _RTAPT-ID-VALUE !
    DUP _RTAPT-INSTRUMENT.SCALE @ _RTAPT-ID-SCALE !
    DUP _RTAPT-INSTRUMENT.UNIT-A @ _RTAPT-ID-UNIT-A !
    DUP _RTAPT-INSTRUMENT.UNIT-U @ _RTAPT-ID-UNIT-U !
    DUP _RTAPT-INSTRUMENT.FORMATTED-U @ _RTAPT-ID-FORMATTED-U !
    DUP _RTAPT-INSTRUMENT.SERIES-ID @ _RTAPT-ID-SERIES-ID !
    _RTAPT-INSTRUMENT.RESERVED @ _RTAPT-ID-RESERVED ! ;

: _RTAPT-INSTRUMENT-UNIT-AUTHORITY?  ( -- flag )
    _RTAPT-ID-UNIT-U @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-ID-UNIT-U @ 0= IF _RTAPT-ID-UNIT-A @ 0= EXIT THEN
    _RTAPT-ID-UNIT-A @ _RTAPT-ID-UNIT-U @ MSPAN-NONWRAPPING? 0= IF
        0 EXIT
    THEN
    _RTAPT-ID-UNIT-A @ _RTAPT-ID-UNIT-U @
        _RTAPT-HAF-OWNED-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-ID-UNIT-A @ _RTAPT-ID-UNIT-U @ _RTAPT-ID-E @
        _RTAPT-BYTE-SPAN-DISJOINT? 0= IF 0 EXIT THEN
    _RTAPT-ID-UNIT-A @ _RTAPT-ID-UNIT-U @
        _RTAPT-ID-I @ RTAPT-INSTRUMENT-SIZE MSPAN-OVERLAP? 0= ;

: _RTAPT-INSTRUMENT-U8-CONT?  ( relative-index -- flag )
    _RTAPT-ID-U8-I @ + DUP _RTAPT-ID-UNIT-U @ U< 0= IF DROP 0 EXIT THEN
    _RTAPT-ID-UNIT-A @ + C@ 0xC0 AND 0x80 = ;

\ UNIT is scalar presentation text: valid UTF-8 with all C0 controls and DEL
\ excluded.  This scanner uses only scratch already covered by the authority
\ gate, so validating a caller span cannot overwrite itself.
: _RTAPT-INSTRUMENT-UNIT-TEXT?  ( -- flag )
    0 _RTAPT-ID-U8-I !
    BEGIN _RTAPT-ID-U8-I @ _RTAPT-ID-UNIT-U @ U< WHILE
        _RTAPT-ID-UNIT-A @ _RTAPT-ID-U8-I @ + C@ DUP _RTAPT-ID-U8-B0 !
        DUP 32 U< SWAP 127 = OR IF 0 EXIT THEN
        _RTAPT-ID-U8-B0 @ 0x80 U< IF
            1 _RTAPT-ID-U8-I +!
        ELSE
            _RTAPT-ID-U8-B0 @ 0xC2 >=
            _RTAPT-ID-U8-B0 @ 0xDF <= AND IF
                1 _RTAPT-INSTRUMENT-U8-CONT? 0= IF 0 EXIT THEN
                2 _RTAPT-ID-U8-I +!
            ELSE
                _RTAPT-ID-U8-B0 @ 0xE0 >=
                _RTAPT-ID-U8-B0 @ 0xEF <= AND IF
                    _RTAPT-ID-UNIT-U @ _RTAPT-ID-U8-I @ - 3 U< IF
                        0 EXIT
                    THEN
                    _RTAPT-ID-UNIT-A @ _RTAPT-ID-U8-I @ + 1+ C@
                        _RTAPT-ID-U8-B1 !
                    _RTAPT-ID-U8-B0 @ 0xE0 = IF
                        _RTAPT-ID-U8-B1 @ 0xA0 >=
                        _RTAPT-ID-U8-B1 @ 0xBF <= AND
                    ELSE
                        _RTAPT-ID-U8-B0 @ 0xED = IF
                            _RTAPT-ID-U8-B1 @ 0x80 >=
                            _RTAPT-ID-U8-B1 @ 0x9F <= AND
                        ELSE
                            _RTAPT-ID-U8-B1 @ 0xC0 AND 0x80 =
                        THEN
                    THEN
                    2 _RTAPT-INSTRUMENT-U8-CONT? AND 0= IF 0 EXIT THEN
                    3 _RTAPT-ID-U8-I +!
                ELSE
                    _RTAPT-ID-U8-B0 @ 0xF0 >=
                    _RTAPT-ID-U8-B0 @ 0xF4 <= AND IF
                        _RTAPT-ID-UNIT-U @ _RTAPT-ID-U8-I @ - 4 U< IF
                            0 EXIT
                        THEN
                        _RTAPT-ID-UNIT-A @ _RTAPT-ID-U8-I @ + 1+ C@
                            _RTAPT-ID-U8-B1 !
                        _RTAPT-ID-U8-B0 @ 0xF0 = IF
                            _RTAPT-ID-U8-B1 @ 0x90 >=
                            _RTAPT-ID-U8-B1 @ 0xBF <= AND
                        ELSE
                            _RTAPT-ID-U8-B0 @ 0xF4 = IF
                                _RTAPT-ID-U8-B1 @ 0x80 >=
                                _RTAPT-ID-U8-B1 @ 0x8F <= AND
                            ELSE
                                _RTAPT-ID-U8-B1 @ 0xC0 AND 0x80 =
                            THEN
                        THEN
                        2 _RTAPT-INSTRUMENT-U8-CONT? AND
                        3 _RTAPT-INSTRUMENT-U8-CONT? AND 0= IF 0 EXIT THEN
                        4 _RTAPT-ID-U8-I +!
                    ELSE
                        0 EXIT
                    THEN
                THEN
            THEN
        THEN
    REPEAT
    -1 ;

\ A POLYLINE's points: every coordinate a UNORM32.  The kind check proved
\ whole pairs and the authority gate the span; the scan uses only scratch
\ that gate covers.
: _RTAPT-INSTRUMENT-POINTS?  ( -- flag )
    0 _RTAPT-ID-U8-I !
    BEGIN _RTAPT-ID-U8-I @ _RTAPT-ID-UNIT-U @ U< WHILE
        _RTAPT-ID-UNIT-A @ _RTAPT-ID-U8-I @ + @ _RTAPT-U32? 0= IF 0 EXIT THEN
        8 _RTAPT-ID-U8-I +!
    REPEAT -1 ;

: _RTAPT-INSTRUMENT-GEOMETRY?  ( -- flag )
    _RTAPT-ID-ROW @ _RTAPT-I32? 0=
    _RTAPT-ID-COL @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-ID-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-ID-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-ID-ROOT-H @ DUP 0= SWAP _RTAPT-U32? 0= OR
    _RTAPT-ID-ROOT-W @ DUP 0= SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-ID-ROW @ _RTAPT-ID-HEIGHT @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTAPT-ID-COL @ _RTAPT-ID-WIDTH @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    -1 ;

-1 1 RSHIFT CONSTANT _RTAPT-IRF-SIGNED-MAX
0x8000000000000000 CONSTANT _RTAPT-IRF-SIGNED-MIN

: _RTAPT-IRF-MAGNITUDE/MOD  ( value positive-scale -- remainder quotient )
    _RTAPT-IRF-SCALE !
    DUP 0< IF
        DUP _RTAPT-IRF-SIGNED-MIN = IF
            DROP _RTAPT-IRF-SIGNED-MAX _RTAPT-IRF-SCALE @ /MOD
            _RTAPT-IRF-QUOT ! 1+ DUP _RTAPT-IRF-SCALE @ = IF
                DROP 0 _RTAPT-IRF-REM !
                _RTAPT-IRF-QUOT @ 1+ _RTAPT-IRF-QUOT !
            ELSE
                _RTAPT-IRF-REM !
            THEN
            _RTAPT-IRF-REM @ _RTAPT-IRF-QUOT @ EXIT
        THEN
        NEGATE
    THEN
    _RTAPT-IRF-SCALE @ /MOD ;

: _RTAPT-IRF-PRODUCT>=SCALE?  ( -- flag )
    _RTAPT-IRF-PROD-HI @ IF -1 EXIT THEN
    _RTAPT-IRF-PROD-LO @ _RTAPT-IRF-SCALE @ U< 0= ;

: _RTAPT-IRF-PRODUCT-SCALE-  ( -- )
    _RTAPT-IRF-PROD-LO @ _RTAPT-IRF-SCALE @ U< IF
        -1 _RTAPT-IRF-PROD-HI +!
    THEN
    _RTAPT-IRF-PROD-LO @ _RTAPT-IRF-SCALE @ - _RTAPT-IRF-PROD-LO ! ;

: _RTAPT-IRF-PERCENT-REMAINDER  ( -- remainder quotient-extra )
    _RTAPT-IRF-REM @ 100 UM*
    _RTAPT-IRF-PROD-HI ! _RTAPT-IRF-PROD-LO !
    0 _RTAPT-IRF-EXTRA !
    BEGIN _RTAPT-IRF-PRODUCT>=SCALE? WHILE
        _RTAPT-IRF-PRODUCT-SCALE-
        1 _RTAPT-IRF-EXTRA +!
    REPEAT
    _RTAPT-IRF-PROD-LO @ _RTAPT-IRF-EXTRA @ ;

: _RTAPT-IRF-Q+  ( u -- )
    _RTAPT-IRF-Q-LO @ OVER + DUP
    _RTAPT-IRF-Q-LO @ U< IF 1 _RTAPT-IRF-Q-HI +! THEN
    _RTAPT-IRF-Q-LO ! DROP ;

: _RTAPT-IRF-INTEGER-CARRY?  ( -- flag )
    _RTAPT-IRF-REM @ 0= IF 0 EXIT THEN
    _RTAPT-IRF-DECIMALS @ 19 U> IF 0 EXIT THEN
    1 _RTAPT-IRF-POW10 !
    _RTAPT-IRF-DECIMALS @ 0 ?DO
        _RTAPT-IRF-POW10 @ 10 * _RTAPT-IRF-POW10 !
    LOOP
    _RTAPT-IRF-SCALE @ _RTAPT-IRF-REM @ -
        _RTAPT-IRF-POW10 @ UM*
    DUP IF 2DROP 0 EXIT THEN DROP
    _RTAPT-IRF-SCALE @ 2/ U> 0= ;

: _RTAPT-IRF-DOUBLE>=THRESHOLD?  ( -- flag )
    _RTAPT-IRF-Q-HI @ _RTAPT-IRF-T-HI @ U< IF 0 EXIT THEN
    _RTAPT-IRF-Q-HI @ _RTAPT-IRF-T-HI @ U> IF -1 EXIT THEN
    _RTAPT-IRF-Q-LO @ _RTAPT-IRF-T-LO @ U< 0= ;

: _RTAPT-IRF-THRESHOLD*10  ( -- )
    _RTAPT-IRF-T-LO @ 10 UM*
    _RTAPT-IRF-PROD-HI ! _RTAPT-IRF-T-LO !
    _RTAPT-IRF-T-HI @ 10 * _RTAPT-IRF-PROD-HI @ +
        _RTAPT-IRF-T-HI ! ;

: _RTAPT-IRF-INTEGER-DIGITS  ( -- digits )
    1 _RTAPT-IRF-DIGITS !
    10 _RTAPT-IRF-T-LO ! 0 _RTAPT-IRF-T-HI !
    BEGIN _RTAPT-IRF-DOUBLE>=THRESHOLD? WHILE
        1 _RTAPT-IRF-DIGITS +!
        _RTAPT-IRF-THRESHOLD*10
    REPEAT
    _RTAPT-IRF-DIGITS @ ;

: _RTAPT-IRF-BASE-RATIONAL  ( -- )
    _RTAPT-IRF-VALUE @ _RTAPT-IRF-SCALE @ _RTAPT-IRF-MAGNITUDE/MOD
    _RTAPT-IRF-QUOT ! _RTAPT-IRF-REM !
    _RTAPT-IRF-FORMAT @ RTAPT-READOUT-PERCENT = IF
        _RTAPT-IRF-QUOT @ 100 UM*
        _RTAPT-IRF-Q-HI ! _RTAPT-IRF-Q-LO !
        _RTAPT-IRF-PERCENT-REMAINDER
        _RTAPT-IRF-EXTRA ! _RTAPT-IRF-REM !
        _RTAPT-IRF-EXTRA @ _RTAPT-IRF-Q+
    ELSE
        _RTAPT-IRF-QUOT @ _RTAPT-IRF-Q-LO !
        0 _RTAPT-IRF-Q-HI !
    THEN
    _RTAPT-IRF-INTEGER-CARRY? IF 1 _RTAPT-IRF-Q+ THEN ;

: _RTAPT-IRF-ADD?  ( u -- flag )
    _RTAPT-IRF-LENGTH @ SWAP _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    _RTAPT-IRF-LENGTH ! -1 ;

: _RTAPT-READOUT-FORMATTED-BYTES?
    ( format decimals value scale unit-bytes -- bytes flag )
    _RTAPT-IRF-UNIT-U ! _RTAPT-IRF-SCALE ! _RTAPT-IRF-VALUE !
    _RTAPT-IRF-DECIMALS ! _RTAPT-IRF-FORMAT !
    _RTAPT-IRF-FORMAT @ DUP RTAPT-READOUT-INTEGER U<
        SWAP RTAPT-READOUT-PERCENT U> OR IF 0 0 EXIT THEN
    _RTAPT-IRF-DECIMALS @ _RTAPT-U32? 0= IF 0 0 EXIT THEN
    _RTAPT-IRF-UNIT-U @ _RTAPT-U32? 0= IF 0 0 EXIT THEN
    _RTAPT-IRF-FORMAT @ RTAPT-READOUT-INTEGER = IF
        _RTAPT-IRF-DECIMALS @ IF 0 0 EXIT THEN
        _RTAPT-IRF-SCALE @ 1 <> IF 0 0 EXIT THEN
    ELSE
        _RTAPT-IRF-SCALE @ 0> 0= IF 0 0 EXIT THEN
    THEN
    _RTAPT-IRF-BASE-RATIONAL
    _RTAPT-IRF-INTEGER-DIGITS _RTAPT-IRF-LENGTH !
    _RTAPT-IRF-VALUE @ 0< IF
        1 _RTAPT-IRF-ADD? 0= IF 0 0 EXIT THEN
    THEN
    _RTAPT-IRF-DECIMALS @ IF
        1 _RTAPT-IRF-ADD? 0= IF 0 0 EXIT THEN
        _RTAPT-IRF-DECIMALS @ _RTAPT-IRF-ADD? 0= IF 0 0 EXIT THEN
    THEN
    _RTAPT-IRF-FORMAT @ RTAPT-READOUT-PERCENT = IF
        1 _RTAPT-IRF-ADD? 0= IF 0 0 EXIT THEN
    THEN
    _RTAPT-IRF-UNIT-U @ _RTAPT-IRF-ADD? 0= IF 0 0 EXIT THEN
    _RTAPT-IRF-LENGTH @ -1 ;

: _RTAPT-INSTRUMENT-FORMAT-SCRUB  ( -- )
    0 _RTAPT-IRF-SCALE ! 0 _RTAPT-IRF-REM ! 0 _RTAPT-IRF-QUOT !
    0 _RTAPT-IRF-FORMAT ! 0 _RTAPT-IRF-DECIMALS !
    0 _RTAPT-IRF-VALUE ! 0 _RTAPT-IRF-UNIT-U !
    0 _RTAPT-IRF-PROD-LO ! 0 _RTAPT-IRF-PROD-HI !
    0 _RTAPT-IRF-EXTRA ! 0 _RTAPT-IRF-Q-LO ! 0 _RTAPT-IRF-Q-HI !
    0 _RTAPT-IRF-POW10 ! 0 _RTAPT-IRF-T-LO ! 0 _RTAPT-IRF-T-HI !
    0 _RTAPT-IRF-DIGITS ! 0 _RTAPT-IRF-LENGTH ! ;

: _RTAPT-INSTRUMENT-KIND?  ( -- flag )
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-WAVEFORM = IF
        _RTAPT-ID-SERIES-ID @ 0= IF 0 EXIT THEN
        _RTAPT-ID-OPTIONS @ 1 INVERT AND IF 0 EXIT THEN
        _RTAPT-ID-MINIMUM @ _RTAPT-ID-MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-ID-VALUE @ _RTAPT-ID-MINIMUM @ < IF 0 EXIT THEN
        _RTAPT-ID-VALUE @ _RTAPT-ID-MAXIMUM @ > IF 0 EXIT THEN
        _RTAPT-ID-MODE @ _RTAPT-ID-SCALE @ OR _RTAPT-ID-UNIT-A @ OR
        _RTAPT-ID-UNIT-U @ OR _RTAPT-ID-FORMATTED-U @ OR IF 0 EXIT THEN
        112 _RTAPT-ID-PAYLOAD-U ! 152 _RTAPT-ID-FRAME-U ! -1 EXIT
    THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-PLOT = IF
        _RTAPT-ID-SERIES-ID @ 0= IF 0 EXIT THEN
        _RTAPT-ID-OPTIONS @ RTAPT-PLOT-FILL RTAPT-PLOT-POINTS OR INVERT AND
            IF 0 EXIT THEN
        _RTAPT-ID-MINIMUM @ _RTAPT-ID-MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-ID-MODE @ _RTAPT-ID-VALUE @ OR _RTAPT-ID-SCALE @ OR
        _RTAPT-ID-UNIT-A @ OR _RTAPT-ID-UNIT-U @ OR
        _RTAPT-ID-FORMATTED-U @ OR IF 0 EXIT THEN
        104 _RTAPT-ID-PAYLOAD-U !
        _RTAPT-PLOT-FRAME-BYTES _RTAPT-ID-FRAME-U ! -1 EXIT
    THEN
    _RTAPT-ID-SERIES-ID @ IF 0 EXIT THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-ID-VALUE @ DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
        _RTAPT-ID-OPTIONS @ RTAPT-POLYLINE-CLOSED INVERT AND IF 0 EXIT THEN
        _RTAPT-ID-UNIT-A @ 0= IF 0 EXIT THEN
        _RTAPT-ID-COLOR-B @ _RTAPT-ID-MODE @ OR _RTAPT-ID-MINIMUM @ OR
        _RTAPT-ID-MAXIMUM @ OR _RTAPT-ID-SCALE @ OR
        _RTAPT-ID-FORMATTED-U @ OR IF 0 EXIT THEN
        _RTAPT-ID-UNIT-U @ _RTAPT-POLYLINE-FRAME? 0= IF 0 EXIT THEN
        DUP _RTAPT-ID-FRAME-U ! 40 - _RTAPT-ID-PAYLOAD-U ! -1 EXIT
    THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-READOUT = IF
        _RTAPT-ID-MINIMUM @ _RTAPT-ID-MAXIMUM @ OR IF 0 EXIT THEN
        _RTAPT-ID-MODE @ _RTAPT-ID-OPTIONS @ _RTAPT-ID-VALUE @
        _RTAPT-ID-SCALE @ _RTAPT-ID-UNIT-U @
            _RTAPT-READOUT-FORMATTED-BYTES? 0= IF DROP 0 EXIT THEN
        _RTAPT-ID-FORMATTED-U @ <> IF 0 EXIT THEN
        _RTAPT-ID-UNIT-U @ 104 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-ID-PAYLOAD-U !
        _RTAPT-ID-UNIT-U @ _RTAPT-READOUT-FRAME-FIXED
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-ID-FRAME-U !
        -1 EXIT
    THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-METER = IF
        _RTAPT-ID-MODE @ DUP RTAPT-METER-HORIZONTAL =
        SWAP RTAPT-METER-VERTICAL = OR 0= IF 0 EXIT THEN
        _RTAPT-ID-OPTIONS @ RTAPT-METER-SHOW-VALUE INVERT AND IF
            0 EXIT
        THEN
        _RTAPT-ID-MINIMUM @ _RTAPT-ID-MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-ID-VALUE @ _RTAPT-ID-MINIMUM @ < IF 0 EXIT THEN
        _RTAPT-ID-VALUE @ _RTAPT-ID-MAXIMUM @ > IF 0 EXIT THEN
        _RTAPT-ID-SCALE @ _RTAPT-ID-UNIT-A @ OR
        _RTAPT-ID-UNIT-U @ OR _RTAPT-ID-FORMATTED-U @ OR IF 0 EXIT THEN
        112 _RTAPT-ID-PAYLOAD-U !
        _RTAPT-METER-FRAME-BYTES _RTAPT-ID-FRAME-U ! -1 EXIT
    THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-STATUS <> IF 0 EXIT THEN
    _RTAPT-ID-MODE @ DUP RTAPT-STATUS-CIRCLE U<
    SWAP RTAPT-STATUS-DIAMOND U> OR IF 0 EXIT THEN
    _RTAPT-ID-OPTIONS @ _RTAPT-ID-MINIMUM @ OR
    _RTAPT-ID-MAXIMUM @ OR _RTAPT-ID-SCALE @ OR
    _RTAPT-ID-UNIT-A @ OR _RTAPT-ID-UNIT-U @ OR
    _RTAPT-ID-FORMATTED-U @ OR IF 0 EXIT THEN
    96 _RTAPT-ID-PAYLOAD-U !
    _RTAPT-STATUS-FRAME-BYTES _RTAPT-ID-FRAME-U ! -1 ;

: _RTAPT-INSTRUMENT-FIELDS?  ( -- flag )
    _RTAPT-ID-OWNER @ 0= _RTAPT-ID-GEN @ 0= OR
    _RTAPT-ID-OBJECT @ 0= OR _RTAPT-ID-REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-ID-PARENT @ _RTAPT-ID-OBJECT @ = IF 0 EXIT THEN
    _RTAPT-ID-VISIBLE @ _RTAPT-CANONICAL-FLAG? 0= IF 0 EXIT THEN
    _RTAPT-ID-Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-ID-COLOR-A @ _RTAPT-U32? 0=
    _RTAPT-ID-COLOR-B @ _RTAPT-U32? 0= OR
    _RTAPT-ID-FORMATTED-U @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-ID-RESERVED @ IF 0 EXIT THEN
    _RTAPT-INSTRUMENT-GEOMETRY? 0= IF 0 EXIT THEN
    _RTAPT-INSTRUMENT-KIND? ;

\ POLYLINE is the vector family's, within the terminal's points for one
\ line; the other kinds are instruments, and a plotted series needs SERIES.
: _RTAPT-INSTRUMENT-LIMITS  ( -- status )
    _RTAPT-ID-E @ _RTAPT-E.LIMITS DUP
        RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-VECTOR AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
        _RTAPT-ID-UNIT-U @ 4 RSHIFT OVER _RTAPT-L.PATH-POINTS @ U> IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN
    ELSE
        DUP _RTAPT-L.FEATURES @ RTAPT-F-INSTRUMENT AND 0= IF
            DROP RTAPT-S-UNSUPPORTED EXIT
        THEN
    THEN
    _RTAPT-ID-KIND @ DUP RTAPT-INSTRUMENT-WAVEFORM =
    SWAP RTAPT-INSTRUMENT-PLOT = OR IF
        DUP _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF DROP RTAPT-S-UNSUPPORTED EXIT THEN
    THEN
    _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-ID-PAYLOAD-U @ OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-READOUT = IF
        _RTAPT-ID-FORMATTED-U @
            OVER _RTAPT-L.GLYPH-RUN-BYTES @ U> IF
            DROP RTAPT-S-CAPACITY EXIT
        THEN
    THEN
    _RTAPT-ID-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP DROP RTAPT-S-CAPACITY EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN
    RTAPT-S-OK ;

: _RTAPT-INSTRUMENT-REGION-OP  ( -- region-op+1|0 )
    _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-ID-E @ _RTAPT-OP-NTH DUP _RTAPT-ID-SCAN-P !
        _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
            _RTAPT-ID-SCAN-P @ _RTAPT-P.COPY-U @
                _RTAPT-REGION-DEFINE-COPY-SIZE = IF
                _RTAPT-ID-SCAN-P @ _RTAPT-P.COPY-OFF @
                    DUP _RTAPT-ID-SCAN-OFF ! 7 AND 0= IF
                    _RTAPT-ID-SCAN-OFF @ _RTAPT-REGION-DEFINE-COPY-SIZE
                        _RTAPT-UADD? IF
                        DUP _RTAPT-ID-SCAN-NEXT !
                        _RTAPT-ID-E @ _RTAPT-E.COPY-USED @ U> 0= IF
                            _RTAPT-ID-E @ _RTAPT-E.COPY-A @
                                _RTAPT-ID-SCAN-OFF @ +
                            DUP _RTAPT-RD.OWNER @ _RTAPT-ID-OWNER @ =
                            OVER _RTAPT-RD.GENERATION @
                                _RTAPT-ID-GEN @ = AND
                            OVER _RTAPT-RD.REGION @
                                _RTAPT-ID-REGION @ = AND
                            SWAP DROP IF I 1+ UNLOOP EXIT THEN
                        THEN
                    THEN
                THEN
            THEN
        THEN
    LOOP
    0 ;

: _RTAPT-INSTRUMENT-PARENT?  ( -- flag )
    _RTAPT-ID-PARENT @ 0= IF -1 EXIT THEN
    _RTAPT-ID-PARENT @ _RTAPT-ID-OBJECT @ U< 0= IF 0 EXIT THEN
    _RTAPT-ID-O @ _RTAPT-O.OBJECT-HIGH @
    _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ MAX
    _RTAPT-ID-PARENT @ U< 0= ;

\ Select the wire mutation from retained-target identity, never from the
\ descriptor kind.  REPLACE_START always constructs an empty hidden target,
\ so every admitted instrument there is a new DEFINE.  In DELTA, LAYOUT, and
\ CONTINUE candidates, an ID at or below the committed high-water is an
\ attempted complete replacement; the aggregate engine proves a selected
\ target exists, while PT remains the exact sparse-ID and object-kind
\ authority.  A genuinely new monotonic ID remains a DEFINE.
: _RTAPT-INSTRUMENT-OPERATION?  ( -- flag )
    0 _RTAPT-ID-REGION-OP !
    _RTAPT-ID-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START = IF
        _RTAPT-OP-INSTRUMENT-DEFINE _RTAPT-ID-OP-KIND ! -1 EXIT
    THEN
    _RTAPT-ID-OBJECT @ _RTAPT-ID-O @ _RTAPT-O.OBJECT-HIGH @ U> IF
        _RTAPT-OP-INSTRUMENT-DEFINE _RTAPT-ID-OP-KIND ! -1 EXIT
    THEN
    _RTAPT-ID-OBJECT @ _RTAPT-ID-REGION @
        _RTAPT-ID-O @ _RTAPT-ID-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        0 EXIT
    THEN
    _RTAPT-OP-INSTRUMENT-REPLACE _RTAPT-ID-OP-KIND ! -1 ;

\ A new line's points join those of the target it builds, within the
\ owner's path-point quota.
: _RTAPT-INSTRUMENT-PATH-QUOTA?  ( -- flag )
    _RTAPT-ID-O @ _RTAPT-O.PENDING-PATH-POINTS @
        _RTAPT-ID-UNIT-U @ 4 RSHIFT _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-ID-NEXT-PATH !
    _RTAPT-ID-O @ _RTAPT-O.ACTIVE-PATH-POINTS @
    _RTAPT-ID-O @ _RTAPT-O.HIDDEN-PATH-POINTS @ _RTAPT-ID-E @
        _RTAPT-TARGET-BASE _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-ID-O @ _RTAPT-O.PATH-POINTS @ U> 0= ;

: _RTAPT-INSTRUMENT-QUOTAS?  ( -- flag )
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-INSTRUMENT-PATH-QUOTA? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECTS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-ID-NEXT-OBJECTS !
    _RTAPT-ID-O @ _RTAPT-ID-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-ID-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-ID-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-ID-O @ _RTAPT-O.OBJECTS @ U> IF 0 EXIT THEN

    \ FORMATTED-U is the complete READOUT representation, including UNIT.
    \ UNIT occupies retry/wire storage but is not charged a second time.
    _RTAPT-ID-FORMATTED-U @ _RTAPT-ID-QUOTA-UTF8 !
    _RTAPT-ID-O @ _RTAPT-ID-E @ _RTAPT-UTF8-BASE
    _RTAPT-ID-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-ID-QUOTA-UTF8 @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-ID-NEXT-UTF8 !
    _RTAPT-ID-O @ _RTAPT-O.UTF8-BYTES @ U> 0= ;

: _RTAPT-INSTRUMENT-CAPACITY?  ( -- flag )
    _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-ID-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-ID-UNIT-U @ _RTAPT-INSTRUMENT-COPY-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN DUP _RTAPT-ID-COPY-U !
    _RTAPT-ID-E @ _RTAPT-E.COPY-U @
        _RTAPT-ID-E @ _RTAPT-E.COPY-USED @ - U> IF 0 EXIT THEN
    _RTAPT-ID-E @ _RTAPT-E.COPY-USED @ _RTAPT-ID-COPY-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-ID-NEXT-COPY !
    _RTAPT-ID-E @ _RTAPT-E.RET-BYTES @ _RTAPT-ID-FRAME-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-ID-NEXT-RET !
    -1 ;

: _RTAPT-INSTRUMENT-CAPTURE  ( -- status )
    _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @ _RTAPT-ID-E @ _RTAPT-OP-NTH
        DUP _RTAPT-ID-P ! _RTAPT-ID-DIRTY-P !
    _RTAPT-ID-E @ _RTAPT-E.COPY-A @ _RTAPT-ID-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-ID-COPY ! _RTAPT-ID-DIRTY-COPY !
    _RTAPT-ID-COPY-U @ _RTAPT-ID-DIRTY-COPY-U !
    _RTAPT-ID-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-ID-COPY @ _RTAPT-ID-COPY-U @ 0 FILL
    _RTAPT-ID-OP-KIND @ _RTAPT-ID-P @ _RTAPT-P.KIND !
    _RTAPT-ID-E @ _RTAPT-E.COPY-USED @
        _RTAPT-ID-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-ID-COPY-U @ _RTAPT-ID-P @ _RTAPT-P.COPY-U !
    _RTAPT-ID-O @ _RTAPT-ID-E @ _RTAPT-OWNER-SLOT
        _RTAPT-ID-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-ID-REGION-OP @ _RTAPT-ID-P @ _RTAPT-P.REGION-OP !
    _RTAPT-ID-OWNER @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.OWNER !
    _RTAPT-ID-GEN @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.GENERATION !
    _RTAPT-ID-OBJECT @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.ID !
    _RTAPT-ID-KIND @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.KIND !
    _RTAPT-ID-SERIES-ID @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.SERIES-ID !
    _RTAPT-ID-VISIBLE @ IF 1 ELSE 0 THEN
        _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.VISIBLE !
    _RTAPT-ID-Z @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.Z !
    _RTAPT-ID-REGION @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.REGION !
    _RTAPT-ID-PARENT @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.PARENT !
    _RTAPT-ID-ROW @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.ROW !
    _RTAPT-ID-COL @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.COL !
    _RTAPT-ID-HEIGHT @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.HEIGHT !
    _RTAPT-ID-WIDTH @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.WIDTH !
    _RTAPT-ID-COLOR-A @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.COLOR-A !
    _RTAPT-ID-COLOR-B @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.COLOR-B !
    _RTAPT-ID-MODE @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.MODE !
    _RTAPT-ID-OPTIONS @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.OPTIONS !
    _RTAPT-ID-MINIMUM @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.MINIMUM !
    _RTAPT-ID-MAXIMUM @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.MAXIMUM !
    _RTAPT-ID-VALUE @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.VALUE !
    _RTAPT-ID-SCALE @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.SCALE !
    _RTAPT-ID-UNIT-U @ _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.UNIT-U !
    _RTAPT-ID-FORMATTED-U @
        _RTAPT-ID-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U !
    _RTAPT-ID-UNIT-U @ IF
        _RTAPT-ID-UNIT-A @ _RTAPT-ID-COPY @ _RTAPT-IDC.UNIT
            _RTAPT-ID-UNIT-U @ MOVE
    THEN
    _RTAPT-ID-OP-KIND @ _RTAPT-OP-INSTRUMENT-DEFINE = IF
        _RTAPT-ID-NEXT-OBJECTS @
            _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECTS !
        _RTAPT-ID-OBJECT @ _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
        _RTAPT-ID-NEXT-UTF8 @ _RTAPT-ID-O @ _RTAPT-O.PENDING-UTF8 !
        _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
            _RTAPT-ID-NEXT-PATH @ _RTAPT-ID-O @ _RTAPT-O.PENDING-PATH-POINTS !
        THEN
    THEN
    _RTAPT-ID-NEXT-COPY @ _RTAPT-ID-E @ _RTAPT-E.COPY-USED !
    _RTAPT-ID-NEXT-RET @ _RTAPT-ID-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-ID-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-ID-DIRTY-P ! 0 _RTAPT-ID-DIRTY-COPY !
    0 _RTAPT-ID-DIRTY-COPY-U !
    RTAPT-S-OK DUP _RTAPT-ID-E @ _RTAPT-E.LAST-STATUS ! ;

\ WAVEFORM can only bind a SERIES defined earlier in this same complete
\ candidate.  There is no active-history inference or cross-owner lookup.
: _RTAPT-WAVEFORM-SERIES-BODY? ( -- flag )
    _RTAPT-WS-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF 0 EXIT THEN
    _RTAPT-WS-COUNT @ _RTAPT-WS-E @ _RTAPT-E.OP-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-WS-COUNT @ 0 ?DO
        I _RTAPT-WS-E @ _RTAPT-OP-NTH DUP _RTAPT-WS-P !
        _RTAPT-P.KIND @ _RTAPT-OP-SERIES-DEFINE = IF
            _RTAPT-WS-P @ _RTAPT-P.COPY-U @ 48 <> IF 0 UNLOOP EXIT THEN
            _RTAPT-WS-P @ _RTAPT-P.COPY-OFF @ 48 _RTAPT-UADD? 0= IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-WS-E @ _RTAPT-E.COPY-USED @ U> IF 0 UNLOOP EXIT THEN
            _RTAPT-WS-E @ _RTAPT-E.COPY-A @ _RTAPT-WS-P @ _RTAPT-P.COPY-OFF @ + _RTAPT-WS-C !
            _RTAPT-WS-C @ @ _RTAPT-WS-OWNER @ =
            _RTAPT-WS-C @ 8 + @ _RTAPT-WS-GEN @ = AND
            _RTAPT-WS-C @ 16 + @ _RTAPT-WS-ID @ = AND IF -1 UNLOOP EXIT THEN
        THEN
    LOOP 0 ;
: _RTAPT-WAVEFORM-SERIES? ( owner generation series prior-count engine -- flag )
    _RTAPT-WS-E ! _RTAPT-WS-COUNT ! _RTAPT-WS-ID ! _RTAPT-WS-GEN ! _RTAPT-WS-OWNER !
    _RTAPT-WAVEFORM-SERIES-BODY?
    0 _RTAPT-WS-E ! 0 _RTAPT-WS-COUNT ! 0 _RTAPT-WS-ID !
    0 _RTAPT-WS-GEN ! 0 _RTAPT-WS-OWNER ! 0 _RTAPT-WS-P ! 0 _RTAPT-WS-C ! ;

: _RTAPT-INSTRUMENT-DEFINE-BODY  ( -- status )
    _RTAPT-ID-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-INSTRUMENT-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-INSTRUMENT-UNIT-AUTHORITY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-ID-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-ID-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-ID-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-INSTRUMENT-CAPACITY? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-INSTRUMENT-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-INSTRUMENT-POINTS?
    ELSE _RTAPT-INSTRUMENT-UNIT-TEXT? THEN 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-ID-OWNER @ _RTAPT-ID-GEN @ _RTAPT-ID-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-ID-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-INSTRUMENT-OPERATION? 0= IF RTAPT-S-INVALID EXIT THEN
    \ The ledger counts each target's line points, not each line's, so a
    \ DELTA cannot charge a changed line exactly; a line changes with its
    \ whole scene.
    _RTAPT-ID-OP-KIND @ _RTAPT-OP-INSTRUMENT-REPLACE =
    _RTAPT-ID-KIND @ RTAPT-INSTRUMENT-POLYLINE = AND IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-ID-OP-KIND @ _RTAPT-OP-INSTRUMENT-DEFINE = IF
        _RTAPT-INSTRUMENT-REGION-OP DUP 0= IF
            DROP RTAPT-S-INVALID EXIT
        THEN _RTAPT-ID-REGION-OP !
        _RTAPT-ID-OBJECT @ _RTAPT-ID-O @ _RTAPT-O.OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-ID-OBJECT @
            _RTAPT-ID-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
    THEN
    _RTAPT-INSTRUMENT-PARENT? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-ID-KIND @ DUP RTAPT-INSTRUMENT-WAVEFORM =
    SWAP RTAPT-INSTRUMENT-PLOT = OR IF
        _RTAPT-ID-OWNER @ _RTAPT-ID-GEN @ _RTAPT-ID-SERIES-ID @
            _RTAPT-ID-E @ _RTAPT-E.OP-COUNT @ _RTAPT-ID-E @
            _RTAPT-WAVEFORM-SERIES? 0= IF RTAPT-S-INVALID EXIT THEN
    THEN
    _RTAPT-ID-OP-KIND @ _RTAPT-OP-INSTRUMENT-DEFINE = IF
        _RTAPT-INSTRUMENT-QUOTAS? 0= IF RTAPT-S-CAPACITY EXIT THEN
    THEN
    _RTAPT-INSTRUMENT-CAPTURE ;

: _RTAPT-INSTRUMENT-SCRUB  ( status -- status )
    _RTAPT-ID-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-ID-DIRTY-COPY @ ?DUP IF
        _RTAPT-ID-DIRTY-COPY-U @ 0 FILL
    THEN
    0 _RTAPT-ID-I ! 0 _RTAPT-ID-E ! 0 _RTAPT-ID-O !
    0 _RTAPT-ID-P ! 0 _RTAPT-ID-COPY !
    0 _RTAPT-ID-DIRTY-P ! 0 _RTAPT-ID-DIRTY-COPY !
    0 _RTAPT-ID-DIRTY-COPY-U !
    0 _RTAPT-ID-OWNER ! 0 _RTAPT-ID-GEN ! 0 _RTAPT-ID-OBJECT !
    0 _RTAPT-ID-KIND ! 0 _RTAPT-ID-VISIBLE ! 0 _RTAPT-ID-Z !
    0 _RTAPT-ID-REGION ! 0 _RTAPT-ID-PARENT !
    0 _RTAPT-ID-ROW ! 0 _RTAPT-ID-COL !
    0 _RTAPT-ID-HEIGHT ! 0 _RTAPT-ID-WIDTH !
    0 _RTAPT-ID-ROOT-H ! 0 _RTAPT-ID-ROOT-W !
    0 _RTAPT-ID-COLOR-A ! 0 _RTAPT-ID-COLOR-B !
    0 _RTAPT-ID-MODE ! 0 _RTAPT-ID-OPTIONS !
    0 _RTAPT-ID-MINIMUM ! 0 _RTAPT-ID-MAXIMUM !
    0 _RTAPT-ID-VALUE ! 0 _RTAPT-ID-SCALE !
    0 _RTAPT-ID-UNIT-A ! 0 _RTAPT-ID-UNIT-U !
    0 _RTAPT-ID-FORMATTED-U ! 0 _RTAPT-ID-RESERVED ! 0 _RTAPT-ID-SERIES-ID !
    0 _RTAPT-ID-OP-KIND !
    0 _RTAPT-ID-COPY-U ! 0 _RTAPT-ID-NEXT-COPY !
    0 _RTAPT-ID-NEXT-RET ! 0 _RTAPT-ID-NEXT-OBJECTS !
    0 _RTAPT-ID-NEXT-UTF8 ! 0 _RTAPT-ID-NEXT-PATH !
    0 _RTAPT-ID-QUOTA-UTF8 !
    0 _RTAPT-ID-REGION-OP ! 0 _RTAPT-ID-FRAME-U !
    0 _RTAPT-ID-PAYLOAD-U ! 0 _RTAPT-ID-SCAN-P !
    0 _RTAPT-ID-SCAN-OFF ! 0 _RTAPT-ID-SCAN-NEXT !
    0 _RTAPT-ID-U8-I ! 0 _RTAPT-ID-U8-B0 ! 0 _RTAPT-ID-U8-B1 !
    _RTAPT-INSTRUMENT-FORMAT-SCRUB
    0 _RTAPT-BSD-A ! 0 _RTAPT-BSD-U ! 0 _RTAPT-BSD-E !
    0 _RTAPT-LPF-SA ! 0 _RTAPT-LPF-SB ! 0 _RTAPT-LPF-SS ! ;

: RTAPT-INSTRUMENT-DEFINE  ( instrument engine -- status )
    2DUP _RTAPT-INSTRUMENT-AUTHORITY? 0= IF
        2DROP RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-ID-E ! _RTAPT-ID-I !
    _RTAPT-INSTRUMENT-LOAD
    ['] _RTAPT-INSTRUMENT-DEFINE-BODY CATCH ?DUP IF
        DROP RTAPT-S-INVALID
    THEN
    _RTAPT-INSTRUMENT-SCRUB ;

\ Separate static OBJECT capture; strings become owned before publication.

: _RTAPT-STATIC-UTF8-CONT?  ( byte -- flag )
    0xC0 AND 0x80 = ;

: _RTAPT-STATIC-UTF8-ONE  ( a u -- bytes|0 )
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
        OVER 1+ C@ _RTAPT-STATIC-UTF8-CONT? IF 2DROP 2 ELSE 2DROP 0 THEN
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
                _RTAPT-STATIC-UTF8-CONT?
            THEN
        THEN
        2 PICK 2 + C@ _RTAPT-STATIC-UTF8-CONT? AND 0= IF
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
                _RTAPT-STATIC-UTF8-CONT?
            THEN
        THEN
        2 PICK 2 + C@ _RTAPT-STATIC-UTF8-CONT? AND
        2 PICK 3 + C@ _RTAPT-STATIC-UTF8-CONT? AND 0= IF
            2DROP R> DROP 0 EXIT
        THEN
        2DROP R> DROP 4 EXIT
    THEN
    2DROP DROP 0 ;

: _RTAPT-STATIC-TEXT-SPAN?  ( a u -- flag )
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RTAPT-STATIC-TEXT?  ( a u -- flag )
    2DUP _RTAPT-STATIC-TEXT-SPAN? 0= IF 2DROP 0 EXIT THEN
    BEGIN DUP WHILE
        2DUP _RTAPT-STATIC-UTF8-ONE DUP 0= IF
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
        R> TUCK - >R + R>
    REPEAT 2DROP -1 ;

: _RTAPT-CHROME-SCALARS?  ( static -- flag )
    DUP _RTAPT-STATIC.HEIGHT @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.CHROME-FLAGS @ 3 INVERT AND IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.LABEL-A @ OVER _RTAPT-STATIC.LABEL-U @ OR
    OVER _RTAPT-STATIC.VALUE-A @ OR OVER _RTAPT-STATIC.VALUE-U @ OR IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-STATIC.KIND @ RTAPT-STATIC-DIVIDER = IF
        DUP _RTAPT-STATIC.SCROLL-TOTAL @
        OVER _RTAPT-STATIC.SCROLL-OFFSET @ OR
        SWAP _RTAPT-STATIC.SCROLL-VISIBLE @ OR 0= EXIT
    THEN
    DUP _RTAPT-STATIC.SCROLL-TOTAL @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.SCROLL-OFFSET @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.SCROLL-VISIBLE @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.SCROLL-TOTAL @ 0<>
    OVER _RTAPT-STATIC.SCROLL-VISIBLE @ 0= AND IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.SCROLL-TOTAL @ OVER _RTAPT-STATIC.SCROLL-VISIBLE @ U> 0= IF
        _RTAPT-STATIC.SCROLL-OFFSET @ 0= EXIT
    THEN
    DUP _RTAPT-STATIC.SCROLL-OFFSET @
    OVER _RTAPT-STATIC.SCROLL-TOTAL @ ROT _RTAPT-STATIC.SCROLL-VISIBLE @ -
    U> 0= ;

: _RTAPT-STATIC-SCALARS?  ( static -- flag )
    DUP _RTAPT-STATIC.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.ID @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.REGION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.PARENT @ IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.CLIP-X @ OVER _RTAPT-STATIC.CLIP-Y @ OR
    OVER _RTAPT-STATIC.CLIP-COLS @ OR OVER _RTAPT-STATIC.CLIP-ROWS @ OR
        IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.VISIBLE @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.Z @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.ROW @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.COL @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.WIDTH @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.ROOT-HEIGHT @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.ROOT-WIDTH @ DUP 0= IF 2DROP 0 EXIT THEN
        _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.KIND @
    DUP RTAPT-STATIC-SCROLLBAR = OVER RTAPT-STATIC-DIVIDER = OR IF
        DROP _RTAPT-CHROME-SCALARS? EXIT
    THEN
    RTAPT-STATIC-STATUS-FIELD <> IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.RESERVED @ IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.EMPHASIZED @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.HEIGHT @ DUP 1 < SWAP 8 > OR IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.SEVERITY @ 5 U< 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.LABEL-COLS @ OVER _RTAPT-STATIC.WIDTH @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.LABEL-U @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.VALUE-U @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-STATIC.LABEL-COLS @ 0= IF
        DUP _RTAPT-STATIC.LABEL-U @ IF DROP 0 EXIT THEN
    THEN
    DUP _RTAPT-STATIC.LABEL-COLS @ OVER _RTAPT-STATIC.WIDTH @ = IF
        DUP _RTAPT-STATIC.VALUE-U @ IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: _RTAPT-PANE-SCALARS? ( pane -- flag )
    DUP _RTAPT-PANE.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.ID @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.REGION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-REGION @ DUP 0= IF 2DROP 0 EXIT THEN
        OVER _RTAPT-PANE.REGION @ = IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.KIND @ RTAPT-PANE-STANDARD <> IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.PARENT @ OVER _RTAPT-PANE.RESERVED @ OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.VISIBLE @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.FOCUSED @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.FOCUSED @ OVER _RTAPT-PANE.VISIBLE @ 0= AND IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.Z @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.ROW @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.COL @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.ROW @ OVER _RTAPT-PANE.HEIGHT @ _RTAPT-LPF-SADD? 0= IF 2DROP 0 EXIT THEN DROP
    DUP _RTAPT-PANE.COL @ OVER _RTAPT-PANE.WIDTH @ _RTAPT-LPF-SADD? 0= IF 2DROP 0 EXIT THEN DROP
    DUP _RTAPT-PANE.ROOT-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.ROOT-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-ROW @ DUP 0< SWAP _RTAPT-I32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-COL @ DUP 0< SWAP _RTAPT-I32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-ROW @ OVER _RTAPT-PANE.CONTENT-HEIGHT @ _RTAPT-LPF-SADD? 0= IF 2DROP 0 EXIT THEN DROP
    DUP _RTAPT-PANE.CONTENT-COL @ OVER _RTAPT-PANE.CONTENT-WIDTH @ _RTAPT-LPF-SADD? 0= IF 2DROP 0 EXIT THEN DROP
    DUP _RTAPT-PANE.CONTENT-ROW @ OVER _RTAPT-PANE.CONTENT-HEIGHT @ +
        OVER _RTAPT-PANE.HEIGHT @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-PANE.CONTENT-COL @ OVER _RTAPT-PANE.CONTENT-WIDTH @ +
        OVER _RTAPT-PANE.WIDTH @ U> IF DROP 0 EXIT THEN
    _RTAPT-PANE.TITLE-U @ _RTAPT-U32? ;

\ Direct capture also calls shared object/UTF8 target helpers defined after
\ hybrid admission. Cover their scratch before loading a borrowed descriptor.
CREATE _RTAPT-STATIC-OWNED-END
: _RTAPT-STATIC-OWNED-DISJOINT? ( a u -- flag )
    _RTAPT-HAF-OWNED-START
    _RTAPT-STATIC-OWNED-END _RTAPT-HAF-OWNED-START -
        MSPAN-OVERLAP? 0= ;

: _RTAPT-STATIC-TEXT-AUTHORITY? ( static engine a u -- flag )
    2DUP _RTAPT-STATIC-TEXT-SPAN? 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    2DUP _RTAPT-STATIC-OWNED-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
    2DUP 5 PICK RTAPT-STATIC-SIZE MSPAN-OVERLAP? IF
        2DROP 2DROP 0 EXIT
    THEN ROT RTAPT-STORAGE-DISJOINT? NIP ;

: _RTAPT-STATIC-AUTHORITY?  ( static engine -- flag )
    OVER RTAPT-STATIC-SIZE _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-STATIC-SIZE _RTAPT-STATIC-OWNED-DISJOINT? 0= IF
        2DROP 0 EXIT
    THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-STATIC-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-STATIC-SIZE 2 PICK
        RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP 3 PICK _RTAPT-STATIC.LABEL-A @
        4 PICK _RTAPT-STATIC.LABEL-U @ _RTAPT-STATIC-TEXT-AUTHORITY? 0= IF
        2DROP 0 EXIT
    THEN
    2DUP 3 PICK _RTAPT-STATIC.VALUE-A @
        4 PICK _RTAPT-STATIC.VALUE-U @ _RTAPT-STATIC-TEXT-AUTHORITY? 0= IF
        2DROP 0 EXIT
    THEN 2DROP -1 ;

: _RTAPT-STATIC-LOAD ( -- )
    _RTAPT-STD-I @ _RTAPT-STATIC.OWNER @ _RTAPT-STD-OWNER !
    _RTAPT-STD-I @ _RTAPT-STATIC.GENERATION @ _RTAPT-STD-GEN !
    _RTAPT-STD-I @ _RTAPT-STATIC.ID @ _RTAPT-STD-OBJECT !
    _RTAPT-STD-I @ _RTAPT-STATIC.REGION @ _RTAPT-STD-REGION !
    _RTAPT-STD-I @ _RTAPT-STATIC.PARENT @ _RTAPT-STD-PARENT !
    _RTAPT-STD-I @ _RTAPT-STATIC.ROW @ _RTAPT-STD-ROW !
    _RTAPT-STD-I @ _RTAPT-STATIC.COL @ _RTAPT-STD-COL !
    _RTAPT-STD-I @ _RTAPT-STATIC.HEIGHT @ _RTAPT-STD-HEIGHT !
    _RTAPT-STD-I @ _RTAPT-STATIC.WIDTH @ _RTAPT-STD-WIDTH !
    _RTAPT-STD-I @ _RTAPT-STATIC.ROOT-HEIGHT @ _RTAPT-STD-ROOT-H !
    _RTAPT-STD-I @ _RTAPT-STATIC.ROOT-WIDTH @ _RTAPT-STD-ROOT-W !
    _RTAPT-STD-I @ _RTAPT-STATIC.LABEL-A @ _RTAPT-STD-LABEL-A !
    _RTAPT-STD-I @ _RTAPT-STATIC.LABEL-U @ _RTAPT-STD-LABEL-U !
    _RTAPT-STD-I @ _RTAPT-STATIC.VALUE-A @ _RTAPT-STD-VALUE-A !
    _RTAPT-STD-I @ _RTAPT-STATIC.VALUE-U @ _RTAPT-STD-VALUE-U ! ;

: _RTAPT-STATIC-FIELDS? ( -- flag )
    _RTAPT-STD-I @ _RTAPT-STATIC-SCALARS? 0= IF 0 EXIT THEN
    _RTAPT-STD-I @ _RTAPT-STATIC.KIND @
    DUP RTAPT-STATIC-SCROLLBAR = IF
        DROP 0 _RTAPT-STD-TEXT-U !
        _RTAPT-SCROLLBAR-PAYLOAD-BYTES _RTAPT-STD-PAYLOAD-U !
        _RTAPT-SCROLLBAR-FRAME-BYTES _RTAPT-STD-FRAME-U ! -1 EXIT
    THEN
    RTAPT-STATIC-DIVIDER = IF
        0 _RTAPT-STD-TEXT-U !
        _RTAPT-DIVIDER-PAYLOAD-BYTES _RTAPT-STD-PAYLOAD-U !
        _RTAPT-DIVIDER-FRAME-BYTES _RTAPT-STD-FRAME-U ! -1 EXIT
    THEN
    _RTAPT-STD-LABEL-U @ _RTAPT-STD-VALUE-U @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTAPT-STD-TEXT-U !
    96 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-STD-PAYLOAD-U !
    _RTAPT-STD-TEXT-U @ _RTAPT-STATIC-FRAME-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-STD-FRAME-U ! -1 ;

: _RTAPT-STATIC-CAPACITY?  ( -- flag )
    _RTAPT-STD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-STD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-STD-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-STD-TEXT-U @ _RTAPT-STATIC-COPY-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN DUP _RTAPT-STD-COPY-U !
    _RTAPT-STD-E @ _RTAPT-E.COPY-U @
        _RTAPT-STD-E @ _RTAPT-E.COPY-USED @ - U> IF 0 EXIT THEN
    _RTAPT-STD-E @ _RTAPT-E.COPY-USED @ _RTAPT-STD-COPY-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-STD-NEXT-COPY !
    _RTAPT-STD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-STD-FRAME-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-STD-NEXT-RET !
    -1 ;

: _RTAPT-STATIC-REGION-OP  ( -- region-op+1|0 )
    _RTAPT-STD-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-STD-E @ _RTAPT-OP-NTH DUP _RTAPT-STD-SCAN-P !
        _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
            _RTAPT-STD-SCAN-P @ _RTAPT-P.COPY-U @
                _RTAPT-REGION-DEFINE-COPY-SIZE = IF
                _RTAPT-STD-SCAN-P @ _RTAPT-P.COPY-OFF @
                    DUP _RTAPT-STD-SCAN-OFF ! 7 AND 0= IF
                    _RTAPT-STD-SCAN-OFF @ _RTAPT-REGION-DEFINE-COPY-SIZE
                        _RTAPT-UADD? IF
                        DUP _RTAPT-STD-SCAN-NEXT !
                        _RTAPT-STD-E @ _RTAPT-E.COPY-USED @ U> 0= IF
                            _RTAPT-STD-E @ _RTAPT-E.COPY-A @
                                _RTAPT-STD-SCAN-OFF @ +
                            DUP _RTAPT-RD.OWNER @ _RTAPT-STD-OWNER @ =
                            OVER _RTAPT-RD.GENERATION @
                                _RTAPT-STD-GEN @ = AND
                            OVER _RTAPT-RD.REGION @
                                _RTAPT-STD-REGION @ = AND
                            SWAP DROP IF I 1+ UNLOOP EXIT THEN
                        THEN
                    THEN
                THEN
            THEN
        THEN
    LOOP
    0 ;

: _RTAPT-STATIC-LIMITS  ( -- status )
    _RTAPT-STD-E @ _RTAPT-E.LIMITS DUP
        RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-L.FEATURES @
        _RTAPT-STD-I @ _RTAPT-STATIC-FEATURE-OK? 0= IF
        DROP RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-STD-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-STD-PAYLOAD-U @ OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-STD-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP DROP RTAPT-S-CAPACITY EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN
    RTAPT-S-OK ;

: _RTAPT-STATIC-QUOTAS?  ( -- flag )
    _RTAPT-STD-O @ _RTAPT-O.PENDING-OBJECTS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-STD-NEXT-OBJECTS !
    _RTAPT-STD-O @ _RTAPT-STD-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-STD-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-STD-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-STD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-STD-O @ _RTAPT-O.OBJECTS @ U> IF 0 EXIT THEN

    _RTAPT-STD-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-STD-TEXT-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN DUP _RTAPT-STD-NEXT-UTF8 !
    _RTAPT-STD-O @ _RTAPT-STD-E @ _RTAPT-UTF8-BASE
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-STD-O @ _RTAPT-O.UTF8-BYTES @ U> 0= ;

: _RTAPT-STATIC-CAPTURE  ( -- status )
    _RTAPT-STD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-STD-E @ _RTAPT-OP-NTH
        DUP _RTAPT-STD-P ! _RTAPT-STD-DIRTY-P !
    _RTAPT-STD-E @ _RTAPT-E.COPY-A @ _RTAPT-STD-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-STD-COPY ! _RTAPT-STD-DIRTY-COPY !
    _RTAPT-STD-COPY-U @ _RTAPT-STD-DIRTY-COPY-U !
    _RTAPT-STD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-STD-COPY @ _RTAPT-STD-COPY-U @ 0 FILL
    _RTAPT-STD-OP-KIND @ _RTAPT-STD-P @ _RTAPT-P.KIND !
    _RTAPT-STD-E @ _RTAPT-E.COPY-USED @
        _RTAPT-STD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-STD-COPY-U @ _RTAPT-STD-P @ _RTAPT-P.COPY-U !
    _RTAPT-STD-O @ _RTAPT-STD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-STD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-STD-REGION-OP @ _RTAPT-STD-P @ _RTAPT-P.REGION-OP !
    _RTAPT-STD-I @ _RTAPT-STD-COPY @ RTAPT-STATIC-SIZE MOVE
    0 _RTAPT-STD-COPY @ _RTAPT-STATIC.LABEL-A !
    0 _RTAPT-STD-COPY @ _RTAPT-STATIC.VALUE-A !
    _RTAPT-STD-LABEL-U @ IF
        _RTAPT-STD-LABEL-A @ _RTAPT-STD-COPY @ RTAPT-STATIC-SIZE +
            _RTAPT-STD-LABEL-U @ MOVE
    THEN
    _RTAPT-STD-VALUE-U @ IF
        _RTAPT-STD-VALUE-A @ _RTAPT-STD-COPY @ RTAPT-STATIC-SIZE +
            _RTAPT-STD-LABEL-U @ + _RTAPT-STD-VALUE-U @ MOVE
    THEN
    _RTAPT-STD-OP-KIND @ _RTAPT-OP-STATIC-DEFINE = IF
        _RTAPT-STD-NEXT-OBJECTS @
            _RTAPT-STD-O @ _RTAPT-O.PENDING-OBJECTS !
        _RTAPT-STD-OBJECT @ _RTAPT-STD-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
        _RTAPT-STD-NEXT-UTF8 @ _RTAPT-STD-O @ _RTAPT-O.PENDING-UTF8 !
    THEN
    _RTAPT-STD-NEXT-COPY @ _RTAPT-STD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-STD-NEXT-RET @ _RTAPT-STD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-STD-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-STD-DIRTY-P ! 0 _RTAPT-STD-DIRTY-COPY !
    0 _RTAPT-STD-DIRTY-COPY-U !
    RTAPT-S-OK DUP _RTAPT-STD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-STATIC-DEFINE-BODY ( -- status )
    _RTAPT-STD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-STATIC-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-STD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-STD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-STD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-STD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        _RTAPT-STD-I @ _RTAPT-STATIC-FEATURE-OK? 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-STATIC-CAPACITY? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-STATIC-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-STD-LABEL-A @ _RTAPT-STD-LABEL-U @ _RTAPT-STATIC-TEXT? 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-STD-VALUE-A @ _RTAPT-STD-VALUE-U @ _RTAPT-STATIC-TEXT? 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-STD-OWNER @ _RTAPT-STD-GEN @ _RTAPT-STD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-STD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    0 _RTAPT-STD-REGION-OP !
    _RTAPT-STD-OP-KIND @ _RTAPT-OP-STATIC-DEFINE = IF
        _RTAPT-STATIC-REGION-OP DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
            _RTAPT-STD-REGION-OP !
        _RTAPT-STD-OBJECT @ _RTAPT-STD-O @ _RTAPT-O.OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-STD-OBJECT @
            _RTAPT-STD-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-STATIC-QUOTAS? 0= IF RTAPT-S-CAPACITY EXIT THEN
    ELSE
        _RTAPT-STD-OBJECT @ _RTAPT-STD-REGION @
        _RTAPT-STD-O @ _RTAPT-STD-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
            RTAPT-S-INVALID EXIT
        THEN
    THEN
    _RTAPT-STATIC-CAPTURE ;

: _RTAPT-STATIC-SCRUB ( status -- status )
    _RTAPT-STD-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-STD-DIRTY-COPY @ ?DUP IF _RTAPT-STD-DIRTY-COPY-U @ 0 FILL THEN
    0 _RTAPT-STD-I !
    0 _RTAPT-STD-E !
    0 _RTAPT-STD-O !
    0 _RTAPT-STD-P !
    0 _RTAPT-STD-COPY !
    0 _RTAPT-STD-DIRTY-P !
    0 _RTAPT-STD-DIRTY-COPY !
    0 _RTAPT-STD-DIRTY-COPY-U !
    0 _RTAPT-STD-OWNER !
    0 _RTAPT-STD-GEN !
    0 _RTAPT-STD-OBJECT !
    0 _RTAPT-STD-REGION !
    0 _RTAPT-STD-PARENT !
    0 _RTAPT-STD-ROW !
    0 _RTAPT-STD-COL !
    0 _RTAPT-STD-HEIGHT !
    0 _RTAPT-STD-WIDTH !
    0 _RTAPT-STD-ROOT-H !
    0 _RTAPT-STD-ROOT-W !
    0 _RTAPT-STD-LABEL-A !
    0 _RTAPT-STD-LABEL-U !
    0 _RTAPT-STD-VALUE-A !
    0 _RTAPT-STD-VALUE-U !
    0 _RTAPT-STD-TEXT-U !
    0 _RTAPT-STD-OP-KIND !
    0 _RTAPT-STD-COPY-U !
    0 _RTAPT-STD-NEXT-COPY !
    0 _RTAPT-STD-NEXT-RET !
    0 _RTAPT-STD-NEXT-OBJECTS !
    0 _RTAPT-STD-NEXT-UTF8 !
    0 _RTAPT-STD-QUOTA-UTF8 !
    0 _RTAPT-STD-REGION-OP !
    0 _RTAPT-STD-FRAME-U !
    0 _RTAPT-STD-PAYLOAD-U !
    0 _RTAPT-STD-SCAN-P !
    0 _RTAPT-STD-SCAN-OFF !
    0 _RTAPT-STD-SCAN-NEXT ! ;

: RTAPT-STATIC-DEFINE ( static engine -- status )
    2DUP _RTAPT-STATIC-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-STD-E ! _RTAPT-STD-I !
    _RTAPT-OP-STATIC-DEFINE _RTAPT-STD-OP-KIND !
    _RTAPT-STATIC-LOAD
    ['] _RTAPT-STATIC-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-STATIC-SCRUB ;

: RTAPT-STATIC-REPLACE ( static engine -- status )
    2DUP _RTAPT-STATIC-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-STD-E ! _RTAPT-STD-I !
    _RTAPT-OP-STATIC-REPLACE _RTAPT-STD-OP-KIND !
    _RTAPT-STATIC-LOAD
    ['] _RTAPT-STATIC-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-STATIC-SCRUB ;

: _RTAPT-PANE-TEXT-AUTHORITY? ( pane engine a u -- flag )
    2DUP _RTAPT-STATIC-TEXT-SPAN? 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    2DUP _RTAPT-STATIC-OWNED-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
    2DUP 5 PICK RTAPT-PANE-SIZE MSPAN-OVERLAP? IF
        2DROP 2DROP 0 EXIT
    THEN ROT RTAPT-STORAGE-DISJOINT? NIP ;

: _RTAPT-PANE-AUTHORITY?  ( pane engine -- flag )
    OVER RTAPT-PANE-SIZE _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-PANE-SIZE _RTAPT-STATIC-OWNED-DISJOINT? 0= IF
        2DROP 0 EXIT
    THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-STATIC-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-PANE-SIZE 2 PICK
        RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP 3 PICK _RTAPT-PANE.TITLE-A @
        4 PICK _RTAPT-PANE.TITLE-U @ _RTAPT-PANE-TEXT-AUTHORITY? 0= IF
        2DROP 0 EXIT
    THEN
    2DROP -1 ;

: _RTAPT-PANE-LOAD ( -- )
    _RTAPT-PND-I @ _RTAPT-PANE.OWNER @ _RTAPT-PND-OWNER !
    _RTAPT-PND-I @ _RTAPT-PANE.GENERATION @ _RTAPT-PND-GEN !
    _RTAPT-PND-I @ _RTAPT-PANE.ID @ _RTAPT-PND-OBJECT !
    _RTAPT-PND-I @ _RTAPT-PANE.REGION @ _RTAPT-PND-REGION !
    _RTAPT-PND-I @ _RTAPT-PANE.PARENT @ _RTAPT-PND-PARENT !
    _RTAPT-PND-I @ _RTAPT-PANE.ROW @ _RTAPT-PND-ROW !
    _RTAPT-PND-I @ _RTAPT-PANE.COL @ _RTAPT-PND-COL !
    _RTAPT-PND-I @ _RTAPT-PANE.HEIGHT @ _RTAPT-PND-HEIGHT !
    _RTAPT-PND-I @ _RTAPT-PANE.WIDTH @ _RTAPT-PND-WIDTH !
    _RTAPT-PND-I @ _RTAPT-PANE.ROOT-HEIGHT @ _RTAPT-PND-ROOT-H !
    _RTAPT-PND-I @ _RTAPT-PANE.ROOT-WIDTH @ _RTAPT-PND-ROOT-W !
    _RTAPT-PND-I @ _RTAPT-PANE.TITLE-A @ _RTAPT-PND-TITLE-A !
    _RTAPT-PND-I @ _RTAPT-PANE.TITLE-U @ _RTAPT-PND-TITLE-U !
    ;

: _RTAPT-PANE-FIELDS? ( -- flag )
    _RTAPT-PND-I @ _RTAPT-PANE-SCALARS? 0= IF 0 EXIT THEN
    _RTAPT-PND-TITLE-U @ DUP _RTAPT-PND-TEXT-U !
    104 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PND-PAYLOAD-U !
    _RTAPT-PND-TEXT-U @ _RTAPT-PANE-FRAME-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PND-FRAME-U ! -1 ;

: _RTAPT-PANE-CAPACITY?  ( -- flag )
    _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-PND-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-PND-TEXT-U @ _RTAPT-PANE-COPY-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN DUP _RTAPT-PND-COPY-U !
    _RTAPT-PND-E @ _RTAPT-E.COPY-U @
        _RTAPT-PND-E @ _RTAPT-E.COPY-USED @ - U> IF 0 EXIT THEN
    _RTAPT-PND-E @ _RTAPT-E.COPY-USED @ _RTAPT-PND-COPY-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PND-NEXT-COPY !
    _RTAPT-PND-E @ _RTAPT-E.RET-BYTES @ _RTAPT-PND-FRAME-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PND-NEXT-RET !
    -1 ;

: _RTAPT-PANE-REGION-OP  ( -- region-op+1|0 )
    _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-PND-E @ _RTAPT-OP-NTH DUP _RTAPT-PND-SCAN-P !
        _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
            _RTAPT-PND-SCAN-P @ _RTAPT-P.COPY-U @
                _RTAPT-REGION-DEFINE-COPY-SIZE = IF
                _RTAPT-PND-SCAN-P @ _RTAPT-P.COPY-OFF @
                    DUP _RTAPT-PND-SCAN-OFF ! 7 AND 0= IF
                    _RTAPT-PND-SCAN-OFF @ _RTAPT-REGION-DEFINE-COPY-SIZE
                        _RTAPT-UADD? IF
                        DUP _RTAPT-PND-SCAN-NEXT !
                        _RTAPT-PND-E @ _RTAPT-E.COPY-USED @ U> 0= IF
                            _RTAPT-PND-E @ _RTAPT-E.COPY-A @
                                _RTAPT-PND-SCAN-OFF @ +
                            DUP _RTAPT-RD.OWNER @ _RTAPT-PND-OWNER @ =
                            OVER _RTAPT-RD.GENERATION @
                                _RTAPT-PND-GEN @ = AND
                            OVER _RTAPT-RD.REGION @
                                _RTAPT-PND-REGION @ = AND
                            SWAP DROP IF I 1+ UNLOOP EXIT THEN
                        THEN
                    THEN
                THEN
            THEN
        THEN
    LOOP
    0 ;

: _RTAPT-PANE-LIMITS  ( -- status )
    _RTAPT-PND-E @ _RTAPT-E.LIMITS DUP
        RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-L.FEATURES @ RTAPT-F-PANES AND 0= IF
        DROP RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-PND-PAYLOAD-U @ OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-PND-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP DROP RTAPT-S-CAPACITY EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN
    RTAPT-S-OK ;

: _RTAPT-PANE-QUOTAS?  ( -- flag )
    _RTAPT-PND-O @ _RTAPT-O.PENDING-OBJECTS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-PND-NEXT-OBJECTS !
    _RTAPT-PND-O @ _RTAPT-PND-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-PND-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-PND-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-PND-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PND-O @ _RTAPT-O.OBJECTS @ U> IF 0 EXIT THEN

    _RTAPT-PND-O @ _RTAPT-O.PENDING-UTF8 @ _RTAPT-PND-TEXT-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN DUP _RTAPT-PND-NEXT-UTF8 !
    _RTAPT-PND-O @ _RTAPT-PND-E @ _RTAPT-UTF8-BASE
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PND-O @ _RTAPT-O.UTF8-BYTES @ U> 0= ;

: _RTAPT-PANE-CAPTURE  ( -- status )
    _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @ _RTAPT-PND-E @ _RTAPT-OP-NTH
        DUP _RTAPT-PND-P ! _RTAPT-PND-DIRTY-P !
    _RTAPT-PND-E @ _RTAPT-E.COPY-A @ _RTAPT-PND-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-PND-COPY ! _RTAPT-PND-DIRTY-COPY !
    _RTAPT-PND-COPY-U @ _RTAPT-PND-DIRTY-COPY-U !
    _RTAPT-PND-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-PND-COPY @ _RTAPT-PND-COPY-U @ 0 FILL
    _RTAPT-PND-OP-KIND @ _RTAPT-PND-P @ _RTAPT-P.KIND !
    _RTAPT-PND-E @ _RTAPT-E.COPY-USED @
        _RTAPT-PND-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-PND-COPY-U @ _RTAPT-PND-P @ _RTAPT-P.COPY-U !
    _RTAPT-PND-O @ _RTAPT-PND-E @ _RTAPT-OWNER-SLOT
        _RTAPT-PND-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-PND-REGION-OP @ _RTAPT-PND-P @ _RTAPT-P.REGION-OP !
    _RTAPT-PND-I @ _RTAPT-PND-COPY @ RTAPT-PANE-SIZE MOVE
    0 _RTAPT-PND-COPY @ _RTAPT-PANE.TITLE-A !
    _RTAPT-PND-TITLE-U @ IF
        _RTAPT-PND-TITLE-A @ _RTAPT-PND-COPY @ RTAPT-PANE-SIZE +
            _RTAPT-PND-TITLE-U @ MOVE
    THEN
    _RTAPT-PND-OP-KIND @ _RTAPT-OP-PANE-DEFINE = IF
        _RTAPT-PND-NEXT-OBJECTS @
            _RTAPT-PND-O @ _RTAPT-O.PENDING-OBJECTS !
        _RTAPT-PND-OBJECT @ _RTAPT-PND-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
        _RTAPT-PND-NEXT-UTF8 @ _RTAPT-PND-O @ _RTAPT-O.PENDING-UTF8 !
    THEN
    _RTAPT-PND-NEXT-COPY @ _RTAPT-PND-E @ _RTAPT-E.COPY-USED !
    _RTAPT-PND-NEXT-RET @ _RTAPT-PND-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-PND-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-PND-DIRTY-P ! 0 _RTAPT-PND-DIRTY-COPY !
    0 _RTAPT-PND-DIRTY-COPY-U !
    RTAPT-S-OK DUP _RTAPT-PND-E @ _RTAPT-E.LAST-STATUS ! ;

\ Only captured regions and a prior same-candidate pane are authority here.
\ No committed region geometry is reconstructed from high-water counters.
: _RTAPT-PANE-GRAPH-FINISH ( flag -- flag )
    0 _RTAPT-PG-I !
    0 _RTAPT-PG-E !
    0 _RTAPT-PG-N !
    0 _RTAPT-PG-P !
    0 _RTAPT-PG-C !
    0 _RTAPT-PG-CHROME !
    0 _RTAPT-PG-CONTENT !
    0 _RTAPT-PG-CHROME-OP !
    0 _RTAPT-PG-PRIOR !
    0 _RTAPT-PG-REPLACE !
    0 _RTAPT-PG-LEFT !
    0 _RTAPT-PG-TOP !
    ;
: _RTAPT-PANE-PRIOR-SAME? ( -- flag )
    _RTAPT-PG-I @ _RTAPT-PANE.ID @ _RTAPT-PG-C @ _RTAPT-PANE.ID @ <> IF 0 EXIT THEN
    _RTAPT-PG-I @ _RTAPT-PANE.REGION @ _RTAPT-PG-C @ _RTAPT-PANE.REGION @ <> IF 0 EXIT THEN
    152 48 DO
        _RTAPT-PG-I @ I + @ _RTAPT-PG-C @ I + @ <> IF 0 UNLOOP EXIT THEN
    8 +LOOP
    _RTAPT-PG-I @ _RTAPT-PANE.TITLE-U @ _RTAPT-PG-C @ _RTAPT-PANE.TITLE-U @ U> 0= ;
: _RTAPT-PANE-GRAPH-BODY? ( -- flag )
    _RTAPT-PG-N @ _RTAPT-PG-E @ _RTAPT-E.OP-COUNT @ U> IF 0 EXIT THEN
    _RTAPT-PG-N @ 0 ?DO
        I _RTAPT-PG-E @ _RTAPT-OP-NTH _RTAPT-PG-P !
        _RTAPT-PG-P @ _RTAPT-P.KIND @ DUP _RTAPT-OP-REGION-DEFINE = IF
            DROP _RTAPT-REGION-DEFINE-COPY-SIZE
        ELSE _RTAPT-PANE-OP? IF RTAPT-PANE-SIZE ELSE 0 THEN THEN
        ?DUP IF
            _RTAPT-PG-P @ SWAP _RTAPT-PG-E @ _RTAPT-PRIOR-COPY? 0= IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-PG-C !
        _RTAPT-PG-C @ @ _RTAPT-PG-I @ _RTAPT-PANE.OWNER @ =
        _RTAPT-PG-C @ 8 + @ _RTAPT-PG-I @ _RTAPT-PANE.GENERATION @ = AND IF
            _RTAPT-PG-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
                _RTAPT-PG-C @ _RTAPT-RD.REGION @ _RTAPT-PG-I @ _RTAPT-PANE.REGION @ = IF
                    _RTAPT-PG-C @ _RTAPT-PG-CHROME ! I 1+ _RTAPT-PG-CHROME-OP !
                THEN
                _RTAPT-PG-C @ _RTAPT-RD.REGION @ _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-REGION @ = IF
                    _RTAPT-PG-C @ _RTAPT-PG-CONTENT !
                THEN
            ELSE
                _RTAPT-PG-P @ _RTAPT-P.KIND @ _RTAPT-PANE-OP? IF
                    _RTAPT-PG-C @ _RTAPT-PANE.CONTENT-REGION @
                    _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-REGION @ = IF
                        _RTAPT-PG-REPLACE @ 0= IF 0 UNLOOP EXIT THEN
                        _RTAPT-PANE-PRIOR-SAME? 0= IF 0 UNLOOP EXIT THEN
                        -1 _RTAPT-PG-PRIOR !
                    THEN
                THEN
            THEN
        THEN
        THEN
    LOOP
    _RTAPT-PG-CHROME @ 0= _RTAPT-PG-CONTENT @ 0= OR IF 0 EXIT THEN
    _RTAPT-PG-I @ _RTAPT-PANE.ROOT-WIDTH @ _RTAPT-PG-CHROME @ _RTAPT-RD.COLS @ <> IF 0 EXIT THEN
    _RTAPT-PG-I @ _RTAPT-PANE.ROOT-HEIGHT @ _RTAPT-PG-CHROME @ _RTAPT-RD.ROWS @ <> IF 0 EXIT THEN
    _RTAPT-PG-REPLACE @ _RTAPT-PG-PRIOR @ 0= AND IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.Z @ _RTAPT-PG-CHROME @ _RTAPT-RD.Z @ < IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.Z @ _RTAPT-PG-CHROME @ _RTAPT-RD.Z @ = IF
        _RTAPT-PG-CONTENT @ _RTAPT-RD.REGION @ _RTAPT-PG-CHROME @ _RTAPT-RD.REGION @ U> 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.FLAGS @ _RTAPT-REGION-F-CLIPPED AND 0= IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-COLS @ 0= IF -1 EXIT THEN
    _RTAPT-PG-CHROME @ _RTAPT-RD.X @ _RTAPT-PG-I @ _RTAPT-PANE.COL @ +
        _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-COL @ + _RTAPT-PG-LEFT !
    _RTAPT-PG-CHROME @ _RTAPT-RD.Y @ _RTAPT-PG-I @ _RTAPT-PANE.ROW @ +
        _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-ROW @ + _RTAPT-PG-TOP !
    _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-X @ _RTAPT-PG-LEFT @ < IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-Y @ _RTAPT-PG-TOP @ < IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-X @ _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-COLS @ +
        _RTAPT-PG-LEFT @ _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-WIDTH @ + > IF 0 EXIT THEN
    _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-Y @ _RTAPT-PG-CONTENT @ _RTAPT-RD.CLIP-ROWS @ +
        _RTAPT-PG-TOP @ _RTAPT-PG-I @ _RTAPT-PANE.CONTENT-HEIGHT @ + > IF 0 EXIT THEN
    -1 ;
: _RTAPT-PANE-GRAPH? ( pane count replace? engine -- chrome-op flag )
    0 _RTAPT-PANE-GRAPH-FINISH DROP
    _RTAPT-PG-E ! _RTAPT-PG-REPLACE ! _RTAPT-PG-N ! _RTAPT-PG-I !
    _RTAPT-PANE-GRAPH-BODY?
    _RTAPT-PG-CHROME-OP @ SWAP _RTAPT-PANE-GRAPH-FINISH ;

: _RTAPT-PANE-DEFINE-BODY ( -- status )
    _RTAPT-PND-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-PANE-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-PND-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-PND-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-PND-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-PND-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-PND-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        RTAPT-F-PANES AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-PANE-CAPACITY? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-PANE-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-PND-TITLE-A @ _RTAPT-PND-TITLE-U @ _RTAPT-STATIC-TEXT? 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-PND-OWNER @ _RTAPT-PND-GEN @ _RTAPT-PND-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-PND-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-PND-I @ _RTAPT-PND-E @ _RTAPT-E.OP-COUNT @
    _RTAPT-PND-OP-KIND @ _RTAPT-OP-PANE-REPLACE = _RTAPT-PND-E @
        _RTAPT-PANE-GRAPH? 0= IF DROP RTAPT-S-INVALID EXIT THEN
        _RTAPT-PND-REGION-OP !
    _RTAPT-PND-OP-KIND @ _RTAPT-OP-PANE-DEFINE = IF
        _RTAPT-PND-OBJECT @ _RTAPT-PND-O @ _RTAPT-O.OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-PND-OBJECT @
            _RTAPT-PND-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-PANE-QUOTAS? 0= IF RTAPT-S-CAPACITY EXIT THEN
    THEN
    _RTAPT-PANE-CAPTURE ;

: _RTAPT-PANE-SCRUB ( status -- status )
    0 _RTAPT-PANE-GRAPH-FINISH DROP
    _RTAPT-PND-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-PND-DIRTY-COPY @ ?DUP IF _RTAPT-PND-DIRTY-COPY-U @ 0 FILL THEN
    0 _RTAPT-PND-I !
    0 _RTAPT-PND-E !
    0 _RTAPT-PND-O !
    0 _RTAPT-PND-P !
    0 _RTAPT-PND-COPY !
    0 _RTAPT-PND-DIRTY-P !
    0 _RTAPT-PND-DIRTY-COPY !
    0 _RTAPT-PND-DIRTY-COPY-U !
    0 _RTAPT-PND-OWNER !
    0 _RTAPT-PND-GEN !
    0 _RTAPT-PND-OBJECT !
    0 _RTAPT-PND-REGION !
    0 _RTAPT-PND-PARENT !
    0 _RTAPT-PND-ROW !
    0 _RTAPT-PND-COL !
    0 _RTAPT-PND-HEIGHT !
    0 _RTAPT-PND-WIDTH !
    0 _RTAPT-PND-ROOT-H !
    0 _RTAPT-PND-ROOT-W !
    0 _RTAPT-PND-TITLE-A !
    0 _RTAPT-PND-TITLE-U !
    0 _RTAPT-PND-TEXT-U !
    0 _RTAPT-PND-OP-KIND !
    0 _RTAPT-PND-COPY-U !
    0 _RTAPT-PND-NEXT-COPY !
    0 _RTAPT-PND-NEXT-RET !
    0 _RTAPT-PND-NEXT-OBJECTS !
    0 _RTAPT-PND-NEXT-UTF8 !
    0 _RTAPT-PND-QUOTA-UTF8 !
    0 _RTAPT-PND-REGION-OP !
    0 _RTAPT-PND-FRAME-U !
    0 _RTAPT-PND-PAYLOAD-U !
    0 _RTAPT-PND-SCAN-P !
    0 _RTAPT-PND-SCAN-OFF !
    0 _RTAPT-PND-SCAN-NEXT ! ;

: RTAPT-PANE-DEFINE ( pane engine -- status )
    2DUP _RTAPT-PANE-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-PND-E ! _RTAPT-PND-I !
    _RTAPT-OP-PANE-DEFINE _RTAPT-PND-OP-KIND !
    _RTAPT-PANE-LOAD
    ['] _RTAPT-PANE-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-PANE-SCRUB ;

: RTAPT-PANE-REPLACE ( pane engine -- status )
    2DUP _RTAPT-PANE-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-PND-E ! _RTAPT-PND-I !
    _RTAPT-OP-PANE-REPLACE _RTAPT-PND-OP-KIND !
    _RTAPT-PANE-LOAD
    ['] _RTAPT-PANE-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-PANE-SCRUB ;

\ IMAGE is a fixed record with no borrowed text: its copy is the descriptor.
\ The resource must be one the owner generation has committed; the engine
\ keeps counts and the highest ID, not an identity table, so the terminal's
\ model remains the exact authority for which IDs still exist.
\ No clip, or one of positive extents inside the IMAGE's rectangle.
: _RTAPT-IMAGE-CLIP? ( image -- flag )
    DUP _RTAPT-IMAGE.CLIP-X @ OVER _RTAPT-IMAGE.CLIP-Y @ OR
    OVER _RTAPT-IMAGE.CLIP-COLS @ OR OVER _RTAPT-IMAGE.CLIP-ROWS @ OR
        0= IF DROP -1 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-X @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-Y @ _RTAPT-U32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-COLS @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-ROWS @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-X @ OVER _RTAPT-IMAGE.CLIP-COLS @ +
        OVER _RTAPT-IMAGE.WIDTH @ U> IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.CLIP-Y @ OVER _RTAPT-IMAGE.CLIP-ROWS @ +
        SWAP _RTAPT-IMAGE.HEIGHT @ U> 0= ;

: _RTAPT-IMAGE-SCALARS? ( image -- flag )
    DUP _RTAPT-IMAGE.OWNER @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.GENERATION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.ID @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.REGION @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.PARENT @ OVER _RTAPT-IMAGE.RESERVED @ OR IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.VISIBLE @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.BACKDROP @ _RTAPT-CANONICAL-FLAG? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.Z @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.ROW @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.COL @ _RTAPT-I32? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.HEIGHT @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.WIDTH @ DUP 0= SWAP _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.RESOURCE @ 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.FIT @ RTAPT-IMAGE-FIT-COVER U> IF DROP 0 EXIT THEN
    DUP _RTAPT-IMAGE.OPACITY @ 256 U< 0= IF DROP 0 EXIT THEN
    _RTAPT-IMAGE-CLIP? ;

VARIABLE _RTAPT-IMD-I
VARIABLE _RTAPT-IMD-E
VARIABLE _RTAPT-IMD-O
VARIABLE _RTAPT-IMD-P
VARIABLE _RTAPT-IMD-COPY
VARIABLE _RTAPT-IMD-DIRTY-P
VARIABLE _RTAPT-IMD-DIRTY-COPY
VARIABLE _RTAPT-IMD-OP-KIND
VARIABLE _RTAPT-IMD-OWNER
VARIABLE _RTAPT-IMD-GEN
VARIABLE _RTAPT-IMD-OBJECT
VARIABLE _RTAPT-IMD-REGION
VARIABLE _RTAPT-IMD-RESOURCE
VARIABLE _RTAPT-IMD-NEXT-COPY
VARIABLE _RTAPT-IMD-NEXT-RET
VARIABLE _RTAPT-IMD-NEXT-OBJECTS
VARIABLE _RTAPT-IMD-REGION-OP
VARIABLE _RTAPT-IMD-SCAN-P
VARIABLE _RTAPT-IMD-SCAN-OFF
CREATE _RTAPT-IMAGE-OWNED-END

: _RTAPT-IMAGE-AUTHORITY?  ( image engine -- flag )
    OVER RTAPT-IMAGE-SIZE _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-IMAGE-SIZE _RTAPT-HAF-OWNED-START
        _RTAPT-IMAGE-OWNED-END _RTAPT-HAF-OWNED-START -
        MSPAN-OVERLAP? IF 2DROP 0 EXIT THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-IMAGE-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    RTAPT-IMAGE-SIZE SWAP RTAPT-STORAGE-DISJOINT? ;

: _RTAPT-IMAGE-LOAD  ( -- )
    _RTAPT-IMD-I @ _RTAPT-IMAGE.OWNER @ _RTAPT-IMD-OWNER !
    _RTAPT-IMD-I @ _RTAPT-IMAGE.GENERATION @ _RTAPT-IMD-GEN !
    _RTAPT-IMD-I @ _RTAPT-IMAGE.ID @ _RTAPT-IMD-OBJECT !
    _RTAPT-IMD-I @ _RTAPT-IMAGE.REGION @ _RTAPT-IMD-REGION !
    _RTAPT-IMD-I @ _RTAPT-IMAGE.RESOURCE @ _RTAPT-IMD-RESOURCE ! ;

: _RTAPT-IMAGE-CAPACITY?  ( -- flag )
    _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT @ 0xFFFFFFFF U< 0= IF 0 EXIT THEN
    _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-IMD-E @ _RTAPT-E.OP-CAP @ U< 0= IF 0 EXIT THEN
    RTAPT-IMAGE-SIZE _RTAPT-IMD-E @ _RTAPT-E.COPY-U @
        _RTAPT-IMD-E @ _RTAPT-E.COPY-USED @ - U> IF 0 EXIT THEN
    _RTAPT-IMD-E @ _RTAPT-E.COPY-USED @ RTAPT-IMAGE-SIZE
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-IMD-NEXT-COPY !
    _RTAPT-IMD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-IMAGE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-IMD-NEXT-RET !
    -1 ;

: _RTAPT-IMAGE-LIMITS  ( -- status )
    _RTAPT-IMD-E @ _RTAPT-E.LIMITS DUP
        RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-L.FEATURES @ RTAPT-F-IMAGE AND 0= IF
        DROP RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT @ 1+
        OVER _RTAPT-L.OPS @ U> IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-IMAGE-PAYLOAD-BYTES OVER _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF
        DROP RTAPT-S-CAPACITY EXIT
    THEN
    _RTAPT-IMD-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES
        _RTAPT-UADD? 0= IF DROP DROP RTAPT-S-CAPACITY EXIT THEN
    SWAP _RTAPT-L.UPDATE-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN
    RTAPT-S-OK ;

\ The REGION_DEFINE captured earlier in this candidate for the image's own
\ owner, generation and region, as its index plus one, or 0.
: _RTAPT-IMAGE-REGION-OP  ( -- region-op+1|0 )
    _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-IMD-E @ _RTAPT-OP-NTH DUP _RTAPT-IMD-SCAN-P !
        _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
        _RTAPT-IMD-SCAN-P @ _RTAPT-P.COPY-U @
            _RTAPT-REGION-DEFINE-COPY-SIZE = IF
        _RTAPT-IMD-SCAN-P @ _RTAPT-P.COPY-OFF @ DUP _RTAPT-IMD-SCAN-OFF !
            7 AND 0= IF
        _RTAPT-IMD-SCAN-OFF @ _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-UADD? IF
            _RTAPT-IMD-E @ _RTAPT-E.COPY-USED @ U> 0= IF
                _RTAPT-IMD-E @ _RTAPT-E.COPY-A @ _RTAPT-IMD-SCAN-OFF @ +
                DUP _RTAPT-RD.OWNER @ _RTAPT-IMD-OWNER @ =
                OVER _RTAPT-RD.GENERATION @ _RTAPT-IMD-GEN @ = AND
                SWAP _RTAPT-RD.REGION @ _RTAPT-IMD-REGION @ = AND IF
                    I 1+ UNLOOP EXIT
                THEN
            THEN
        ELSE DROP THEN
        THEN THEN THEN
    LOOP
    0 ;

: _RTAPT-IMAGE-QUOTAS?  ( -- flag )
    _RTAPT-IMD-O @ _RTAPT-O.PENDING-OBJECTS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-IMD-NEXT-OBJECTS !
    _RTAPT-IMD-O @ _RTAPT-IMD-E @ _RTAPT-SHARED-OBJECT-BASE? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-IMD-O @ _RTAPT-O.PENDING-OBJECTS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-IMD-O @ _RTAPT-O.PENDING-CONTROLS @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-IMD-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-IMD-O @ _RTAPT-O.OBJECTS @ U> 0= ;

: _RTAPT-IMAGE-CAPTURE  ( -- status )
    _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-IMD-E @ _RTAPT-OP-NTH
        DUP _RTAPT-IMD-P ! _RTAPT-IMD-DIRTY-P !
    _RTAPT-IMD-E @ _RTAPT-E.COPY-A @ _RTAPT-IMD-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-IMD-COPY ! _RTAPT-IMD-DIRTY-COPY !
    _RTAPT-IMD-P @ RTAPT-OP-SIZE 0 FILL
    _RTAPT-IMD-OP-KIND @ _RTAPT-IMD-P @ _RTAPT-P.KIND !
    _RTAPT-IMD-E @ _RTAPT-E.COPY-USED @ _RTAPT-IMD-P @ _RTAPT-P.COPY-OFF !
    RTAPT-IMAGE-SIZE _RTAPT-IMD-P @ _RTAPT-P.COPY-U !
    _RTAPT-IMD-O @ _RTAPT-IMD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-IMD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-IMD-REGION-OP @ _RTAPT-IMD-P @ _RTAPT-P.REGION-OP !
    _RTAPT-IMD-I @ _RTAPT-IMD-COPY @ RTAPT-IMAGE-SIZE MOVE
    _RTAPT-IMD-OP-KIND @ _RTAPT-OP-IMAGE-DEFINE = IF
        _RTAPT-IMD-NEXT-OBJECTS @ _RTAPT-IMD-O @ _RTAPT-O.PENDING-OBJECTS !
        _RTAPT-IMD-OBJECT @ _RTAPT-IMD-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
    THEN
    _RTAPT-IMD-NEXT-COPY @ _RTAPT-IMD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-IMD-NEXT-RET @ _RTAPT-IMD-E @ _RTAPT-E.RET-BYTES !
    1 _RTAPT-IMD-E @ _RTAPT-E.OP-COUNT +!
    0 _RTAPT-IMD-DIRTY-P ! 0 _RTAPT-IMD-DIRTY-COPY !
    RTAPT-S-OK DUP _RTAPT-IMD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-IMAGE-DEFINE-BODY ( -- status )
    _RTAPT-IMD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-I @ _RTAPT-IMAGE-SCALARS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-IMD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-IMD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        RTAPT-F-IMAGE AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-IMAGE-CAPACITY? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-IMAGE-LIMITS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-IMD-OWNER @ _RTAPT-IMD-GEN @ _RTAPT-IMD-E @
        _RTAPT-OWNER-FIND DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-IMD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-IMD-O @ _RTAPT-O.RES-COUNT @ 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-RESOURCE @ _RTAPT-IMD-O @ _RTAPT-O.RES-HIGH @ U> IF
        RTAPT-S-INVALID EXIT
    THEN
    \ Updates run between an upload's frames, and the picture it sends is
    \ not committed until its last one.
    _RTAPT-IMD-E @ _RTAPT-JOB-IN-PROGRESS? IF
        _RTAPT-IMD-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-UPLOAD =
        _RTAPT-IMD-E @ _RTAPT-E.JOB-O @ _RTAPT-IMD-O @ = AND
        _RTAPT-IMD-E @ _RTAPT-E.JOB-RESOURCE @ _RTAPT-IMD-RESOURCE @ = AND IF
            RTAPT-S-INVALID EXIT
        THEN
    THEN
    0 _RTAPT-IMD-REGION-OP !
    _RTAPT-IMD-OP-KIND @ _RTAPT-OP-IMAGE-DEFINE = IF
        _RTAPT-IMAGE-REGION-OP DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
            _RTAPT-IMD-REGION-OP !
        _RTAPT-IMD-OBJECT @ _RTAPT-IMD-O @ _RTAPT-O.OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-IMD-OBJECT @
            _RTAPT-IMD-O @ _RTAPT-O.PENDING-OBJECT-HIGH @ U> 0= IF
            RTAPT-S-INVALID EXIT
        THEN
        _RTAPT-IMAGE-QUOTAS? 0= IF RTAPT-S-CAPACITY EXIT THEN
    ELSE
        _RTAPT-IMD-OBJECT @ _RTAPT-IMD-REGION @
        _RTAPT-IMD-O @ _RTAPT-IMD-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
            RTAPT-S-INVALID EXIT
        THEN
    THEN
    _RTAPT-IMAGE-CAPTURE ;

: _RTAPT-IMAGE-SCRUB ( status -- status )
    _RTAPT-IMD-DIRTY-P @ ?DUP IF RTAPT-OP-SIZE 0 FILL THEN
    _RTAPT-IMD-DIRTY-COPY @ ?DUP IF RTAPT-IMAGE-SIZE 0 FILL THEN
    0 _RTAPT-IMD-I !
    0 _RTAPT-IMD-E !
    0 _RTAPT-IMD-O !
    0 _RTAPT-IMD-P !
    0 _RTAPT-IMD-COPY !
    0 _RTAPT-IMD-DIRTY-P !
    0 _RTAPT-IMD-DIRTY-COPY !
    0 _RTAPT-IMD-OP-KIND !
    0 _RTAPT-IMD-OWNER !
    0 _RTAPT-IMD-GEN !
    0 _RTAPT-IMD-OBJECT !
    0 _RTAPT-IMD-REGION !
    0 _RTAPT-IMD-RESOURCE !
    0 _RTAPT-IMD-NEXT-COPY !
    0 _RTAPT-IMD-NEXT-RET !
    0 _RTAPT-IMD-NEXT-OBJECTS !
    0 _RTAPT-IMD-REGION-OP !
    0 _RTAPT-IMD-SCAN-P !
    0 _RTAPT-IMD-SCAN-OFF ! ;

\ RTAPT-IMAGE-DEFINE ( image engine -- status )
\   Capture a new IMAGE into the open candidate.  Its region must be defined
\   earlier in the same candidate and its resource committed beforehand.
: RTAPT-IMAGE-DEFINE ( image engine -- status )
    2DUP _RTAPT-IMAGE-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-E ! _RTAPT-IMD-I !
    _RTAPT-OP-IMAGE-DEFINE _RTAPT-IMD-OP-KIND !
    _RTAPT-IMAGE-LOAD
    ['] _RTAPT-IMAGE-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-IMAGE-SCRUB ;

\ RTAPT-IMAGE-REPLACE ( image engine -- status )
\   Capture a replacement of an IMAGE the owner already has.
: RTAPT-IMAGE-REPLACE ( image engine -- status )
    2DUP _RTAPT-IMAGE-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-IMD-E ! _RTAPT-IMD-I !
    _RTAPT-OP-IMAGE-REPLACE _RTAPT-IMD-OP-KIND !
    _RTAPT-IMAGE-LOAD
    ['] _RTAPT-IMAGE-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-IMAGE-SCRUB ;


\ A SERIES call freezes one complete history.  There is deliberately no public
\ append operation: all chunk mutations belong to this same REPLACE_START.
: _RTAPT-SERIES-AUTHORITY? ( series engine -- flag )
    OVER RTAPT-SERIES-SIZE _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-SERIES-SIZE _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-SERIES-SIZE _RTAPT-STATIC-OWNED-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    _RTAPT-HAF-OWNED-START
        _RTAPT-STATIC-OWNED-END _RTAPT-HAF-OWNED-START -
        2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTAPT-SERIES-SIZE 2 PICK RTAPT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER _RTAPT-SERIES.SAMPLES-U @ 0= IF
        SWAP _RTAPT-SERIES.SAMPLES-A @ 0= NIP EXIT
    THEN
    OVER _RTAPT-SERIES.SAMPLES-A @ 2 PICK _RTAPT-SERIES.SAMPLES-U @
        2DUP _RTAPT-SPAN? 0= IF 2DROP 2DROP 0 EXIT THEN
        2DUP _RTAPT-CONTENT-SCRATCH-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
        2DUP _RTAPT-STATIC-OWNED-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
        2DUP 5 PICK RTAPT-SERIES-SIZE MSPAN-OVERLAP? IF 2DROP 2DROP 0 EXIT THEN
        2 PICK RTAPT-STORAGE-DISJOINT? NIP NIP ;

: _RTAPT-SERIES-LOAD ( -- )
    _RTAPT-SD-I @ _RTAPT-SERIES.OWNER @ _RTAPT-SD-OWNER !
    _RTAPT-SD-I @ _RTAPT-SERIES.GENERATION @ _RTAPT-SD-GEN !
    _RTAPT-SD-I @ _RTAPT-SERIES.ID @ _RTAPT-SD-ID !
    _RTAPT-SD-I @ _RTAPT-SERIES.CAPACITY @ _RTAPT-SD-CAPACITY !
    _RTAPT-SD-I @ _RTAPT-SERIES.MODE @ _RTAPT-SD-MODE !
    _RTAPT-SD-I @ _RTAPT-SERIES.INTERVAL-US @ _RTAPT-SD-INTERVAL !
    _RTAPT-SD-I @ _RTAPT-SERIES.FIRST-US @ _RTAPT-SD-FIRST !
    _RTAPT-SD-I @ _RTAPT-SERIES.SAMPLES-A @ _RTAPT-SD-A !
    _RTAPT-SD-I @ _RTAPT-SERIES.SAMPLES-U @ _RTAPT-SD-U !
    _RTAPT-SD-I @ _RTAPT-SERIES.CHUNK-SAMPLES @ _RTAPT-SD-CHUNK ! ;

: _RTAPT-SERIES-FIELDS? ( -- flag )
    _RTAPT-SD-OWNER @ 0= _RTAPT-SD-GEN @ 0= OR _RTAPT-SD-ID @ 0= OR IF 0 EXIT THEN
    _RTAPT-SD-I @ _RTAPT-SERIES.RESERVED @ IF 0 EXIT THEN
    _RTAPT-SD-CAPACITY @ DUP 0= SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-SD-CHUNK @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-SD-MODE @ 1 U> IF 0 EXIT THEN
    _RTAPT-SD-MODE @ IF
        _RTAPT-SD-INTERVAL @ 0= IF 0 EXIT THEN 8
    ELSE
        _RTAPT-SD-INTERVAL @ _RTAPT-SD-FIRST @ OR IF 0 EXIT THEN 16
    THEN _RTAPT-SD-STRIDE !
    _RTAPT-SD-A @ 7 AND IF 0 EXIT THEN
    _RTAPT-SD-U @ _RTAPT-SD-STRIDE @ MOD IF 0 EXIT THEN
    _RTAPT-SD-U @ _RTAPT-SD-STRIDE @ / DUP _RTAPT-SD-COUNT !
    _RTAPT-SD-CAPACITY @ U> IF 0 EXIT THEN
    _RTAPT-SD-COUNT @ 0= IF _RTAPT-SD-FIRST @ _RTAPT-SD-CHUNK @ OR 0= EXIT THEN
    _RTAPT-SD-CHUNK @ 0= IF 0 EXIT THEN
    _RTAPT-SD-MODE @ IF
        _RTAPT-SD-COUNT @ 1- _RTAPT-SD-INTERVAL @ _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
        _RTAPT-SD-FIRST @ _RTAPT-UADD? NIP EXIT
    THEN -1 ;

: _RTAPT-SERIES-ORDERED? ( -- flag )
    _RTAPT-SD-MODE @ _RTAPT-SD-COUNT @ 0= OR IF -1 EXIT THEN
    _RTAPT-SD-A @ @ _RTAPT-SD-LAST !
    _RTAPT-SD-COUNT @ 1 ?DO
        _RTAPT-SD-A @ I 16 * + @ DUP _RTAPT-SD-LAST @ U> 0= IF
            DROP 0 UNLOOP EXIT
        THEN _RTAPT-SD-LAST !
    LOOP -1 ;

: _RTAPT-SERIES-BUDGET? ( -- flag )
    _RTAPT-SD-COUNT @ IF
        _RTAPT-SD-COUNT @ _RTAPT-SD-CHUNK @ /MOD SWAP IF 1+ THEN
    ELSE 0 THEN
        DUP _RTAPT-SD-CHUNKS ! 1+ DUP _RTAPT-SD-OPS !
    48 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-SD-U @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-SD-COPY-U !
    _RTAPT-SD-OPS @ 80 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    _RTAPT-SD-U @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-SD-RET-U !
    _RTAPT-SD-E @ _RTAPT-E.COPY-USED @ _RTAPT-SD-COPY-U @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-SD-NEXT-COPY ! _RTAPT-SD-E @ _RTAPT-E.COPY-U @ U> IF 0 EXIT THEN
    _RTAPT-SD-E @ _RTAPT-E.OP-COUNT @ _RTAPT-SD-OPS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-SD-NEXT-OPS ! _RTAPT-SD-E @ _RTAPT-E.OP-CAP @ U> IF 0 EXIT THEN
    _RTAPT-SD-E @ _RTAPT-E.RET-BYTES @ _RTAPT-SD-RET-U @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-SD-NEXT-RET !
    _RTAPT-SD-E @ _RTAPT-E.LIMITS _RTAPT-SD-LIMITS !
    _RTAPT-SD-NEXT-OPS @ _RTAPT-SD-LIMITS @ _RTAPT-L.OPS @ U> IF 0 EXIT THEN
    _RTAPT-SD-CAPACITY @ _RTAPT-SD-LIMITS @ _RTAPT-L.SERIES-HISTORY @ U> IF 0 EXIT THEN
    _RTAPT-SD-CHUNK @ _RTAPT-SD-LIMITS @ _RTAPT-L.SAMPLES-APPEND @ U> IF 0 EXIT THEN
    _RTAPT-SD-COUNT @ _RTAPT-SD-CHUNK @ MIN _RTAPT-SD-STRIDE @ * 40 +
        _RTAPT-SD-LIMITS @ _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF 0 EXIT THEN
    _RTAPT-SD-NEXT-RET @ _RTAPT-UPDATE-ENVELOPE-FRAME-BYTES _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-SD-LIMITS @ _RTAPT-L.UPDATE-BYTES @ U> IF 0 EXIT THEN
    _RTAPT-SD-O @ _RTAPT-O.PENDING-SERIES @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-SD-NEXT-SERIES ! _RTAPT-SD-O @ _RTAPT-O.SERIES @ U> IF 0 EXIT THEN
    _RTAPT-SD-O @ _RTAPT-O.PENDING-SAMPLES @ _RTAPT-SD-CAPACITY @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-SD-NEXT-SLOTS ! _RTAPT-SD-O @ _RTAPT-O.SAMPLES @ U> IF 0 EXIT THEN
    -1 ;

: _RTAPT-SERIES-CAPTURE-OP ( kind copy-u backlink -- )
    _RTAPT-SD-P @ _RTAPT-P.REGION-OP !
    DUP _RTAPT-SD-P @ _RTAPT-P.COPY-U !
    _RTAPT-SD-P @ RTAPT-OP-SIZE + >R
    SWAP _RTAPT-SD-P @ _RTAPT-P.KIND !
    _RTAPT-SD-COPY @ _RTAPT-SD-E @ _RTAPT-E.COPY-A @ -
        _RTAPT-SD-P @ _RTAPT-P.COPY-OFF !
    _RTAPT-SD-O @ _RTAPT-SD-E @ _RTAPT-OWNER-SLOT
        _RTAPT-SD-P @ _RTAPT-P.OWNER-SLOT !
    _RTAPT-SD-OWNER @ _RTAPT-SD-COPY @ !
    _RTAPT-SD-GEN @ _RTAPT-SD-COPY @ 8 + !
    _RTAPT-SD-ID @ _RTAPT-SD-COPY @ 16 + !
    _RTAPT-SD-COPY +! R> _RTAPT-SD-P ! ;

: _RTAPT-SERIES-CAPTURE ( -- status )
    _RTAPT-SD-E @ _RTAPT-E.OP-COUNT @ DUP 1+ _RTAPT-SD-LINK !
        _RTAPT-SD-E @ _RTAPT-OP-NTH DUP _RTAPT-SD-P ! _RTAPT-SD-DIRTY-P !
    _RTAPT-SD-OPS @ RTAPT-OP-SIZE * DUP _RTAPT-SD-DIRTY-P-U !
        _RTAPT-SD-P @ SWAP 0 FILL
    _RTAPT-SD-E @ _RTAPT-E.COPY-A @ _RTAPT-SD-E @ _RTAPT-E.COPY-USED @ +
        DUP _RTAPT-SD-COPY ! _RTAPT-SD-DIRTY-COPY !
    _RTAPT-SD-COPY-U @ DUP _RTAPT-SD-DIRTY-COPY-U !
        _RTAPT-SD-COPY @ SWAP 0 FILL
    _RTAPT-SD-CAPACITY @ _RTAPT-SD-COPY @ 24 + !
    _RTAPT-SD-MODE @ _RTAPT-SD-COPY @ 32 + !
    _RTAPT-SD-INTERVAL @ _RTAPT-SD-COPY @ 40 + !
    _RTAPT-OP-SERIES-DEFINE 48 0 _RTAPT-SERIES-CAPTURE-OP
    0 _RTAPT-SD-OFF !
    _RTAPT-SD-CHUNKS @ 0 ?DO
        _RTAPT-SD-COUNT @ _RTAPT-SD-OFF @ - _RTAPT-SD-CHUNK @ MIN _RTAPT-SD-TAKE !
        _RTAPT-SD-MODE @ _RTAPT-SD-COPY @ 24 + !
        _RTAPT-SD-MODE @ IF
            _RTAPT-SD-FIRST @ _RTAPT-SD-OFF @ _RTAPT-SD-INTERVAL @ * +
        ELSE 0 THEN _RTAPT-SD-COPY @ 32 + !
        _RTAPT-SD-TAKE @ _RTAPT-SD-COPY @ 40 + !
        _RTAPT-SD-A @ _RTAPT-SD-OFF @ _RTAPT-SD-STRIDE @ * +
            _RTAPT-SD-COPY @ 48 + _RTAPT-SD-TAKE @ _RTAPT-SD-STRIDE @ * MOVE
        I 0= IF _RTAPT-OP-SERIES-REPLACE ELSE _RTAPT-OP-SERIES-APPEND THEN
        _RTAPT-SD-TAKE @ _RTAPT-SD-STRIDE @ * 48 + _RTAPT-SD-LINK @
            _RTAPT-SERIES-CAPTURE-OP
        _RTAPT-SD-TAKE @ _RTAPT-SD-OFF +!
    LOOP
    _RTAPT-SD-NEXT-SERIES @ _RTAPT-SD-O @ _RTAPT-O.PENDING-SERIES !
    _RTAPT-SD-NEXT-SLOTS @ _RTAPT-SD-O @ _RTAPT-O.PENDING-SAMPLES !
    _RTAPT-SD-ID @ _RTAPT-SD-O @ _RTAPT-O.PENDING-SERIES-HIGH !
    _RTAPT-SD-NEXT-COPY @ _RTAPT-SD-E @ _RTAPT-E.COPY-USED !
    _RTAPT-SD-NEXT-RET @ _RTAPT-SD-E @ _RTAPT-E.RET-BYTES !
    _RTAPT-SD-NEXT-OPS @ _RTAPT-SD-E @ _RTAPT-E.OP-COUNT !
    0 _RTAPT-SD-DIRTY-P ! 0 _RTAPT-SD-DIRTY-COPY !
    RTAPT-S-OK DUP _RTAPT-SD-E @ _RTAPT-E.LAST-STATUS ! ;

: _RTAPT-SERIES-DEFINE-BODY ( -- status )
    _RTAPT-SD-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SERIES-FIELDS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SD-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-SD-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <> IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-SD-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SD-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SD-E @ _RTAPT-E.LIMITS DUP RTAPT-LIMITS-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF RTAPT-S-UNSUPPORTED EXIT THEN
    _RTAPT-SD-OWNER @ _RTAPT-SD-GEN @ _RTAPT-SD-E @ _RTAPT-OWNER-FIND
        DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN
        DUP _RTAPT-SD-O ! _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-SD-ID @ _RTAPT-SD-O @ _RTAPT-O.SERIES-HIGH @ U> 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SD-ID @ _RTAPT-SD-O @ _RTAPT-O.PENDING-SERIES-HIGH @ U> 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SERIES-BUDGET? 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-SERIES-ORDERED? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-SERIES-CAPTURE ;

: _RTAPT-SERIES-SCRUB ( status -- status )
    _RTAPT-SD-DIRTY-P @ ?DUP IF _RTAPT-SD-DIRTY-P-U @ 0 FILL THEN
    _RTAPT-SD-DIRTY-COPY @ ?DUP IF _RTAPT-SD-DIRTY-COPY-U @ 0 FILL THEN
    0 _RTAPT-SD-I !
    0 _RTAPT-SD-E !
    0 _RTAPT-SD-O !
    0 _RTAPT-SD-P !
    0 _RTAPT-SD-COPY !
    0 _RTAPT-SD-OWNER !
    0 _RTAPT-SD-GEN !
    0 _RTAPT-SD-ID !
    0 _RTAPT-SD-CAPACITY !
    0 _RTAPT-SD-MODE !
    0 _RTAPT-SD-INTERVAL !
    0 _RTAPT-SD-FIRST !
    0 _RTAPT-SD-A !
    0 _RTAPT-SD-U !
    0 _RTAPT-SD-CHUNK !
    0 _RTAPT-SD-STRIDE !
    0 _RTAPT-SD-COUNT !
    0 _RTAPT-SD-CHUNKS !
    0 _RTAPT-SD-OPS !
    0 _RTAPT-SD-COPY-U !
    0 _RTAPT-SD-RET-U !
    0 _RTAPT-SD-NEXT-COPY !
    0 _RTAPT-SD-NEXT-RET !
    0 _RTAPT-SD-NEXT-OPS !
    0 _RTAPT-SD-NEXT-SERIES !
    0 _RTAPT-SD-NEXT-SLOTS !
    0 _RTAPT-SD-INDEX !
    0 _RTAPT-SD-TAKE !
    0 _RTAPT-SD-OFF !
    0 _RTAPT-SD-LINK !
    0 _RTAPT-SD-LIMITS !
    0 _RTAPT-SD-DIRTY-P !
    0 _RTAPT-SD-DIRTY-P-U !
    0 _RTAPT-SD-DIRTY-COPY !
    0 _RTAPT-SD-DIRTY-COPY-U !
    0 _RTAPT-SD-LAST !
    0 _RTAPT-SD-SCAN-P !
    0 _RTAPT-SD-SCAN-COPY ! ;

: RTAPT-SERIES-DEFINE ( series engine -- status )
    2DUP _RTAPT-SERIES-AUTHORITY? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-SD-E ! _RTAPT-SD-I ! _RTAPT-SERIES-LOAD
    ['] _RTAPT-SERIES-DEFINE-BODY CATCH ?DUP IF DROP RTAPT-S-INVALID THEN
    _RTAPT-SERIES-SCRUB ;

VARIABLE _RTAPT-RS-E
VARIABLE _RTAPT-RS-DISPOSITION

: RTAPT-RICH-SEAL  ( disposition engine -- status )
    _RTAPT-RS-E ! _RTAPT-RS-DISPOSITION !
    \ SEAL freezes only the loop-free descriptor.  Appenders validated every
    \ admitted operation; the sole exhaustive caller-mutation audit runs in
    \ CELL-COMMIT immediately before serialization.
    _RTAPT-RS-E @ _RTAPT-CAPTURE-READY? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RS-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RS-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CAPTURING <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RS-E @ _RTAPT-E.RET-MODE @ _RTAPT-RS-DISPOSITION @
        _RTAPT-MODE-DISPOSITION? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RS-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA =
    _RTAPT-RS-E @ _RTAPT-E.OP-COUNT @ 0= AND IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RS-DISPOSITION @ _RTAPT-RS-E @ _RTAPT-E.DISPOSITION !
    RTAPT-UPDATE-SEALED _RTAPT-RS-E @ _RTAPT-E.UPDATE-STATE !
    RTAPT-S-OK DUP _RTAPT-RS-E @ _RTAPT-E.LAST-STATUS ! ;

: RTAPT-RICH-CANCEL  ( engine -- status )
    DUP _RTAPT-ENGINE-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ DUP RTAPT-UPDATE-IDLE = IF
        DROP RTAPT-S-OK DUP ROT _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    DUP RTAPT-UPDATE-CAPTURING = SWAP RTAPT-UPDATE-SEALED = OR 0= IF
        DROP RTAPT-S-BUSY EXIT
    THEN
    DUP _RTAPT-CANDIDATE-DISCARD
    RTAPT-S-OK DUP ROT _RTAPT-E.LAST-STATUS ! ;

VARIABLE _RTAPT-PF-E
VARIABLE _RTAPT-PF-COLS
VARIABLE _RTAPT-PF-ROWS
VARIABLE _RTAPT-PF-O
VARIABLE _RTAPT-PF-P
VARIABLE _RTAPT-PF-COPY
VARIABLE _RTAPT-PF-COPY-U
VARIABLE _RTAPT-PF-RCOUNT
VARIABLE _RTAPT-PF-OCOUNT
VARIABLE _RTAPT-PF-UTF8
VARIABLE _RTAPT-PF-TOTAL
VARIABLE _RTAPT-PF-RHIGH
VARIABLE _RTAPT-PF-OHIGH
VARIABLE _RTAPT-PF-CCOUNT
VARIABLE _RTAPT-PF-CHIGH
VARIABLE _RTAPT-PF-CONTENT-ITEMS
VARIABLE _RTAPT-PF-CPHASE
VARIABLE _RTAPT-PF-CBAR-COUNT
VARIABLE _RTAPT-PF-CROOT-ID
VARIABLE _RTAPT-PF-CMENU-FIRST
VARIABLE _RTAPT-PF-CMENU-LAST
VARIABLE _RTAPT-PF-CPARENT
VARIABLE _RTAPT-PF-CORDER
VARIABLE _RTAPT-PF-COPEN-MENU
VARIABLE _RTAPT-PF-CSELECTED-ROOT-CHILD
VARIABLE _RTAPT-PF-CSELECTED-ITEM-PARENT

VARIABLE _RTAPT-PRR-I
VARIABLE _RTAPT-PRR-E
VARIABLE _RTAPT-PRR-P
VARIABLE _RTAPT-PRR-REGION
VARIABLE _RTAPT-PRR-SOURCE
VARIABLE _RTAPT-PRR-OWNER
VARIABLE _RTAPT-PRR-GENERATION
VARIABLE _RTAPT-PRR-REGION-ID

: _RTAPT-REGION-BACKLINK-FINISH  ( flag -- flag )
    0 _RTAPT-PRR-I ! 0 _RTAPT-PRR-E ! 0 _RTAPT-PRR-P !
    0 _RTAPT-PRR-REGION ! 0 _RTAPT-PRR-SOURCE !
    0 _RTAPT-PRR-OWNER ! 0 _RTAPT-PRR-GENERATION !
    0 _RTAPT-PRR-REGION-ID ! ;

\ Prove an exact sparse REGION_DEFINE dependency through the captured
\ index-plus-one backlink.  No prefix search is needed, and arbitrary owner
\ interleaving remains legal.
: _RTAPT-REGION-BACKLINK-VALUES?
  ( index owner generation region op-record engine -- flag )
    _RTAPT-PRR-E ! _RTAPT-PRR-P !
    _RTAPT-PRR-REGION-ID ! _RTAPT-PRR-GENERATION !
    _RTAPT-PRR-OWNER ! _RTAPT-PRR-I !
    _RTAPT-PRR-P @ _RTAPT-P.REGION-OP @ DUP 0= IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    1- DUP _RTAPT-PRR-I @ U< 0= IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    _RTAPT-PRR-E @ _RTAPT-OP-NTH DUP _RTAPT-PRR-REGION !
    DUP _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE <> IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    DUP _RTAPT-P.OWNER-SLOT @
        _RTAPT-PRR-P @ _RTAPT-P.OWNER-SLOT @ <> IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    DUP _RTAPT-P.COPY-U @ _RTAPT-REGION-DEFINE-COPY-SIZE <> IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    _RTAPT-P.COPY-OFF @ DUP 7 AND IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    _RTAPT-REGION-DEFINE-COPY-SIZE _RTAPT-UADD? 0= IF
        DROP 0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    _RTAPT-PRR-E @ _RTAPT-E.COPY-USED @ U> IF
        0 _RTAPT-REGION-BACKLINK-FINISH EXIT
    THEN
    _RTAPT-PRR-REGION @ _RTAPT-P.COPY-OFF @
        _RTAPT-PRR-E @ _RTAPT-E.COPY-A @ + _RTAPT-PRR-REGION !
    _RTAPT-PRR-REGION @ _RTAPT-RD.OWNER @
        _RTAPT-PRR-OWNER @ =
    _RTAPT-PRR-REGION @ _RTAPT-RD.GENERATION @
        _RTAPT-PRR-GENERATION @ = AND
    _RTAPT-PRR-REGION @ _RTAPT-RD.REGION @
        _RTAPT-PRR-REGION-ID @ = AND
    _RTAPT-REGION-BACKLINK-FINISH ;

: _RTAPT-REGION-BACKLINK?  ( index glyph-copy op-record engine -- flag )
    _RTAPT-PRR-E ! _RTAPT-PRR-P ! _RTAPT-PRR-SOURCE ! _RTAPT-PRR-I !
    _RTAPT-PRR-I @
    _RTAPT-PRR-SOURCE @ _RTAPT-LD.OWNER @
    _RTAPT-PRR-SOURCE @ _RTAPT-LD.GENERATION @
    _RTAPT-PRR-SOURCE @ _RTAPT-LD.REGION @
    _RTAPT-PRR-P @ _RTAPT-PRR-E @ _RTAPT-REGION-BACKLINK-VALUES? ;

: _RTAPT-INSTRUMENT-REGION-BACKLINK?
  ( index instrument-copy op-record engine -- flag )
    _RTAPT-PRR-E ! _RTAPT-PRR-P ! _RTAPT-PRR-SOURCE ! _RTAPT-PRR-I !
    _RTAPT-PRR-I @
    _RTAPT-PRR-SOURCE @ _RTAPT-INSTRUMENT.OWNER @
    _RTAPT-PRR-SOURCE @ _RTAPT-INSTRUMENT.GENERATION @
    _RTAPT-PRR-SOURCE @ _RTAPT-INSTRUMENT.REGION @
    _RTAPT-PRR-P @ _RTAPT-PRR-E @ _RTAPT-REGION-BACKLINK-VALUES? ;

: _RTAPT-STATIC-REGION-BACKLINK?
  ( index static-copy op-record engine -- flag )
    _RTAPT-PRR-E ! _RTAPT-PRR-P ! _RTAPT-PRR-SOURCE ! _RTAPT-PRR-I !
    _RTAPT-PRR-I @
    _RTAPT-PRR-SOURCE @ _RTAPT-STATIC.OWNER @
    _RTAPT-PRR-SOURCE @ _RTAPT-STATIC.GENERATION @
    _RTAPT-PRR-SOURCE @ _RTAPT-STATIC.REGION @
    _RTAPT-PRR-P @ _RTAPT-PRR-E @ _RTAPT-REGION-BACKLINK-VALUES? ;

: _RTAPT-REGION-COPY-SHAPE?  ( copy cols rows -- flag )
    _RTAPT-PF-ROWS ! _RTAPT-PF-COLS ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY @ _RTAPT-RD.OWNER @ 0=
    _RTAPT-PF-COPY @ _RTAPT-RD.GENERATION @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-RD.REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-RD.Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-RD.X @
    _RTAPT-PF-COPY @ _RTAPT-RD.Y @
    _RTAPT-PF-COPY @ _RTAPT-RD.COLS @
    _RTAPT-PF-COPY @ _RTAPT-RD.ROWS @
    _RTAPT-PF-COPY @ _RTAPT-RD.CLIP-X @
    _RTAPT-PF-COPY @ _RTAPT-RD.CLIP-Y @
    _RTAPT-PF-COPY @ _RTAPT-RD.CLIP-COLS @
    _RTAPT-PF-COPY @ _RTAPT-RD.CLIP-ROWS @
    _RTAPT-PF-COPY @ _RTAPT-RD.FLAGS @
    _RTAPT-PF-COLS @ _RTAPT-PF-ROWS @ _RTAPT-REGION-GEOMETRY? ;

: _RTAPT-WIRE-BOOL?  ( value -- flag )
    DUP 0= SWAP 1 = OR ;

: _RTAPT-GLYPH-RUN-COPY-SHAPE?  ( copy copy-u -- flag )
    _RTAPT-PF-COPY-U ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY-U @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED U< IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.TEXT-U @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.TEXT-U @
        _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U @ <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-BV-RAW-U @ +
    _RTAPT-PF-COPY-U @ _RTAPT-BV-RAW-U @ -
        _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.OWNER @ 0=
    _RTAPT-PF-COPY @ _RTAPT-LD.GENERATION @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-LD.OBJECT @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-LD.REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.PARENT @ IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.X @ _RTAPT-I32? 0=
    _RTAPT-PF-COPY @ _RTAPT-LD.Y @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.COLS @ DUP 0=
        SWAP _RTAPT-U32? 0= OR
    _RTAPT-PF-COPY @ _RTAPT-LD.ROWS @ DUP 0=
        SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.X @
    _RTAPT-PF-COPY @ _RTAPT-LD.COLS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTAPT-PF-COPY @ _RTAPT-LD.Y @
    _RTAPT-PF-COPY @ _RTAPT-LD.ROWS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTAPT-PF-COPY @ _RTAPT-LD.Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.VISIBLE @ _RTAPT-WIRE-BOOL? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.FG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.BG-RGBA @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.ATTRS @
        _RTAPT-GLYPH-RUN-ATTRS? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.TEXT
    _RTAPT-PF-COPY @ _RTAPT-LD.TEXT-U @ _RTAPT-GLYPH-RUN-UTF8? ;

: _RTAPT-PANE-COPY-SHAPE? ( copy bytes -- flag )
    2DUP _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    DUP RTAPT-PANE-SIZE U< IF 2DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY @ _RTAPT-PANE-SCALARS? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-PF-COPY-U @ _RTAPT-PANE-COPY-FRAME? 0= IF DROP 0 EXIT THEN
        _RTAPT-BV-FRAME !
    _RTAPT-PF-COPY @ _RTAPT-PANE.TITLE-U @ RTAPT-PANE-SIZE + _RTAPT-BV-RAW-U !
    _RTAPT-PF-COPY @ _RTAPT-BV-RAW-U @ +
        _RTAPT-PF-COPY-U @ _RTAPT-BV-RAW-U @ - _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-PANE.TITLE-U @ IF
        _RTAPT-PF-COPY @ RTAPT-PANE-SIZE +
        _RTAPT-PF-COPY @ _RTAPT-PANE.TITLE-U @ _RTAPT-STATIC-TEXT? EXIT
    THEN -1 ;

: _RTAPT-STATIC-COPY-SHAPE? ( copy copy-u -- flag )
    2DUP _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    DUP RTAPT-STATIC-SIZE U< IF 2DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY @ _RTAPT-STATIC-SCALARS? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-A @
    _RTAPT-PF-COPY @ _RTAPT-STATIC.VALUE-A @ OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-U @
    _RTAPT-PF-COPY @ _RTAPT-STATIC.VALUE-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN DUP _RTAPT-BV-TEXT-U !
    RTAPT-STATIC-SIZE _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U @ <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-BV-RAW-U @ +
    _RTAPT-PF-COPY-U @ _RTAPT-BV-RAW-U @ -
        _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-U @ IF
        _RTAPT-PF-COPY @ RTAPT-STATIC-SIZE +
        _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-U @
            _RTAPT-STATIC-TEXT? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.VALUE-U @ IF
        _RTAPT-PF-COPY @ RTAPT-STATIC-SIZE +
        _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-U @ +
        _RTAPT-PF-COPY @ _RTAPT-STATIC.VALUE-U @
            _RTAPT-STATIC-TEXT? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.KIND @
    DUP RTAPT-STATIC-SCROLLBAR = IF
        DROP _RTAPT-SCROLLBAR-FRAME-BYTES _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    RTAPT-STATIC-DIVIDER = IF
        _RTAPT-DIVIDER-FRAME-BYTES _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-BV-TEXT-U @ _RTAPT-STATIC-FRAME-FIXED
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-BV-FRAME ! -1 ;

: _RTAPT-IMAGE-COPY-SHAPE? ( copy copy-u -- flag )
    2DUP _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    RTAPT-IMAGE-SIZE <> IF DROP 0 EXIT THEN
    _RTAPT-IMAGE-SCALARS? 0= IF 0 EXIT THEN
    _RTAPT-IMAGE-FRAME-BYTES _RTAPT-BV-FRAME ! -1 ;

\ Every coordinate of a POLYLINE copy's points is a UNORM32.
: _RTAPT-POINTS-U32?  ( a u -- flag )
    3 RSHIFT 0 ?DO
        DUP I 8 * + @ _RTAPT-U32? 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP DROP -1 ;

: _RTAPT-INSTRUMENT-COPY-SHAPE?  ( copy copy-u -- flag )
    _RTAPT-PF-COPY-U ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY-U @ _RTAPT-INSTRUMENT-COPY-FIXED U< IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ _RTAPT-U32? 0=
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @
        _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
        _RTAPT-INSTRUMENT-COPY-FIXED _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U @ <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-BV-RAW-U @ +
    _RTAPT-PF-COPY-U @ _RTAPT-BV-RAW-U @ -
        _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-A @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ROOT-HEIGHT @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ROOT-WIDTH @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.RESERVED @ OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OWNER @ 0=
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.GENERATION @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.PARENT @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @ = IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VISIBLE @
        _RTAPT-WIRE-BOOL? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ROW @ _RTAPT-I32? 0=
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.COL @ _RTAPT-I32? 0= OR IF
        0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.HEIGHT @ DUP 0=
    SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.WIDTH @ DUP 0=
    SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ROW @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.HEIGHT @
        _RTAPT-LPF-SADD? 0= IF DROP 0 EXIT THEN DROP
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.COL @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.WIDTH @
        _RTAPT-LPF-SADD? 0= IF DROP 0 EXIT THEN DROP
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-U32? 0=
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.COLOR-B @
        _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-IDC.UNIT
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-POINTS-U32?
    ELSE _RTAPT-CONTROL-TEXT? THEN 0= IF 0 EXIT THEN

    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-WAVEFORM = IF
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @ 1 INVERT AND IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @ < IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ > IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 EXIT THEN
        152 _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-PLOT = IF
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
            RTAPT-PLOT-FILL RTAPT-PLOT-POINTS OR INVERT AND IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 EXIT THEN
        _RTAPT-PLOT-FRAME-BYTES _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @ IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @ DUP 0=
            SWAP _RTAPT-U32? 0= OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
            RTAPT-POLYLINE-CLOSED INVERT AND IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.COLOR-B @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
            _RTAPT-POLYLINE-FRAME? 0= IF 0 EXIT THEN
        _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-READOUT = IF
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
            _RTAPT-READOUT-FORMATTED-BYTES? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ <> IF
            0 EXIT
        THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
            _RTAPT-READOUT-FRAME-FIXED _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-METER = IF
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @ DUP
            RTAPT-METER-HORIZONTAL =
        SWAP RTAPT-METER-VERTICAL = OR 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
            RTAPT-METER-SHOW-VALUE INVERT AND IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ >= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @ < IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.VALUE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ > IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF
            0 EXIT
        THEN
        _RTAPT-METER-FRAME-BYTES _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-STATUS <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MODE @ DUP
        RTAPT-STATUS-CIRCLE U<
    SWAP RTAPT-STATUS-DIAMOND U> OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MINIMUM @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SCALE @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ OR
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @ OR IF 0 EXIT THEN
    _RTAPT-STATUS-FRAME-BYTES _RTAPT-BV-FRAME ! -1 ;

: _RTAPT-CONTROL-COPY-ROOT-BOUNDS?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-CD.X @ _RTAPT-I32? 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.Y @ _RTAPT-I32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.COLS @ DUP 0=
        SWAP _RTAPT-U32? 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ DUP 0=
        SWAP _RTAPT-U32? 0= OR OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.X @
    _RTAPT-PF-COPY @ _RTAPT-CD.COLS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP
    _RTAPT-PF-COPY @ _RTAPT-CD.Y @
    _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ _RTAPT-LPF-SADD? 0= IF
        DROP 0 EXIT
    THEN DROP -1 ;

: _RTAPT-CONTROL-COPY-DESCENDANT?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ 0<>
    _RTAPT-PF-COPY @ _RTAPT-CD.Z @ 0= AND
    _RTAPT-PF-COPY @ _RTAPT-CD.X @
    _RTAPT-PF-COPY @ _RTAPT-CD.Y @ OR
    _RTAPT-PF-COPY @ _RTAPT-CD.COLS @ OR
    _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ OR 0= AND ;

: _RTAPT-CONTROL-COPY-KIND-SHAPE?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-DIALOG = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
            RTAPT-CONTROL-F-VISIBLE INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    \ The header check has proved an item view's exact ITM1 length, and the
    \ content check a document's exact DOC1 length.
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ DUP RTAPT-CONTROL-ITEM-VIEW =
    SWAP RTAPT-CONTROL-DOCUMENT = OR IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-FIELDS @ IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @
        _RTAPT-CONTROL-TEXT-COLLECTION-KIND? IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-U @ 72 U< IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-RUNS @
            _RTAPT-STX1-BYTES? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-U @ <> IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0B INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-U @
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @ OR
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @ OR
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-RUNS @ OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TASKBAR = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ OR _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ DUP 1 < SWAP 8 > OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x03 INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TASK =
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-LAUNCHER = OR IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ 0= _RTAPT-PF-COPY @ _RTAPT-CD.Z @ 0<> OR
        _RTAPT-PF-COPY @ _RTAPT-CD.Y @ 0<> OR _RTAPT-PF-COPY @ _RTAPT-CD.X @ 0< OR
        _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ DUP 1 < SWAP 8 > OR OR _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ 0= OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TASK = IF
            _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x2B INVERT AND IF 0 EXIT THEN
            _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-SELECTED AND
            _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-MINIMIZED AND 0<> AND IF 0 EXIT THEN
        ELSE _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x03 INVERT AND IF 0 EXIT THEN THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN

    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TABSET = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR
            INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-MENUBAR = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ OR
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR
            INVERT AND IF 0 EXIT THEN
        _RTAPT-CONTROL-COPY-ROOT-BOUNDS? EXIT
    THEN
    _RTAPT-CONTROL-COPY-DESCENDANT? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-MENU = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ 0=
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ 0<> OR IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0F INVERT AND 0= EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-ITEM = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x1B INVERT AND 0= EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TAB = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ 0x0B INVERT AND 0= EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
        RTAPT-CONTROL-F-VISIBLE INVERT AND 0= ;

: _RTAPT-CONTROL-COPY-SHAPE?  ( copy copy-u -- flag )
    2DUP _RTAPT-SPAN? 0= IF 2DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U ! _RTAPT-PF-COPY !
    _RTAPT-PF-COPY-U @ _RTAPT-CONTROL-COPY-FIXED U< IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ _RTAPT-U32? 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-U32? 0= OR IF
        0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-U @ _RTAPT-U32? 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @ _RTAPT-U32? 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-U32? 0= OR IF
        0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CONTROL-CONTENT-META? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-U @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTAPT-BV-TEXT-U !
    _RTAPT-CONTROL-COPY-FIXED _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY-U @ <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-BV-RAW-U @ +
    _RTAPT-PF-COPY-U @ _RTAPT-BV-RAW-U @ -
        _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CONTROL-COPY-CONTENT-HEADER? 0= IF
        0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.OWNER @ 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.GENERATION @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.REGION @ 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ _RTAPT-CONTROL-KIND? 0= IF
        0 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ _RTAPT-U16? 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
        _RTAPT-CONTROL-F-MASK INVERT AND 0<> OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.Z @ _RTAPT-I32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-U32? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.X @ _RTAPT-I32? 0=
    _RTAPT-PF-COPY @ _RTAPT-CD.Y @ _RTAPT-I32? 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.COLS @ _RTAPT-U32? 0= OR
    _RTAPT-PF-COPY @ _RTAPT-CD.ROWS @ _RTAPT-U32? 0= OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
        RTAPT-CONTROL-F-OPEN RTAPT-CONTROL-F-SELECTED OR AND IF
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @
            RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR AND
        RTAPT-CONTROL-F-VISIBLE RTAPT-CONTROL-F-ENABLED OR <> IF
            0 EXIT
        THEN
    THEN
    _RTAPT-CONTROL-COPY-KIND-SHAPE? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-FIELD = IF
        _RTAPT-PF-COPY @ _RTAPT-CONTROL-COPY-FIELD? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-DIALOG = IF
        _RTAPT-PF-COPY @ _RTAPT-CONTROL-COPY-DIALOG? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-BUTTON = IF
        _RTAPT-PF-COPY @ _RTAPT-CONTROL-COPY-BUTTON? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ DUP _RTAPT-CONTROL-TASKBAR-KIND?
        SWAP RTAPT-CONTROL-BUTTON = OR IF
        _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ ?DUP IF
            _RTAPT-PF-COPY @ _RTAPT-CD.TEXT SWAP FDC1-TEXT? 0= IF 0 EXIT THEN
        THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ ?DUP IF
            _RTAPT-PF-COPY @ _RTAPT-CD.TEXT _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ +
            SWAP FDC1-TEXT? 0= IF 0 EXIT THEN
        THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.TEXT
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
        _RTAPT-CONTROL-TEXT? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.TEXT
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @ +
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-CONTROL-TEXT? ;

\ The DEFINE graph is proven in one capture-order pass.  Complete menu forests
\ may repeat, with each new bar resetting the current MENU interval.  Global
\ contiguous IDs still make parent checks independent of a caller-bank rescan.
: _RTAPT-PF-CONTROL-NEXT-ID?  ( -- flag )
    _RTAPT-PF-CCOUNT @ 0= IF
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ DUP
        _RTAPT-PF-CHIGH @ U> 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-CHIGH ! -1 EXIT
    THEN
    _RTAPT-PF-CHIGH @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ <> IF DROP 0 EXIT THEN
    _RTAPT-PF-CHIGH ! -1 ;

: _RTAPT-PF-CONTROL-MENU?  ( -- flag )
    _RTAPT-PF-CPHASE @ DUP _RTAPT-PF-CONTROL-PHASE-BAR =
    SWAP _RTAPT-PF-CONTROL-PHASE-MENU = OR 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CROOT-ID @ <>
        IF 0 EXIT THEN
    _RTAPT-PF-CPHASE @ _RTAPT-PF-CONTROL-PHASE-BAR = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PF-CMENU-FIRST !
    ELSE
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER @ U> 0=
            IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PF-CMENU-LAST !
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CPARENT !
    _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER !
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-OPEN AND IF
        _RTAPT-PF-COPEN-MENU @ IF 0 EXIT THEN
        -1 _RTAPT-PF-COPEN-MENU !
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-SELECTED AND IF
        _RTAPT-PF-CSELECTED-ROOT-CHILD @ IF 0 EXIT THEN
        -1 _RTAPT-PF-CSELECTED-ROOT-CHILD !
    THEN
    _RTAPT-PF-CONTROL-PHASE-MENU _RTAPT-PF-CPHASE ! -1 ;

: _RTAPT-PF-CONTROL-ITEM?  ( -- flag )
    _RTAPT-PF-CPHASE @ DUP _RTAPT-PF-CONTROL-PHASE-MENU =
    SWAP _RTAPT-PF-CONTROL-PHASE-ITEM = OR 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-CMENU-FIRST @ U< IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
        _RTAPT-PF-CMENU-LAST @ U> IF 0 EXIT THEN
    _RTAPT-PF-CPHASE @ _RTAPT-PF-CONTROL-PHASE-ITEM = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CPARENT @ U<
            IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CPARENT @ = IF
            _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER @ U> 0=
                IF 0 EXIT THEN
        THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-ITEM =
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-SELECTED AND 0<> AND IF
        _RTAPT-PF-CSELECTED-ITEM-PARENT @
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ = IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @
            _RTAPT-PF-CSELECTED-ITEM-PARENT !
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CPARENT !
    _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER !
    _RTAPT-PF-CONTROL-PHASE-ITEM _RTAPT-PF-CPHASE ! -1 ;

: _RTAPT-PF-CONTROL-ROOT-START  ( phase -- flag )
    _RTAPT-PF-CPHASE !
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PF-CROOT-ID !
    0 _RTAPT-PF-CMENU-FIRST ! 0 _RTAPT-PF-CMENU-LAST !
    0 _RTAPT-PF-CPARENT ! 0 _RTAPT-PF-CORDER !
    0 _RTAPT-PF-COPEN-MENU !
    0 _RTAPT-PF-CSELECTED-ROOT-CHILD !
    0 _RTAPT-PF-CSELECTED-ITEM-PARENT !
    -1 ;

: _RTAPT-PF-CONTROL-TAB?  ( -- flag )
    _RTAPT-PF-CPHASE @ DUP _RTAPT-PF-CONTROL-PHASE-TABSET =
    SWAP _RTAPT-PF-CONTROL-PHASE-TAB = OR 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-CROOT-ID @ <>
        IF 0 EXIT THEN
    _RTAPT-PF-CPHASE @ _RTAPT-PF-CONTROL-PHASE-TAB = IF
        _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER @ U> 0=
            IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ RTAPT-CONTROL-F-SELECTED AND IF
        _RTAPT-PF-CSELECTED-ROOT-CHILD @ IF 0 EXIT THEN
        -1 _RTAPT-PF-CSELECTED-ROOT-CHILD !
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @ _RTAPT-PF-CORDER !
    _RTAPT-PF-CONTROL-PHASE-TAB _RTAPT-PF-CPHASE ! -1 ;

: _RTAPT-PF-CONTROL-DEFINE-GRAPH?  ( -- flag )
    _RTAPT-PF-CONTROL-NEXT-ID? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ _RTAPT-CONTROL-TASKBAR-KIND? IF
        _RTAPT-PF-CONTROL-PHASE-COLLECTION _RTAPT-PF-CONTROL-ROOT-START EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ DUP RTAPT-CONTROL-FIELD =
        SWAP _RTAPT-DIALOG-KIND? OR IF
        _RTAPT-PF-CONTROL-PHASE-COLLECTION _RTAPT-PF-CONTROL-ROOT-START EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @
        _RTAPT-CONTROL-CONTENT-ROOT-KIND? IF
        \ A standalone collection preserves the already-proved menu forest,
        \ but closes its parent interval.  Only a later MENUBAR may reopen a
        \ menu phase; no MENU or ITEM can attach across this root barrier.
        _RTAPT-PF-CONTROL-PHASE-COLLECTION
            _RTAPT-PF-CONTROL-ROOT-START EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TABSET = IF
        _RTAPT-PF-CONTROL-PHASE-TABSET
            _RTAPT-PF-CONTROL-ROOT-START EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-TAB = IF
        _RTAPT-PF-CONTROL-TAB? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-MENUBAR = IF
        _RTAPT-PF-CBAR-COUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-CBAR-COUNT !
        _RTAPT-PF-CONTROL-PHASE-BAR
            _RTAPT-PF-CONTROL-ROOT-START EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ RTAPT-CONTROL-MENU = IF
        _RTAPT-PF-CONTROL-MENU? EXIT
    THEN
    _RTAPT-PF-CONTROL-ITEM? ;

VARIABLE _RTAPT-PA-E
VARIABLE _RTAPT-PA-COLS
VARIABLE _RTAPT-PA-ROWS
VARIABLE _RTAPT-PA-NONDEFINITIONS
VARIABLE _RTAPT-PA-I
VARIABLE _RTAPT-PA-LEDGER
VARIABLE _RTAPT-PA-PRIOR-P
VARIABLE _RTAPT-PA-PRIOR-COPY
VARIABLE _RTAPT-PA-NEW-UTF8

: _RTAPT-PUBLICATION-OWNERS-INIT  ( -- )
    -1 _RTAPT-AUDIT-SCRATCH-DIRTY !
    _RTAPT-PA-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OWNER-NTH
        _RTAPT-OWNER-AUDIT-CLEAR
        I _RTAPT-PA-E @ _RTAPT-OWNER-NTH DUP _RTAPT-O.STATE @
            RTAPT-OWNER-ST-FREE <> IF
            DUP _RTAPT-O.REGION-HIGH @ OVER _RTAPT-O.A-RHIGH !
            DUP _RTAPT-O.OBJECT-HIGH @ OVER _RTAPT-O.A-OHIGH !
            DUP _RTAPT-O.CONTROL-HIGH @ OVER _RTAPT-O.A-CHIGH !
            DUP _RTAPT-O.SERIES-HIGH @ OVER _RTAPT-O.A-SERIES-HIGH !
            DUP _RTAPT-CONTROL-TARGETS? IF
                DUP _RTAPT-O.ACTIVE-UTF8 @ OVER _RTAPT-O.A-UTF8 !
                DUP _RTAPT-O.ACTIVE-CONTENT-ITEMS @
                    OVER _RTAPT-O.A-CONTENT-ITEMS !
            THEN
        THEN
        DROP
    LOOP ;

: _RTAPT-PUBLICATION-OWNER-LOAD  ( owner-record -- )
    DUP _RTAPT-PF-O !
    DUP _RTAPT-O.A-RCOUNT @ _RTAPT-PF-RCOUNT !
    DUP _RTAPT-O.A-RHIGH @ _RTAPT-PF-RHIGH !
    DUP _RTAPT-O.A-OCOUNT @ _RTAPT-PF-OCOUNT !
    DUP _RTAPT-O.A-OHIGH @ _RTAPT-PF-OHIGH !
    DUP _RTAPT-O.A-UTF8 @ _RTAPT-PF-UTF8 !
    DUP _RTAPT-O.A-CCOUNT @ _RTAPT-PF-CCOUNT !
    DUP _RTAPT-O.A-CHIGH @ _RTAPT-PF-CHIGH !
    DUP _RTAPT-O.A-CONTENT-ITEMS @ _RTAPT-PF-CONTENT-ITEMS !
    DUP _RTAPT-O.A-CPHASE @ _RTAPT-PF-CPHASE !
    DUP _RTAPT-O.A-CBAR-COUNT @ _RTAPT-PF-CBAR-COUNT !
    DUP _RTAPT-O.A-CROOT-ID @ _RTAPT-PF-CROOT-ID !
    DUP _RTAPT-O.A-CMENU-FIRST @ _RTAPT-PF-CMENU-FIRST !
    DUP _RTAPT-O.A-CMENU-LAST @ _RTAPT-PF-CMENU-LAST !
    DUP _RTAPT-O.A-CPARENT @ _RTAPT-PF-CPARENT !
    DUP _RTAPT-O.A-CORDER @ _RTAPT-PF-CORDER !
    DUP _RTAPT-O.A-COPEN-MENU @ _RTAPT-PF-COPEN-MENU !
    DUP _RTAPT-O.A-CSELECTED-ROOT-CHILD @
        _RTAPT-PF-CSELECTED-ROOT-CHILD !
    _RTAPT-O.A-CSELECTED-ITEM-PARENT @
        _RTAPT-PF-CSELECTED-ITEM-PARENT ! ;

: _RTAPT-PUBLICATION-OWNER-SAVE  ( -- flag )
    _RTAPT-PF-RCOUNT @ _RTAPT-PF-O @ _RTAPT-O.A-RCOUNT !
    _RTAPT-PF-RHIGH @ _RTAPT-PF-O @ _RTAPT-O.A-RHIGH !
    _RTAPT-PF-OCOUNT @ _RTAPT-PF-O @ _RTAPT-O.A-OCOUNT !
    _RTAPT-PF-OHIGH @ _RTAPT-PF-O @ _RTAPT-O.A-OHIGH !
    _RTAPT-PF-UTF8 @ _RTAPT-PF-O @ _RTAPT-O.A-UTF8 !
    _RTAPT-PF-CCOUNT @ _RTAPT-PF-O @ _RTAPT-O.A-CCOUNT !
    _RTAPT-PF-CHIGH @ _RTAPT-PF-O @ _RTAPT-O.A-CHIGH !
    _RTAPT-PF-CONTENT-ITEMS @
        _RTAPT-PF-O @ _RTAPT-O.A-CONTENT-ITEMS !
    _RTAPT-PF-CPHASE @ _RTAPT-PF-O @ _RTAPT-O.A-CPHASE !
    _RTAPT-PF-CBAR-COUNT @ _RTAPT-PF-O @ _RTAPT-O.A-CBAR-COUNT !
    _RTAPT-PF-CROOT-ID @ _RTAPT-PF-O @ _RTAPT-O.A-CROOT-ID !
    _RTAPT-PF-CMENU-FIRST @ _RTAPT-PF-O @ _RTAPT-O.A-CMENU-FIRST !
    _RTAPT-PF-CMENU-LAST @ _RTAPT-PF-O @ _RTAPT-O.A-CMENU-LAST !
    _RTAPT-PF-CPARENT @ _RTAPT-PF-O @ _RTAPT-O.A-CPARENT !
    _RTAPT-PF-CORDER @ _RTAPT-PF-O @ _RTAPT-O.A-CORDER !
    _RTAPT-PF-COPEN-MENU @ _RTAPT-PF-O @ _RTAPT-O.A-COPEN-MENU !
    _RTAPT-PF-CSELECTED-ROOT-CHILD @
        _RTAPT-PF-O @ _RTAPT-O.A-CSELECTED-ROOT-CHILD !
    _RTAPT-PF-CSELECTED-ITEM-PARENT @
        _RTAPT-PF-O @ _RTAPT-O.A-CSELECTED-ITEM-PARENT !
    _RTAPT-PF-O @ _RTAPT-O.A-OPS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-PF-O @ _RTAPT-O.A-OPS !
    -1 ;

: _RTAPT-PUBLICATION-AUDIT-FINISH  ( flag -- flag )
    _RTAPT-AUDIT-SCRATCH-DIRTY @ _RTAPT-PA-E @ 0<> AND IF
        _RTAPT-PA-E @
        DUP _RTAPT-E.OWNER-CAP @ 0 ?DO
            I OVER _RTAPT-OWNER-NTH
            _RTAPT-OWNER-AUDIT-CLEAR
        LOOP
        DROP
    THEN
    0 _RTAPT-AUDIT-SCRATCH-DIRTY !
    0 _RTAPT-SA-DEFINE !
    0 _RTAPT-SA-COUNT !
    0 _RTAPT-SA-LAST !
    0 _RTAPT-SA-PREV !
    0 _RTAPT-SA-MODE !
    0 _RTAPT-SA-FIRST !
    0 _RTAPT-SA-N !
    0 _RTAPT-SA-STRIDE !
    0 _RTAPT-SA-P !
    0 _RTAPT-SA-C !
    _RTAPT-INSTRUMENT-FORMAT-SCRUB
    0 _RTAPT-LPF-SA ! 0 _RTAPT-LPF-SB ! 0 _RTAPT-LPF-SS !
    0 _RTAPT-PA-E ! 0 _RTAPT-PA-COLS ! 0 _RTAPT-PA-ROWS !
    0 _RTAPT-PA-NONDEFINITIONS !
    0 _RTAPT-PA-LEDGER ! 0 _RTAPT-PA-PRIOR-P !
    0 _RTAPT-PA-PRIOR-COPY ! 0 _RTAPT-PA-NEW-UTF8 !
    0 _RTAPT-PF-E ! 0 _RTAPT-PF-O ! 0 _RTAPT-PF-P ! 0 _RTAPT-PF-COPY ! ;

\ One structural/semantic operation pass used only by the final publication
\ audit.  It replaces the separate captured-bank and owner-times-operation
\ candidate scans at COMMIT.
: _RTAPT-PUBLICATION-OP-SHAPE?  ( -- flag )
    _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @
        _RTAPT-PA-E @ _RTAPT-E.OWNER-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-PA-I @ _RTAPT-PA-E @
        _RTAPT-DEFINITION-REGION-OP? 0= IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.COPY-OFF @ _RTAPT-BV-OFF @ <> IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.COPY-U @ DUP 0= IF DROP 0 EXIT THEN
        _RTAPT-BV-COPY-U !
    _RTAPT-BV-OFF @ _RTAPT-BV-COPY-U @ _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RTAPT-BV-NEXT !
    _RTAPT-PA-E @ _RTAPT-E.COPY-USED @ U> IF 0 EXIT THEN
    _RTAPT-BV-NEXT @ _RTAPT-PA-E @ _RTAPT-E.COPY-U @ U> IF 0 EXIT THEN
    _RTAPT-PA-E @ _RTAPT-E.COPY-A @ _RTAPT-BV-OFF @ +
        DUP _RTAPT-BV-COPY ! _RTAPT-PF-COPY !
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-DROP-OP? IF
        _RTAPT-BV-COPY-U @ _RTAPT-DROP-COPY-SIZE <> IF 0 EXIT THEN
        _RTAPT-DROP-FRAME-BYTES _RTAPT-BV-FRAME !
        -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-SERIES-OP? IF
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF 0 EXIT THEN
        _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @
            _RTAPT-SERIES-COPY-FRAME? 0= IF DROP 0 EXIT THEN
        _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
        _RTAPT-BV-COPY-U @ _RTAPT-REGION-DEFINE-COPY-SIZE <> IF 0 EXIT THEN
        _RTAPT-REGION-DEFINE-FRAME-BYTES _RTAPT-BV-FRAME !
        -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-GLYPH-RUN-OP? IF
        _RTAPT-BV-COPY-U @ _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED U< IF
            0 EXIT
        THEN
        _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @ _RTAPT-U32? 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @
            _RTAPT-GLYPH-RUN-DEFINE-COPY-FIXED _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
        _RTAPT-BV-COPY-U @ <> IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
        _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
            _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-LD.TEXT-U @
            _RTAPT-GLYPH-RUN-DEFINE-FRAME-FIXED _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-CONTROL-WRITE-OP? IF
        _RTAPT-BV-COPY-U @ _RTAPT-CONTROL-COPY-FIXED U< IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-CD.LABEL-U @ _RTAPT-U32? 0=
        _RTAPT-BV-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-U32? 0= OR IF
            0 EXIT
        THEN
        _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-U @ _RTAPT-U32? 0=
        _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-ITEMS @ _RTAPT-U32? 0= OR
        _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-U32? 0= OR IF
            0 EXIT
        THEN
        _RTAPT-BV-COPY @ _RTAPT-CONTROL-CONTENT-META? 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-CD.LABEL-U @
        _RTAPT-BV-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN
        _RTAPT-BV-COPY @ _RTAPT-CD.CONTENT-U @ _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN DUP _RTAPT-BV-TEXT-U !
        _RTAPT-CONTROL-COPY-FIXED _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-BV-RAW-U ! _RTAPT-ALIGN8? 0= IF DROP 0 EXIT THEN
        _RTAPT-BV-COPY-U @ <> IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-BV-RAW-U @ +
        _RTAPT-BV-COPY-U @ _RTAPT-BV-RAW-U @ -
            _RTAPT-ZERO-SPAN? 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-CONTROL-COPY-CONTENT-HEADER? 0= IF
            0 EXIT
        THEN
        _RTAPT-BV-TEXT-U @ _RTAPT-CONTROL-FRAME-FIXED _RTAPT-UADD? 0= IF
            DROP 0 EXIT
        THEN _RTAPT-BV-FRAME ! -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-INSTRUMENT-OP? IF
        _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @
            _RTAPT-INSTRUMENT-COPY-SHAPE? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-PANE-OP? IF
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-PANES AND 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @ _RTAPT-PANE-COPY-SHAPE? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-STATIC-OP? IF
        _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @
            _RTAPT-STATIC-COPY-SHAPE? 0= IF 0 EXIT THEN
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            _RTAPT-BV-COPY @ _RTAPT-STATIC-FEATURE-OK? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-IMAGE-OP? IF
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
            RTAPT-F-IMAGE AND 0= IF 0 EXIT THEN
        _RTAPT-BV-COPY @ _RTAPT-BV-COPY-U @ _RTAPT-IMAGE-COPY-SHAPE? EXIT
    THEN
    0 ;

\ The region the copy of an operation writes into, or 0 for a kind that
\ writes into none.  A pane's content region is the terminal's to check.
: _RTAPT-OP-REGION@  ( op copy -- region|0 )
    SWAP _RTAPT-P.KIND @
    DUP _RTAPT-CONTROL-WRITE-OP? IF DROP _RTAPT-CD.REGION @ EXIT THEN
    DUP _RTAPT-GLYPH-RUN-OP? IF DROP _RTAPT-LD.REGION @ EXIT THEN
    DUP _RTAPT-INSTRUMENT-OP? IF DROP _RTAPT-INSTRUMENT.REGION @ EXIT THEN
    DUP _RTAPT-STATIC-OP? IF DROP _RTAPT-STATIC.REGION @ EXIT THEN
    DUP _RTAPT-PANE-OP? IF DROP _RTAPT-PANE.REGION @ EXIT THEN
    _RTAPT-IMAGE-OP? IF _RTAPT-IMAGE.REGION @ EXIT THEN
    DROP 0 ;

: _RTAPT-PUBLICATION-OWNER?  ( -- flag )
    _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ _RTAPT-PA-E @ _RTAPT-OWNER-NTH
        DUP _RTAPT-PF-O !
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF DROP 0 EXIT THEN
    DUP _RTAPT-O.OWNER @ _RTAPT-PF-COPY @ _RTAPT-LD.OWNER @ =
    SWAP _RTAPT-O.GENERATION @
        _RTAPT-PF-COPY @ _RTAPT-LD.GENERATION @ = AND 0= IF 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-PUBLICATION-OWNER-LOAD -1 ;

: _RTAPT-PUBLICATION-NONDEFINITION+?  ( -- flag )
    _RTAPT-PA-NONDEFINITIONS @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PA-NONDEFINITIONS ! -1 ;

: _RTAPT-PUBLICATION-REGION?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-PA-COLS @ _RTAPT-PA-ROWS @
        _RTAPT-REGION-COPY-SHAPE? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-RD.REGION @
        _RTAPT-PF-RHIGH @ U> 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-RD.REGION @ _RTAPT-PF-RHIGH !
    _RTAPT-PF-RCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-RCOUNT ! -1 ;

: _RTAPT-PUBLICATION-GLYPH?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-P.COPY-U @
        _RTAPT-GLYPH-RUN-COPY-SHAPE? 0= IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-GLYPH-RUN-DEFINE = IF
        _RTAPT-PF-P @ _RTAPT-P.REGION-OP @ IF
            _RTAPT-PA-I @ _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-PA-E @
                _RTAPT-REGION-BACKLINK? 0= IF 0 EXIT THEN
        ELSE
            _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF
                0 EXIT
            THEN
            _RTAPT-PF-COPY @ _RTAPT-LD.REGION @ _RTAPT-PF-O @
                _RTAPT-GLYPH-RUN-ACTIVE-REGION? 0= IF 0 EXIT THEN
        THEN
        _RTAPT-PF-COPY @ _RTAPT-LD.OBJECT @
            _RTAPT-PF-OHIGH @ U> 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-LD.OBJECT @ _RTAPT-PF-OHIGH !
        _RTAPT-PF-UTF8 @ _RTAPT-PF-COPY @ _RTAPT-LD.TEXT-U @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
        _RTAPT-PF-OCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-OCOUNT ! -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-LD.OBJECT @
    _RTAPT-PF-COPY @ _RTAPT-LD.REGION @
    _RTAPT-PF-O @ _RTAPT-PA-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        0 EXIT
    THEN
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

: _RTAPT-PUBLICATION-INSTRUMENT-PARENT?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.PARENT @ 0= IF -1 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.PARENT @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @ U< 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.PARENT @
        _RTAPT-PF-OHIGH @ U> 0= ;

\ A line is the vector family's, within the terminal's points for one
\ line, and only ever defined; its points join its owner's audit total.
: _RTAPT-PUBLICATION-POLYLINE?  ( -- flag )
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-INSTRUMENT-DEFINE <> IF 0 EXIT THEN
    _RTAPT-PA-E @ _RTAPT-E.LIMITS DUP _RTAPT-L.FEATURES @ RTAPT-F-VECTOR AND
        0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ 4 RSHIFT
        SWAP _RTAPT-L.PATH-POINTS @ OVER U< IF DROP 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.A-PATH-POINTS @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.A-PATH-POINTS ! -1 ;

: _RTAPT-PUBLICATION-INSTRUMENT?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ DUP RTAPT-INSTRUMENT-WAVEFORM =
    SWAP RTAPT-INSTRUMENT-PLOT = OR IF
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.OWNER @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.GENERATION @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @
        _RTAPT-PA-I @ _RTAPT-PA-E @ _RTAPT-WAVEFORM-SERIES? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-P.COPY-U @
        _RTAPT-INSTRUMENT-COPY-SHAPE? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-PUBLICATION-POLYLINE? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PUBLICATION-INSTRUMENT-PARENT? 0= IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-INSTRUMENT-DEFINE = IF
        _RTAPT-PA-I @ _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-PA-E @
            _RTAPT-INSTRUMENT-REGION-BACKLINK? 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @
            _RTAPT-PF-OHIGH @ U> 0= IF 0 EXIT THEN
        _RTAPT-PF-UTF8 @
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.FORMATTED-U @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
        _RTAPT-PF-OCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-OCOUNT !
        _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @ _RTAPT-PF-OHIGH !
        -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @
        _RTAPT-OP-INSTRUMENT-REPLACE <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.ID @
    _RTAPT-PF-COPY @ _RTAPT-INSTRUMENT.REGION @
    _RTAPT-PF-O @ _RTAPT-PA-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        0 EXIT
    THEN
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

: _RTAPT-PUBLICATION-PANE? ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-PA-I @
        _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-PANE-REPLACE = _RTAPT-PA-E @
        _RTAPT-PANE-GRAPH? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.REGION-OP @ <> IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-PANE-REPLACE = IF
        _RTAPT-PUBLICATION-NONDEFINITION+? EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-PANE.ID @ _RTAPT-PF-OHIGH @ U> 0= IF 0 EXIT THEN
    _RTAPT-PF-UTF8 @ _RTAPT-PF-COPY @ _RTAPT-PANE.TITLE-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
    _RTAPT-PF-OCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-OCOUNT !
    _RTAPT-PF-COPY @ _RTAPT-PANE.ID @ _RTAPT-PF-OHIGH ! -1 ;

: _RTAPT-PUBLICATION-STATIC? ( -- flag )
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-STATIC-DEFINE = IF
        _RTAPT-PA-I @ _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-PA-E @
            _RTAPT-STATIC-REGION-BACKLINK? 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-STATIC.ID @
            _RTAPT-PF-OHIGH @ U> 0= IF 0 EXIT THEN
        _RTAPT-PF-UTF8 @
        _RTAPT-PF-COPY @ _RTAPT-STATIC.LABEL-U @
        _RTAPT-PF-COPY @ _RTAPT-STATIC.VALUE-U @
            _RTAPT-UADD? 0= IF DROP DROP 0 EXIT THEN
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
        _RTAPT-PF-OCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-OCOUNT !
        _RTAPT-PF-COPY @ _RTAPT-STATIC.ID @ _RTAPT-PF-OHIGH !
        -1 EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @
        _RTAPT-OP-STATIC-REPLACE <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-STATIC.ID @
    _RTAPT-PF-COPY @ _RTAPT-STATIC.REGION @
    _RTAPT-PF-O @ _RTAPT-PA-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        0 EXIT
    THEN
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

\ No upload runs while a candidate exists, so the owner's resource ledger
\ read here is the one the image was captured against.
: _RTAPT-PUBLICATION-IMAGE? ( -- flag )
    _RTAPT-PF-O @ _RTAPT-O.RES-COUNT @ 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-IMAGE.RESOURCE @
        _RTAPT-PF-O @ _RTAPT-O.RES-HIGH @ U> IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-IMAGE-DEFINE = IF
        _RTAPT-PA-I @
        _RTAPT-PF-COPY @ _RTAPT-IMAGE.OWNER @
        _RTAPT-PF-COPY @ _RTAPT-IMAGE.GENERATION @
        _RTAPT-PF-COPY @ _RTAPT-IMAGE.REGION @
        _RTAPT-PF-P @ _RTAPT-PA-E @
            _RTAPT-REGION-BACKLINK-VALUES? 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-IMAGE.ID @
            _RTAPT-PF-OHIGH @ U> 0= IF 0 EXIT THEN
        _RTAPT-PF-OCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-OCOUNT !
        _RTAPT-PF-COPY @ _RTAPT-IMAGE.ID @ _RTAPT-PF-OHIGH !
        -1 EXIT
    THEN
    _RTAPT-PF-COPY @ _RTAPT-IMAGE.ID @
    _RTAPT-PF-COPY @ _RTAPT-IMAGE.REGION @
    _RTAPT-PF-O @ _RTAPT-PA-E @ _RTAPT-GLYPH-RUN-TARGET? 0= IF
        0 EXIT
    THEN
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

\ Whether an earlier operation replaces or drops this control: each control
\ on screen changes at most once.  The framing pass proved every earlier
\ copy, and a replacement's and a drop's both keep the control at +16.
: _RTAPT-PUBLICATION-CONTROL-CHANGED?  ( -- flag )
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
            _RTAPT-P.KIND @ DUP _RTAPT-OP-CONTROL-REPLACE =
            SWAP _RTAPT-OP-CONTROL-DROP = OR IF
            _RTAPT-PA-PRIOR-P @ _RTAPT-P.OWNER-SLOT @
                _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = IF
                _RTAPT-PA-E @ _RTAPT-E.COPY-A @
                _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ +
                    DUP _RTAPT-PA-PRIOR-COPY ! _RTAPT-CD.CONTROL @
                _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ = IF
                    -1 UNLOOP EXIT
                THEN
            THEN
        THEN
    LOOP 0 ;

\ Whether an earlier operation drops control ID of this owner.  A control
\ dropped is no parent for a control that stays.
: _RTAPT-PUBLICATION-CONTROL-DROPPED?  ( id -- flag )
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
        DUP _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DROP =
        SWAP _RTAPT-P.OWNER-SLOT @
            _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = AND IF
            _RTAPT-PA-E @ _RTAPT-E.COPY-A @
            _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ + _RTAPT-CD.CONTROL @
            OVER = IF DROP -1 UNLOOP EXIT THEN
        THEN
    LOOP DROP 0 ;

: _RTAPT-PUBLICATION-CONTROL-REPLACE?  ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.ACTIVE-CONTROLS @ 0= IF 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.ACTIVE-REGIONS @ 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.REGION @
        _RTAPT-PF-O @ _RTAPT-O.REGION-HIGH @ U> IF 0 EXIT THEN
    _RTAPT-PF-O @
    _RTAPT-PF-COPY @ _RTAPT-CD.GENERATION @
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PA-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-PA-LEDGER ! _RTAPT-CL.META @
    DUP _RTAPT-CL-ACTIVE AND 0= IF DROP 0 EXIT THEN
    _RTAPT-CL-KIND-MASK AND
        _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ <> IF 0 EXIT THEN
    _RTAPT-PUBLICATION-CONTROL-CHANGED? IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ ?DUP IF
        _RTAPT-PUBLICATION-CONTROL-DROPPED? IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN _RTAPT-PA-NEW-UTF8 !
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @
        _RTAPT-MUTABLE-CONTROL-KIND? 0= IF
        _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
            _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @ <>
        _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
            _RTAPT-PA-NEW-UTF8 @ <> OR IF 0 EXIT THEN
    THEN
    _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
        _RTAPT-PF-CONTENT-ITEMS @ U> IF 0 EXIT THEN
    _RTAPT-PF-CONTENT-ITEMS @
        _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @ -
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN _RTAPT-PF-CONTENT-ITEMS !
    _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
        _RTAPT-PF-UTF8 @ U> IF 0 EXIT THEN
    _RTAPT-PF-UTF8 @ _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @ -
    _RTAPT-PA-NEW-UTF8 @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
    _RTAPT-PF-CBAR-COUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-CBAR-COUNT !
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

VARIABLE _RTAPT-PA-PARENT
VARIABLE _RTAPT-PA-PARENT-KIND
VARIABLE _RTAPT-PA-PARENT-MATCHES

: _RTAPT-PUBLICATION-CONTROL-PARENT-KIND?
  ( child-kind parent-kind -- flag )
    _RTAPT-PA-PARENT-KIND !
    DUP RTAPT-CONTROL-MENU = IF
        DROP _RTAPT-PA-PARENT-KIND @ RTAPT-CONTROL-MENUBAR = EXIT
    THEN
    DUP RTAPT-CONTROL-ITEM = OVER RTAPT-CONTROL-SEPARATOR = OR IF
        DROP _RTAPT-PA-PARENT-KIND @ RTAPT-CONTROL-MENU = EXIT
    THEN
    RTAPT-CONTROL-TAB = IF
        _RTAPT-PA-PARENT-KIND @ RTAPT-CONTROL-TABSET = EXIT
    THEN
    0 ;

: _RTAPT-PUBLICATION-CONTROL-DELTA-PARENT-PRIOR?  ( -- flag )
    0 _RTAPT-PA-PARENT-MATCHES ! 0 _RTAPT-PA-PARENT-KIND !
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
        DUP _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DEFINE =
        SWAP _RTAPT-P.OWNER-SLOT @
            _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = AND IF
            _RTAPT-PA-E @ _RTAPT-E.COPY-A @
            _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ +
                DUP _RTAPT-PA-PRIOR-COPY ! _RTAPT-CD.CONTROL @
            _RTAPT-PA-PARENT @ = IF
                _RTAPT-PA-PRIOR-COPY @ _RTAPT-CD.KIND @
                    _RTAPT-PA-PARENT-KIND !
                1 _RTAPT-PA-PARENT-MATCHES +!
            THEN
        THEN
    LOOP
    _RTAPT-PA-PARENT-MATCHES @ 1 <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ _RTAPT-PA-PARENT-KIND @
        _RTAPT-PUBLICATION-CONTROL-PARENT-KIND? ;

: _RTAPT-PUBLICATION-CONTROL-DELTA-PARENT?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ DUP 0= IF
        DROP _RTAPT-PF-COPY @ _RTAPT-CD.KIND @
            _RTAPT-CONTROL-ROOT-KIND? EXIT
    THEN DUP _RTAPT-PA-PARENT !
    DUP _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ U< 0= IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-PF-CHIGH @ U> IF DROP 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.CONTROL-HIGH @ U> IF
        _RTAPT-PUBLICATION-CONTROL-DELTA-PARENT-PRIOR? EXIT
    THEN
    _RTAPT-PF-O @
    _RTAPT-PF-COPY @ _RTAPT-CD.GENERATION @
    _RTAPT-PA-PARENT @ _RTAPT-PA-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-PA-LEDGER ! _RTAPT-CL.META @
        DUP _RTAPT-CL-ACTIVE AND 0= IF DROP 0 EXIT THEN
        _RTAPT-CL-KIND-MASK AND _RTAPT-PA-PARENT-KIND !
    _RTAPT-PA-PARENT @ _RTAPT-PUBLICATION-CONTROL-DROPPED? IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ _RTAPT-PA-PARENT-KIND @
        _RTAPT-PUBLICATION-CONTROL-PARENT-KIND? ;

\ A DELTA definition extends the acknowledged control graph rather than
\ rebuilding it.  Its parent may therefore be an already-active control or
\ an earlier definition in this same capture.  The transport is the exact
\ sparse-graph authority; this aggregate audit proves the monotonic identity,
\ active-region backlink, and quota ledger without pretending that the delta
\ contains a second complete graph description.
: _RTAPT-PUBLICATION-CONTROL-DELTA-DEFINE?  ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.REGION @
        _RTAPT-PF-O @ _RTAPT-O.REGION-HIGH @ U> IF
        \ A region this capture defined before the control.
        _RTAPT-PF-RCOUNT @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.REGION @ _RTAPT-PF-RHIGH @ U> IF 0 EXIT THEN
    ELSE
        _RTAPT-PF-O @ _RTAPT-O.ACTIVE-REGIONS @ 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @
        _RTAPT-PF-CHIGH @ U> 0= IF 0 EXIT THEN
    _RTAPT-PUBLICATION-CONTROL-DELTA-PARENT? 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PF-CHIGH !
    _RTAPT-PF-CCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-CCOUNT !
    _RTAPT-PF-CONTENT-ITEMS @
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-CONTENT-ITEMS !
    _RTAPT-PF-UTF8 @ _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @
        _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
    -1 ;

\ Whether an earlier definition or replacement takes the dropped control as
\ its parent.
: _RTAPT-PUBLICATION-CONTROL-ORPHANS?  ( -- flag )
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
        DUP _RTAPT-P.KIND @ _RTAPT-CONTROL-WRITE-OP?
        SWAP _RTAPT-P.OWNER-SLOT @
            _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = AND IF
            _RTAPT-PA-E @ _RTAPT-E.COPY-A @
            _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ + _RTAPT-CD.PARENT @
            _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ = IF -1 UNLOOP EXIT THEN
        THEN
    LOOP 0 ;

\ A DELTA drop names an active control, not a TASKBAR graph's, that no
\ earlier operation replaced, dropped or took as a parent.  Its items and
\ UTF-8 bytes leave the owner's resulting targets.  The terminal is the
\ authority for the controls on screen that name it as their parent; the
\ ledger keeps no parents.
: _RTAPT-PUBLICATION-CONTROL-DROP?  ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF 0 EXIT THEN
    _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        RTAPT-F-CONTROLS AND 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-XD.ID @ DUP 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-O @ _RTAPT-O.CONTROL-HIGH @ U> IF 0 EXIT THEN
    _RTAPT-PF-O @
    _RTAPT-PF-COPY @ _RTAPT-XD.GENERATION @
    _RTAPT-PF-COPY @ _RTAPT-XD.ID @ _RTAPT-PA-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-PA-LEDGER ! _RTAPT-CL.META @
    DUP _RTAPT-CL-ACTIVE AND 0= IF DROP 0 EXIT THEN
    _RTAPT-CL-KIND-MASK AND _RTAPT-CONTROL-TASKBAR-KIND? IF 0 EXIT THEN
    _RTAPT-PUBLICATION-CONTROL-CHANGED? IF 0 EXIT THEN
    _RTAPT-PUBLICATION-CONTROL-ORPHANS? IF 0 EXIT THEN
    _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @
        _RTAPT-PF-CONTENT-ITEMS @ U> IF 0 EXIT THEN
    _RTAPT-PF-CONTENT-ITEMS @
        _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-ITEMS @ -
        _RTAPT-PF-CONTENT-ITEMS !
    _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @
        _RTAPT-PF-UTF8 @ U> IF 0 EXIT THEN
    _RTAPT-PF-UTF8 @ _RTAPT-PA-LEDGER @ _RTAPT-CL.ACTIVE-UTF8 @ -
        _RTAPT-PF-UTF8 !
    _RTAPT-PF-O @ _RTAPT-O.A-CDROPS @ 1 _RTAPT-UADD? 0= IF
        DROP 0 EXIT
    THEN _RTAPT-PF-O @ _RTAPT-O.A-CDROPS !
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

\ Whether an earlier operation of this owner drops region ID.
: _RTAPT-PUBLICATION-REGION-DROPPED?  ( id -- flag )
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
        DUP _RTAPT-P.KIND @ _RTAPT-OP-REGION-DROP =
        SWAP _RTAPT-P.OWNER-SLOT @
            _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = AND IF
            _RTAPT-PA-E @ _RTAPT-E.COPY-A @
            _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ + _RTAPT-XD.ID @
            OVER = IF DROP -1 UNLOOP EXIT THEN
        THEN
    LOOP DROP 0 ;

\ Whether an earlier operation of this owner writes into region ID.
: _RTAPT-PUBLICATION-REGION-WRITTEN?  ( id -- flag )
    _RTAPT-PA-I @ 0 ?DO
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PA-PRIOR-P !
        _RTAPT-P.OWNER-SLOT @ _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ = IF
            _RTAPT-PA-PRIOR-P @
            _RTAPT-PA-E @ _RTAPT-E.COPY-A @
                _RTAPT-PA-PRIOR-P @ _RTAPT-P.COPY-OFF @ +
            _RTAPT-OP-REGION@ OVER = IF DROP -1 UNLOOP EXIT THEN
        THEN
    LOOP DROP 0 ;

\ A DELTA region drop names a region on screen that no earlier operation
\ dropped or wrote into, while the candidate keeps an active region to
\ drop.  The terminal is the authority for what lies in the region on
\ screen; the engine keeps no ledger of it.
: _RTAPT-PUBLICATION-REGION-DROP?  ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-XD.ID @ DUP 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-O @ _RTAPT-O.REGION-HIGH @ U> IF 0 EXIT THEN
    _RTAPT-PF-O @ _RTAPT-O.A-RDROPS @
        _RTAPT-PF-O @ _RTAPT-O.ACTIVE-REGIONS @ U< 0= IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-XD.ID @
        _RTAPT-PUBLICATION-REGION-DROPPED? IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-XD.ID @
        _RTAPT-PUBLICATION-REGION-WRITTEN? IF 0 EXIT THEN
    1 _RTAPT-PF-O @ _RTAPT-O.A-RDROPS +!
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

: _RTAPT-PUBLICATION-CONTROL?  ( -- flag )
    _RTAPT-PF-COPY @ _RTAPT-CD.KIND @ _RTAPT-CONTROL-TASKBAR-KIND? IF
        _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF 0 EXIT THEN
        _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DEFINE <> IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.OWNER @ _RTAPT-PF-COPY @ _RTAPT-CD.GENERATION @
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-PF-COPY @ _RTAPT-CD.KIND @
        _RTAPT-PF-COPY @ _RTAPT-CD.STATE @ _RTAPT-PF-COPY @ _RTAPT-CD.REGION @
        _RTAPT-PF-COPY @ _RTAPT-CD.PARENT @ _RTAPT-PF-COPY @ _RTAPT-CD.ORDER @
        _RTAPT-PF-COPY @ _RTAPT-CD.X @ _RTAPT-PF-COPY @ _RTAPT-CD.COLS @
        _RTAPT-PA-I @ _RTAPT-PA-E @ _RTAPT-TASKBAR-GRAPH? 0= IF 0 EXIT THEN
    THEN
    _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-P.COPY-U @
    _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        _RTAPT-CONTROL-COPY-CONTENT-STATUS RTAPT-S-OK <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ _RTAPT-PF-P @ _RTAPT-P.COPY-U @
        _RTAPT-CONTROL-COPY-SHAPE? 0= IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DEFINE = IF
        _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-DELTA = IF
            _RTAPT-PUBLICATION-CONTROL-DELTA-DEFINE? EXIT
        THEN
        _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <>
            IF 0 EXIT THEN
        _RTAPT-PF-RCOUNT @ 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.REGION @ _RTAPT-PF-RHIGH @ U>
            IF 0 EXIT THEN
        _RTAPT-PF-CONTROL-DEFINE-GRAPH? 0= IF 0 EXIT THEN
        _RTAPT-PF-CCOUNT @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-CCOUNT !
        _RTAPT-PF-CONTENT-ITEMS @
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-ITEMS @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-CONTENT-ITEMS !
        _RTAPT-PF-UTF8 @ _RTAPT-PF-COPY @ _RTAPT-CD.LABEL-U @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.SHORTCUT-U @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-PF-COPY @ _RTAPT-CD.CONTENT-UTF8 @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-UTF8 !
        -1 EXIT
    THEN
    _RTAPT-PUBLICATION-CONTROL-REPLACE? ;


: _RTAPT-PUBLICATION-SERIES? ( -- flag )
    _RTAPT-PA-E @ _RTAPT-E.RET-MODE @ PT-RET-REPLACE-START <> IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-SERIES-DEFINE = IF
        _RTAPT-PF-COPY @ 16 + @ _RTAPT-PF-O @ _RTAPT-O.A-SERIES-HIGH @ U> 0= IF 0 EXIT THEN
        _RTAPT-PF-COPY @ 24 + @ DUP 0= OVER _RTAPT-U32? 0= OR IF DROP 0 EXIT THEN
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.SERIES-HISTORY @ U> IF 0 EXIT THEN
        _RTAPT-PF-COPY @ 32 + @ DUP 1 U> IF DROP 0 EXIT THEN
        IF _RTAPT-PF-COPY @ 40 + @ 0= IF 0 EXIT THEN
        ELSE _RTAPT-PF-COPY @ 40 + @ IF 0 EXIT THEN THEN
        _RTAPT-PF-O @ _RTAPT-O.A-SERIES @ 1 _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-PF-O @ _RTAPT-O.A-SERIES !
        _RTAPT-PF-O @ _RTAPT-O.A-SAMPLES @ _RTAPT-PF-COPY @ 24 + @
            _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-PF-O @ _RTAPT-O.A-SAMPLES !
        _RTAPT-PF-COPY @ 16 + @ _RTAPT-PF-O @ _RTAPT-O.A-SERIES-HIGH !
        _RTAPT-PF-COPY @ _RTAPT-SA-DEFINE !
        0 _RTAPT-SA-COUNT ! 0 _RTAPT-SA-LAST ! -1 EXIT
    THEN
    \ Backlink is already bounded by the operation framing pass.
    _RTAPT-PF-P @ _RTAPT-P.REGION-OP @ 1- _RTAPT-PA-E @ _RTAPT-OP-NTH
        DUP _RTAPT-SA-P ! _RTAPT-P.KIND @ _RTAPT-OP-SERIES-DEFINE <> IF 0 EXIT THEN
    _RTAPT-SA-P @ _RTAPT-P.OWNER-SLOT @
        _RTAPT-PF-P @ _RTAPT-P.OWNER-SLOT @ <> IF 0 EXIT THEN
    _RTAPT-SA-P @ _RTAPT-P.COPY-U @ 48 <> IF 0 EXIT THEN
    _RTAPT-SA-P @ _RTAPT-P.COPY-OFF @ _RTAPT-PA-E @ _RTAPT-E.COPY-A @ +
        DUP _RTAPT-SA-C ! _RTAPT-SA-DEFINE @ <> IF 0 EXIT THEN
    _RTAPT-SA-C @ @ _RTAPT-PF-COPY @ @ <>
    _RTAPT-SA-C @ 8 + @ _RTAPT-PF-COPY @ 8 + @ <> OR
    _RTAPT-SA-C @ 16 + @ _RTAPT-PF-COPY @ 16 + @ <> OR IF 0 EXIT THEN
    _RTAPT-PF-COPY @ 24 + @ DUP _RTAPT-SA-MODE !
        _RTAPT-SA-C @ 32 + @ <> IF 0 EXIT THEN
    _RTAPT-PF-COPY @ 32 + @ _RTAPT-SA-FIRST !
    _RTAPT-PF-COPY @ 40 + @ DUP _RTAPT-SA-N !
        _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.SAMPLES-APPEND @ U> IF 0 EXIT THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-SERIES-REPLACE = IF
        _RTAPT-PF-P @ _RTAPT-P.REGION-OP @ _RTAPT-PA-I @ <> IF 0 EXIT THEN
        _RTAPT-SA-COUNT @ IF 0 EXIT THEN
    ELSE
        _RTAPT-PA-I @ 1- _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-SA-PREV !
        _RTAPT-P.KIND @ _RTAPT-SERIES-SAMPLE-OP? 0= IF 0 EXIT THEN
        _RTAPT-SA-PREV @ _RTAPT-P.REGION-OP @
            _RTAPT-PF-P @ _RTAPT-P.REGION-OP @ <> IF 0 EXIT THEN
        _RTAPT-SA-COUNT @ 0= IF 0 EXIT THEN
    THEN
    _RTAPT-SA-N @ _RTAPT-SA-COUNT @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
        _RTAPT-SA-C @ 24 + @ U> IF 0 EXIT THEN
    _RTAPT-SA-MODE @ IF
        _RTAPT-SA-COUNT @ IF
            _RTAPT-SA-LAST @ _RTAPT-SA-C @ 40 + @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN
            _RTAPT-SA-FIRST @ <> IF 0 EXIT THEN
        THEN
        _RTAPT-SA-N @ 1- _RTAPT-SA-C @ 40 + @ _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
        _RTAPT-SA-FIRST @ _RTAPT-UADD? 0= IF DROP 0 EXIT THEN _RTAPT-SA-LAST !
    ELSE
        _RTAPT-SA-FIRST @ IF 0 EXIT THEN
        _RTAPT-SA-N @ 0 ?DO
            _RTAPT-PF-COPY @ 48 + I 16 * + @
            _RTAPT-SA-COUNT @ I OR IF
                DUP _RTAPT-SA-LAST @ U> 0= IF DROP 0 UNLOOP EXIT THEN
            THEN _RTAPT-SA-LAST !
        LOOP
    THEN
    _RTAPT-SA-N @ _RTAPT-SA-COUNT +!
    _RTAPT-BV-FRAME @ 40 - _RTAPT-PA-E @ _RTAPT-E.LIMITS _RTAPT-L.OUTBOUND-PAYLOAD @ U> IF 0 EXIT THEN
    _RTAPT-PUBLICATION-NONDEFINITION+? ;

: _RTAPT-PUBLICATION-SEMANTICS?  ( -- flag )
    _RTAPT-PF-O @ _RTAPT-O.PENDING-REGION-DROPS @ IF
        _RTAPT-PF-P @ _RTAPT-PF-COPY @ _RTAPT-OP-REGION@ ?DUP IF
            _RTAPT-PUBLICATION-REGION-DROPPED? IF 0 EXIT THEN
        THEN
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-SERIES-OP? IF
        _RTAPT-PUBLICATION-SERIES? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
        _RTAPT-PUBLICATION-REGION? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-GLYPH-RUN-OP? IF
        _RTAPT-PUBLICATION-GLYPH? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-CONTROL-WRITE-OP? IF
        _RTAPT-PUBLICATION-CONTROL? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DROP = IF
        _RTAPT-PUBLICATION-CONTROL-DROP? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DROP = IF
        _RTAPT-PUBLICATION-REGION-DROP? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-INSTRUMENT-OP? IF
        _RTAPT-PUBLICATION-INSTRUMENT? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-PANE-OP? IF
        _RTAPT-PUBLICATION-PANE? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-STATIC-OP? IF
        _RTAPT-PUBLICATION-STATIC? EXIT
    THEN
    _RTAPT-PF-P @ _RTAPT-P.KIND @ _RTAPT-IMAGE-OP? IF
        _RTAPT-PUBLICATION-IMAGE? EXIT
    THEN
    0 ;

: _RTAPT-PUBLICATION-OPS?  ( -- flag )
    0 _RTAPT-BV-OFF ! 0 _RTAPT-BV-RET ! 0 _RTAPT-PF-TOTAL !
    0 _RTAPT-PA-NONDEFINITIONS !
    _RTAPT-PA-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-PA-I !
        I _RTAPT-PA-E @ _RTAPT-OP-NTH DUP _RTAPT-PF-P ! _RTAPT-BV-P !
        _RTAPT-PUBLICATION-OP-SHAPE? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-PUBLICATION-OWNER? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-PUBLICATION-SEMANTICS? 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-PUBLICATION-OWNER-SAVE 0= IF 0 UNLOOP EXIT THEN
        _RTAPT-BV-NEXT @ _RTAPT-BV-OFF !
        _RTAPT-BV-RET @ _RTAPT-BV-FRAME @ _RTAPT-UADD? 0= IF
            DROP 0 UNLOOP EXIT
        THEN _RTAPT-BV-RET !
        1 _RTAPT-PF-TOTAL +!
    LOOP
    _RTAPT-BV-OFF @ _RTAPT-PA-E @ _RTAPT-E.COPY-USED @ =
    _RTAPT-BV-RET @ _RTAPT-PA-E @ _RTAPT-E.RET-BYTES @ = AND
    _RTAPT-PF-TOTAL @ _RTAPT-PA-E @ _RTAPT-E.OP-COUNT @ = AND ;

: _RTAPT-PUBLICATION-AUDIT-BODY  ( -- flag )
    _RTAPT-PA-E @ _RTAPT-CONTROL-LEDGER-VALID? 0= IF 0 EXIT THEN
    _RTAPT-PUBLICATION-OWNERS-INIT
    _RTAPT-PUBLICATION-OPS? 0= IF 0 EXIT THEN
    _RTAPT-PA-NONDEFINITIONS @ -1 _RTAPT-PA-E @
        _RTAPT-OWNER-LEDGERS-FROM? ;

: _RTAPT-PUBLICATION-AUDIT?  ( cols rows engine -- flag )
    _RTAPT-PA-E ! _RTAPT-PA-ROWS ! _RTAPT-PA-COLS !
    _RTAPT-PA-E @ _RTAPT-PF-E !
    _RTAPT-PA-COLS @ _RTAPT-PF-COLS !
    _RTAPT-PA-ROWS @ _RTAPT-PF-ROWS !
    ['] _RTAPT-PUBLICATION-AUDIT-BODY CATCH ?DUP IF DROP 0 THEN
    _RTAPT-PUBLICATION-AUDIT-FINISH ;

VARIABLE _RTAPT-CB-E
VARIABLE _RTAPT-CB-COLS
VARIABLE _RTAPT-CB-ROWS
VARIABLE _RTAPT-CB-SPANS
VARIABLE _RTAPT-CB-CELLS
VARIABLE _RTAPT-CB-WORDS
VARIABLE _RTAPT-CB-MODE
VARIABLE _RTAPT-CB-STATE
VARIABLE _RTAPT-CB-STATUS

\ Stack: cols rows span-count cell-count cluster-words cell-mode engine
\        -- status
\ CLUSTER-WORDS is the transaction's CELL-1 cluster-tail words.
\ The span RTAPT-CELL-SPAN-BEGIN last checked: its engine and the cells it
\ has left to write.  Every other CELL feed word ends it.
VARIABLE _RTAPT-SPAN-E
VARIABLE _RTAPT-SPAN-LEFT

: _RTAPT-SPAN-END  ( -- )  0 _RTAPT-SPAN-E !  0 _RTAPT-SPAN-LEFT ! ;

: RTAPT-CELL-BEGIN
    _RTAPT-SPAN-END
    _RTAPT-CB-E ! _RTAPT-CB-MODE ! _RTAPT-CB-WORDS !
    _RTAPT-CB-CELLS ! _RTAPT-CB-SPANS !
    _RTAPT-CB-ROWS ! _RTAPT-CB-COLS !
    _RTAPT-CB-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CB-E @ _RTAPT-E.UPDATE-STATE @ DUP _RTAPT-CB-STATE !
    DUP RTAPT-UPDATE-IDLE = SWAP RTAPT-UPDATE-SEALED = OR 0= IF
        RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-CB-STATE @ RTAPT-UPDATE-SEALED = IF
        _RTAPT-CB-E @ _RTAPT-SEALED-READY? 0= IF
            RTAPT-S-INVALID EXIT
        THEN
    ELSE
        \ CELL-only BEGIN has no retained candidate handoff, so retain the
        \ complete engine check on that independent path.
        _RTAPT-CB-E @ _RTAPT-ENGINE-VALID? 0= IF
            RTAPT-S-INVALID EXIT
        THEN
    THEN
    _RTAPT-CB-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-CB-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <>
    _RTAPT-CB-E @ _RTAPT-E.QUEUE-HEAD @ OR
    _RTAPT-CB-E @ _RTAPT-E.QUEUE-TAIL @ OR IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CB-COLS @ _RTAPT-CB-ROWS @ _RTAPT-CB-SPANS @ _RTAPT-CB-CELLS @
        _RTAPT-CB-MODE @ _RTAPT-CELL-COUNTS? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CB-MODE @ PT-CELL-NONE =
    _RTAPT-CB-STATE @ RTAPT-UPDATE-SEALED <> AND IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CB-STATE @ RTAPT-UPDATE-SEALED = IF
        _RTAPT-CB-COLS @ _RTAPT-CB-ROWS @
        _RTAPT-CB-SPANS @ _RTAPT-CB-CELLS @ _RTAPT-CB-WORDS @
        _RTAPT-CB-E @ _RTAPT-E.OP-COUNT @
        _RTAPT-CB-E @ _RTAPT-E.RET-BYTES @
        _RTAPT-CB-MODE @ _RTAPT-CB-E @ _RTAPT-E.RET-MODE @
        _RTAPT-CB-E @ _RTAPT-E.SESSION @ PT-PRESENT-BEGIN _RTAPT-PT>STATUS
    ELSE
        _RTAPT-CB-COLS @ _RTAPT-CB-ROWS @
        _RTAPT-CB-SPANS @ _RTAPT-CB-CELLS @ _RTAPT-CB-WORDS @ 0 0
        _RTAPT-CB-MODE @ PT-RET-NONE
        _RTAPT-CB-E @ _RTAPT-E.SESSION @ PT-PRESENT-BEGIN _RTAPT-PT>STATUS
    THEN
    DUP _RTAPT-CB-STATUS ! RTAPT-S-OK <> IF
        _RTAPT-CB-STATUS @ RTAPT-S-SESSION-LOST = IF
            RTAPT-S-SESSION-LOST _RTAPT-CB-E @ _RTAPT-QUARANTINE-ALL EXIT
        THEN
        _RTAPT-CB-STATUS @ DUP _RTAPT-CB-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    _RTAPT-CB-STATE @ RTAPT-UPDATE-IDLE = IF
        PT-RET-NONE _RTAPT-CB-E @ _RTAPT-E.RET-MODE !
        PT-COMMIT _RTAPT-CB-E @ _RTAPT-E.DISPOSITION !
    THEN
    _RTAPT-CB-MODE @ PT-CELL-NONE = IF RTAPT-COUPLING-RETAINED
        ELSE RTAPT-COUPLING-CELL THEN
        _RTAPT-CB-E @ _RTAPT-E.COUPLING !
    _RTAPT-CB-COLS @ _RTAPT-CB-E @ _RTAPT-E.COLS !
    _RTAPT-CB-ROWS @ _RTAPT-CB-E @ _RTAPT-E.ROWS !
    _RTAPT-CB-SPANS @ _RTAPT-CB-E @ _RTAPT-E.CELL-SPANS !
    _RTAPT-CB-CELLS @ _RTAPT-CB-E @ _RTAPT-E.CELLS !
    _RTAPT-CB-MODE @ _RTAPT-CB-E @ _RTAPT-E.CELL-MODE !
    0 _RTAPT-CB-E @ _RTAPT-E.SEND-INDEX !
    RTAPT-UPDATE-CELL-OPEN _RTAPT-CB-E @ _RTAPT-E.UPDATE-STATE !
    RTAPT-S-OK DUP _RTAPT-CB-E @ _RTAPT-E.LAST-STATUS ! ;

VARIABLE _RTAPT-CW-E
VARIABLE _RTAPT-CW-STATUS
VARIABLE _RTAPT-CW-SPAN-ROW
VARIABLE _RTAPT-CW-SPAN-COL
VARIABLE _RTAPT-CW-SPAN-COUNT
VARIABLE _RTAPT-CW-SPAN-WORDS
VARIABLE _RTAPT-CW-EXTRAS-A
VARIABLE _RTAPT-CW-EXTRAS-N
VARIABLE _RTAPT-CW-CODEPOINT
VARIABLE _RTAPT-CW-FG
VARIABLE _RTAPT-CW-BG
VARIABLE _RTAPT-CW-ATTRS
VARIABLE _RTAPT-CW-CURSOR-ROW
VARIABLE _RTAPT-CW-CURSOR-COL
VARIABLE _RTAPT-CW-CURSOR-VISIBLE

\ Private feed predicate: every caller must first validate engine storage and
\ return any latched quarantine status.  Only open-feed state remains here.
: _RTAPT-CELL-FEED-READY?  ( engine -- flag )
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CELL-OPEN <>
        IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-CELL <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-O @
    OVER _RTAPT-E.QUEUE-HEAD @ OR
    OVER _RTAPT-E.QUEUE-TAIL @ OR IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ IF DROP 0 EXIT THEN
    DUP _RTAPT-E.CELL-MODE @ _RTAPT-CELL-MODE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COLS @
    OVER _RTAPT-E.ROWS @
    2 PICK _RTAPT-E.CELL-SPANS @
    3 PICK _RTAPT-E.CELLS @
    4 PICK _RTAPT-E.CELL-MODE @ _RTAPT-CELL-COUNTS? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ PT-RET-NONE = IF
        DUP _RTAPT-E.OP-COUNT @
        OVER _RTAPT-E.COPY-USED @ OR
        OVER _RTAPT-E.RET-BYTES @ OR IF DROP 0 EXIT THEN
        DUP _RTAPT-E.DISPOSITION @ PT-COMMIT <> IF DROP 0 EXIT THEN
    ELSE
        DUP _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-E.RET-MODE @ OVER _RTAPT-E.DISPOSITION @
            _RTAPT-MODE-DISPOSITION? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-E.RET-MODE @ PT-RET-DELTA =
        OVER _RTAPT-E.OP-COUNT @ 0= AND IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: _RTAPT-FEED-RESULT  ( status engine -- status )
    _RTAPT-CW-E ! DUP _RTAPT-CW-STATUS !
    DUP RTAPT-S-SESSION-LOST = IF
        DROP RTAPT-S-SESSION-LOST _RTAPT-CW-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    DUP _RTAPT-CW-E @ _RTAPT-E.LAST-STATUS ! ;

: RTAPT-CELL-SPAN-BEGIN  ( row col count cluster-words engine -- status )
    _RTAPT-SPAN-END
    _RTAPT-CW-E ! _RTAPT-CW-SPAN-WORDS ! _RTAPT-CW-SPAN-COUNT !
    _RTAPT-CW-SPAN-COL ! _RTAPT-CW-SPAN-ROW !
    _RTAPT-CW-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CW-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-CW-E @ _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    _RTAPT-CW-E @ _RTAPT-CELL-FEED-READY? 0= IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CW-SPAN-ROW @ _RTAPT-CW-SPAN-COL @ _RTAPT-CW-SPAN-COUNT @
        _RTAPT-CW-SPAN-WORDS @
        _RTAPT-CW-E @ _RTAPT-E.SESSION @ PT-SPAN-BEGIN _RTAPT-PT>STATUS
        _RTAPT-CW-E @ _RTAPT-FEED-RESULT
    DUP RTAPT-S-OK = IF
        _RTAPT-CW-E @ _RTAPT-SPAN-E !
        _RTAPT-CW-SPAN-COUNT @ _RTAPT-SPAN-LEFT !
    THEN ;

\ A cell of the span RTAPT-CELL-SPAN-BEGIN checked for ENGINE, which has
\ cells left.  It need not check the engine's storage or its CELL
\ transaction again: between the span's cells run only this word, the PT
\ cell writers, which write the session's own buffers, and the result
\ record, which writes the last status and, on a lost session, quarantines
\ the engine.  A quarantine is therefore the one change to look for.
: _RTAPT-SPAN-CELL?  ( engine -- flag )
    DUP _RTAPT-SPAN-E @ <> IF DROP 0 EXIT THEN
    _RTAPT-SPAN-LEFT @ 0= IF DROP 0 EXIT THEN
    _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF 0 EXIT THEN
    -1 _RTAPT-SPAN-LEFT +!  -1 ;

\ A cluster cell passes its further scalars as EXTRAS-N u32 values at
\ EXTRAS-A; a cell of one scalar passes 0 0.
: RTAPT-CELL-WRITE
  ( codepoint fg bg attrs extras-a extras-n engine -- status )
    _RTAPT-CW-E ! _RTAPT-CW-EXTRAS-N ! _RTAPT-CW-EXTRAS-A !
    _RTAPT-CW-ATTRS ! _RTAPT-CW-BG !
    _RTAPT-CW-FG ! _RTAPT-CW-CODEPOINT !
    _RTAPT-CW-E @ _RTAPT-SPAN-CELL? 0= IF
        _RTAPT-SPAN-END
        _RTAPT-CW-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
        _RTAPT-CW-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
            _RTAPT-CW-E @ _RTAPT-E.LAST-STATUS @ EXIT
        THEN
        _RTAPT-CW-E @ _RTAPT-CELL-FEED-READY? 0= IF RTAPT-S-BUSY EXIT THEN
    THEN
    _RTAPT-CW-CODEPOINT @ _RTAPT-CW-FG @
    _RTAPT-CW-BG @ _RTAPT-CW-ATTRS @
    _RTAPT-CW-EXTRAS-N @ IF
        _RTAPT-CW-EXTRAS-A @ _RTAPT-CW-EXTRAS-N @
        _RTAPT-CW-E @ _RTAPT-E.SESSION @ PT-CLUSTER-CELL
    ELSE
        _RTAPT-CW-E @ _RTAPT-E.SESSION @ PT-CELL
    THEN _RTAPT-PT>STATUS
        _RTAPT-CW-E @ _RTAPT-FEED-RESULT ;

: RTAPT-CELL-CURSOR  ( row col visible engine -- status )
    _RTAPT-SPAN-END
    _RTAPT-CW-E ! _RTAPT-CW-CURSOR-VISIBLE !
    _RTAPT-CW-CURSOR-COL ! _RTAPT-CW-CURSOR-ROW !
    _RTAPT-CW-E @ _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CW-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-CW-E @ _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    _RTAPT-CW-E @ _RTAPT-CELL-FEED-READY? 0= IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-CW-CURSOR-ROW @ _RTAPT-CW-CURSOR-COL @
    _RTAPT-CW-CURSOR-VISIBLE @
        _RTAPT-CW-E @ _RTAPT-E.SESSION @ PT-CURSOR _RTAPT-PT>STATUS
        _RTAPT-CW-E @ _RTAPT-FEED-RESULT ;

VARIABLE _RTAPT-CA-E
VARIABLE _RTAPT-CA-REASON
VARIABLE _RTAPT-CA-STATUS

: _RTAPT-ABORT-OPEN  ( reason engine -- status )
    _RTAPT-CA-E ! _RTAPT-CA-REASON !
    _RTAPT-CA-REASON @ _RTAPT-CA-E @ _RTAPT-E.SESSION @
        PT-TX-ABORT _RTAPT-PT>STATUS DUP _RTAPT-CA-STATUS !
    RTAPT-S-OK = IF
        _RTAPT-CA-E @ _RTAPT-WIRE-REWIND
        RTAPT-S-OK DUP _RTAPT-CA-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    RTAPT-S-SESSION-LOST _RTAPT-CA-E @ _RTAPT-QUARANTINE-ALL ;

: RTAPT-CELL-ABORT  ( reason engine -- status )
    _RTAPT-SPAN-END
    DUP _RTAPT-CA-E !
    DUP _RTAPT-ENGINE-VALID? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        NIP _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    OVER 0xFFFF U> IF 2DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ DUP RTAPT-UPDATE-IDLE =
    SWAP RTAPT-UPDATE-SEALED = OR IF
        2DROP RTAPT-S-OK DUP _RTAPT-CA-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CELL-OPEN <> IF
        2DROP RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-ABORT-OPEN ;

VARIABLE _RTAPT-CS-E
VARIABLE _RTAPT-CS-P
VARIABLE _RTAPT-CS-COPY
VARIABLE _RTAPT-CS-REPLACE
VARIABLE _RTAPT-CS-MODE
VARIABLE _RTAPT-CS-OPTIONS
VARIABLE _RTAPT-CS-RGBA

: _RTAPT-SEND-REGION  ( -- status )
    _RTAPT-CS-COPY @ _RTAPT-RD.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-RD.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-RD.REGION @
    _RTAPT-CS-COPY @ _RTAPT-RD.X @
    _RTAPT-CS-COPY @ _RTAPT-RD.Y @
    _RTAPT-CS-COPY @ _RTAPT-RD.COLS @
    _RTAPT-CS-COPY @ _RTAPT-RD.ROWS @
    _RTAPT-CS-COPY @ _RTAPT-RD.CLIP-X @
    _RTAPT-CS-COPY @ _RTAPT-RD.CLIP-Y @
    _RTAPT-CS-COPY @ _RTAPT-RD.CLIP-COLS @
    _RTAPT-CS-COPY @ _RTAPT-RD.CLIP-ROWS @
    _RTAPT-CS-COPY @ _RTAPT-RD.Z @
    _RTAPT-CS-COPY @ _RTAPT-RD.FLAGS @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @ PT-REGION-DEFINE _RTAPT-PT>STATUS ;

: _RTAPT-SEND-GLYPH-RUN  ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-COPY @ _RTAPT-LD.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-LD.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-LD.OBJECT @
    _RTAPT-CS-COPY @ _RTAPT-LD.REGION @
    _RTAPT-CS-COPY @ _RTAPT-LD.PARENT @
    _RTAPT-CS-COPY @ _RTAPT-LD.X @
    _RTAPT-CS-COPY @ _RTAPT-LD.Y @
    _RTAPT-CS-COPY @ _RTAPT-LD.COLS @
    _RTAPT-CS-COPY @ _RTAPT-LD.ROWS @
    _RTAPT-CS-COPY @ _RTAPT-LD.Z @
    _RTAPT-CS-COPY @ _RTAPT-LD.VISIBLE @
    _RTAPT-CS-COPY @ _RTAPT-LD.FG-RGBA @ 24 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.FG-RGBA @ 16 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.FG-RGBA @ 8 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.FG-RGBA @ 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.BG-RGBA @ 24 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.BG-RGBA @ 16 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.BG-RGBA @ 8 RSHIFT 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.BG-RGBA @ 0xFF AND
    _RTAPT-CS-COPY @ _RTAPT-LD.ATTRS @
    _RTAPT-CS-COPY @ _RTAPT-LD.TEXT-U @ IF
        _RTAPT-CS-COPY @ _RTAPT-LD.TEXT
        _RTAPT-CS-COPY @ _RTAPT-LD.TEXT-U @
    ELSE 0 0 THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF
        PT-GLYPH-RUN-REPLACE
    ELSE
        PT-GLYPH-RUN-DEFINE
    THEN _RTAPT-PT>STATUS
    0 _RTAPT-CS-REPLACE ! ;

: _RTAPT-READOUT-MODE>PT  ( provider-mode -- pt-mode flag )
    DUP RTAPT-READOUT-INTEGER = IF
        DROP PT-READOUT-INTEGER -1 EXIT
    THEN
    DUP RTAPT-READOUT-FIXED = IF DROP PT-READOUT-FIXED -1 EXIT THEN
    RTAPT-READOUT-PERCENT = IF PT-READOUT-PERCENT -1 EXIT THEN
    0 0 ;

: _RTAPT-METER-MODE>PT  ( provider-mode -- pt-mode flag )
    DUP RTAPT-METER-HORIZONTAL = IF
        DROP PT-METER-HORIZONTAL -1 EXIT
    THEN
    RTAPT-METER-VERTICAL = IF PT-METER-VERTICAL -1 EXIT THEN
    0 0 ;

: _RTAPT-METER-OPTIONS>PT  ( provider-options -- pt-options flag )
    DUP RTAPT-METER-SHOW-VALUE INVERT AND IF DROP 0 0 EXIT THEN
    0 SWAP RTAPT-METER-SHOW-VALUE AND IF
        PT-METER-SHOW-VALUE OR
    THEN -1 ;

: _RTAPT-STATUS-MODE>PT  ( provider-mode -- pt-mode flag )
    DUP RTAPT-STATUS-CIRCLE = IF DROP PT-STATUS-CIRCLE -1 EXIT THEN
    DUP RTAPT-STATUS-SQUARE = IF DROP PT-STATUS-SQUARE -1 EXIT THEN
    RTAPT-STATUS-DIAMOND = IF PT-STATUS-DIAMOND -1 EXIT THEN
    0 0 ;

: _RTAPT-PUSH-RGBA  ( rgba -- red green blue alpha )
    _RTAPT-CS-RGBA !
    _RTAPT-CS-RGBA @ 24 RSHIFT 0xFF AND
    _RTAPT-CS-RGBA @ 16 RSHIFT 0xFF AND
    _RTAPT-CS-RGBA @ 8 RSHIFT 0xFF AND
    _RTAPT-CS-RGBA @ 0xFF AND ;

: _RTAPT-PUSH-INSTRUMENT-COMMON  ( -- common-prefix )
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.ID @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.REGION @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.PARENT @
    \ This is the single low-level geometry seam: map the neutral row/column
    \ tuple to PT's signed x/y plus unsigned cols/rows common prefix.  REGION
    \ owns the independent physical clip; no provider-side conversion or
    \ containment policy is applied here.
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COL @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.ROW @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.WIDTH @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.HEIGHT @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.Z @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VISIBLE @ ;

: _RTAPT-SEND-READOUT  ( -- status )
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-READOUT-MODE>PT 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN _RTAPT-CS-MODE !
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-MODE @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VALUE @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.SCALE @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.UNIT-U @ IF
        _RTAPT-CS-COPY @ _RTAPT-IDC.UNIT
        _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
    ELSE 0 0 THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF
        PT-READOUT-REPLACE
    ELSE
        PT-READOUT-DEFINE
    THEN _RTAPT-PT>STATUS
    0 _RTAPT-CS-MODE ! ;

: _RTAPT-SEND-METER  ( -- status )
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-METER-MODE>PT 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN _RTAPT-CS-MODE !
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
        _RTAPT-METER-OPTIONS>PT 0= IF
        DROP 0 _RTAPT-CS-MODE ! RTAPT-S-INVALID EXIT
    THEN _RTAPT-CS-OPTIONS !
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-MODE @ _RTAPT-CS-OPTIONS @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VALUE @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-METER-REPLACE ELSE PT-METER-DEFINE THEN
        _RTAPT-PT>STATUS
    0 _RTAPT-CS-MODE ! 0 _RTAPT-CS-OPTIONS ! ;

: _RTAPT-SEND-STATUS  ( -- status )
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MODE @
        _RTAPT-STATUS-MODE>PT 0= IF
        DROP RTAPT-S-INVALID EXIT
    THEN _RTAPT-CS-MODE !
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VALUE @ _RTAPT-CS-MODE @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-STATUS-REPLACE ELSE PT-STATUS-DEFINE THEN
        _RTAPT-PT>STATUS
    0 _RTAPT-CS-MODE ! ;

: _RTAPT-SEND-WAVEFORM ( -- status )
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VALUE @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-WAVEFORM-REPLACE ELSE PT-WAVEFORM-DEFINE THEN _RTAPT-PT>STATUS ;

: _RTAPT-SEND-PLOT ( -- status )
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.SERIES-ID @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MINIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.MAXIMUM @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-B @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-PLOT-REPLACE ELSE PT-PLOT-DEFINE THEN _RTAPT-PT>STATUS ;

\ A line's copy keeps its points, native cell pairs as PT takes them, where
\ a READOUT's keeps its unit.  Capture never replaces a line.
: _RTAPT-SEND-POLYLINE ( -- status )
    _RTAPT-CS-REPLACE @ IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-VECTOR AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-PUSH-INSTRUMENT-COMMON
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.VALUE @
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.COLOR-A @ _RTAPT-PUSH-RGBA
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.OPTIONS @
    _RTAPT-CS-COPY @ _RTAPT-IDC.UNIT
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.UNIT-U @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @ PT-POLYLINE-DEFINE _RTAPT-PT>STATUS ;

: _RTAPT-SEND-INSTRUMENT-FINISH  ( status -- status )
    0 _RTAPT-CS-REPLACE ! 0 _RTAPT-CS-MODE !
    0 _RTAPT-CS-OPTIONS ! 0 _RTAPT-CS-RGBA ! ;

: _RTAPT-SEND-INSTRUMENT  ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-WAVEFORM = IF
        _RTAPT-SEND-WAVEFORM _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-PLOT = IF
        _RTAPT-SEND-PLOT _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @ RTAPT-INSTRUMENT-POLYLINE = IF
        _RTAPT-SEND-POLYLINE _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-READOUT = IF
        _RTAPT-SEND-READOUT _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-METER = IF
        _RTAPT-SEND-METER _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-INSTRUMENT.KIND @
        RTAPT-INSTRUMENT-STATUS = IF
        _RTAPT-SEND-STATUS _RTAPT-SEND-INSTRUMENT-FINISH EXIT
    THEN
    RTAPT-S-INVALID _RTAPT-SEND-INSTRUMENT-FINISH ;

: _RTAPT-SEND-STATIC ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-COPY @ _RTAPT-CS-P @ _RTAPT-P.COPY-U @
        _RTAPT-STATIC-COPY-SHAPE? 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        _RTAPT-CS-COPY @ _RTAPT-STATIC-FEATURE-OK? 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-STATIC.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.ID @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.REGION @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.PARENT @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.COL @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.ROW @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.WIDTH @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.HEIGHT @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.Z @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.VISIBLE @ IF 1 ELSE 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-STATIC.KIND @
    DUP RTAPT-STATIC-SCROLLBAR = IF
        DROP
        _RTAPT-CS-COPY @ _RTAPT-STATIC.CHROME-FLAGS @
        _RTAPT-CS-COPY @ _RTAPT-STATIC.SCROLL-TOTAL @
        _RTAPT-CS-COPY @ _RTAPT-STATIC.SCROLL-OFFSET @
        _RTAPT-CS-COPY @ _RTAPT-STATIC.SCROLL-VISIBLE @
        _RTAPT-CS-E @ _RTAPT-E.SESSION @
        _RTAPT-CS-REPLACE @ IF
            PT-SCROLLBAR-REPLACE ELSE PT-SCROLLBAR-DEFINE
        THEN _RTAPT-PT>STATUS
        0 _RTAPT-CS-REPLACE ! EXIT
    THEN
    RTAPT-STATIC-DIVIDER = IF
        _RTAPT-CS-COPY @ _RTAPT-STATIC.CHROME-FLAGS @
        _RTAPT-CS-E @ _RTAPT-E.SESSION @
        _RTAPT-CS-REPLACE @ IF
            PT-DIVIDER-REPLACE ELSE PT-DIVIDER-DEFINE
        THEN _RTAPT-PT>STATUS
        0 _RTAPT-CS-REPLACE ! EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-STATIC.LABEL-COLS @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.SEVERITY @
    _RTAPT-CS-COPY @ _RTAPT-STATIC.EMPHASIZED @ IF 1 ELSE 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-STATIC.LABEL-U @ IF
        _RTAPT-CS-COPY @ RTAPT-STATIC-SIZE +
        _RTAPT-CS-COPY @ _RTAPT-STATIC.LABEL-U @
    ELSE 0 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-STATIC.VALUE-U @ IF
        _RTAPT-CS-COPY @ RTAPT-STATIC-SIZE +
        _RTAPT-CS-COPY @ _RTAPT-STATIC.LABEL-U @ +
        _RTAPT-CS-COPY @ _RTAPT-STATIC.VALUE-U @
    ELSE 0 0 THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF
        PT-STATUS-FIELD-REPLACE ELSE PT-STATUS-FIELD-DEFINE
    THEN _RTAPT-PT>STATUS
    0 _RTAPT-CS-REPLACE ! ;

: _RTAPT-IMAGE-FIT>PT  ( fit -- pt-fit )
    DUP RTAPT-IMAGE-FIT-CONTAIN = IF DROP PT-IMAGE-FIT-CONTAIN EXIT THEN
    RTAPT-IMAGE-FIT-COVER = IF PT-IMAGE-FIT-COVER EXIT THEN
    PT-IMAGE-FIT-STRETCH ;

: _RTAPT-SEND-IMAGE ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        RTAPT-F-IMAGE AND 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-CS-P @ _RTAPT-P.COPY-U @
        _RTAPT-IMAGE-COPY-SHAPE? 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.ID @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.REGION @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.PARENT @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.COL @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.ROW @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.WIDTH @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.HEIGHT @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.Z @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.VISIBLE @ IF 1 ELSE 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.RESOURCE @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.FIT @ _RTAPT-IMAGE-FIT>PT
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.OPACITY @
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.BACKDROP @ IF PT-IMAGE-BACKDROP ELSE 0 THEN
        PT-IMAGE-CLIP OR
    _RTAPT-CS-COPY @ _RTAPT-IMAGE.CLIP-COLS @ IF
        _RTAPT-CS-COPY @ _RTAPT-IMAGE.CLIP-X @
        _RTAPT-CS-COPY @ _RTAPT-IMAGE.CLIP-Y @
        _RTAPT-CS-COPY @ _RTAPT-IMAGE.CLIP-COLS @
        _RTAPT-CS-COPY @ _RTAPT-IMAGE.CLIP-ROWS @
    ELSE
        0 0 _RTAPT-CS-COPY @ _RTAPT-IMAGE.WIDTH @
        _RTAPT-CS-COPY @ _RTAPT-IMAGE.HEIGHT @
    THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-IMAGE-REPLACE ELSE PT-IMAGE-DEFINE THEN
        _RTAPT-PT>STATUS
    0 _RTAPT-CS-REPLACE ! ;

: _RTAPT-SEND-PANE ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        RTAPT-F-PANES AND 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-CS-P @ _RTAPT-P.COPY-U @
        _RTAPT-PANE-COPY-SHAPE? 0= IF
        0 _RTAPT-CS-REPLACE ! RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-PANE.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-PANE.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-PANE.ID @
    _RTAPT-CS-COPY @ _RTAPT-PANE.REGION @
    _RTAPT-CS-COPY @ _RTAPT-PANE.PARENT @
    _RTAPT-CS-COPY @ _RTAPT-PANE.COL @
    _RTAPT-CS-COPY @ _RTAPT-PANE.ROW @
    _RTAPT-CS-COPY @ _RTAPT-PANE.WIDTH @
    _RTAPT-CS-COPY @ _RTAPT-PANE.HEIGHT @
    _RTAPT-CS-COPY @ _RTAPT-PANE.Z @
    _RTAPT-CS-COPY @ _RTAPT-PANE.VISIBLE @ IF 1 ELSE 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-PANE.CONTENT-REGION @
    _RTAPT-CS-COPY @ _RTAPT-PANE.CONTENT-COL @
    _RTAPT-CS-COPY @ _RTAPT-PANE.CONTENT-ROW @
    _RTAPT-CS-COPY @ _RTAPT-PANE.CONTENT-WIDTH @
    _RTAPT-CS-COPY @ _RTAPT-PANE.CONTENT-HEIGHT @
    _RTAPT-CS-COPY @ _RTAPT-PANE.FOCUSED @ IF PT-PANE-FOCUSED ELSE 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-PANE.TITLE-U @ IF
        _RTAPT-CS-COPY @ RTAPT-PANE-SIZE +
        _RTAPT-CS-COPY @ _RTAPT-PANE.TITLE-U @
    ELSE 0 0 THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF
        PT-PANE-REPLACE ELSE PT-PANE-DEFINE
    THEN _RTAPT-PT>STATUS
    0 _RTAPT-CS-REPLACE ! ;


: _RTAPT-CONTROL-KIND>PT  ( provider-kind -- pt-kind flag )
    DUP RTAPT-CONTROL-TASKBAR = IF DROP PT-CONTROL-TASKBAR -1 EXIT THEN
    DUP RTAPT-CONTROL-TASK = IF DROP PT-CONTROL-TASK -1 EXIT THEN
    DUP RTAPT-CONTROL-LAUNCHER = IF DROP PT-CONTROL-LAUNCHER -1 EXIT THEN
    DUP RTAPT-CONTROL-FIELD = IF DROP PT-CONTROL-FIELD -1 EXIT THEN
    DUP RTAPT-CONTROL-DIALOG = IF DROP PT-CONTROL-DIALOG -1 EXIT THEN
    DUP RTAPT-CONTROL-BUTTON = IF DROP PT-CONTROL-BUTTON -1 EXIT THEN
    DUP RTAPT-CONTROL-MENUBAR = IF
        DROP PT-CONTROL-MENU-BAR -1 EXIT
    THEN
    DUP RTAPT-CONTROL-MENU = IF DROP PT-CONTROL-MENU -1 EXIT THEN
    DUP RTAPT-CONTROL-ITEM = IF DROP PT-CONTROL-MENU-ITEM -1 EXIT THEN
    DUP RTAPT-CONTROL-SEPARATOR = IF
        DROP PT-CONTROL-MENU-SEPARATOR -1 EXIT
    THEN
    DUP RTAPT-CONTROL-TEXT-AREA = IF
        DROP PT-CONTROL-TEXT-AREA -1 EXIT
    THEN
    DUP RTAPT-CONTROL-TEXT-GRID = IF
        DROP PT-CONTROL-TEXT-GRID -1 EXIT
    THEN
    DUP RTAPT-CONTROL-TABSET = IF
        DROP PT-CONTROL-TABSET -1 EXIT
    THEN
    DUP RTAPT-CONTROL-ITEM-VIEW = IF
        DROP PT-CONTROL-ITEM-VIEW -1 EXIT
    THEN
    DUP RTAPT-CONTROL-DOCUMENT = IF
        DROP PT-CONTROL-DOCUMENT -1 EXIT
    THEN
    RTAPT-CONTROL-TAB = IF
        PT-CONTROL-TAB -1 EXIT
    THEN
    0 0 ;

: _RTAPT-CONTROL-STATE>PT  ( provider-state -- pt-state )
    0 SWAP
    DUP RTAPT-CONTROL-F-VISIBLE AND IF
        SWAP PT-CONTROL-F-VISIBLE OR SWAP
    THEN
    DUP RTAPT-CONTROL-F-ENABLED AND IF
        SWAP PT-CONTROL-F-ENABLED OR SWAP
    THEN
    DUP RTAPT-CONTROL-F-OPEN AND IF
        SWAP PT-CONTROL-F-OPEN OR SWAP
    THEN
    DUP RTAPT-CONTROL-F-SELECTED AND IF
        SWAP PT-CONTROL-F-SELECTED OR SWAP
    THEN
    DUP RTAPT-CONTROL-F-CHECKED AND IF
        SWAP PT-CONTROL-F-CHECKED OR SWAP
    THEN
    DUP RTAPT-CONTROL-F-MINIMIZED AND IF
        SWAP PT-CONTROL-F-MINIMIZED OR SWAP
    THEN
    DROP ;

: _RTAPT-SEND-CONTROL  ( replace? -- status )
    _RTAPT-CS-REPLACE !
    _RTAPT-CS-COPY @ _RTAPT-CS-P @ _RTAPT-P.COPY-U @
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @
        _RTAPT-CONTROL-COPY-CONTENT-STATUS
    DUP RTAPT-S-OK <> IF 0 _RTAPT-CS-REPLACE ! EXIT THEN DROP
    _RTAPT-CS-COPY @ _RTAPT-CD.KIND @ DUP RTAPT-CONTROL-FIELD =
        SWAP RTAPT-CONTROL-DIALOG = OR IF
        _RTAPT-CS-COPY @ _RTAPT-CS-P @ _RTAPT-P.COPY-U @
            _RTAPT-CONTROL-COPY-SHAPE? 0= IF
            0 _RTAPT-CS-REPLACE ! RTAPT-S-INVALID EXIT
        THEN
    THEN
    _RTAPT-CS-COPY @ _RTAPT-CD.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-CD.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-CD.CONTROL @
    _RTAPT-CS-COPY @ _RTAPT-CD.KIND @ _RTAPT-CONTROL-KIND>PT 0= IF
        2DROP 2DROP 0 _RTAPT-CS-REPLACE ! RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-CS-COPY @ _RTAPT-CD.STATE @ _RTAPT-CONTROL-STATE>PT
    _RTAPT-CS-COPY @ _RTAPT-CD.Z @
    _RTAPT-CS-COPY @ _RTAPT-CD.REGION @
    _RTAPT-CS-COPY @ _RTAPT-CD.PARENT @
    _RTAPT-CS-COPY @ _RTAPT-CD.ORDER @
    _RTAPT-CS-COPY @ _RTAPT-CD.X @
    _RTAPT-CS-COPY @ _RTAPT-CD.Y @
    _RTAPT-CS-COPY @ _RTAPT-CD.COLS @
    _RTAPT-CS-COPY @ _RTAPT-CD.ROWS @
    _RTAPT-CS-COPY @ _RTAPT-CD.LABEL-U @ IF
        _RTAPT-CS-COPY @ _RTAPT-CD.TEXT
        _RTAPT-CS-COPY @ _RTAPT-CD.LABEL-U @
    ELSE 0 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-CD.SHORTCUT-U @ IF
        _RTAPT-CS-COPY @ _RTAPT-CD.TEXT
        _RTAPT-CS-COPY @ _RTAPT-CD.LABEL-U @ +
        _RTAPT-CS-COPY @ _RTAPT-CD.SHORTCUT-U @
    ELSE 0 0 THEN
    _RTAPT-CS-COPY @ _RTAPT-CD.CONTENT-U @ IF
        _RTAPT-CS-COPY @ _RTAPT-CD.TEXT
        _RTAPT-CS-COPY @ _RTAPT-CD.LABEL-U @ +
        _RTAPT-CS-COPY @ _RTAPT-CD.SHORTCUT-U @ +
        _RTAPT-CS-COPY @ _RTAPT-CD.CONTENT-U @
    ELSE 0 0 THEN
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-REPLACE @ IF PT-CONTROL-REPLACE ELSE PT-CONTROL-DEFINE THEN
        _RTAPT-PT>STATUS
    0 _RTAPT-CS-REPLACE ! ;

: _RTAPT-SEND-DROP  ( -- status )
    _RTAPT-CS-COPY @ _RTAPT-XD.OWNER @
    _RTAPT-CS-COPY @ _RTAPT-XD.GENERATION @
    _RTAPT-CS-COPY @ _RTAPT-XD.ID @
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DROP = IF
        PT-REGION-DROP
    ELSE PT-CONTROL-DROP THEN _RTAPT-PT>STATUS ;

\ Copy shape and full dependency audit are required before the publication loop.
: _RTAPT-SEND-SERIES ( -- status )
    _RTAPT-CS-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-SERIES AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    _RTAPT-CS-COPY @ @ _RTAPT-CS-COPY @ 8 + @ _RTAPT-CS-COPY @ 16 + @
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-SERIES-DEFINE = IF
        _RTAPT-CS-COPY @ 24 + @ _RTAPT-CS-COPY @ 32 + @ _RTAPT-CS-COPY @ 40 + @
        _RTAPT-CS-E @ _RTAPT-E.SESSION @ PT-SERIES-DEFINE _RTAPT-PT>STATUS EXIT
    THEN
    _RTAPT-CS-COPY @ 24 + @ _RTAPT-CS-COPY @ 32 + @
    _RTAPT-CS-COPY @ 48 + _RTAPT-CS-P @ _RTAPT-P.COPY-U @ 48 -
    _RTAPT-CS-E @ _RTAPT-E.SESSION @
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-SERIES-REPLACE = IF
        PT-SERIES-REPLACE ELSE PT-SERIES-APPEND THEN _RTAPT-PT>STATUS ;

: _RTAPT-SEND-CAPTURED  ( op-record engine -- status )
    _RTAPT-CS-E ! DUP _RTAPT-CS-P !
    _RTAPT-P.COPY-OFF @ _RTAPT-CS-E @ _RTAPT-E.COPY-A @ +
        _RTAPT-CS-COPY !
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-SERIES-OP? IF _RTAPT-SEND-SERIES EXIT THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-REGION-DEFINE = IF
        _RTAPT-SEND-REGION EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-GLYPH-RUN-DEFINE = IF
        0 _RTAPT-SEND-GLYPH-RUN EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-GLYPH-RUN-REPLACE = IF
        -1 _RTAPT-SEND-GLYPH-RUN EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-DEFINE = IF
        0 _RTAPT-SEND-CONTROL EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-CONTROL-REPLACE = IF
        -1 _RTAPT-SEND-CONTROL EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-DROP-OP? IF
        _RTAPT-SEND-DROP EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-PANE-DEFINE = IF
        0 _RTAPT-SEND-PANE EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-PANE-REPLACE = IF
        -1 _RTAPT-SEND-PANE EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-STATIC-DEFINE = IF
        0 _RTAPT-SEND-STATIC EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-STATIC-REPLACE = IF
        -1 _RTAPT-SEND-STATIC EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-IMAGE-DEFINE = IF
        0 _RTAPT-SEND-IMAGE EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-IMAGE-REPLACE = IF
        -1 _RTAPT-SEND-IMAGE EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-INSTRUMENT-DEFINE = IF
        0 _RTAPT-SEND-INSTRUMENT EXIT
    THEN
    _RTAPT-CS-P @ _RTAPT-P.KIND @ _RTAPT-OP-INSTRUMENT-REPLACE = IF
        -1 _RTAPT-SEND-INSTRUMENT EXIT
    THEN
    RTAPT-S-INVALID ;

1 CONSTANT _RTAPT-ABORT-SERIALIZATION
VARIABLE _RTAPT-CM-E
VARIABLE _RTAPT-CM-STATUS

: _RTAPT-COMMIT-READY?  ( engine -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CELL-OPEN <>
        IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-O @
    OVER _RTAPT-E.QUEUE-HEAD @ OR
    OVER _RTAPT-E.QUEUE-TAIL @ OR IF DROP 0 EXIT THEN
    DUP _RTAPT-E.SEND-INDEX @ IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COLS @
    OVER _RTAPT-E.ROWS @
    2 PICK _RTAPT-E.CELL-SPANS @
    3 PICK _RTAPT-E.CELLS @
    4 PICK _RTAPT-E.CELL-MODE @ _RTAPT-CELL-COUNTS? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.RET-MODE @ PT-RET-NONE = IF
        DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-CELL <> IF DROP 0 EXIT THEN
        DUP _RTAPT-E.CELL-MODE @ _RTAPT-CELL-MODE? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-E.OP-COUNT @
        OVER _RTAPT-E.COPY-USED @ OR
        OVER _RTAPT-E.RET-BYTES @ OR IF DROP 0 EXIT THEN
        DUP _RTAPT-E.DISPOSITION @ PT-COMMIT <> IF DROP 0 EXIT THEN
    ELSE
        DUP _RTAPT-E.RET-MODE @ _RTAPT-MODE? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-E.RET-MODE @ OVER _RTAPT-E.DISPOSITION @
            _RTAPT-MODE-DISPOSITION? 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-E.RET-MODE @ PT-RET-DELTA =
        OVER _RTAPT-E.OP-COUNT @ 0= AND IF DROP 0 EXIT THEN
        DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-CELL = IF
            DUP _RTAPT-E.CELL-MODE @ _RTAPT-CELL-MODE? 0=
                IF DROP 0 EXIT THEN
        ELSE
            DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-RETAINED <>
                IF DROP 0 EXIT THEN
            DUP _RTAPT-E.CELL-MODE @ PT-CELL-NONE <>
            OVER _RTAPT-E.CELL-SPANS @ OR
            OVER _RTAPT-E.CELLS @ OR IF DROP 0 EXIT THEN
        THEN
    THEN
    DROP -1 ;

: _RTAPT-COMMIT-FAILED  ( original-status engine -- status )
    _RTAPT-CM-E ! _RTAPT-CM-STATUS !
    _RTAPT-ABORT-SERIALIZATION _RTAPT-CM-E @ _RTAPT-ABORT-OPEN
    DUP RTAPT-S-OK <> IF DROP
        RTAPT-S-SESSION-LOST _RTAPT-CM-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN DROP
    _RTAPT-CM-STATUS @ DUP _RTAPT-CM-E @ _RTAPT-E.LAST-STATUS ! ;

: RTAPT-CELL-COMMIT  ( engine -- status )
    _RTPROF-PH-OTHER _RTPROF-MARK
    _RTAPT-SPAN-END
    DUP _RTAPT-CM-E ! _RTAPT-ENGINE-STORAGE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-CM-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-CM-E @ _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    _RTAPT-CM-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CELL-OPEN <>
        IF RTAPT-S-BUSY EXIT THEN
    _RTPROF-PH-COMMIT-PRECHECK _RTPROF-MARK
    _RTAPT-CM-E @ _RTAPT-COMMIT-READY?
    _RTPROF-PH-OTHER _RTPROF-MARK
    0= IF
        RTAPT-S-INVALID _RTAPT-CM-E @ _RTAPT-COMMIT-FAILED EXIT
    THEN
    _RTPROF-PH-RTAPT-AUDIT _RTPROF-MARK
    _RTAPT-CM-E @ _RTAPT-E.COLS @
    _RTAPT-CM-E @ _RTAPT-E.ROWS @ _RTAPT-CM-E @
        _RTAPT-PUBLICATION-AUDIT?
    _RTPROF-PH-OTHER _RTPROF-MARK
    0= IF
        RTAPT-S-INVALID _RTAPT-CM-E @ _RTAPT-COMMIT-FAILED EXIT
    THEN
    _RTAPT-CM-E @ _RTAPT-E.RET-MODE @ PT-RET-NONE <> IF
        _RTPROF-PH-WIRE-ENCODE _RTPROF-MARK
    THEN
    BEGIN
        _RTAPT-CM-E @ _RTAPT-E.SEND-INDEX @
        _RTAPT-CM-E @ _RTAPT-E.OP-COUNT @ U<
    WHILE
        _RTAPT-CM-E @ _RTAPT-E.SEND-INDEX @ _RTAPT-CM-E @ _RTAPT-OP-NTH
        _RTAPT-CM-E @ _RTAPT-SEND-CAPTURED
        DUP RTAPT-S-OK <> IF
            _RTPROF-PH-OTHER _RTPROF-MARK
            _RTAPT-CM-E @ _RTAPT-COMMIT-FAILED EXIT
        THEN DROP
        1 _RTAPT-CM-E @ _RTAPT-E.SEND-INDEX +!
    REPEAT
    _RTAPT-CM-E @ _RTAPT-E.DISPOSITION @
        _RTAPT-CM-E @ _RTAPT-E.SESSION @ PT-PRESENT-COMMIT _RTAPT-PT>STATUS
    _RTPROF-PH-OTHER _RTPROF-MARK
    DUP RTAPT-S-OK <> IF _RTAPT-CM-E @ _RTAPT-COMMIT-FAILED EXIT THEN DROP
    RTAPT-UPDATE-AWAITING _RTAPT-CM-E @ _RTAPT-E.UPDATE-STATE !
    _RTAPT-ACTIVE-OUTPUT _RTAPT-CM-E @ _RTAPT-E.ACTIVE-KIND !
    RTAPT-S-OK DUP _RTAPT-CM-E @ _RTAPT-E.LAST-STATUS ! ;

\ =====================================================================
\  PT lifecycle completion reconciliation
\ =====================================================================

VARIABLE _RTAPT-ST-E
VARIABLE _RTAPT-ST-O
VARIABLE _RTAPT-ST-PT
VARIABLE _RTAPT-ST-HAS
VARIABLE _RTAPT-ST-TOMBSTONE
VARIABLE _RTAPT-ST-STATE

: _RTAPT-LAST-RESULT!  ( wire-status detail revision engine -- )
    >R
    R@ _RTAPT-E.LAST-REVISION !
    R@ _RTAPT-E.LAST-DETAIL !
    R> _RTAPT-E.LAST-WIRE ! ;

: _RTAPT-ACTIVE-CLEAR  ( engine -- )
    DUP _RTAPT-E.ACTIVE-O OFF
    _RTAPT-ACTIVE-NONE SWAP _RTAPT-E.ACTIVE-KIND ! ;

VARIABLE _RTAPT-CLA-E
VARIABLE _RTAPT-CLA-ENTRY
VARIABLE _RTAPT-CLA-META
VARIABLE _RTAPT-CLA-OLD-USED
VARIABLE _RTAPT-CLA-WRITE

: _RTAPT-CONTROL-LEDGER-CLEAR-HIDDEN  ( engine -- )
    DUP _RTAPT-CLA-E ! _RTAPT-E.CONTROL-LEDGER-USED @
        DUP _RTAPT-CLA-OLD-USED !
    0 _RTAPT-CLA-WRITE !
    0 ?DO
        I _RTAPT-CLA-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY !
        DUP _RTAPT-CL.META @ _RTAPT-CL-HIDDEN INVERT AND
            DUP _RTAPT-CLA-META ! SWAP _RTAPT-CL.META !
        0 _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS !
        0 _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 !
        _RTAPT-CLA-META @ _RTAPT-CL-ACTIVE AND IF
            _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
                _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY @ <> IF
                _RTAPT-CLA-ENTRY @ SWAP
                    RTAPT-CONTROL-LEDGER-SIZE MOVE
            ELSE DROP THEN
            1 _RTAPT-CLA-WRITE +!
        THEN
    LOOP
    _RTAPT-CLA-WRITE @ _RTAPT-CLA-OLD-USED @ U< IF
        _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
            _RTAPT-CONTROL-LEDGER-NTH
        _RTAPT-CLA-OLD-USED @ _RTAPT-CLA-WRITE @ -
            RTAPT-CONTROL-LEDGER-SIZE * 0 FILL
    THEN
    _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
        _RTAPT-E.CONTROL-LEDGER-USED ! ;

: _RTAPT-CONTROL-LEDGER-CLONE-ACTIVE  ( engine -- )
    DUP _RTAPT-CONTROL-LEDGER-CLEAR-HIDDEN
    DUP _RTAPT-CLA-E ! _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLA-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY !
        DUP _RTAPT-CL.ACTIVE-ITEMS @
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS !
        DUP _RTAPT-CL.ACTIVE-UTF8 @
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 !
        _RTAPT-CL.META DUP @ _RTAPT-CL-HIDDEN OR SWAP !
    LOOP ;

: _RTAPT-CONTROL-LEDGER-PROMOTE-HIDDEN  ( engine -- )
    DUP _RTAPT-CLA-E ! _RTAPT-E.CONTROL-LEDGER-USED @
        DUP _RTAPT-CLA-OLD-USED !
    0 _RTAPT-CLA-WRITE !
    0 ?DO
        I _RTAPT-CLA-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY !
        DUP _RTAPT-CL.META @ _RTAPT-CL-HIDDEN AND IF
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS @
                _RTAPT-CLA-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS !
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 @
                _RTAPT-CLA-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 !
            0 _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS !
            0 _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 !
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.META @
                _RTAPT-CL-KIND-MASK AND _RTAPT-CL-ACTIVE OR
                _RTAPT-CLA-ENTRY @ _RTAPT-CL.META !
            _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
                _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY @ <> IF
                _RTAPT-CLA-ENTRY @ SWAP
                    RTAPT-CONTROL-LEDGER-SIZE MOVE
            ELSE DROP THEN
            1 _RTAPT-CLA-WRITE +!
        THEN DROP
    LOOP
    _RTAPT-CLA-WRITE @ _RTAPT-CLA-OLD-USED @ U< IF
        _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
            _RTAPT-CONTROL-LEDGER-NTH
        _RTAPT-CLA-OLD-USED @ _RTAPT-CLA-WRITE @ -
            RTAPT-CONTROL-LEDGER-SIZE * 0 FILL
    THEN
    _RTAPT-CLA-WRITE @ _RTAPT-CLA-E @
        _RTAPT-E.CONTROL-LEDGER-USED ! ;

VARIABLE _RTAPT-CLI-E
VARIABLE _RTAPT-CLI-P
VARIABLE _RTAPT-CLI-COPY
VARIABLE _RTAPT-CLI-O
VARIABLE _RTAPT-CLI-CONTROL
VARIABLE _RTAPT-CLI-KIND
VARIABLE _RTAPT-CLI-UTF8
VARIABLE _RTAPT-CLI-POS
VARIABLE _RTAPT-CLI-USED
VARIABLE _RTAPT-CLI-ENTRY
VARIABLE _RTAPT-CLI-ACTIVE

: _RTAPT-CONTROL-LEDGER-INSERT?  ( op copy active? engine -- flag )
    _RTAPT-CLI-E ! _RTAPT-CLI-ACTIVE !
    _RTAPT-CLI-COPY ! _RTAPT-CLI-P !
    _RTAPT-CLI-P @ _RTAPT-P.OWNER-SLOT @
        _RTAPT-CLI-E @ _RTAPT-OWNER-NTH _RTAPT-CLI-O !
    _RTAPT-CLI-COPY @ _RTAPT-CD.CONTROL @ DUP 0= IF DROP 0 EXIT THEN
        _RTAPT-CLI-CONTROL !
    _RTAPT-CLI-COPY @ _RTAPT-CD.KIND @ DUP
        _RTAPT-CONTROL-KIND-SCALAR? 0= IF DROP 0 EXIT THEN
        _RTAPT-CLI-KIND !
    _RTAPT-CLI-COPY @ _RTAPT-CD.LABEL-U @
    _RTAPT-CLI-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CLI-COPY @ _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
        _RTAPT-CLI-UTF8 !
    _RTAPT-CLI-E @ _RTAPT-E.CONTROL-LEDGER-USED @
        DUP _RTAPT-CLI-USED !
    _RTAPT-CLI-E @ _RTAPT-E.CONTROL-LEDGER-CAP @ U< 0= IF 0 EXIT THEN
    _RTAPT-CLI-USED @ _RTAPT-CLI-POS !
    _RTAPT-CLI-USED @ 0 ?DO
        I _RTAPT-CLI-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLI-ENTRY ! _RTAPT-CL.OWNER-SLOT @
        DUP _RTAPT-CLI-O @ U> IF DROP I _RTAPT-CLI-POS ! LEAVE THEN
        _RTAPT-CLI-O @ = IF
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.CONTROL @
            DUP _RTAPT-CLI-CONTROL @ = IF DROP 0 UNLOOP EXIT THEN
            _RTAPT-CLI-CONTROL @ U> IF I _RTAPT-CLI-POS ! LEAVE THEN
        THEN
    LOOP
    _RTAPT-CLI-POS @ _RTAPT-CLI-E @ _RTAPT-CONTROL-LEDGER-NTH
        _RTAPT-CLI-ENTRY !
    _RTAPT-CLI-POS @ _RTAPT-CLI-USED @ U< IF
        _RTAPT-CLI-ENTRY @ DUP RTAPT-CONTROL-LEDGER-SIZE +
        _RTAPT-CLI-USED @ _RTAPT-CLI-POS @ -
            RTAPT-CONTROL-LEDGER-SIZE * MOVE
    THEN
    _RTAPT-CLI-ENTRY @ RTAPT-CONTROL-LEDGER-SIZE 0 FILL
    _RTAPT-CLI-O @ _RTAPT-CLI-ENTRY @ _RTAPT-CL.OWNER-SLOT !
    _RTAPT-CLI-COPY @ _RTAPT-CD.GENERATION @
        _RTAPT-CLI-ENTRY @ _RTAPT-CL.GENERATION !
    _RTAPT-CLI-CONTROL @ _RTAPT-CLI-ENTRY @ _RTAPT-CL.CONTROL !
    _RTAPT-CLI-ACTIVE @ IF
        _RTAPT-CLI-KIND @ _RTAPT-CL-ACTIVE OR
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.META !
        _RTAPT-CLI-COPY @ _RTAPT-CD.CONTENT-ITEMS @
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS !
        _RTAPT-CLI-UTF8 @ _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 !
    ELSE
        _RTAPT-CLI-KIND @ _RTAPT-CL-HIDDEN OR
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.META !
        _RTAPT-CLI-COPY @ _RTAPT-CD.CONTENT-ITEMS @
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.HIDDEN-ITEMS !
        _RTAPT-CLI-UTF8 @ _RTAPT-CLI-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 !
    THEN
    _RTAPT-CLI-USED @ 1+ _RTAPT-CLI-E @
        _RTAPT-E.CONTROL-LEDGER-USED ! -1 ;

: _RTAPT-CONTROL-LEDGER-INSERT-HIDDEN?  ( op copy engine -- flag )
    0 SWAP _RTAPT-CONTROL-LEDGER-INSERT? ;

: _RTAPT-CONTROL-LEDGER-INSERT-ACTIVE?  ( op copy engine -- flag )
    -1 SWAP _RTAPT-CONTROL-LEDGER-INSERT? ;

: _RTAPT-CONTROL-LEDGER-REPLACE-ACTIVE?  ( op copy engine -- flag )
    _RTAPT-CLI-E ! _RTAPT-CLI-COPY ! _RTAPT-CLI-P !
    _RTAPT-CLI-P @ _RTAPT-P.OWNER-SLOT @
        _RTAPT-CLI-E @ _RTAPT-OWNER-NTH _RTAPT-CLI-O !
    _RTAPT-CLI-O @
    _RTAPT-CLI-COPY @ _RTAPT-CD.GENERATION @
    _RTAPT-CLI-COPY @ _RTAPT-CD.CONTROL @ _RTAPT-CLI-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-CLI-ENTRY ! _RTAPT-CL.META @
        DUP _RTAPT-CL-ACTIVE AND 0= IF DROP 0 EXIT THEN
        _RTAPT-CL-KIND-MASK AND
        _RTAPT-CLI-COPY @ _RTAPT-CD.KIND @ <> IF 0 EXIT THEN
    _RTAPT-CLI-COPY @ _RTAPT-CD.LABEL-U @
    _RTAPT-CLI-COPY @ _RTAPT-CD.SHORTCUT-U @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN
    _RTAPT-CLI-COPY @ _RTAPT-CD.CONTENT-UTF8 @ _RTAPT-UADD?
        0= IF DROP 0 EXIT THEN DUP _RTAPT-U32? 0= IF DROP 0 EXIT THEN
        _RTAPT-CLI-UTF8 !
    _RTAPT-CLI-COPY @ _RTAPT-CD.CONTENT-ITEMS @
        _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS !
    _RTAPT-CLI-UTF8 @ _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 ! -1 ;

\ A DELTA drop takes the control out of the active target.  A control the
\ hidden target also holds keeps its entry for that target; otherwise the
\ entry goes and the sorted entries after it move down one place.
: _RTAPT-CONTROL-LEDGER-DROP-ACTIVE?  ( op copy engine -- flag )
    _RTAPT-CLI-E ! _RTAPT-CLI-COPY ! _RTAPT-CLI-P !
    _RTAPT-CLI-P @ _RTAPT-P.OWNER-SLOT @ _RTAPT-CLI-E @ _RTAPT-OWNER-NTH
    _RTAPT-CLI-COPY @ _RTAPT-XD.GENERATION @
    _RTAPT-CLI-COPY @ _RTAPT-XD.ID @ _RTAPT-CLI-E @
        _RTAPT-CONTROL-LEDGER-FIND DUP 0= IF DROP 0 EXIT THEN
        DUP _RTAPT-CLI-ENTRY ! _RTAPT-CL.META @
        DUP _RTAPT-CL-ACTIVE AND 0= IF DROP 0 EXIT THEN
    _RTAPT-CL-HIDDEN AND IF
        _RTAPT-CLI-ENTRY @ _RTAPT-CL.META @ _RTAPT-CL-ACTIVE INVERT AND
            _RTAPT-CLI-ENTRY @ _RTAPT-CL.META !
        0 _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-ITEMS !
        0 _RTAPT-CLI-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 ! -1 EXIT
    THEN
    _RTAPT-CLI-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 1- _RTAPT-CLI-USED !
    _RTAPT-CLI-ENTRY @ RTAPT-CONTROL-LEDGER-SIZE + _RTAPT-CLI-ENTRY @
    _RTAPT-CLI-USED @ _RTAPT-CLI-E @ _RTAPT-CONTROL-LEDGER-NTH
        _RTAPT-CLI-ENTRY @ - MOVE
    _RTAPT-CLI-USED @ _RTAPT-CLI-E @ _RTAPT-CONTROL-LEDGER-NTH
        RTAPT-CONTROL-LEDGER-SIZE 0 FILL
    _RTAPT-CLI-USED @ _RTAPT-CLI-E @ _RTAPT-E.CONTROL-LEDGER-USED ! -1 ;

: _RTAPT-CONTROL-LEDGER-REFRESH-UTF8?  ( engine -- flag )
    _RTAPT-CLA-E !
    _RTAPT-CLA-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        I _RTAPT-CLA-E @ _RTAPT-OWNER-NTH
        DUP _RTAPT-O.ACTIVE-CONTROL-UTF8 OFF
        _RTAPT-O.HIDDEN-CONTROL-UTF8 OFF
    LOOP
    _RTAPT-CLA-E @ _RTAPT-E.CONTROL-LEDGER-USED @ 0 ?DO
        I _RTAPT-CLA-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY ! _RTAPT-CL.OWNER-SLOT @
        _RTAPT-CLA-ENTRY @ _RTAPT-CL.META @ _RTAPT-CL-ACTIVE AND IF
            DUP _RTAPT-O.ACTIVE-CONTROL-UTF8 @
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.ACTIVE-UTF8 @ _RTAPT-UADD?
                0= IF 2DROP 0 UNLOOP EXIT THEN
            OVER _RTAPT-O.ACTIVE-CONTROL-UTF8 !
        THEN
        _RTAPT-CLA-ENTRY @ _RTAPT-CL.META @ _RTAPT-CL-HIDDEN AND IF
            DUP _RTAPT-O.HIDDEN-CONTROL-UTF8 @
            _RTAPT-CLA-ENTRY @ _RTAPT-CL.HIDDEN-UTF8 @ _RTAPT-UADD?
                0= IF 2DROP 0 UNLOOP EXIT THEN
            OVER _RTAPT-O.HIDDEN-CONTROL-UTF8 !
        THEN DROP
    LOOP -1 ;

VARIABLE _RTAPT-CLAP-E
VARIABLE _RTAPT-CLAP-MODE
VARIABLE _RTAPT-CLAP-P
VARIABLE _RTAPT-CLAP-COPY

: _RTAPT-CONTROL-LEDGER-APPLY?  ( engine -- flag )
    DUP _RTAPT-CLAP-E ! _RTAPT-E.RET-MODE @ _RTAPT-CLAP-MODE !
    _RTAPT-CLAP-MODE @ PT-RET-REPLACE-START = IF
        _RTAPT-CLAP-E @ _RTAPT-CONTROL-LEDGER-CLEAR-HIDDEN
    THEN
    _RTAPT-CLAP-MODE @ PT-RET-LAYOUT-START = IF
        _RTAPT-CLAP-E @ _RTAPT-CONTROL-LEDGER-CLONE-ACTIVE
    THEN
    _RTAPT-CLAP-E @ _RTAPT-E.OP-COUNT @ 0 ?DO
        I _RTAPT-CLAP-E @ _RTAPT-OP-NTH DUP _RTAPT-CLAP-P !
        _RTAPT-P.COPY-OFF @ _RTAPT-CLAP-E @ _RTAPT-E.COPY-A @ +
            _RTAPT-CLAP-COPY !
        _RTAPT-CLAP-MODE @ PT-RET-REPLACE-START =
        _RTAPT-CLAP-P @ _RTAPT-P.KIND @
            _RTAPT-OP-CONTROL-DEFINE = AND IF
            _RTAPT-CLAP-P @ _RTAPT-CLAP-COPY @ _RTAPT-CLAP-E @
                _RTAPT-CONTROL-LEDGER-INSERT-HIDDEN? 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RTAPT-CLAP-MODE @ PT-RET-DELTA =
        _RTAPT-CLAP-P @ _RTAPT-P.KIND @
            _RTAPT-OP-CONTROL-DEFINE = AND IF
            _RTAPT-CLAP-P @ _RTAPT-CLAP-COPY @ _RTAPT-CLAP-E @
                _RTAPT-CONTROL-LEDGER-INSERT-ACTIVE? 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RTAPT-CLAP-MODE @ PT-RET-DELTA =
        _RTAPT-CLAP-P @ _RTAPT-P.KIND @
            _RTAPT-OP-CONTROL-REPLACE = AND IF
            _RTAPT-CLAP-P @ _RTAPT-CLAP-COPY @ _RTAPT-CLAP-E @
                _RTAPT-CONTROL-LEDGER-REPLACE-ACTIVE? 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RTAPT-CLAP-MODE @ PT-RET-DELTA =
        _RTAPT-CLAP-P @ _RTAPT-P.KIND @
            _RTAPT-OP-CONTROL-DROP = AND IF
            _RTAPT-CLAP-P @ _RTAPT-CLAP-COPY @ _RTAPT-CLAP-E @
                _RTAPT-CONTROL-LEDGER-DROP-ACTIVE? 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
    LOOP
    _RTAPT-CLAP-E @ _RTAPT-E.DISPOSITION @ PT-COMMIT-AND-REVEAL = IF
        _RTAPT-CLAP-E @ _RTAPT-CONTROL-LEDGER-PROMOTE-HIDDEN
    THEN
    _RTAPT-CLAP-E @ _RTAPT-CONTROL-LEDGER-REFRESH-UTF8? ;

VARIABLE _RTAPT-CLR-E
VARIABLE _RTAPT-CLR-O

: _RTAPT-CONTROL-LEDGER-REMOVE-OWNER  ( owner-record engine -- )
    _RTAPT-CLR-E ! _RTAPT-CLR-O !
    _RTAPT-CLR-E @ _RTAPT-E.CONTROL-LEDGER-USED @
        DUP _RTAPT-CLA-OLD-USED ! 0 _RTAPT-CLA-WRITE !
    0 ?DO
        I _RTAPT-CLR-E @ _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY ! _RTAPT-CL.OWNER-SLOT @
            _RTAPT-CLR-O @ <> IF
            _RTAPT-CLA-WRITE @ _RTAPT-CLR-E @
                _RTAPT-CONTROL-LEDGER-NTH
            DUP _RTAPT-CLA-ENTRY @ <> IF
                _RTAPT-CLA-ENTRY @ SWAP
                    RTAPT-CONTROL-LEDGER-SIZE MOVE
            ELSE DROP THEN
            1 _RTAPT-CLA-WRITE +!
        THEN
    LOOP
    _RTAPT-CLA-WRITE @ _RTAPT-CLA-OLD-USED @ U< IF
        _RTAPT-CLA-WRITE @ _RTAPT-CLR-E @
            _RTAPT-CONTROL-LEDGER-NTH
        _RTAPT-CLA-OLD-USED @ _RTAPT-CLA-WRITE @ -
            RTAPT-CONTROL-LEDGER-SIZE * 0 FILL
    THEN
    _RTAPT-CLA-WRITE @ _RTAPT-CLR-E @
        _RTAPT-E.CONTROL-LEDGER-USED ! ;

: _RTAPT-OWNER-CLEAR  ( owner-record engine -- )
    2DUP _RTAPT-CONTROL-LEDGER-REMOVE-OWNER
    >R RTAPT-OWNER-SIZE 0 FILL
    R@ _RTAPT-E.OWNER-USED @ 1- R@ _RTAPT-E.OWNER-USED !
    R> DROP ;

VARIABLE _RTAPT-OT-O
VARIABLE _RTAPT-OT-OWNER
VARIABLE _RTAPT-OT-GENERATION

\ A settled tombstone carries only the exact tuple.  Quota authority and
\ transient queue/result fields are released at the successful drop boundary.
: _RTAPT-OWNER>TOMBSTONE  ( owner-record -- )
    DUP _RTAPT-OT-O !
    DUP _RTAPT-O.OWNER @ _RTAPT-OT-OWNER !
    _RTAPT-O.GENERATION @ _RTAPT-OT-GENERATION !
    _RTAPT-OT-O @ RTAPT-OWNER-SIZE 0 FILL
    _RTAPT-OT-OWNER @ _RTAPT-OT-O @ _RTAPT-O.OWNER !
    _RTAPT-OT-GENERATION @ _RTAPT-OT-O @ _RTAPT-O.GENERATION !
    RTAPT-OWNER-ST-TOMBSTONE _RTAPT-OT-O @ _RTAPT-O.STATE ! ;

\ A newer-generation open candidate does not supersede the terminal's exact
\ tombstone until RET_OK.  Any local admission failure or rejected result
\ restores the prior tuple instead of fabricating a new tombstone.
: _RTAPT-OWNER-RESTORE-TOMBSTONE  ( owner-record -- flag )
    DUP _RTAPT-O.PRIOR-GENERATION @ DUP 0= IF 2DROP 0 EXIT THEN
    _RTAPT-OT-GENERATION !
    DUP _RTAPT-O.OWNER @ _RTAPT-OT-OWNER !
    DUP RTAPT-OWNER-SIZE 0 FILL
    _RTAPT-OT-OWNER @ OVER _RTAPT-O.OWNER !
    _RTAPT-OT-GENERATION @ OVER _RTAPT-O.GENERATION !
    RTAPT-OWNER-ST-TOMBSTONE SWAP _RTAPT-O.STATE ! -1 ;

: _RTAPT-COMPLETION-IDENTITY?  ( expected-kind expected-request owner e -- flag )
    >R
    R@ _RTAPT-E.COMPLETION PT-COMPLETION-OWNER@ =
    R@ _RTAPT-E.COMPLETION PT-COMPLETION-REQUEST@ ROT = AND
    R@ _RTAPT-E.COMPLETION PT-COMPLETION-KIND@ ROT = AND
    R> DROP ;

: _RTAPT-COMPLETION-GENERATION?  ( owner-record engine -- flag )
    >R _RTAPT-O.GENERATION @
    R> _RTAPT-E.COMPLETION PT-COMPLETION-GENERATION@ = ;

: _RTAPT-RECONCILE-OPEN  ( engine -- status )
    DUP _RTAPT-ST-E ! _RTAPT-E.ACTIVE-O @ _RTAPT-ST-O !
    _RTAPT-ST-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE-OPENING =
        _RTAPT-ST-TOMBSTONE !
    PT-COMPLETE-RET PT-REQUEST-OWNER-OPEN
    _RTAPT-ST-O @ _RTAPT-O.OWNER @ _RTAPT-ST-E @
    _RTAPT-COMPLETION-IDENTITY? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-COMPLETION-GENERATION? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-STATUS@ DUP
        DUP _RTAPT-ST-PT ! _RTAPT-ST-O @ _RTAPT-O.WIRE-STATUS !
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REVISION@
    _RTAPT-ST-E @ _RTAPT-LAST-RESULT!
    _RTAPT-ST-PT @ PT-RET-ABORTED = IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
    _RTAPT-ST-PT @ PT-RET-OK = IF
        0 _RTAPT-ST-O @ _RTAPT-O.PRIOR-GENERATION !
        RTAPT-OWNER-ST-OPEN _RTAPT-ST-O @ _RTAPT-O.STATE ! RTAPT-S-OK
    ELSE
        _RTAPT-ST-TOMBSTONE @ IF
            _RTAPT-ST-O @ _RTAPT-OWNER-RESTORE-TOMBSTONE 0= IF
                RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
            THEN
        ELSE _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-OWNER-CLEAR THEN
        RTAPT-S-REJECTED
    THEN ;

\ The terminal answered a RESIZE.  Yes installs the larger quota set; no
\ room keeps the old one and is reported REJECTED.  Either way the owner is
\ OPEN again.  Any other answer means the terminal and this engine disagree
\ about the owner, so every binding is quarantined.
: _RTAPT-RECONCILE-RESIZE  ( engine -- status )
    DUP _RTAPT-ST-E ! _RTAPT-E.ACTIVE-O @ _RTAPT-ST-O !
    PT-COMPLETE-RET PT-REQUEST-OWNER-RESIZE
    _RTAPT-ST-O @ _RTAPT-O.OWNER @ _RTAPT-ST-E @
    _RTAPT-COMPLETION-IDENTITY? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-COMPLETION-GENERATION? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-STATUS@ DUP
        DUP _RTAPT-ST-PT ! _RTAPT-ST-O @ _RTAPT-O.WIRE-STATUS !
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REVISION@
    _RTAPT-ST-E @ _RTAPT-LAST-RESULT!
    _RTAPT-ST-PT @ PT-RET-ABORTED = IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-PT @ PT-RET-OK =
    _RTAPT-ST-PT @ PT-RET-NO-CAPACITY = OR 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
    _RTAPT-ST-PT @ PT-RET-OK = IF
        _RTAPT-ST-O @ _RTAPT-O.ASK-REGIONS _RTAPT-ST-O @ _RTAPT-O.REGIONS
            56 MOVE
        _RTAPT-ST-O @ _RTAPT-O.ASK-PATH-POINTS @
            _RTAPT-ST-O @ _RTAPT-O.PATH-POINTS !
    THEN
    _RTAPT-ST-O @ _RTAPT-O.ASK-REGIONS 56 0 FILL
    _RTAPT-ST-O @ _RTAPT-O.ASK-PATH-POINTS OFF
    RTAPT-OWNER-ST-OPEN _RTAPT-ST-O @ _RTAPT-O.STATE !
    _RTAPT-ST-PT @ PT-RET-OK = IF RTAPT-S-OK ELSE RTAPT-S-REJECTED THEN ;

: _RTAPT-RECONCILE-DROP  ( engine -- status )
    DUP _RTAPT-ST-E ! _RTAPT-E.ACTIVE-O @ _RTAPT-ST-O !
    _RTAPT-ST-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE-DROPPING =
        _RTAPT-ST-TOMBSTONE !
    PT-COMPLETE-TX PT-REQUEST-OWNER-DROP
    _RTAPT-ST-O @ _RTAPT-O.OWNER @ _RTAPT-ST-E @
    _RTAPT-COMPLETION-IDENTITY? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-COMPLETION-GENERATION? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-STATUS@ DUP
        DUP _RTAPT-ST-PT ! _RTAPT-ST-O @ _RTAPT-O.WIRE-STATUS !
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REVISION@
    _RTAPT-ST-E @ _RTAPT-LAST-RESULT!
    _RTAPT-ST-PT @ PT-TX-RESULT-ABORTED = IF
        \ Crossed-reset replay is deliberately not guessed in this slice.
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-PT @ PT-TX-RESULT-STALE U> IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
    _RTAPT-ST-PT @ PT-TX-RESULT-OK = IF
        _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-CONTROL-LEDGER-REMOVE-OWNER
        _RTAPT-ST-O @ _RTAPT-OWNER>TOMBSTONE
        RTAPT-S-OK EXIT
    THEN
    _RTAPT-ST-TOMBSTONE @ IF
        _RTAPT-ST-O @ _RTAPT-OWNER>TOMBSTONE
    ELSE RTAPT-OWNER-ST-DROPPING _RTAPT-ST-O @ _RTAPT-O.STATE ! THEN
    RTAPT-S-REJECTED ;

VARIABLE _RTAPT-PR-E
VARIABLE _RTAPT-PR-O
VARIABLE _RTAPT-PR-MODE
VARIABLE _RTAPT-PR-DISPOSITION
VARIABLE _RTAPT-PR-PENDING

: _RTAPT-LIVE-OWNER?  ( owner-record -- flag )
    _RTAPT-O.STATE @ DUP RTAPT-OWNER-ST-OPEN =
    SWAP RTAPT-OWNER-ST-DROPPING = OR ;

: _RTAPT-APPLY-OUTPUT  ( engine -- )
    DUP _RTAPT-PR-E !
    DUP _RTAPT-E.RET-MODE @ _RTAPT-PR-MODE !
    _RTAPT-E.DISPOSITION @ _RTAPT-PR-DISPOSITION !
    \ START establishes its global target base for every live owner before
    \ any staged definitions are applied.  High-water is never rewound.
    _RTAPT-PR-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-PR-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        DUP _RTAPT-PR-O ! _RTAPT-LIVE-OWNER? IF
            _RTAPT-PR-MODE @ PT-RET-REPLACE-START = IF
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SERIES !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SAMPLES !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-PATH-POINTS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-REGIONS !
            0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-OBJECTS !
            0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTROLS !
            0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS !
            0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-UTF8 !
            THEN
            _RTAPT-PR-MODE @ PT-RET-LAYOUT-START = IF
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-SERIES @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SERIES !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-SAMPLES @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SAMPLES !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-PATH-POINTS @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-PATH-POINTS !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-REGIONS @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-REGIONS !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-OBJECTS @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-OBJECTS !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTROLS @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTROLS !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS !
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-UTF8 @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-UTF8 !
            THEN
        THEN
    LOOP
    \ Apply every owner's staged additions to the selected committed target.
    _RTAPT-PR-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
        _RTAPT-PR-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
        DUP _RTAPT-PR-O ! _RTAPT-LIVE-OWNER? IF
            _RTAPT-PR-O @ _RTAPT-O.PENDING-REGIONS @
                DUP _RTAPT-PR-PENDING ! IF
                _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-REGIONS +!
                ELSE
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.HIDDEN-REGIONS +!
                THEN
                _RTAPT-PR-O @ _RTAPT-O.PENDING-REGION-HIGH @
                    _RTAPT-PR-O @ _RTAPT-O.REGION-HIGH !
            THEN
            \ Only a DELTA drops, from the active target.
            _RTAPT-PR-O @ _RTAPT-KEPT-REGIONS
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-REGIONS !
            _RTAPT-PR-O @ _RTAPT-O.PENDING-OBJECTS @
                DUP _RTAPT-PR-PENDING ! IF
                _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-OBJECTS +!
                ELSE
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.HIDDEN-OBJECTS +!
                THEN
                _RTAPT-PR-O @ _RTAPT-O.PENDING-OBJECT-HIGH @
                    _RTAPT-PR-O @ _RTAPT-O.OBJECT-HIGH !
            THEN
            _RTAPT-PR-O @ _RTAPT-O.PENDING-PATH-POINTS @
                DUP _RTAPT-PR-PENDING ! IF
                _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-PATH-POINTS +!
                ELSE
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.HIDDEN-PATH-POINTS +!
                THEN
            THEN
            _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROLS @
                DUP _RTAPT-PR-PENDING ! IF
                _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTROLS +!
                ELSE
                    _RTAPT-PR-PENDING @
                        _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTROLS +!
                THEN
                _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROL-HIGH @
                    _RTAPT-PR-O @ _RTAPT-O.CONTROL-HIGH !
            THEN
            \ Only a DELTA drops, from the active target.
            _RTAPT-PR-O @ _RTAPT-KEPT-CONTROLS
                _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTROLS !
            _RTAPT-PR-O @ _RTAPT-CONTROL-TARGETS? IF
                _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTENT-TARGET @
                _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @ +
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS !
            ELSE
                _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTENT-ITEMS @
                    DUP _RTAPT-PR-PENDING ! IF
                    _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                        _RTAPT-PR-PENDING @
                            _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS +!
                    ELSE
                        _RTAPT-PR-PENDING @
                            _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS +!
                    THEN
                THEN
            THEN
            _RTAPT-PR-MODE @ PT-RET-DELTA = IF
                _RTAPT-PR-O @ _RTAPT-CONTROL-TARGETS? IF
                    _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8-TARGET @
                    _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8 @ +
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-UTF8 !
                ELSE
                    _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8 @
                        _RTAPT-PR-O @ _RTAPT-O.ACTIVE-UTF8 +!
                THEN
            ELSE
                _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8 @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-UTF8 +!
            THEN
            _RTAPT-PR-O @ _RTAPT-O.PENDING-SERIES @ IF
                _RTAPT-PR-O @ _RTAPT-O.PENDING-SERIES @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SERIES +!
                _RTAPT-PR-O @ _RTAPT-O.PENDING-SAMPLES @
                    _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SAMPLES +!
                _RTAPT-PR-O @ _RTAPT-O.PENDING-SERIES-HIGH @
                    _RTAPT-PR-O @ _RTAPT-O.SERIES-HIGH !
            THEN
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-SERIES !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-SERIES-HIGH !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-SAMPLES !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-PATH-POINTS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-REGIONS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-REGION-HIGH !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-REGION-DROPS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-OBJECTS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-OBJECT-HIGH !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROLS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROL-HIGH !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTENT-ITEMS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8 !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROL-REPLACEMENTS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTROL-DROPS !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-CONTENT-TARGET !
            0 _RTAPT-PR-O @ _RTAPT-O.PENDING-UTF8-TARGET !
        THEN
    LOOP
    \ A successful reveal is likewise global: every live owner's complete
    \ hidden ledger becomes active and the hidden ledger is retired.
    _RTAPT-PR-DISPOSITION @ PT-COMMIT-AND-REVEAL = IF
        _RTAPT-PR-E @ _RTAPT-E.OWNER-CAP @ 0 ?DO
            _RTAPT-PR-E @ _RTAPT-E.OWNERS-A @ I RTAPT-OWNER-SIZE * +
            DUP _RTAPT-PR-O ! _RTAPT-LIVE-OWNER? IF
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SERIES @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-SERIES !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SAMPLES @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-SAMPLES !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-PATH-POINTS @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-PATH-POINTS !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-REGIONS @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-REGIONS !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-OBJECTS @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-OBJECTS !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTROLS @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTROLS !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-CONTENT-ITEMS !
                _RTAPT-PR-O @ _RTAPT-O.HIDDEN-UTF8 @
                    _RTAPT-PR-O @ _RTAPT-O.ACTIVE-UTF8 !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SERIES !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-SAMPLES !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-PATH-POINTS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-REGIONS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-OBJECTS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTROLS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-CONTENT-ITEMS !
                0 _RTAPT-PR-O @ _RTAPT-O.HIDDEN-UTF8 !
            THEN
        LOOP
    THEN ;

: _RTAPT-OUTPUT-COMPLETION?  ( engine -- flag )
    DUP _RTAPT-E.COMPLETION PT-COMPLETION-KIND@ PT-COMPLETE-TX =
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-REQUEST@
        PT-REQUEST-PRESENT-COMMIT = AND
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-TXID@ 0<> AND
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@ 0= AND
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-OWNER@ 0= AND
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-GENERATION@ 0= AND
    OVER _RTAPT-E.COMPLETION PT-COMPLETION-ITEM@ 0= AND
    SWAP _RTAPT-E.COMPLETION PT-COMPLETION-ACCEPTED-BYTES@ 0= AND ;

: _RTAPT-RECONCILE-OUTPUT  ( engine -- status )
    DUP _RTAPT-ST-E ! _RTAPT-OUTPUT-COMPLETION? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-STATUS@ DUP
        _RTAPT-ST-PT !
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REVISION@
    _RTAPT-ST-E @ _RTAPT-LAST-RESULT!
    _RTAPT-ST-PT @ PT-TX-RESULT-STALE U> IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-PT @ PT-TX-RESULT-OK = IF
        _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
        _RTAPT-ST-E @ _RTAPT-CONTROL-LEDGER-APPLY? 0= IF
            RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
        THEN
        _RTAPT-ST-E @ _RTAPT-APPLY-OUTPUT
        _RTAPT-ST-E @ _RTAPT-CANDIDATE-DISCARD
        RTAPT-S-OK EXIT
    THEN
    _RTAPT-ST-PT @ PT-TX-RESULT-ABORTED = IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COUPLING @ RTAPT-COUPLING-RETAINED = IF
        _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
        _RTAPT-ST-E @ _RTAPT-WIRE-REWIND
        RTAPT-S-REJECTED EXIT
    THEN
    RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL ;

\ =====================================================================
\  Jobs: resource uploads, drops and pixel questions
\ =====================================================================
\
\ Resources are immutable pictures an owner uploads once and IMAGE objects
\ show (APT-1-RETAINED-1 section 8): raw RGBA8 pixels, or a file in a
\ format the terminal decodes, sent as it is.  One upload may be open
\ session-wide, and no owner request may overlap it, so the engine runs one
\ job at a time: an upload, sent as BEGIN, chunks each sent once the
\ terminal's credit has covered the one before, and COMMIT; a drop; or a
\ question of how many pixels a cell rectangle covers (section 8.1), which
\ may likewise be sent only while nothing else is outstanding.  RTAPT-STEP
\ sends a queued job's next frame once nothing else is outstanding and
\ reconciles its completion or answer.  While a job is in progress, owner
\ requests and other jobs are BUSY.  Updates run between its frames, taking
\ turns with them, so an upload never holds up the screen, and no IMAGE may
\ name the resource an upload in progress sends.  The engine holds none of
\ an upload's bytes: once the terminal has begun it, the job WANTS each
\ chunk in turn and the caller feeds it, so the caller need hold only one
\ chunk at a time.

VARIABLE _RTAPT-RU-E
VARIABLE _RTAPT-RU-O
VARIABLE _RTAPT-RU-OWNER
VARIABLE _RTAPT-RU-GEN
VARIABLE _RTAPT-RU-RESOURCE
VARIABLE _RTAPT-RU-W
VARIABLE _RTAPT-RU-H
VARIABLE _RTAPT-RU-U
VARIABLE _RTAPT-RU-FORMAT
VARIABLE _RTAPT-RU-DECODED
VARIABLE _RTAPT-RU-X
VARIABLE _RTAPT-RU-Y

\ What every new job needs: a valid, ready engine whose terminal shows
\ pictures, with no candidate, no owner request and no job of its own.  The
\ limit snapshot is refreshed for the checks after it.
: _RTAPT-JOB-IDLE  ( -- status )
    _RTAPT-RU-E @ _RTAPT-ENGINE-VALID? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RU-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-RU-E @ _RTAPT-E.QUEUE-HEAD @ IF RTAPT-S-BUSY EXIT THEN
    _RTAPT-RU-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-NONE <> IF
        RTAPT-S-BUSY EXIT
    THEN
    _RTAPT-RU-E @ _RTAPT-LIMITS-AFTER-VALID@
        DUP RTAPT-S-OK <> IF NIP EXIT THEN 2DROP
    _RTAPT-RU-E @ _RTAPT-E.LIMITS _RTAPT-L.FEATURES @ RTAPT-F-IMAGE AND 0= IF
        RTAPT-S-UNSUPPORTED EXIT
    THEN
    RTAPT-S-OK ;

\ A resource job also needs an open owner.
: _RTAPT-JOB-ADMIT  ( -- status )
    _RTAPT-JOB-IDLE DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RU-OWNER @ 0= _RTAPT-RU-GEN @ 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-OWNER @ _RTAPT-RU-GEN @ _RTAPT-RU-E @ _RTAPT-OWNER-FIND
        DUP 0= IF DROP RTAPT-S-INVALID EXIT THEN _RTAPT-RU-O !
    _RTAPT-RU-O @ _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN <> IF
        RTAPT-S-BUSY EXIT
    THEN
    RTAPT-S-OK ;

\ The upload's picture: in a format the terminal takes, of a positive size
\ within its limits, sent as exactly its RGBA8 bytes when raw and as a
\ file's positive length otherwise.  Its decoded size is what the owner is
\ charged.
: _RTAPT-UPLOAD-SHAPE?  ( -- flag )
    _RTAPT-RU-FORMAT @ 1- 4 U< 0= IF 0 EXIT THEN
    _RTAPT-RU-E @ _RTAPT-E.LIMITS _RTAPT-L.IMAGE-FORMATS @
        _RTAPT-RU-FORMAT @ 1- RSHIFT 1 AND 0= IF 0 EXIT THEN
    _RTAPT-RU-W @ DUP 0= SWAP
        _RTAPT-RU-E @ _RTAPT-E.LIMITS _RTAPT-L.IMAGE-WIDTH @ U> OR IF
        0 EXIT
    THEN
    _RTAPT-RU-H @ DUP 0= SWAP
        _RTAPT-RU-E @ _RTAPT-E.LIMITS _RTAPT-L.IMAGE-HEIGHT @ U> OR IF
        0 EXIT
    THEN
    _RTAPT-RU-W @ _RTAPT-RU-H @ _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    4 _RTAPT-UMUL? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-RU-DECODED !
    _RTAPT-RU-FORMAT @ RTAPT-PICTURE-RGBA8 = IF _RTAPT-RU-U @ = EXIT THEN
    DROP _RTAPT-RU-U @ 0<> ;

\ RTAPT-RESOURCE-UPLOAD
\   ( owner generation resource format width height bytes engine -- status )
\   Queue an upload of BYTES bytes, a WIDTH by HEIGHT picture in FORMAT, one
\   of RTAPT-PICTURE-, as RESOURCE of an open owner: raw row-major RGBA8
\   pixels, or a file the terminal decodes, as it is.  The terminal must
\   take FORMAT.  RESOURCE must be above every ID the owner generation has
\   used, which it then has.  Once the terminal has begun the upload, the
\   job WANTS each chunk in turn, and the caller feeds it
\   (RTAPT-RESOURCE-WANTS@, RTAPT-RESOURCE-FEED).  The owner is charged the
\   picture's decoded size, WIDTH * HEIGHT * 4, whatever the format.
\   CAPACITY when its reservation has no room for one more resource of that
\   size beside those it holds: ask for more with RTAPT-OWNER-RESIZE first.
: RTAPT-RESOURCE-UPLOAD
    _RTAPT-RU-E ! _RTAPT-RU-U !
    _RTAPT-RU-H ! _RTAPT-RU-W ! _RTAPT-RU-FORMAT ! _RTAPT-RU-RESOURCE !
    _RTAPT-RU-GEN ! _RTAPT-RU-OWNER !
    _RTAPT-JOB-ADMIT DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RU-RESOURCE @ DUP 0=
    SWAP _RTAPT-RU-O @ _RTAPT-O.RES-HIGH @ U> 0= OR IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-UPLOAD-SHAPE? 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-O @ _RTAPT-O.RES-COUNT @
        _RTAPT-RU-O @ _RTAPT-O.RESOURCES @ U< 0= IF RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RU-O @ _RTAPT-O.RES-USED-BYTES @ _RTAPT-RU-DECODED @ _RTAPT-UADD?
        0= IF DROP RTAPT-S-CAPACITY EXIT THEN
    _RTAPT-RU-O @ _RTAPT-O.RES-BYTES @ U> IF RTAPT-S-CAPACITY EXIT THEN
    RTAPT-JOB-UPLOAD _RTAPT-RU-E @ _RTAPT-E.JOB-KIND !
    _RTAPT-JP-BEGIN _RTAPT-RU-E @ _RTAPT-E.JOB-PHASE !
    _RTAPT-RU-O @ _RTAPT-RU-E @ _RTAPT-E.JOB-O !
    _RTAPT-RU-RESOURCE @ _RTAPT-RU-E @ _RTAPT-E.JOB-RESOURCE !
    _RTAPT-RU-W @ _RTAPT-RU-E @ _RTAPT-E.JOB-WIDTH !
    _RTAPT-RU-H @ _RTAPT-RU-E @ _RTAPT-E.JOB-HEIGHT !
    _RTAPT-RU-U @ _RTAPT-RU-E @ _RTAPT-E.JOB-U !
    _RTAPT-RU-FORMAT @ _RTAPT-RU-E @ _RTAPT-E.JOB-FORMAT !
    _RTAPT-RU-RESOURCE @ _RTAPT-RU-O @ _RTAPT-O.RES-HIGH !
    RTAPT-JOB-QUEUED _RTAPT-RU-E @ _RTAPT-E.JOB-STATE !
    RTAPT-S-OK DUP _RTAPT-RU-E @ _RTAPT-E.LAST-STATUS ! ;

\ RTAPT-RESOURCE-DROP ( owner generation resource bytes engine -- status )
\   Queue a drop of the owner's committed RESOURCE, whose decoded size is
\   BYTES, which no IMAGE in its active or committed hidden target may still
\   show.  It gives back the owner's usage, not its reservation;
\   RTAPT-OWNER-RESIZE does.
: RTAPT-RESOURCE-DROP
    _RTAPT-RU-E ! _RTAPT-RU-U ! _RTAPT-RU-RESOURCE ! _RTAPT-RU-GEN !
    _RTAPT-RU-OWNER !
    _RTAPT-JOB-ADMIT DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RU-RESOURCE @ DUP 0=
    SWAP _RTAPT-RU-O @ _RTAPT-O.RES-HIGH @ U> OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-O @ _RTAPT-O.RES-COUNT @ 0= IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-U @ DUP 0=
    SWAP _RTAPT-RU-O @ _RTAPT-O.RES-USED-BYTES @ U> OR IF
        RTAPT-S-INVALID EXIT
    THEN
    RTAPT-JOB-DROP _RTAPT-RU-E @ _RTAPT-E.JOB-KIND !
    _RTAPT-JP-DROP _RTAPT-RU-E @ _RTAPT-E.JOB-PHASE !
    _RTAPT-RU-O @ _RTAPT-RU-E @ _RTAPT-E.JOB-O !
    _RTAPT-RU-RESOURCE @ _RTAPT-RU-E @ _RTAPT-E.JOB-RESOURCE !
    _RTAPT-RU-U @ _RTAPT-RU-E @ _RTAPT-E.JOB-U !
    RTAPT-JOB-QUEUED _RTAPT-RU-E @ _RTAPT-E.JOB-STATE !
    RTAPT-S-OK DUP _RTAPT-RU-E @ _RTAPT-E.LAST-STATUS ! ;

\ RTAPT-RESOURCE-CANCEL ( engine -- status )
\   Stop an upload that is QUEUED or WANTS.  One the terminal has not begun
\   ends at once, FAILED with REJECTED; one it has opened is aborted first,
\   and a chunk fed but not sent is dropped.  BUSY while one of the job's
\   frames awaits its completion.
: RTAPT-RESOURCE-CANCEL  ( engine -- status )
    DUP _RTAPT-ENGINE-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-E.JOB-STATE @ RTAPT-JOB-AWAITING = IF
        DROP RTAPT-S-BUSY EXIT
    THEN
    DUP _RTAPT-E.JOB-STATE @ DUP RTAPT-JOB-QUEUED <> SWAP RTAPT-JOB-WANTS <> AND
    OVER _RTAPT-E.JOB-KIND @ RTAPT-JOB-UPLOAD <> OR IF
        DROP RTAPT-S-INVALID EXIT
    THEN
    DUP _RTAPT-E.JOB-PHASE @ _RTAPT-JP-BEGIN = IF
        RTAPT-S-REJECTED OVER _RTAPT-E.JOB-RESULT !
        RTAPT-JOB-FAILED SWAP _RTAPT-E.JOB-STATE ! RTAPT-S-OK EXIT
    THEN
    0 OVER _RTAPT-E.JOB-A !  0 OVER _RTAPT-E.JOB-CHUNK !
    _RTAPT-JP-ABORT OVER _RTAPT-E.JOB-PHASE !
    RTAPT-JOB-QUEUED OVER _RTAPT-E.JOB-STATE !
    DROP RTAPT-S-OK ;

\ RTAPT-PIXELS-ASK ( x y cols rows engine -- status )
\   Queue a question of how many pixels the cell rectangle X Y COLS ROWS of
\   the selected surface covers.  The answer is advice: the terminal scales
\   every picture to its IMAGE's rectangle whatever its size.  Read it with
\   RTAPT-PIXELS@ once the job is DONE.
: RTAPT-PIXELS-ASK
    _RTAPT-RU-E ! _RTAPT-RU-H ! _RTAPT-RU-W ! _RTAPT-RU-Y ! _RTAPT-RU-X !
    _RTAPT-JOB-IDLE DUP RTAPT-S-OK <> IF EXIT THEN DROP
    _RTAPT-RU-X @ _RTAPT-I32? 0= _RTAPT-RU-Y @ _RTAPT-I32? 0= OR IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-RU-W @ DUP 0= SWAP _RTAPT-U32? 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-H @ DUP 0= SWAP _RTAPT-U32? 0= OR IF RTAPT-S-INVALID EXIT THEN
    _RTAPT-RU-E @ _RTAPT-E.PIXELS-QUERY @ 1+ DUP 0= IF 1+ THEN
        DUP _RTAPT-RU-E @ _RTAPT-E.PIXELS-QUERY !
        _RTAPT-RU-E @ _RTAPT-E.JOB-RESOURCE !
    RTAPT-JOB-PIXELS _RTAPT-RU-E @ _RTAPT-E.JOB-KIND !
    _RTAPT-JP-PIXELS _RTAPT-RU-E @ _RTAPT-E.JOB-PHASE !
    _RTAPT-RU-X @ _RTAPT-RU-E @ _RTAPT-E.JOB-X !
    _RTAPT-RU-Y @ _RTAPT-RU-E @ _RTAPT-E.JOB-Y !
    _RTAPT-RU-W @ _RTAPT-RU-E @ _RTAPT-E.JOB-COLS !
    _RTAPT-RU-H @ _RTAPT-RU-E @ _RTAPT-E.JOB-ROWS !
    RTAPT-JOB-QUEUED _RTAPT-RU-E @ _RTAPT-E.JOB-STATE !
    RTAPT-S-OK DUP _RTAPT-RU-E @ _RTAPT-E.LAST-STATUS ! ;

VARIABLE _RTAPT-JQ-E

\ RTAPT-PIXELS@ ( engine -- geometry width height status )
\   A DONE pixel question's answer: the terminal's geometry generation it
\   holds for, and the pixels the rectangle covers.  BUSY while the question
\   is in progress, a FAILED question's outcome, INVALID without one.
: RTAPT-PIXELS@  ( engine -- geometry width height status )
    DUP _RTAPT-JQ-E ! _RTAPT-ENGINE-STORAGE? 0= IF
        0 0 0 RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-JQ-E @ _RTAPT-E.JOB-KIND @ RTAPT-JOB-PIXELS <> IF
        0 0 0 RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-JQ-E @ _RTAPT-JOB-IN-PROGRESS? IF 0 0 0 RTAPT-S-BUSY EXIT THEN
    _RTAPT-JQ-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-DONE <> IF
        0 0 0 _RTAPT-JQ-E @ _RTAPT-E.JOB-RESULT @ EXIT
    THEN
    _RTAPT-JQ-E @ _RTAPT-E.JOB-GEOMETRY @
    _RTAPT-JQ-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-JQ-E @ _RTAPT-E.JOB-HEIGHT @
    RTAPT-S-OK ;

\ RTAPT-JOB@ ( engine -- state kind resource result status )
\   The job: its RTAPT-JOB- state and kind, its resource (a pixel
\   question's query ID), and, once DONE or FAILED, its outcome (OK,
\   CAPACITY when the terminal had no room, BAD-CONTENT when it refused an
\   upload's bytes, REJECTED when cancelled, BUSY when a drop found the
\   resource still shown, INVALID otherwise).
: RTAPT-JOB@  ( engine -- state kind resource result status )
    DUP _RTAPT-JQ-E ! _RTAPT-ENGINE-STORAGE? 0= IF
        0 0 0 0 RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-JQ-E @ _RTAPT-E.JOB-STATE @ _RTAPT-JQ-E @ _RTAPT-E.JOB-KIND @
    _RTAPT-JQ-E @ _RTAPT-E.JOB-RESOURCE @ _RTAPT-JQ-E @ _RTAPT-E.JOB-RESULT @
    RTAPT-S-OK ;

\ RTAPT-JOB-CLEAR ( engine -- status )
\   Forget a finished job so another can start.  BUSY while it is in
\   progress.
: RTAPT-JOB-CLEAR  ( engine -- status )
    DUP _RTAPT-ENGINE-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-JOB-IN-PROGRESS? IF DROP RTAPT-S-BUSY EXIT THEN
    _RTAPT-E.JOB-STATE _RTAPT-JOB-BYTES 0 FILL RTAPT-S-OK ;

\ RTAPT-OWNER-RESOURCES@ ( owner generation engine -- count bytes high status )
\   The owner's resource store: committed resources, their bytes, and the
\   highest resource ID its generation has used.
: RTAPT-OWNER-RESOURCES@  ( owner generation engine -- count bytes high status )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF 2DROP DROP 0 0 0 RTAPT-S-INVALID EXIT THEN
    _RTAPT-OWNER-FIND DUP 0= IF DROP 0 0 0 RTAPT-S-INVALID EXIT THEN
    DUP _RTAPT-O.RES-COUNT @ OVER _RTAPT-O.RES-USED-BYTES @
    ROT _RTAPT-O.RES-HIGH @ RTAPT-S-OK ;

VARIABLE _RTAPT-JS-E
VARIABLE _RTAPT-JS-O

\ The longest chunk one frame carries: the terminal's chunk limit, and the
\ outbound payload after the chunk's 32-byte prefix.
: _RTAPT-JOB-CHUNK-LIMIT  ( -- bytes )
    _RTAPT-JS-E @ _RTAPT-E.LIMITS _RTAPT-L.OUTBOUND-PAYLOAD @
    DUP 32 U> IF 32 - ELSE DROP 0 THEN
    _RTAPT-JS-E @ _RTAPT-E.LIMITS _RTAPT-L.CHUNK-BYTES @
    2DUP U< IF DROP ELSE NIP THEN ;

: _RTAPT-JOB-IDENTITY  ( -- owner generation resource )
    _RTAPT-JS-O @ _RTAPT-O.OWNER @ _RTAPT-JS-O @ _RTAPT-O.GENERATION @
    _RTAPT-JS-E @ _RTAPT-E.JOB-RESOURCE @ ;

\ The most the chunk a WANTS upload waits for may carry: what is left of
\ its bytes, and one frame's chunk.
: _RTAPT-JOB-WANTED  ( -- bytes )
    _RTAPT-JS-E @ _RTAPT-E.JOB-U @ _RTAPT-JS-E @ _RTAPT-E.JOB-OFFSET @ -
    _RTAPT-JOB-CHUNK-LIMIT 2DUP U< IF DROP ELSE NIP THEN ;

\ RTAPT-RESOURCE-WANTS@ ( engine -- offset most status )
\   The chunk an upload WANTS: where it starts in the upload's bytes, and
\   the most it may carry, one frame's chunk and no more than is left.
\   INVALID unless the job is an upload that WANTS its next chunk.
: RTAPT-RESOURCE-WANTS@  ( engine -- offset most status )
    DUP _RTAPT-JS-E ! _RTAPT-ENGINE-STORAGE? 0= IF 0 0 RTAPT-S-INVALID EXIT THEN
    _RTAPT-JS-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-WANTS <> IF
        0 0 RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-JS-E @ _RTAPT-E.JOB-OFFSET @ _RTAPT-JOB-WANTED
    DUP 0= IF 2DROP 0 0 RTAPT-S-INVALID EXIT THEN
    RTAPT-S-OK ;

\ RTAPT-RESOURCE-FEED ( a u engine -- status )
\   Give an upload that WANTS its next chunk the chunk's bytes: U of them at
\   A, at least one and no more than RTAPT-RESOURCE-WANTS@ allows, outside
\   the engine's storage.  The job's next frame carries them, and the caller
\   keeps them unchanged until the job no longer holds them: once it WANTS
\   again or ends.  INVALID, with nothing taken, for a chunk it does not
\   want.
: RTAPT-RESOURCE-FEED  ( a u engine -- status )
    DUP _RTAPT-JS-E ! _RTAPT-ENGINE-VALID? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    _RTAPT-JS-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-WANTS <> IF
        2DROP RTAPT-S-INVALID EXIT
    THEN
    DUP 0= OVER _RTAPT-JOB-WANTED U> OR IF 2DROP RTAPT-S-INVALID EXIT THEN
    OVER 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP RTAPT-S-INVALID EXIT THEN
    2DUP _RTAPT-JS-E @ RTAPT-STORAGE-DISJOINT? 0= IF
        2DROP RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-JS-E @ _RTAPT-E.JOB-CHUNK ! _RTAPT-JS-E @ _RTAPT-E.JOB-A !
    RTAPT-JOB-QUEUED _RTAPT-JS-E @ _RTAPT-E.JOB-STATE !
    RTAPT-S-OK DUP _RTAPT-JS-E @ _RTAPT-E.LAST-STATUS ! ;

\ Send the job's next frame through PT; a PT status.
: _RTAPT-JOB-FRAME  ( -- pt-status )
    _RTAPT-JS-E @ _RTAPT-E.JOB-PHASE @
    DUP _RTAPT-JP-BEGIN = IF
        DROP _RTAPT-JOB-IDENTITY _RTAPT-JS-E @ _RTAPT-E.JOB-FORMAT @
        _RTAPT-JS-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-JS-E @ _RTAPT-E.JOB-HEIGHT @
        0 _RTAPT-JS-E @ _RTAPT-E.JOB-U @
        _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-RESOURCE-BEGIN EXIT
    THEN
    DUP _RTAPT-JP-CHUNK = IF
        DROP _RTAPT-JOB-IDENTITY _RTAPT-JS-E @ _RTAPT-E.JOB-OFFSET @
        _RTAPT-JS-E @ _RTAPT-E.JOB-A @ _RTAPT-JS-E @ _RTAPT-E.JOB-CHUNK @
        _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-RESOURCE-CHUNK EXIT
    THEN
    DUP _RTAPT-JP-COMMIT = IF
        DROP _RTAPT-JOB-IDENTITY
        _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-RESOURCE-COMMIT EXIT
    THEN
    DUP _RTAPT-JP-DROP = IF
        DROP _RTAPT-JOB-IDENTITY
        _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-RESOURCE-DROP EXIT
    THEN
    _RTAPT-JP-PIXELS = IF
        _RTAPT-JS-E @ _RTAPT-E.JOB-RESOURCE @
        _RTAPT-JS-E @ _RTAPT-E.JOB-X @ _RTAPT-JS-E @ _RTAPT-E.JOB-Y @
        _RTAPT-JS-E @ _RTAPT-E.JOB-COLS @ _RTAPT-JS-E @ _RTAPT-E.JOB-ROWS @
        _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-PIXELS-QUERY EXIT
    THEN
    _RTAPT-JOB-IDENTITY PT-RESOURCE-ABORT-CALLER-CANCEL
    _RTAPT-JS-E @ _RTAPT-E.SESSION @ PT-RESOURCE-ABORT ;

\ The job's frame was refused before the terminal saw it.  A BEGIN, DROP or
\ pixel question opened nothing, so the job fails with the refusal as its
\ outcome, which is its caller's to read, and the step itself is OK; a
\ refused chunk, COMMIT or abort would strand an open upload, which only a
\ broken engine allows.
: _RTAPT-JOB-REFUSED  ( status -- status )
    _RTAPT-JS-E @ _RTAPT-E.JOB-PHASE @
    DUP _RTAPT-JP-BEGIN = OVER _RTAPT-JP-DROP = OR
    SWAP _RTAPT-JP-PIXELS = OR IF
        _RTAPT-JS-E @ _RTAPT-E.JOB-RESULT !
        RTAPT-JOB-FAILED _RTAPT-JS-E @ _RTAPT-E.JOB-STATE ! RTAPT-S-OK EXIT
    THEN
    DROP RTAPT-S-INVALID _RTAPT-JS-E @ _RTAPT-QUARANTINE-ALL ;

\ RTAPT-STEP's turn for a queued job: send its next frame and await it.  PT
\ copies a chunk into its frame, so the caller's bytes are no longer the
\ job's once it is sent; a chunk that could not go yet keeps them.
: _RTAPT-JOB-SEND  ( engine -- status )
    DUP _RTAPT-JS-E ! _RTAPT-E.JOB-O @ _RTAPT-JS-O !
    _RTAPT-JOB-FRAME _RTAPT-PT>STATUS
    DUP RTAPT-S-OK = IF
        DROP RTAPT-JOB-AWAITING _RTAPT-JS-E @ _RTAPT-E.JOB-STATE !
        0 _RTAPT-JS-E @ _RTAPT-E.JOB-A !
        _RTAPT-JS-O @ _RTAPT-JS-E @ _RTAPT-E.ACTIVE-O !
        _RTAPT-ACTIVE-JOB _RTAPT-JS-E @ _RTAPT-E.ACTIVE-KIND !
        RTAPT-S-OK EXIT
    THEN
    DUP RTAPT-S-WOULD-BLOCK = IF EXIT THEN
    DUP RTAPT-S-SESSION-LOST = IF _RTAPT-JS-E @ _RTAPT-QUARANTINE-ALL EXIT THEN
    _RTAPT-JOB-REFUSED ;

: _RTAPT-JOB-WIRE-REQUEST  ( phase -- request )
    DUP _RTAPT-JP-BEGIN = IF DROP PT-REQUEST-RESOURCE-BEGIN EXIT THEN
    DUP _RTAPT-JP-CHUNK = IF DROP PT-REQUEST-RESOURCE-CHUNK EXIT THEN
    DUP _RTAPT-JP-COMMIT = IF DROP PT-REQUEST-RESOURCE-COMMIT EXIT THEN
    _RTAPT-JP-DROP = IF PT-REQUEST-RESOURCE-DROP EXIT THEN
    PT-REQUEST-RESOURCE-ABORT ;

\ The job's outcome for a wire status other than OK.
: _RTAPT-JOB-WIRE>RESULT  ( wire-status -- status )
    DUP PT-RET-NO-CAPACITY = IF DROP RTAPT-S-CAPACITY EXIT THEN
    DUP PT-RET-IN-USE = IF DROP RTAPT-S-BUSY EXIT THEN
    DUP PT-RET-BAD-CONTENT = IF DROP RTAPT-S-BAD-CONTENT EXIT THEN
    PT-RET-ABORTED = IF RTAPT-S-REJECTED EXIT THEN
    RTAPT-S-INVALID ;

: _RTAPT-JOB-FINISH  ( result state -- )
    _RTAPT-ST-E @ _RTAPT-E.JOB-STATE !
    _RTAPT-ST-E @ _RTAPT-E.JOB-RESULT !
    0 _RTAPT-ST-E @ _RTAPT-E.JOB-A !
    0 _RTAPT-ST-E @ _RTAPT-E.JOB-CHUNK ! ;

\ A frame of the job has its completion: advance the upload, finish the
\ job, or, for a completion that does not answer the frame sent, stop.
: _RTAPT-RECONCILE-RESOURCE  ( engine -- status )
    DUP _RTAPT-ST-E ! _RTAPT-E.ACTIVE-O @ _RTAPT-ST-O !
    \ PT aborts an open upload itself when a soft reset crosses it.
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REQUEST@
        PT-REQUEST-RESOURCE-ABORT =
    _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-ABORT <> AND IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    PT-COMPLETE-RET _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JOB-WIRE-REQUEST
    _RTAPT-ST-O @ _RTAPT-O.OWNER @ _RTAPT-ST-E @
    _RTAPT-COMPLETION-IDENTITY? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-COMPLETION-GENERATION? 0= IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-ITEM@
        _RTAPT-ST-E @ _RTAPT-E.JOB-RESOURCE @ <> IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-STATUS@ DUP
        DUP _RTAPT-ST-PT ! _RTAPT-ST-E @ _RTAPT-E.JOB-WIRE !
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-DETAIL@
    _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-REVISION@
    _RTAPT-ST-E @ _RTAPT-LAST-RESULT!
    _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
    _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE @ _RTAPT-JP-ABORT = IF
        \ The upload is gone whatever the answer.
        RTAPT-S-REJECTED RTAPT-JOB-FAILED _RTAPT-JOB-FINISH
        RTAPT-S-OK EXIT
    THEN
    _RTAPT-ST-PT @ PT-RET-ABORTED = IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
    THEN
    \ The terminal refused the frame: the job fails with the refusal as its
    \ outcome.  The step reconciled the answer, so it is OK; a job's outcome
    \ never stands as the engine's status, which its updates are judged by.
    _RTAPT-ST-PT @ PT-RET-OK <> IF
        _RTAPT-ST-PT @ _RTAPT-JOB-WIRE>RESULT RTAPT-JOB-FAILED
            _RTAPT-JOB-FINISH
        RTAPT-S-OK EXIT
    THEN
    \ Once begun, the upload waits for its caller's chunks, and once every
    \ byte is taken it commits.
    _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE @
    DUP _RTAPT-JP-BEGIN = IF
        DROP _RTAPT-JP-CHUNK _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE !
        RTAPT-JOB-WANTS _RTAPT-ST-E @ _RTAPT-E.JOB-STATE !
        RTAPT-S-OK EXIT
    THEN
    DUP _RTAPT-JP-CHUNK = IF
        DROP
        _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-ACCEPTED-BYTES@
            _RTAPT-ST-E @ _RTAPT-E.JOB-CHUNK @ <> IF
            RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
        THEN
        _RTAPT-ST-E @ _RTAPT-E.JOB-CHUNK @
            _RTAPT-ST-E @ _RTAPT-E.JOB-OFFSET +!
        0 _RTAPT-ST-E @ _RTAPT-E.JOB-CHUNK !
        _RTAPT-ST-E @ _RTAPT-E.JOB-OFFSET @ _RTAPT-ST-E @ _RTAPT-E.JOB-U @ = IF
            _RTAPT-JP-COMMIT _RTAPT-ST-E @ _RTAPT-E.JOB-PHASE !
            RTAPT-JOB-QUEUED
        ELSE RTAPT-JOB-WANTS THEN
        _RTAPT-ST-E @ _RTAPT-E.JOB-STATE !
        RTAPT-S-OK EXIT
    THEN
    _RTAPT-JP-COMMIT = IF
        _RTAPT-ST-E @ _RTAPT-E.COMPLETION PT-COMPLETION-ACCEPTED-BYTES@
            _RTAPT-ST-E @ _RTAPT-E.JOB-U @ <> IF
            RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
        THEN
        \ The owner holds the decoded picture, whatever was sent.
        1 _RTAPT-ST-O @ _RTAPT-O.RES-COUNT +!
        _RTAPT-ST-E @ _RTAPT-E.JOB-WIDTH @ _RTAPT-ST-E @ _RTAPT-E.JOB-HEIGHT @
            * 4 * _RTAPT-ST-O @ _RTAPT-O.RES-USED-BYTES +!
        RTAPT-S-OK RTAPT-JOB-DONE _RTAPT-JOB-FINISH
        RTAPT-S-OK EXIT
    THEN
    \ A drop.
    -1 _RTAPT-ST-O @ _RTAPT-O.RES-COUNT +!
    _RTAPT-ST-E @ _RTAPT-E.JOB-U @ NEGATE _RTAPT-ST-O @ _RTAPT-O.RES-USED-BYTES +!
    RTAPT-S-OK RTAPT-JOB-DONE _RTAPT-JOB-FINISH
    RTAPT-S-OK ;

VARIABLE _RTAPT-PX-A

\ An awaited pixel question has its answer once PT holds one, which must
\ echo the question exactly.  Only a reset or a lost session takes back a
\ question PT has not answered.
: _RTAPT-POLL-PIXELS  ( engine -- status had-answer )
    _RTAPT-ST-E !
    _RTAPT-ST-E @ _RTAPT-E.SESSION @ PT-PIXELS-STATE@
    DUP PT-PIXELS-PENDING = IF DROP RTAPT-S-OK 0 EXIT THEN
    PT-PIXELS-ANSWERED <> IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL 0 EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.SESSION @ PT-PIXELS-ANSWER@ 40 <> IF
        DROP RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL -1 EXIT
    THEN _RTAPT-PX-A !
    _RTAPT-PX-A @ _RTAPT-LE64@ _RTAPT-ST-E @ _RTAPT-E.JOB-RESOURCE @ <>
    _RTAPT-PX-A @ 16 + L@
        _RTAPT-ST-E @ _RTAPT-E.JOB-X @ 0xFFFFFFFF AND <> OR
    _RTAPT-PX-A @ 20 + L@
        _RTAPT-ST-E @ _RTAPT-E.JOB-Y @ 0xFFFFFFFF AND <> OR
    _RTAPT-PX-A @ 24 + L@ _RTAPT-ST-E @ _RTAPT-E.JOB-COLS @ <> OR
    _RTAPT-PX-A @ 28 + L@ _RTAPT-ST-E @ _RTAPT-E.JOB-ROWS @ <> OR IF
        0 _RTAPT-PX-A !
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL -1 EXIT
    THEN
    _RTAPT-PX-A @ 8 + _RTAPT-LE64@ _RTAPT-ST-E @ _RTAPT-E.JOB-GEOMETRY !
    _RTAPT-PX-A @ 32 + L@ _RTAPT-ST-E @ _RTAPT-E.JOB-WIDTH !
    _RTAPT-PX-A @ 36 + L@ _RTAPT-ST-E @ _RTAPT-E.JOB-HEIGHT !
    0 _RTAPT-PX-A !
    _RTAPT-ST-E @ _RTAPT-ACTIVE-CLEAR
    RTAPT-S-OK RTAPT-JOB-DONE _RTAPT-JOB-FINISH
    RTAPT-S-OK -1 ;

: _RTAPT-POLL-COMPLETION  ( engine -- status had-completion )
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-JOB =
    OVER _RTAPT-E.JOB-KIND @ RTAPT-JOB-PIXELS = AND IF
        _RTAPT-POLL-PIXELS EXIT
    THEN
    DUP _RTAPT-ST-E !
    DUP _RTAPT-E.COMPLETION SWAP _RTAPT-E.SESSION @ PT-COMPLETION-POLL
    _RTAPT-ST-HAS ! _RTAPT-PT>STATUS _RTAPT-ST-PT !
    _RTAPT-ST-PT @ RTAPT-S-SESSION-LOST = IF
        RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL 0 EXIT
    THEN
    _RTAPT-ST-PT @ RTAPT-S-INVALID = IF
        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL 0 EXIT
    THEN
    _RTAPT-ST-PT @ RTAPT-S-OK <> IF _RTAPT-ST-PT @ 0 EXIT THEN
    _RTAPT-ST-HAS @ 0= IF RTAPT-S-OK 0 EXIT THEN
    _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND @
    DUP _RTAPT-ACTIVE-OWNER-OPEN = IF
        DROP _RTAPT-ST-E @ _RTAPT-RECONCILE-OPEN -1 EXIT
    THEN
    DUP _RTAPT-ACTIVE-OWNER-DROP = IF
        DROP
        _RTAPT-ST-E @ _RTAPT-RECONCILE-DROP -1 EXIT
    THEN
    DUP _RTAPT-ACTIVE-OWNER-RESIZE = IF
        DROP _RTAPT-ST-E @ _RTAPT-RECONCILE-RESIZE -1 EXIT
    THEN
    DUP _RTAPT-ACTIVE-JOB = IF
        DROP _RTAPT-ST-E @ _RTAPT-RECONCILE-RESOURCE -1 EXIT
    THEN
    _RTAPT-ACTIVE-OUTPUT = IF
        _RTAPT-ST-E @ _RTAPT-RECONCILE-OUTPUT -1 EXIT
    THEN
    RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL -1 ;

: _RTAPT-OWNER-SEND  ( owner-record engine -- status )
    _RTAPT-ST-E ! _RTAPT-ST-O !
    _RTAPT-ST-O @ _RTAPT-O.STATE @ DUP _RTAPT-ST-STATE !
    DUP RTAPT-OWNER-ST-OPEN-QUEUED =
    SWAP RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED = OR IF
        _RTAPT-ST-O @ _RTAPT-O.OWNER @
        _RTAPT-ST-O @ _RTAPT-O.GENERATION @
        _RTAPT-ST-O @ _RTAPT-O.REGIONS @
        _RTAPT-ST-O @ _RTAPT-O.RESOURCES @
        _RTAPT-ST-O @ _RTAPT-O.OBJECTS @
        _RTAPT-ST-O @ _RTAPT-O.SERIES @
        _RTAPT-ST-O @ _RTAPT-O.RES-BYTES @
        _RTAPT-ST-O @ _RTAPT-O.UTF8-BYTES @
        _RTAPT-ST-O @ _RTAPT-O.SAMPLES @
        _RTAPT-ST-O @ _RTAPT-O.PATH-POINTS @
        _RTAPT-ST-E @ _RTAPT-E.SESSION @ PT-OWNER-OPEN _RTAPT-PT>STATUS
        DUP RTAPT-S-OK = IF
            DROP
            _RTAPT-ST-STATE @ RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED = IF
                RTAPT-OWNER-ST-TOMBSTONE-OPENING
            ELSE RTAPT-OWNER-ST-OPENING THEN
            _RTAPT-ST-O @ _RTAPT-O.STATE !
            _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-E.ACTIVE-O !
            _RTAPT-ACTIVE-OWNER-OPEN _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND !
            RTAPT-S-OK
        THEN EXIT
    THEN
    _RTAPT-ST-STATE @ RTAPT-OWNER-ST-RESIZE-QUEUED = IF
        _RTAPT-ST-O @ _RTAPT-O.OWNER @
        _RTAPT-ST-O @ _RTAPT-O.GENERATION @
        _RTAPT-ST-O @ _RTAPT-O.ASK-REGIONS @
        _RTAPT-ST-O @ _RTAPT-O.ASK-RESOURCES @
        _RTAPT-ST-O @ _RTAPT-O.ASK-OBJECTS @
        _RTAPT-ST-O @ _RTAPT-O.ASK-SERIES @
        _RTAPT-ST-O @ _RTAPT-O.ASK-RES-BYTES @
        _RTAPT-ST-O @ _RTAPT-O.ASK-UTF8-BYTES @
        _RTAPT-ST-O @ _RTAPT-O.ASK-SAMPLES @
        _RTAPT-ST-O @ _RTAPT-O.ASK-PATH-POINTS @
        _RTAPT-ST-E @ _RTAPT-E.SESSION @ PT-OWNER-RESIZE _RTAPT-PT>STATUS
        DUP RTAPT-S-OK = IF
            DROP
            RTAPT-OWNER-ST-RESIZING _RTAPT-ST-O @ _RTAPT-O.STATE !
            _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-E.ACTIVE-O !
            _RTAPT-ACTIVE-OWNER-RESIZE _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND !
            RTAPT-S-OK
        THEN EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-O.STATE @ DUP _RTAPT-ST-STATE !
    DUP RTAPT-OWNER-ST-DROP-QUEUED =
    OVER RTAPT-OWNER-ST-DROP-RETRY-QUEUED = OR
    SWAP RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED = OR 0= IF
        RTAPT-S-INVALID EXIT
    THEN
    _RTAPT-ST-O @ _RTAPT-O.OWNER @
    _RTAPT-ST-O @ _RTAPT-O.GENERATION @
    _RTAPT-ST-E @ _RTAPT-E.SESSION @ PT-OWNER-DROP _RTAPT-PT>STATUS
    DUP RTAPT-S-OK = IF
        DROP
        _RTAPT-ST-STATE @ RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED = IF
            RTAPT-OWNER-ST-TOMBSTONE-DROPPING
        ELSE _RTAPT-ST-STATE @ RTAPT-OWNER-ST-DROP-RETRY-QUEUED = IF
            RTAPT-OWNER-ST-DROP-RETRY-DROPPING
        ELSE RTAPT-OWNER-ST-DROPPING THEN THEN
        _RTAPT-ST-O @ _RTAPT-O.STATE !
        _RTAPT-ST-O @ _RTAPT-ST-E @ _RTAPT-E.ACTIVE-O !
        _RTAPT-ACTIVE-OWNER-DROP _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND !
        RTAPT-S-OK
    THEN ;

: _RTAPT-OWNER-ADMISSION-FAILED  ( owner-record engine -- flag )
    >R
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-OPEN-QUEUED = IF
        R> _RTAPT-OWNER-CLEAR -1 EXIT
    THEN
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE-OPEN-QUEUED = IF
        _RTAPT-OWNER-RESTORE-TOMBSTONE R> DROP EXIT
    THEN
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-DROP-QUEUED = IF
        RTAPT-OWNER-ST-OPEN SWAP _RTAPT-O.STATE ! R> DROP -1 EXIT
    THEN
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-DROP-RETRY-QUEUED = IF
        RTAPT-OWNER-ST-DROPPING SWAP _RTAPT-O.STATE ! R> DROP -1 EXIT
    THEN
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-TOMBSTONE-DROP-QUEUED = IF
        RTAPT-OWNER-ST-TOMBSTONE SWAP _RTAPT-O.STATE ! R> DROP -1 EXIT
    THEN
    \ A resize that could not be sent leaves the granted quotas in force.
    DUP _RTAPT-O.STATE @ RTAPT-OWNER-ST-RESIZE-QUEUED = IF
        DUP _RTAPT-O.ASK-REGIONS 56 0 FILL
        DUP _RTAPT-O.ASK-PATH-POINTS OFF
        RTAPT-OWNER-ST-OPEN SWAP _RTAPT-O.STATE ! R> DROP -1 EXIT
    THEN
    DROP R> DROP 0 ;

\ An idle service poll reads no owner, control, or captured operation.  Prove
\ its entire fixed state before skipping those banks: the only remaining
\ action is readiness/status observation.  This does not certify the retained
\ ledgers.  Queued lifecycle work, explicit VALID? and final publication
\ retain their exhaustive audits, including caller mutations made between
\ service turns; BEGIN and completion reconciliation walk the ledgers only
\ with every-frame checks on or lifecycle work queued (_RTAPT-ENGINE-FRAME?).
: _RTAPT-IDLE-SERVICE?  ( engine -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP 0 EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.ACTIVE-O @
    OVER _RTAPT-E.QUEUE-HEAD @ OR
    OVER _RTAPT-E.QUEUE-TAIL @ OR IF DROP 0 EXIT THEN
    DUP _RTAPT-E.JOB-STATE @ RTAPT-JOB-QUEUED = IF DROP 0 EXIT THEN
    DUP _RTAPT-E.COUPLING @ RTAPT-COUPLING-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.OP-COUNT @ OVER _RTAPT-E.COPY-USED @ OR
    OVER _RTAPT-E.RET-BYTES @ OR OVER _RTAPT-E.SEND-INDEX @ OR IF
        DROP 0 EXIT
    THEN
    DUP _RTAPT-E.RET-MODE @ PT-RET-NONE <> IF DROP 0 EXIT THEN
    DUP _RTAPT-E.DISPOSITION @ PT-COMMIT <> IF DROP 0 EXIT THEN
    _RTAPT-ZERO-CELL-GEOMETRY? ;

: _RTAPT-STEP-VALID?  ( engine -- flag )
    DUP _RTAPT-IDLE-SERVICE? IF DROP -1 EXIT THEN
    _RTAPT-ENGINE-FRAME? ;

VARIABLE _RTAPT-ST-KIND

\ The step that takes an update's answer gives the turn to a job waiting
\ between its frames: its next frame goes at once, before another update can
\ begin, so frames that follow one another never hold an upload back.  The
\ step that takes one of the job's own answers sends nothing, so the screen's
\ next frame goes first.  The update's status stays the step's, unless
\ sending the job's frame lost the session or quarantined the engine.
: _RTAPT-JOB-AFTER-UPDATE  ( status -- status )
    DUP RTAPT-S-OK <> IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-QUEUED <> IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-E.QUEUE-HEAD @ IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-READY-STATUS RTAPT-S-OK <> IF EXIT THEN
    _RTAPT-ST-E @ _RTAPT-JOB-SEND
    DUP RTAPT-S-SESSION-LOST = OVER RTAPT-S-INVALID = OR IF NIP EXIT THEN
    DROP ;

\ RTAPT-STEP performs at most one completion reconciliation or one lifecycle
\ publication, but for the job's frame that follows an update's answer.
\ It never calls PT-SERVICE and cannot consume input events.
: RTAPT-STEP  ( engine -- status )
    DUP _RTAPT-STEP-VALID? 0= IF DROP RTAPT-S-INVALID EXIT THEN
    \ This store consumes ENGINE: retaining it below STATUS would leak one
    \ data-stack cell through every terminal-service turn.
    _RTAPT-ST-E !
    _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND @
        _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS @ EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF
        \ PT-COMPLETION-POLL has no completion to return after a synchronized
        \ close.  Detect that boundary here so an unconsumed output cannot
        \ remain WOULD_BLOCK forever while shutdown waits on this engine.
        _RTAPT-ST-E @ _RTAPT-SESSION-ENDED? IF
            RTAPT-S-SESSION-LOST _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL EXIT
        THEN
        _RTAPT-ST-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ST-KIND !
        _RTAPT-ST-E @ _RTAPT-POLL-COMPLETION
        IF
            _RTAPT-ST-KIND @ _RTAPT-ACTIVE-OUTPUT = IF _RTAPT-JOB-AFTER-UPDATE THEN
            DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
        THEN
        DUP RTAPT-S-OK <> IF
            DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
        THEN DROP
        RTAPT-S-WOULD-BLOCK DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-READY-STATUS DUP RTAPT-S-OK <> IF
        DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN DROP
    _RTAPT-ST-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-CELL-OPEN = IF
        RTAPT-S-BUSY DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF
        \ CAPTURING and SEALED are caller-owned candidates.  STEP never
        \ promotes either one to a retained-only publication implicitly.
        RTAPT-S-OK DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.QUEUE-HEAD @ 0= IF
        _RTAPT-ST-E @ _RTAPT-E.JOB-STATE @ RTAPT-JOB-QUEUED = IF
            _RTAPT-ST-E @ _RTAPT-JOB-SEND
        ELSE RTAPT-S-OK THEN
        DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! EXIT
    THEN
    _RTAPT-ST-E @ _RTAPT-E.QUEUE-HEAD @ DUP 0= IF
        DROP RTAPT-S-INVALID
    ELSE
        DUP _RTAPT-ST-O ! _RTAPT-ST-E @ _RTAPT-OWNER-SEND
        DUP RTAPT-S-WOULD-BLOCK <> IF
            DUP _RTAPT-ST-PT !
            _RTAPT-ST-E @ _RTAPT-QUEUE-POP
            _RTAPT-ST-O @ <> IF
                DROP RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL
            ELSE
                DROP
                _RTAPT-ST-PT @ RTAPT-S-OK <> IF
                    _RTAPT-ST-O @ _RTAPT-ST-E @
                    _RTAPT-OWNER-ADMISSION-FAILED 0= IF
                        RTAPT-S-INVALID _RTAPT-ST-E @ _RTAPT-QUARANTINE-ALL
                    ELSE _RTAPT-ST-PT @ RTAPT-S-SESSION-LOST = IF
                        RTAPT-S-SESSION-LOST _RTAPT-ST-E @
                            _RTAPT-QUARANTINE-ALL
                    ELSE _RTAPT-ST-PT @ THEN THEN
                ELSE RTAPT-S-OK THEN
            THEN
        THEN
    THEN
    DUP _RTAPT-ST-E @ _RTAPT-E.LAST-STATUS ! ;

\ RTAPT-WORK-PENDING? ( engine -- flag )
\   Read-only outer-scheduler hint: true when the next RTAPT-STEP would
\   publish queued lifecycle work or a queued job's next frame.  A completion the engine awaits, and a
\   session's retained output becoming available, both arrive as PT input.
: RTAPT-WORK-PENDING?  ( engine -- flag )
    DUP _RTAPT-ENGINE-STORAGE? 0= IF DROP FALSE EXIT THEN
    DUP _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE <> IF DROP FALSE EXIT THEN
    DUP _RTAPT-E.UPDATE-STATE @ RTAPT-UPDATE-IDLE <> IF DROP FALSE EXIT THEN
    DUP _RTAPT-E.QUEUE-HEAD @ 0=
    OVER _RTAPT-E.JOB-STATE @ RTAPT-JOB-QUEUED <> AND IF DROP FALSE EXIT THEN
    _RTAPT-E.SESSION @ PT-RETAINED-STATE@ PT-RET-ST-AVAILABLE = ;

VARIABLE _RTAPT-SE-E

\ RTAPT-SETTLE ( engine -- status pending? )
\   Reconcile only an already-admitted owner/output completion.  Local rich
\ candidates, an open CELL transaction, and queued lifecycle requests carry
\ no emitted-result authority and neither block nor become published here.
\ This operation never services PT and never starts ordinary queue work.
: RTAPT-SETTLE  ( engine -- status pending? )
    DUP _RTAPT-SE-E ! _RTAPT-ENGINE-VALID? 0= IF
        RTAPT-S-INVALID 0 EXIT
    THEN
    _RTAPT-SE-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-QUARANTINED = IF
        _RTAPT-SE-E @ _RTAPT-E.LAST-STATUS @ 0 EXIT
    THEN
    _RTAPT-SE-E @ _RTAPT-SESSION-ENDED? IF
        RTAPT-S-SESSION-LOST _RTAPT-SE-E @ _RTAPT-QUARANTINE-ALL 0 EXIT
    THEN
    _RTAPT-SE-E @ _RTAPT-E.ACTIVE-KIND @ _RTAPT-ACTIVE-NONE = IF
        RTAPT-S-OK 0 EXIT
    THEN
    _RTAPT-SE-E @ _RTAPT-POLL-COMPLETION IF
        DUP _RTAPT-SE-E @ _RTAPT-E.LAST-STATUS ! 0 EXIT
    THEN
    DUP RTAPT-S-OK <> IF
        DUP _RTAPT-SE-E @ _RTAPT-E.LAST-STATUS ! 0 EXIT
    THEN DROP
    RTAPT-S-WOULD-BLOCK DUP _RTAPT-SE-E @ _RTAPT-E.LAST-STATUS ! -1 ;
