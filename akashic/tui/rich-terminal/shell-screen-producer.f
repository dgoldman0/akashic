\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Optional shell candidate paired with the aggregate producer's exact ACK bank.
\ Complete immutable copies only.  Refusal never changes the legacy candidate.
\ The shell's part of each frame is frozen into one of the screen producer's
\ extension blocks and named by the frame's bank (_RTHP-TB.XBLOCK), so that
\ bank is the one record of the frame.  The shell owns no storage: it builds
\ each candidate in the screen producer's scratch block and plans its runs
\ in the producer's glyph banks, and the producer grows both on demand.
PROVIDED akashic-tui-rshsp
REQUIRE hybrid-screen-producer.f
REQUIRE shell-membership.f
REQUIRE family-batch.f
REQUIRE shell-family-emit.f
REQUIRE frame-shadow.f
REQUIRE ../check-mode.f

104 CONSTANT RSHSP-SIZE
96 CONSTANT RSHSP-PART-HEADER-SIZE
0x5253485350303031 CONSTANT _RSHSP-MAGIC
: _RSHSP.MAGIC ( s -- a ) ;
: _RSHSP.SIZE ( s -- a ) 8 + ;
: _RSHSP.SELF ( s -- a ) 16 + ;
: _RSHSP.PRODUCER ( s -- a ) 24 + ;
: _RSHSP.SOURCE ( s -- a ) 32 + ;
: _RSHSP.SHELL ( s -- a ) 40 + ;
\ The most bytes of the extension block the last build needed for the
\ shell's part of the frame, and the most of the producer's scratch block
\ it used.
: _RSHSP.PART-BYTES ( s -- a ) 48 + ;
: _RSHSP.SCRATCH-USED ( s -- a ) 56 + ;
: _RSHSP.EXTENSION ( s -- a ) 64 + ;
\ The extension record the screen producer calls lies here, whole:
\ RTHP-EXTENSION-SIZE bytes.
: RSHSP-BYTES ( -- n ) RSHSP-SIZE ;
: RSHSP-SCRATCH-USED@ ( s -- n ) _RSHSP.SCRATCH-USED @ ;
: RSHSP-PART-BYTES@ ( s -- n ) _RSHSP.PART-BYTES @ ;
\ The shell's part of a frame, at the start of an extension block: offsets
\ into the part of the shell model, the taskbar's correlations and
\ actions, the panes' membership and the batch, then the frontiers.  The
\ bank that names the part holds its bytes, draw and owner.
: RSHSP-PART.BATCH ( b -- a ) ;
: RSHSP-PART.MODEL ( b -- a ) 8 + ;
: RSHSP-PART.MODEL-U ( b -- a ) 16 + ;
: RSHSP-PART.CORRELATIONS ( b -- a ) 24 + ;
: RSHSP-PART.CORRELATIONS-U ( b -- a ) 32 + ;
: RSHSP-PART.ACTIONS ( b -- a ) 40 + ;
: RSHSP-PART.ACTIONS-U ( b -- a ) 48 + ;
: RSHSP-PART.MEMBERSHIP ( b -- a ) 56 + ;
: RSHSP-PART.MEMBERSHIP-U ( b -- a ) 64 + ;
: RSHSP-PART.NEXT-REGION ( b -- a ) 72 + ;
: RSHSP-PART.NEXT-OBJECT ( b -- a ) 80 + ;
\ The control of Desk's own prompt, or zero.
: RSHSP-PART.PROMPT ( b -- a ) 88 + ;

CREATE _RSHSP-OWNED-START VARIABLE _RSHSP-OWNED-LIMIT
: RSHSP-STORAGE-DISJOINT? ( a u -- flag )
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    2DUP _RSHSP-OWNED-START _RSHSP-OWNED-LIMIT @ _RSHSP-OWNED-START -
        MSPAN-OVERLAP? IF 2DROP 0 EXIT THEN
    2DUP RTHP-MODULE-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP RSHMM-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    RTE-FAMILY-EMIT-STORAGE-DISJOINT? ;
: _RSHSP-SPAN? ( a u -- flag )
    OVER 0= OVER 0> 0= OR IF 2DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP 0 EXIT THEN RSHSP-STORAGE-DISJOINT? ;

VARIABLE _RSHSP-S VARIABLE _RSHSP-P VARIABLE _RSHSP-CURSOR VARIABLE _RSHSP-END
VARIABLE _RSHSP-BASE
VARIABLE _RSHSP-M VARIABLE _RSHSP-MU VARIABLE _RSHSP-N VARIABLE _RSHSP-E
VARIABLE _RSHSP-Q VARIABLE _RSHSP-RESULT VARIABLE _RSHSP-ELIGIBLE
VARIABLE _RSHSP-REGIONS VARIABLE _RSHSP-PANES VARIABLE _RSHSP-CONTROLS
VARIABLE _RSHSP-TEXT VARIABLE _RSHSP-CORR VARIABLE _RSHSP-CLAIMS VARIABLE _RSHSP-ACTIONS
VARIABLE _RSHSP-MAP VARIABLE _RSHSP-MAP-U
VARIABLE _RSHSP-CATALOG VARIABLE _RSHSP-BATCH VARIABLE _RSHSP-ADMISSION
VARIABLE _RSHSP-FAMILIES VARIABLE _RSHSP-FAMILY-N VARIABLE _RSHSP-FAMILY-CAP
VARIABLE _RSHSP-REGION-N VARIABLE _RSHSP-FIRST-REGION VARIABLE _RSHSP-NEXT-ID
VARIABLE _RSHSP-SHELL-CONTROLS VARIABLE _RSHSP-BANDS VARIABLE _RSHSP-CONTENT-Z
VARIABLE _RSHSP-ITEM VARIABLE _RSHSP-OUT VARIABLE _RSHSP-BYTES VARIABLE _RSHSP-START
VARIABLE _RSHSP-KIND VARIABLE _RSHSP-COUNT VARIABLE _RSHSP-STRIDE
VARIABLE _RSHSP-REGION VARIABLE _RSHSP-FAMILY VARIABLE _RSHSP-PLAN
VARIABLE _RSHSP-I VARIABLE _RSHSP-J VARIABLE _RSHSP-RUN VARIABLE _RSHSP-MEMBER
VARIABLE _RSHSP-TEMP VARIABLE _RSHSP-SAVED VARIABLE _RSHSP-NEW
VARIABLE _RSHSP-CLAIM-BANK VARIABLE _RSHSP-CLAIM-U VARIABLE _RSHSP-BASE-CLAIM-U
VARIABLE _RSHSP-UNDER-CLAIM-U VARIABLE _RSHSP-OVERLAY-CLAIM-U
VARIABLE _RSHSP-HEADS VARIABLE _RSHSP-EVENTS VARIABLE _RSHSP-EVENTS-U
VARIABLE _RSHSP-DIFF VARIABLE _RSHSP-GQ
VARIABLE _RSHSP-GITEMS VARIABLE _RSHSP-GREFS VARIABLE _RSHSP-GTEXT
VARIABLE _RSHSP-GCOUNT VARIABLE _RSHSP-GUSED VARIABLE _RSHSP-GLIMIT VARIABLE _RSHSP-GCELLS
VARIABLE _RSHSP-GSLOTS
VARIABLE _RSHSP-GBASE VARIABLE _RSHSP-GR VARIABLE _RSHSP-REUSE
VARIABLE _RSHSP-GX0 VARIABLE _RSHSP-GW VARIABLE _RSHSP-GY0 VARIABLE _RSHSP-GY1
VARIABLE _RSHSP-GCX VARIABLE _RSHSP-GCY VARIABLE _RSHSP-GCW VARIABLE _RSHSP-GCH VARIABLE _RSHSP-GCF
VARIABLE _RSHSP-GA-ITEMS VARIABLE _RSHSP-GA-REFS VARIABLE _RSHSP-GA-TEXT VARIABLE _RSHSP-GA-TEXT-U
VARIABLE _RSHSP-GA-N VARIABLE _RSHSP-GA-I VARIABLE _RSHSP-GA-ITEM VARIABLE _RSHSP-GA-REF
VARIABLE _RSHSP-GA-REFS-U VARIABLE _RSHSP-GA-DAMAGED
VARIABLE _RSHSP-DBATCH
VARIABLE _RSHSP-PBACK VARIABLE _RSHSP-PRESIDUE VARIABLE _RSHSP-PCOLS VARIABLE _RSHSP-PROWS
VARIABLE _RSHSP-PART VARIABLE _RSHSP-PART-CAP
VARIABLE _RSHSP-PCURSOR VARIABLE _RSHSP-PEND VARIABLE _RSHSP-DENSE-AT

: _RSHSP-FAIL ( -- ) RTE-S-UNAVAILABLE THROW ;
: _RSHSP-CHECK ( flag -- ) 0= IF _RSHSP-FAIL THEN ;
\ What a check that runs only with every-frame checks on names when it
\ fails (check-mode.f).
: _RSHSP-PARTS-DAMAGED ( -- c-addr u ) S" the shell's part of the frame" ;
: _RSHSP-MODEL-DAMAGED ( -- c-addr u ) S" the shell's model copy" ;
: _RSHSP-RECORDS-DAMAGED ( -- c-addr u ) S" the shell producer's records" ;
: _RSHSP-ADD ( n n -- n ) _RTHP-U32+? 0= IF DROP RTE-S-CAPACITY THROW THEN ;
: _RSHSP-MUL ( n n -- n ) _RTHP-U32*? 0= IF DROP RTE-S-CAPACITY THROW THEN ;
: _RSHSP-ALIGN ( n -- n ) 7 _RSHSP-ADD -8 AND ;
: _RSHSP-TAKE ( n -- a )
    _RSHSP-ALIGN
    DUP _RSHSP-CURSOR @ _RSHSP-BASE @ - _RSHSP-ADD
        _RSHSP-S @ _RSHSP.SCRATCH-USED @ MAX _RSHSP-S @ _RSHSP.SCRATCH-USED !
    DUP _RSHSP-END @ _RSHSP-CURSOR @ - U> IF DROP RTE-S-CAPACITY THROW THEN
    _RSHSP-CURSOR @ SWAP DUP _RSHSP-CURSOR +! OVER SWAP 0 FILL ;
: _RSHSP-COPY ( a u -- dst ) DUP _RSHSP-TAKE DUP >R SWAP MOVE R> ;
\ The shell's part of the frame is written where it is kept, in the
\ extension block STAGE names in _RSHSP-PART: what a frame reads after the
\ build is taken from there, past the part's header, as the build makes
\ it, and everything else from the scratch block.  A take past the block's
\ end records what the part needed so far, as the scratch block's does,
\ and STAGE grows the block and builds again.
: _RSHSP-PTAKE ( n -- a )
    _RSHSP-ALIGN
    DUP _RSHSP-PCURSOR @ _RSHSP-PART @ - _RSHSP-ADD
        _RSHSP-S @ _RSHSP.PART-BYTES @ MAX _RSHSP-S @ _RSHSP.PART-BYTES !
    DUP _RSHSP-PEND @ _RSHSP-PCURSOR @ - U> IF DROP RTE-S-CAPACITY THROW THEN
    _RSHSP-PCURSOR @ SWAP DUP _RSHSP-PCURSOR +! OVER SWAP 0 FILL ;
: _RSHSP-PCOPY ( a u -- dst ) DUP _RSHSP-PTAKE DUP >R SWAP MOVE R> ;
\ ( a -- offset ) Where in the part an address of it lies.
: _RSHSP-PART-OFFSET ( a -- offset ) _RSHSP-PART @ - ;
\ A build's passing work starts at the screen producer's scratch block,
\ which holds nothing kept: 0 0 until the producer first grows it.
: _RSHSP-SCRATCH! ( -- )
    0 _RSHSP-S @ _RSHSP.SCRATCH-USED !
    _RSHSP-P @ _RTHP.XSCRATCH-A @ DUP _RSHSP-BASE ! DUP _RSHSP-CURSOR !
    _RSHSP-P @ _RTHP.XSCRATCH-U @ + _RSHSP-END ! ;
\ A build's part starts at the free extension block with its header, which
\ FINISH fills in.
: _RSHSP-PART-START ( -- )
    0 _RSHSP-S @ _RSHSP.PART-BYTES !
    _RSHSP-PART @ _RSHSP-PCURSOR !
    _RSHSP-PART @ _RSHSP-PART-CAP @ + _RSHSP-PEND !
    RSHSP-PART-HEADER-SIZE _RSHSP-PTAKE DROP ;
: _RSHSP-ZSPAN ( a u -- a|0 u ) DUP 0= IF NIP 0 SWAP THEN ;
\ Where the base candidate's items are read from: the producer's pending
\ target bank, which keeps the one copy of each, its references addresses
\ into the bank's own copies.  For a DELTA the base producer has matched
\ their identities to the acknowledged ones.  The batch takes them where
\ they lie, so the bank must hold the candidate whole.
VARIABLE _RSHSP-SRC-CONTROLS VARIABLE _RSHSP-SRC-CORR VARIABLE _RSHSP-SRC-REGIONS
VARIABLE _RSHSP-SRC-INSTRUMENTS VARIABLE _RSHSP-SRC-INSTRUMENT-CORR
VARIABLE _RSHSP-SRC-UNITS VARIABLE _RSHSP-SRC-UNITS-U
VARIABLE _RSHSP-SRC-SERIES VARIABLE _RSHSP-SRC-SAMPLES VARIABLE _RSHSP-SRC-SAMPLES-U
VARIABLE _RSHSP-SRC-STATICS VARIABLE _RSHSP-SRC-STATIC-CORR
: _RSHSP-SOURCE-TARGET ( -- )
    _RSHSP-P @ _RTHP.TARGET-PENDING @ >R
    R@ _RTHP-TB.CONTROL-COUNT @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ =
    R@ _RTHP-TB.STATIC-COUNT @ _RSHSP-P @ _RTHP.STATIC-COUNT @ = AND
    R@ _RTHP-TB.INSTRUMENT-COUNT @ _RSHSP-P @ _RTHP.INSTRUMENT-COUNT @ = AND
    R@ _RTHP-TB.INSTRUMENT-REGION-COUNT @ _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ = AND
    R@ _RTHP-TB.SERIES-COUNT @ _RSHSP-P @ _RTHP.SERIES-COUNT @ = AND _RSHSP-CHECK
    R@ _RTHP-PACK-STATICS-A _RSHSP-SRC-STATICS !
    R@ _RTHP-PACK-STATIC-CORR-A _RSHSP-SRC-STATIC-CORR !
    R@ _RTHP-PACK-CONTROLS-A _RSHSP-SRC-CONTROLS !
    R@ _RTHP-PACK-CORR-A _RSHSP-SRC-CORR !
    R@ _RTHP-PACK-INSTRUMENT-REGIONS-A _RSHSP-SRC-REGIONS !
    R@ _RTHP-PACK-INSTRUMENTS-A _RSHSP-SRC-INSTRUMENTS !
    R@ _RTHP-PACK-INSTRUMENT-CORR-A _RSHSP-SRC-INSTRUMENT-CORR !
    R@ _RTHP-PACK-INSTRUMENT-UNITS-A _RSHSP-SRC-UNITS !
    R@ _RTHP-TB.INSTRUMENT-UNIT-BYTES @ _RSHSP-SRC-UNITS-U !
    R@ _RTHP-PACK-SERIES-A _RSHSP-SRC-SERIES !
    R@ _RTHP-PACK-SERIES-SAMPLES-A _RSHSP-SRC-SAMPLES !
    R> _RTHP-TB.SERIES-SAMPLE-BYTES @ _RSHSP-SRC-SAMPLES-U ! ;
: _RSHSP-REGION@ ( id -- row ) _RSHSP-CATALOG @ RTE-REGION-CATALOG-FIND DUP _RSHSP-CHECK ;
: _RSHSP-MEMBER@ ( token -- row ) _RSHSP-MAP @ _RSHSP-MAP-U @ RSHMM-FIND DUP _RSHSP-CHECK ;
: _RSHSP-CLEAR-RECT ( row col h w -- )
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-RECT-CLEAR?
    SHSN-S-OK = _RSHSP-CHECK _RSHSP-CHECK ;
: _RSHSP-ENTRY ( i -- e ) _RSHSP-M @ SHM-ENTRY ;
\ An overlay pane: a slot its host paints above the others, such as one of
\ Desk's own screens.
: _RSHSP-OVERLAY-PANE? ( e -- flag )
    DUP SHME.KIND @ SHM-K-PANE = SWAP SHME.FLAGS @ SHM-F-OVERLAY AND 0<> AND ;
: _RSHSP-CONTENT-RECT ( e -- row col h w )
    >R R@ SHME.CONTENT-ROW @ R@ SHME.CONTENT-COL @
    R@ SHME.CONTENT-H @ R> SHME.CONTENT-W @ ;
: _RSHSP-OVERLAP? ( e e -- flag )
    >R DUP SHME.CONTENT-ROW @ R@ SHME.CONTENT-ROW @ R@ SHME.CONTENT-H @ + <
    OVER SHME.CONTENT-ROW @ 2 PICK SHME.CONTENT-H @ + R@ SHME.CONTENT-ROW @ > AND
    OVER SHME.CONTENT-COL @ R@ SHME.CONTENT-COL @ R@ SHME.CONTENT-W @ + < AND
    SWAP DUP SHME.CONTENT-COL @ SWAP SHME.CONTENT-W @ + R> SHME.CONTENT-COL @ > AND ;
\ Panes do not overlap, but an overlay pane lies over the ordinary panes
\ beneath it.
: _RSHSP-PANES-APART? ( e e -- flag )
    OVER _RSHSP-OVERLAY-PANE? OVER _RSHSP-OVERLAY-PANE? <> IF 2DROP -1 EXIT THEN
    _RSHSP-OVERLAP? 0= ;
\ The host paints an overlay pane after the panes beneath it, as foreground,
\ and that paint is the overlay pane's own.  A rectangle of a pane beneath
\ is clear when every cell no overlay pane covers is: its rows are taken in
\ bands between the overlay panes' top and bottom edges, and each band in
\ the spans between the overlay panes it meets.  Overlay panes do not
\ overlap one another; where they would, the cells of the later one are
\ checked, which refuses.
VARIABLE _RSHSP-CX-R0 VARIABLE _RSHSP-CX-C0 VARIABLE _RSHSP-CX-R1 VARIABLE _RSHSP-CX-C1
VARIABLE _RSHSP-CX-A VARIABLE _RSHSP-CX-B VARIABLE _RSHSP-CX-COL
VARIABLE _RSHSP-CX-S VARIABLE _RSHSP-CX-E
: _RSHSP-CX-EDGE ( row -- )
    DUP _RSHSP-CX-A @ > OVER _RSHSP-CX-B @ < AND IF _RSHSP-CX-B ! ELSE DROP THEN ;
\ B: the first overlay pane edge below row A, or the rectangle's end.
: _RSHSP-CX-BAND ( -- )
    _RSHSP-CX-R1 @ _RSHSP-CX-B !
    _RSHSP-N @ 0 ?DO
        I _RSHSP-ENTRY DUP _RSHSP-OVERLAY-PANE? IF
            DUP SHME.CONTENT-ROW @ _RSHSP-CX-EDGE
            DUP SHME.CONTENT-ROW @ OVER SHME.CONTENT-H @ + _RSHSP-CX-EDGE
        THEN DROP
    LOOP ;
\ S..E: the first span from COL on that an overlay pane covers in band
\ A..B, cut to the rectangle; S = E = the rectangle's end when none does.
: _RSHSP-CX-SPAN ( -- )
    _RSHSP-CX-C1 @ DUP _RSHSP-CX-S ! _RSHSP-CX-E !
    _RSHSP-N @ 0 ?DO
        I _RSHSP-ENTRY DUP _RSHSP-OVERLAY-PANE? IF
            DUP SHME.CONTENT-ROW @ _RSHSP-CX-A @ > 0=
            OVER DUP SHME.CONTENT-ROW @ SWAP SHME.CONTENT-H @ + _RSHSP-CX-B @ < 0= AND IF
                DUP SHME.CONTENT-COL @ _RSHSP-CX-C0 @ MAX
                OVER DUP SHME.CONTENT-COL @ SWAP SHME.CONTENT-W @ + _RSHSP-CX-C1 @ MIN
                2DUP <
                2 PICK _RSHSP-CX-COL @ < 0= AND
                2 PICK _RSHSP-CX-S @ < AND IF
                    _RSHSP-CX-E ! _RSHSP-CX-S !
                ELSE 2DROP THEN
            THEN
        THEN DROP
    LOOP ;
: _RSHSP-UNCOVERED-CLEAR ( row col h w -- )
    _RSHSP-CX-C1 ! _RSHSP-CX-R1 ! _RSHSP-CX-C0 ! _RSHSP-CX-R0 !
    _RSHSP-CX-C0 @ _RSHSP-CX-C1 +! _RSHSP-CX-R0 @ _RSHSP-CX-R1 +!
    _RSHSP-CX-R0 @ _RSHSP-CX-A !
    BEGIN _RSHSP-CX-A @ _RSHSP-CX-R1 @ < WHILE
        _RSHSP-CX-BAND _RSHSP-CX-C0 @ _RSHSP-CX-COL !
        BEGIN _RSHSP-CX-COL @ _RSHSP-CX-C1 @ < WHILE
            _RSHSP-CX-SPAN
            _RSHSP-CX-S @ _RSHSP-CX-COL @ > IF
                _RSHSP-CX-A @ _RSHSP-CX-COL @
                _RSHSP-CX-B @ _RSHSP-CX-A @ - _RSHSP-CX-S @ _RSHSP-CX-COL @ -
                _RSHSP-CLEAR-RECT
            THEN
            _RSHSP-CX-E @ _RSHSP-CX-COL !
        REPEAT
        _RSHSP-CX-B @ _RSHSP-CX-A !
    REPEAT ;
\ A pane's overlay.  The document in a pane may paint one overlay over its
\ own content: the prompt it shows, captured as the last record of its
\ field snapshot, or the dialog it shows, a DIALOG with its buttons after
\ it and inside it.  The overlay's cells are its own; every other cell of
\ the pane must still be the shell's to project.  With dialogs negotiated
\ the overlay goes in a modal region over the pane's content, so the
\ terminal shows the rest of that application inactive while it is open.
\ Without them a prompt stays in the pane's content region, and there is no
\ dialog.  A record per overlay: its root's control index, its pane's SHM
\ entry index, and its modal region (0 while there is none).
24 CONSTANT _RSHSP-OV-SIZE
VARIABLE _RSHSP-OVERLAYS VARIABLE _RSHSP-OV-N VARIABLE _RSHSP-MODAL-N
VARIABLE _RSHSP-OVR VARIABLE _RSHSP-OVC VARIABLE _RSHSP-OVH VARIABLE _RSHSP-OVW
: _RSHSP-OV ( i -- record ) _RSHSP-OV-SIZE * _RSHSP-OVERLAYS @ + ;
: _RSHSP-SRC-KIND ( index -- kind )
    RTE-CONTROL-SIZE * _RSHSP-SRC-CONTROLS @ + _RTE-CONTROL.KIND @ ;
: _RSHSP-SRC-ATTACHMENT ( index -- token )
    RUCP-CORRELATION-SIZE * _RSHSP-SRC-CORR @ + RUCP-CORRELATION-ATTACHMENT@ ;
: _RSHSP-SRC-SOURCE ( index -- source )
    RUCP-CORRELATION-SIZE * _RSHSP-SRC-CORR @ + RUCP-CORRELATION-SOURCE@ ;
\ The root of an overlay: a document's prompt field, or the dialog widget
\ it shows.  A dialog element is the document's own paint, not an overlay.
: _RSHSP-OVERLAY-CONTROL? ( index -- flag )
    DUP _RSHSP-SRC-KIND DUP RTE-CONTROL-DIALOG = IF
        DROP _RSHSP-SRC-SOURCE UDLSN-SOURCE-OVERLAY = EXIT
    THEN
    RTE-CONTROL-FIELD <> IF DROP 0 EXIT THEN
    _RSHSP-SRC-SOURCE UFLSN-SOURCE-OVERLAY = ;
\ The signed slot of the document a token names; refuses an absent one.
: _RSHSP-DOCUMENT-SLOT ( token -- slot-id )
    _RSHSP-P @ _RTHP.SOURCE-DIR-USED @ RUHA-DOCUMENT-SIZE / 0 ?DO
        _RSHSP-P @ _RTHP.SOURCE-DIR-A @ I RUHA-DOCUMENT-SIZE * +
        2DUP RUHA-DOCUMENT-TOKEN@ = IF NIP RUHA-DOCUMENT-SLOT-ID@ UNLOOP EXIT THEN
        DROP
    LOOP DROP _RSHSP-FAIL ;
\ The SHM entry index of the pane that shows a slot; refuses none.
: _RSHSP-SLOT-PANE ( slot-id -- index )
    _RSHSP-N @ 0 ?DO
        I _RSHSP-ENTRY DUP SHME.KIND @ SHM-K-PANE =
        SWAP SHME.IDENTITY @ 2 PICK = AND IF DROP I UNLOOP EXIT THEN
    LOOP DROP _RSHSP-FAIL ;
: _RSHSP-OVERLAYS! ( -- )
    _RSHSP-N @ _RSHSP-OV-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-OVERLAYS !
    0 _RSHSP-OV-N !
    _RSHSP-P @ _RTHP.CONTROL-COUNT @ 0 ?DO
        I _RSHSP-OVERLAY-CONTROL? IF
            I _RSHSP-SRC-ATTACHMENT _RSHSP-DOCUMENT-SLOT _RSHSP-SLOT-PANE
            \ One overlay a pane.
            _RSHSP-OV-N @ 0 ?DO DUP I _RSHSP-OV 8 + @ <> _RSHSP-CHECK LOOP
            _RSHSP-OV-N @ _RSHSP-N @ U< _RSHSP-CHECK
            _RSHSP-OV-N @ _RSHSP-OV I OVER ! TUCK 8 + ! 0 SWAP 16 + !
            1 _RSHSP-OV-N +!
        THEN
    LOOP ;
: _RSHSP-PANE-OVERLAY ( index -- record|0 )
    _RSHSP-OV-N @ 0 ?DO
        I _RSHSP-OV DUP 8 + @ 2 PICK = IF NIP UNLOOP EXIT THEN DROP
    LOOP DROP 0 ;
: _RSHSP-OV-CONTROL ( record -- control ) @ RTE-CONTROL-SIZE * _RSHSP-SRC-CONTROLS @ + ;
: _RSHSP-BAND-CLEAR ( row col h w -- )
    DUP 0> 2 PICK 0> AND IF _RSHSP-UNCOVERED-CLEAR ELSE 2DROP 2DROP THEN ;
\ The overlay's root lies inside the pane's content, and the four bands of
\ the pane around it are clear.  The overlay's own cells are taken as its
\ paint, as the aggregate adapter took them; a dialog's buttons lie inside
\ its root.
: _RSHSP-OVERLAY-CLEAR ( entry control -- )
    DUP _RTE-CONTROL.ROW @ _RSHSP-OVR ! DUP _RTE-CONTROL.COL @ _RSHSP-OVC !
    DUP _RTE-CONTROL.HEIGHT @ _RSHSP-OVH ! _RTE-CONTROL.WIDTH @ _RSHSP-OVW !
    _RSHSP-E !
    _RSHSP-OVH @ 0> _RSHSP-OVW @ 0> AND _RSHSP-CHECK
    _RSHSP-OVR @ _RSHSP-E @ SHME.CONTENT-ROW @ >= _RSHSP-CHECK
    _RSHSP-OVC @ _RSHSP-E @ SHME.CONTENT-COL @ >= _RSHSP-CHECK
    _RSHSP-OVR @ _RSHSP-OVH @ +
        _RSHSP-E @ SHME.CONTENT-ROW @ _RSHSP-E @ SHME.CONTENT-H @ + > 0= _RSHSP-CHECK
    _RSHSP-OVC @ _RSHSP-OVW @ +
        _RSHSP-E @ SHME.CONTENT-COL @ _RSHSP-E @ SHME.CONTENT-W @ + > 0= _RSHSP-CHECK
    _RSHSP-E @ SHME.ROW @ _RSHSP-E @ SHME.COL @
        _RSHSP-OVR @ _RSHSP-E @ SHME.ROW @ - _RSHSP-E @ SHME.WIDTH @ _RSHSP-BAND-CLEAR
    _RSHSP-OVR @ _RSHSP-OVH @ + _RSHSP-E @ SHME.COL @
        _RSHSP-E @ SHME.ROW @ _RSHSP-E @ SHME.HEIGHT @ + _RSHSP-OVR @ _RSHSP-OVH @ + -
        _RSHSP-E @ SHME.WIDTH @ _RSHSP-BAND-CLEAR
    _RSHSP-OVR @ _RSHSP-E @ SHME.COL @ _RSHSP-OVH @
        _RSHSP-OVC @ _RSHSP-E @ SHME.COL @ - _RSHSP-BAND-CLEAR
    _RSHSP-OVR @ _RSHSP-OVC @ _RSHSP-OVW @ + _RSHSP-OVH @
        _RSHSP-E @ SHME.COL @ _RSHSP-E @ SHME.WIDTH @ + _RSHSP-OVC @ _RSHSP-OVW @ + -
        _RSHSP-BAND-CLEAR ;
\ Every cell of a pane is the shell's to project but its document's overlay
\ and the overlay panes above it.  An overlay pane's cells are its own
\ foreground paint.  Its document shows no overlay of its own, which would
\ need a modal region above the overlay pane's.
: _RSHSP-PANE-CLEAR ( index entry -- )
    DUP _RSHSP-OVERLAY-PANE? IF DROP _RSHSP-PANE-OVERLAY 0= _RSHSP-CHECK EXIT THEN
    SWAP _RSHSP-PANE-OVERLAY ?DUP IF _RSHSP-OV-CONTROL _RSHSP-OVERLAY-CLEAR EXIT THEN
    >R R@ SHME.ROW @ R@ SHME.COL @ R@ SHME.HEIGHT @ R> SHME.WIDTH @
    DUP 0> 2 PICK 0> AND _RSHSP-CHECK _RSHSP-UNCOVERED-CLEAR ;
\ Desk's own prompt, while it holds the hidden taskbar row: its field's
\ UFLD model in the copied shell model, its control and its region.
VARIABLE _RSHSP-PROMPT-A VARIABLE _RSHSP-PROMPT-U VARIABLE _RSHSP-PROMPT-N
VARIABLE _RSHSP-PROMPT-ID VARIABLE _RSHSP-PROMPT-REGION VARIABLE _RSHSP-ROW-ID
: _RSHSP-DIALOGS? ( -- flag )
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-FEATURES@ RTE-F-DIALOGS AND 0<> ;
\ The app shell's notice, with dialogs negotiated: its UDLG model in the
\ copied shell model, where its root lies, its control and its region.
\ Without dialogs a notice is paint over the taskbar, as before.
VARIABLE _RSHSP-NOTICE-A VARIABLE _RSHSP-NOTICE-U VARIABLE _RSHSP-NOTICE-N
VARIABLE _RSHSP-NOTICE-ID VARIABLE _RSHSP-NOTICE-REGION
VARIABLE _RSHSP-NR VARIABLE _RSHSP-NC VARIABLE _RSHSP-NH VARIABLE _RSHSP-NW
: _RSHSP-NOTICE! ( -- )
    _RSHSP-DIALOGS? IF _RSHSP-M @ SHM-NOTICE@ ELSE 0 0 THEN
    DUP _RSHSP-NOTICE-U ! SWAP _RSHSP-NOTICE-A ! 0<> 1 AND _RSHSP-NOTICE-N !
    0 _RSHSP-NR ! 0 _RSHSP-NC ! 0 _RSHSP-NH ! 0 _RSHSP-NW !
    _RSHSP-NOTICE-N @ 0= IF EXIT THEN
    _RSHSP-M @ SHM.NOTICE-ROW @ _RSHSP-NR ! _RSHSP-M @ SHM.NOTICE-COL @ _RSHSP-NC !
    _RSHSP-NOTICE-A @ DUP UDLG-HEIGHT@ _RSHSP-NH ! UDLG-WIDTH@ _RSHSP-NW ! ;
: _RSHSP-IN-NOTICE? ( row col -- flag )
    _RSHSP-NC @ - _RSHSP-NW @ U< SWAP _RSHSP-NR @ - _RSHSP-NH @ U< AND ;
\ The notice's cells are its own paint.  A rectangle of the shell is clear
\ when every cell of it the notice leaves is: what one rectangle leaves of
\ another is at most the bands above and below it and the spans beside it.
VARIABLE _RSHSP-NX-R0 VARIABLE _RSHSP-NX-C0 VARIABLE _RSHSP-NX-R1 VARIABLE _RSHSP-NX-C1
VARIABLE _RSHSP-PC-R0 VARIABLE _RSHSP-PC-C0 VARIABLE _RSHSP-PC-R1 VARIABLE _RSHSP-PC-C1
\ Rows R0 to R1 and columns C0 to C1, ends excluded, are clear; an empty
\ part is.
: _RSHSP-PART-CLEAR? ( r0 c0 r1 c1 -- flag )
    _RSHSP-PC-C1 ! _RSHSP-PC-R1 ! _RSHSP-PC-C0 ! _RSHSP-PC-R0 !
    _RSHSP-PC-R1 @ _RSHSP-PC-R0 @ > 0= _RSHSP-PC-C1 @ _RSHSP-PC-C0 @ > 0= OR
        IF -1 EXIT THEN
    _RSHSP-PC-R0 @ _RSHSP-PC-C0 @
    _RSHSP-PC-R1 @ _RSHSP-PC-R0 @ - _RSHSP-PC-C1 @ _RSHSP-PC-C0 @ -
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-RECT-CLEAR?
    SHSN-S-OK = AND ;
: _RSHSP-UNNOTICED-CLEAR? ( row col h w -- flag )
    DUP 0> 2 PICK 0> AND 0= IF 2DROP 2DROP 0 EXIT THEN
    2 PICK + _RSHSP-NX-C1 ! 2 PICK + _RSHSP-NX-R1 ! _RSHSP-NX-C0 ! _RSHSP-NX-R0 !
    _RSHSP-NOTICE-N @ 0<>
    _RSHSP-NR @ _RSHSP-NX-R1 @ < AND _RSHSP-NR @ _RSHSP-NH @ + _RSHSP-NX-R0 @ > AND
    _RSHSP-NC @ _RSHSP-NX-C1 @ < AND _RSHSP-NC @ _RSHSP-NW @ + _RSHSP-NX-C0 @ > AND 0= IF
        _RSHSP-NX-R0 @ _RSHSP-NX-C0 @ _RSHSP-NX-R1 @ _RSHSP-NX-C1 @ _RSHSP-PART-CLEAR? EXIT
    THEN
    _RSHSP-NX-R0 @ _RSHSP-NX-C0 @ _RSHSP-NR @ _RSHSP-NX-C1 @
        _RSHSP-PART-CLEAR? 0= IF 0 EXIT THEN
    _RSHSP-NR @ _RSHSP-NH @ + _RSHSP-NX-C0 @ _RSHSP-NX-R1 @ _RSHSP-NX-C1 @
        _RSHSP-PART-CLEAR? 0= IF 0 EXIT THEN
    _RSHSP-NR @ _RSHSP-NX-R0 @ MAX _RSHSP-NX-C0 @
        _RSHSP-NR @ _RSHSP-NH @ + _RSHSP-NX-R1 @ MIN _RSHSP-NC @
        _RSHSP-PART-CLEAR? 0= IF 0 EXIT THEN
    _RSHSP-NR @ _RSHSP-NX-R0 @ MAX _RSHSP-NC @ _RSHSP-NW @ +
        _RSHSP-NR @ _RSHSP-NH @ + _RSHSP-NX-R1 @ MIN _RSHSP-NX-C1 @
        _RSHSP-PART-CLEAR? ;
\ Desk's status at the taskbar's right end, with status fields negotiated:
\ its USF model in the copied shell model, where it lies, the identity its
\ static takes and its region.  Its cells the notice leaves must be the
\ shell's own paint; otherwise, or without status fields, it is residual
\ glyphs, as before.
VARIABLE _RSHSP-STATUS-A VARIABLE _RSHSP-STATUS-N
VARIABLE _RSHSP-STATUS-ID VARIABLE _RSHSP-STATUS-REGION
VARIABLE _RSHSP-SR VARIABLE _RSHSP-SC VARIABLE _RSHSP-SW
: _RSHSP-TB-H ( -- h )
    _RSHSP-N @ 0 ?DO
        I _RSHSP-ENTRY DUP SHME.KIND @ SHM-K-PANE <> IF
            SHME.HEIGHT @ UNLOOP EXIT
        ELSE DROP THEN
    LOOP
    _RSHSP-STATUS-N @ IF _RSHSP-P @ _RTHP.ROWS @ _RSHSP-SR @ - EXIT THEN
    1 ;
: _RSHSP-STATUS-H ( -- h )
    _RSHSP-P @ _RTHP.ROWS @ _RSHSP-SR @ - 1 MAX ;
: _RSHSP-PROMPT-H ( -- h )
    _RSHSP-PROMPT-A @ UFLD-HEIGHT@ 1 MAX ;

: _RSHSP-STATUS! ( -- )
    0 _RSHSP-STATUS-N ! 0 _RSHSP-SR ! 0 _RSHSP-SC ! 0 _RSHSP-SW !
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-FEATURES@ RTE-F-STATUS-FIELDS AND 0= IF EXIT THEN
    _RSHSP-M @ SHM-STATUS@ 0= IF DROP EXIT THEN _RSHSP-STATUS-A !
    _RSHSP-M @ SHM.STATUS-ROW @ _RSHSP-SR ! _RSHSP-M @ SHM.STATUS-COL @ _RSHSP-SC !
    _RSHSP-STATUS-A @ USF-WIDTH@ _RSHSP-SW !
    _RSHSP-SR @ _RSHSP-SC @ _RSHSP-STATUS-H _RSHSP-SW @ _RSHSP-UNNOTICED-CLEAR?
        1 AND _RSHSP-STATUS-N ! ;
\ Desk's taskbar divider between tasks and launchers, with chrome negotiated:
\ one vertical DIVIDER static on the taskbar strip at SHM.DIVIDER-COL, in its
\ own 1-col clipped region at the taskbar's z, when the prompt is not holding
\ the taskbar and its cells are clear of any notice.
VARIABLE _RSHSP-DIV-N VARIABLE _RSHSP-DIV-ID VARIABLE _RSHSP-DIV-REGION
VARIABLE _RSHSP-DR VARIABLE _RSHSP-DC
: _RSHSP-DIVIDER! ( -- )
    0 _RSHSP-DIV-N ! 0 _RSHSP-DR ! 0 _RSHSP-DC !
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-FEATURES@ RTE-F-CHROME AND 0= IF EXIT THEN
    _RSHSP-PROMPT-N @ IF EXIT THEN
    _RSHSP-M @ SHM.DIVIDER-COL @ DUP 0< IF DROP EXIT THEN
    DUP _RSHSP-P @ _RTHP.COLS @ U< 0= IF DROP EXIT THEN
    _RSHSP-DC ! _RSHSP-P @ _RTHP.ROWS @ _RSHSP-TB-H - _RSHSP-DR !
    _RSHSP-DR @ _RSHSP-DC @ _RSHSP-TB-H 1 _RSHSP-UNNOTICED-CLEAR?
        1 AND _RSHSP-DIV-N ! ;
: _RSHSP-ELIGIBILITY ( -- )
    _RSHSP-N @ 0 ?DO I _RSHSP-ENTRY DUP SHME.KIND @ SHM-K-PANE = IF
        DUP _RSHSP-E ! I SWAP _RSHSP-PANE-CLEAR
        I 0 ?DO I _RSHSP-ENTRY DUP SHME.KIND @ SHM-K-PANE = IF
            _RSHSP-E @ _RSHSP-PANES-APART? _RSHSP-CHECK ELSE DROP THEN LOOP
        1 _RSHSP-ELIGIBLE @ I 8 * + !
    ELSE DROP THEN LOOP ;
: _RSHSP-GAP-BLANK? ( row col h w -- flag )
    _RSHSP-BYTES ! _RSHSP-COUNT ! _RSHSP-START ! _RSHSP-TEMP !
    _RSHSP-COUNT @ 0 ?DO
        _RSHSP-BYTES @ 0 ?DO
            _RSHSP-TEMP @ J + _RSHSP-START @ I + _RSHSP-IN-NOTICE? 0= IF
                _RSHSP-TEMP @ J + _RSHSP-START @ I + SCR-GET
                DUP _SCR-C-PAIR AND IF DROP 0 UNLOOP UNLOOP EXIT THEN
                CELL-CP@ DUP 0= SWAP 32 = OR 0= IF 0 UNLOOP UNLOOP EXIT THEN
            THEN
        LOOP
    LOOP -1 ;
: _RSHSP-BAND? ( kind -- flag )
    _RSHSP-KIND !
    _RSHSP-KIND @ _RSHSP-M @ _RSHSP-MU @ _RSHPL-BAND-BOUNDS-PROVED
    RSHPL-S-OK <> IF 2DROP 2DROP 0 EXIT THEN
    _RSHSP-UNNOTICED-CLEAR? 0= IF 0 EXIT THEN
    0 _RSHSP-I ! BEGIN
        _RSHSP-I @ _RSHSP-KIND @ _RSHSP-M @ _RSHSP-MU @ _RSHPL-GAP-BOUNDS-PROVED
        DUP RSHPL-S-END = IF DROP 2DROP 2DROP -1 EXIT THEN
        RSHPL-S-OK <> IF 2DROP 2DROP 0 EXIT THEN
        _RSHSP-GAP-BLANK? 0= IF 0 EXIT THEN 1 _RSHSP-I +!
    AGAIN ;

: _RSHSP-BANDS! ( -- )
    0 _RSHSP-BANDS !
    SHM-K-TASK _RSHSP-BAND? IF 1 _RSHSP-BANDS +! THEN
    SHM-K-LAUNCHER _RSHSP-BAND? IF 2 _RSHSP-BANDS +! THEN
    _RSHSP-N @ 0 ?DO I _RSHSP-ENTRY SHME.KIND @
        DUP SHM-K-TASK = IF _RSHSP-BANDS @ 1 AND 0= IF 0 _RSHSP-BANDS ! THEN THEN
        SHM-K-LAUNCHER = IF _RSHSP-BANDS @ 2 AND 0= IF 0 _RSHSP-BANDS ! THEN THEN
    LOOP ;
: _RSHSP-ALLOCATE-PLAN ( -- )
    _RSHSP-N @ 8 _RSHSP-MUL _RSHSP-TAKE _RSHSP-ELIGIBLE !
    RSHPL-REQUEST-SIZE _RSHSP-TAKE _RSHSP-Q !
    RSHPL-RESULT-SIZE _RSHSP-TAKE _RSHSP-RESULT !
    _RSHSP-N @ 2 _RSHSP-ADD 96 _RSHSP-MUL _RSHSP-TAKE _RSHSP-REGIONS !
    _RSHSP-N @ RTE-PANE-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-PANES !
    _RSHSP-N @ 2 _RSHSP-ADD RTE-CONTROL-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-CONTROLS !
    _RSHSP-MU @ _RSHSP-TAKE _RSHSP-TEXT !
    _RSHSP-N @ 2 _RSHSP-ADD RSHPL-CORRELATION-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-CORR !
    _RSHSP-N @ 4 _RSHSP-MUL 2 _RSHSP-ADD RSHPL-CLAIM-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-CLAIMS !
    _RSHSP-MU @ _RSHSP-TAKE _RSHSP-ACTIONS !
    _RSHSP-N @ RSHMM-ENTRY-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-MAP !
    _RSHSP-M @ SHM-PROMPT@ DUP _RSHSP-PROMPT-U ! SWAP _RSHSP-PROMPT-A !
        IF 1 ELSE 0 THEN _RSHSP-PROMPT-N !
    _RSHSP-NOTICE! _RSHSP-STATUS! _RSHSP-DIVIDER!
    _RSHSP-OVERLAYS! _RSHSP-ELIGIBILITY _RSHSP-BANDS!
    \ The panes' content takes the Z of the candidate's own region, above
    \ its instrument regions (_RTHP-BASE-LAYER!); the chrome lies above.
    _RSHSP-P @ _RTHP.BASE-Z @ DUP 2147483642 > IF DROP _RSHSP-FAIL THEN
        _RSHSP-CONTENT-Z !
    _RSHSP-P @ _RTHP.REGION @ _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ _RSHSP-ADD
        1 _RSHSP-ADD _RSHSP-FIRST-REGION !
    \ The first identity past the base candidate's objects.  The shell's
    \ controls take the identities after the applet controls, and the
    \ producer numbered its instruments and statics past them
    \ (_RSHSP-COUNT-CONTROLS); Desk's status takes this one, and the panes
    \ and residual glyphs follow.
    _RSHSP-P @ _RTHP.FIRST-OBJECT @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ _RSHSP-ADD
        _RSHSP-P @ _RTHP.SHELL-CONTROLS @ _RSHSP-ADD
        _RSHSP-P @ _RTHP.INSTRUMENT-LAST @ 1 _RSHSP-ADD MAX
        _RSHSP-P @ _RTHP.STATIC-LAST @ 1 _RSHSP-ADD MAX _RSHSP-STATUS-ID !
    _RSHSP-STATUS-ID @ _RSHSP-STATUS-N @ _RSHSP-ADD _RSHSP-DIV-ID !
    _RSHSP-M @ _RSHSP-MU @ _RSHSP-M @ SHM.OWNER-ID @
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-ELIGIBLE @ _RSHSP-N @ 8 *
    _RSHSP-BANDS @ _RSHSP-Q @ RSHPL-REQUEST-SOURCE!
    _RSHSP-P @ _RTHP.OWNER @ _RSHSP-P @ _RTHP.OWNER-GEN @ _RSHSP-FIRST-REGION @
    _RSHSP-DIV-ID @ _RSHSP-DIV-N @ _RSHSP-ADD
    _RSHSP-P @ _RTHP.FIRST-OBJECT @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ _RSHSP-ADD
    _RSHSP-Q @ RSHPL-REQUEST-IDENTITY!
    -3 _RSHSP-CONTENT-Z @ _RSHSP-CONTENT-Z @ 1+ _RSHSP-Q @ RSHPL-REQUEST-Z!
    _RSHSP-REGIONS @ _RSHSP-N @ 2 + 96 *
    _RSHSP-PANES @ _RSHSP-N @ RTE-PANE-SIZE *
    _RSHSP-CONTROLS @ _RSHSP-N @ 2 + RTE-CONTROL-SIZE *
    _RSHSP-TEXT @ _RSHSP-MU @
    _RSHSP-CORR @ _RSHSP-N @ 2 + RSHPL-CORRELATION-SIZE *
    _RSHSP-CLAIMS @ _RSHSP-N @ 4 * 2 + RSHPL-CLAIM-SIZE *
    _RSHSP-ACTIONS @ _RSHSP-MU @ _RSHSP-RESULT @ RSHPL-RESULT-SIZE
    _RSHSP-Q @ RSHPL-REQUEST-OUTPUT!
    _RSHSP-Q @ _RSHPL-BUILD-PROVED RSHPL-S-OK = _RSHSP-CHECK
    _RSHSP-RESULT @ RSHPL-RESULT.PANES @
    _RSHSP-RESULT @ RSHPL-RESULT.TASKBARS @ OR _RSHSP-CHECK
    _RSHSP-RESULT @ RSHPL-RESULT.CONTROLS @ _RSHSP-SHELL-CONTROLS !
    \ The producer numbered past as many controls as the plan adds.
    _RSHSP-SHELL-CONTROLS @ _RSHSP-PROMPT-N @ + _RSHSP-NOTICE-N @ +
        _RSHSP-P @ _RTHP.SHELL-CONTROLS @ = _RSHSP-CHECK
    \ Desk's prompt follows the shell's taskbar controls, and the notice it.
    _RSHSP-PROMPT-N @ IF
        _RSHSP-P @ _RTHP.FIRST-OBJECT @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ _RSHSP-ADD
        _RSHSP-SHELL-CONTROLS @ _RSHSP-ADD
    ELSE 0 THEN _RSHSP-PROMPT-ID !
    _RSHSP-NOTICE-N @ IF
        _RSHSP-P @ _RTHP.FIRST-OBJECT @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ _RSHSP-ADD
        _RSHSP-SHELL-CONTROLS @ _RSHSP-ADD _RSHSP-PROMPT-N @ _RSHSP-ADD
    ELSE 0 THEN _RSHSP-NOTICE-ID !
    _RSHSP-Q @ _RSHPL-Q.FIRST-OBJECT @
        _RSHSP-RESULT @ RSHPL-RESULT.PANES @ _RSHSP-ADD _RSHSP-NEXT-ID !
    _RSHSP-M @ _RSHSP-MU @
    _RSHSP-P @ _RTHP.SOURCE-DIR-A @ _RSHSP-P @ _RTHP.SOURCE-DIR-USED @
    _RSHSP-CORR @ _RSHSP-RESULT @ RSHPL-RESULT.CORRELATIONS @ RSHPL-CORRELATION-SIZE *
    _RSHSP-MAP @ _RSHSP-N @ RSHMM-ENTRY-SIZE * _RSHMM-BUILD-PROVED
        RSHMM-S-OK = _RSHSP-CHECK _RSHSP-MAP-U ! DROP ;

: _RSHSP-INSTRUMENT-CLIP! ( copied-region -- )
    \ RUIP omits an explicit clip when it equals the complete logical root.
    \ Shell ownership uses the same physical rectangle in explicit form.
    DUP _RTE-IR.FLAGS @ RTE-REGION-CLIPPED AND IF DROP EXIT THEN
    DUP _RTE-IR.X @ OVER _RTE-IR.CLIP-X !
    DUP _RTE-IR.Y @ OVER _RTE-IR.CLIP-Y !
    DUP _RTE-IR.COLS @ OVER _RTE-IR.CLIP-COLS !
    DUP _RTE-IR.ROWS @ OVER _RTE-IR.CLIP-ROWS !
    DUP _RTE-IR.FLAGS @ RTE-REGION-CLIPPED OR SWAP _RTE-IR.FLAGS ! ;

\ A modal region for each overlay follows every other region of the shell,
\ so an overlay that opens or closes in a DELTA leaves the others their
\ identities.  Like a pane's content region it has the surface as its
\ logical bounds and the pane's content as its clip, and it sits above the
\ panes, at a z of its own below the overlay panes'.  In a DELTA a modal
\ region keeps the identity the frame on screen gave the modal region with
\ the same clip, the one over the same pane, and a new one takes the next
\ identity past every region the producer has used; the rows then go in
\ the order of their identities.
VARIABLE _RSHSP-DMODAL-NEXT
VARIABLE _RSHSP-DMODAL-ROW
: _RSHSP-APP-MODAL? ( row -- flag )
    DUP _RTE-IR.FLAGS @ RTE-REGION-MODAL AND 0= IF DROP 0 EXIT THEN
    DUP _RTE-IR.CLIP-X @ OVER _RTE-IR.CLIP-Y @ OR
    OVER _RTE-IR.CLIP-COLS @ _RSHSP-P @ _RTHP.COLS @ <> OR
    SWAP _RTE-IR.CLIP-ROWS @ _RSHSP-P @ _RTHP.ROWS @ <> OR ;
: _RSHSP-D-MODAL-ID ( row -- id )
    _RSHSP-DMODAL-ROW !
    _RSHSP-DBATCH @ _RTE-FB.CATALOG-A @ DUP _RTE-RC.REGIONS-A @
    SWAP _RTE-RC.REGIONS-U @ 96 / 0 ?DO
        DUP _RSHSP-APP-MODAL? IF
            DUP _RTE-IR.CLIP-X 32 _RSHSP-DMODAL-ROW @ _RTE-IR.CLIP-X 32 COMPARE 0= IF
                _RTE-IR.ID @ UNLOOP EXIT
            THEN
        THEN 96 +
    LOOP DROP
    _RSHSP-DMODAL-NEXT @ DUP 1 _RSHSP-ADD _RSHSP-DMODAL-NEXT ! ;
\ Sort N rows at A by identity; a pane shows one overlay, so N is small.
VARIABLE _RSHSP-MS-A
VARIABLE _RSHSP-MS-J
VARIABLE _RSHSP-MS-T
: _RSHSP-ROW-SWAP ( a b -- )
    12 0 DO
        OVER I 8 * + @ _RSHSP-MS-T !
        DUP I 8 * + @ 2 PICK I 8 * + !
        _RSHSP-MS-T @ OVER I 8 * + !
    LOOP 2DROP ;
: _RSHSP-MODAL-SORT ( a n -- )
    DUP 2 < IF 2DROP EXIT THEN
    SWAP _RSHSP-MS-A ! 1 ?DO
        I _RSHSP-MS-J !
        BEGIN
            _RSHSP-MS-J @ 0>
            IF _RSHSP-MS-A @ _RSHSP-MS-J @ 96 * + DUP 96 - _RTE-IR.ID @
                SWAP _RTE-IR.ID @ U> ELSE 0 THEN
        WHILE
            _RSHSP-MS-A @ _RSHSP-MS-J @ 96 * + DUP 96 - _RSHSP-ROW-SWAP
            -1 _RSHSP-MS-J +!
        REPEAT
    LOOP ;
: _RSHSP-MODAL-ROWS ( first-row -- next-row )
    DUP _RSHSP-MODAL-N @ 0 ?DO
        I _RSHSP-OV 8 + @ _RSHSP-ENTRY _RSHSP-E !
        _RSHSP-P @ _RTHP.COLS @ OVER _RTE-IR.COLS !
        _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.ROWS !
        _RSHSP-E @ SHME.CONTENT-COL @ OVER _RTE-IR.CLIP-X !
        _RSHSP-E @ SHME.CONTENT-ROW @ OVER _RTE-IR.CLIP-Y !
        _RSHSP-E @ SHME.CONTENT-W @ OVER _RTE-IR.CLIP-COLS !
        _RSHSP-E @ SHME.CONTENT-H @ OVER _RTE-IR.CLIP-ROWS !
        _RSHSP-CONTENT-Z @ 2 + OVER _RTE-IR.Z !
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-MODAL OR
            OVER _RTE-IR.FLAGS !
        _RSHSP-DBATCH @ IF DUP _RSHSP-D-MODAL-ID
        ELSE _RSHSP-ROW-ID @ DUP 1 _RSHSP-ADD _RSHSP-ROW-ID ! THEN
        DUP I _RSHSP-OV 16 + ! OVER _RTE-IR.ID !
        96 +
    LOOP
    _RSHSP-DBATCH @ IF SWAP _RSHSP-MODAL-N @ _RSHSP-MODAL-SORT ELSE NIP THEN ;
\ An overlay pane's host gives it every key while it is open and ignores a
\ press outside it, as Desk does its own screens.  With dialogs the
\ overlay pane's document therefore goes in a modal region over the whole
\ screen, surface-sized with the surface as its clip: a modal scope over
\ everything beneath it.  The regions lie above the overlays' modal
\ regions, at a z of their own, and Desk's prompt lies above all.
VARIABLE _RSHSP-SCREEN-N VARIABLE _RSHSP-SCREEN-FIRST
: _RSHSP-SCREEN-ROWS ( first-row -- next-row )
    _RSHSP-ROW-ID @ _RSHSP-SCREEN-FIRST !
    _RSHSP-SCREEN-N @ 0 ?DO
        _RSHSP-ROW-ID @ OVER _RTE-IR.ID ! 1 _RSHSP-ROW-ID +!
        _RSHSP-P @ _RTHP.COLS @ 2DUP SWAP _RTE-IR.COLS ! OVER _RTE-IR.CLIP-COLS !
        _RSHSP-P @ _RTHP.ROWS @ 2DUP SWAP _RTE-IR.ROWS ! OVER _RTE-IR.CLIP-ROWS !
        _RSHSP-CONTENT-Z @ 3 + OVER _RTE-IR.Z !
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-MODAL OR
            OVER _RTE-IR.FLAGS !
        96 +
    LOOP ;
\ The modal region of the overlay pane at INDEX, in pane order, or 0.
: _RSHSP-SCREEN-REGION ( index -- region|0 )
    _RSHSP-SCREEN-N @ 0= IF DROP 0 EXIT THEN
    DUP _RSHSP-ENTRY _RSHSP-OVERLAY-PANE? 0= IF DROP 0 EXIT THEN
    _RSHSP-SCREEN-FIRST @ SWAP 0 ?DO
        I _RSHSP-ENTRY _RSHSP-OVERLAY-PANE? IF 1+ THEN
    LOOP ;
\ Desk's own prompt holds the hidden taskbar row.  With dialogs its region
\ is a modal scope over the whole screen, since Desk takes no other input
\ while the prompt is open; without them it is that row alone.  It sits
\ above every other region of the shell, the panes' modal regions too.
: _RSHSP-PROMPT-REGION-ROW ( row -- next-row )
    _RSHSP-PROMPT-N @ 0= IF 0 _RSHSP-PROMPT-REGION ! EXIT THEN
    _RSHSP-ROW-ID @ DUP _RSHSP-PROMPT-REGION ! OVER _RTE-IR.ID ! 1 _RSHSP-ROW-ID +!
    _RSHSP-P @ _RTHP.COLS @ 2DUP SWAP _RTE-IR.COLS ! OVER _RTE-IR.CLIP-COLS !
    _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.ROWS !
    _RSHSP-DIALOGS? IF
        _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.CLIP-ROWS !
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-MODAL OR
    ELSE
        _RSHSP-P @ _RTHP.ROWS @ _RSHSP-PROMPT-H - OVER _RTE-IR.CLIP-Y !
        _RSHSP-PROMPT-H OVER _RTE-IR.CLIP-ROWS !
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR
    THEN OVER _RTE-IR.FLAGS !
    _RSHSP-CONTENT-Z @ 4 + OVER _RTE-IR.Z ! 96 + ;
\ The app shell's notice lies in a region of its own, its rectangle the
\ clip, above every other region of the shell, Desk's prompt too.  It is no
\ modal scope: the notice takes no input, and what lies beneath it stays
\ active.
: _RSHSP-NOTICE-REGION-ROW ( row -- next-row )
    _RSHSP-NOTICE-N @ 0= IF 0 _RSHSP-NOTICE-REGION ! EXIT THEN
    _RSHSP-ROW-ID @ DUP _RSHSP-NOTICE-REGION ! OVER _RTE-IR.ID ! 1 _RSHSP-ROW-ID +!
    _RSHSP-P @ _RTHP.COLS @ OVER _RTE-IR.COLS !
    _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.ROWS !
    _RSHSP-NC @ OVER _RTE-IR.CLIP-X ! _RSHSP-NR @ OVER _RTE-IR.CLIP-Y !
    _RSHSP-NW @ OVER _RTE-IR.CLIP-COLS ! _RSHSP-NH @ OVER _RTE-IR.CLIP-ROWS !
    _RSHSP-CONTENT-Z @ 5 + OVER _RTE-IR.Z !
    RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR OVER _RTE-IR.FLAGS !
    96 + ;

\ Desk's status lies in a region of its own across the taskbar's right end,
\ past its entries, at the taskbar's z.  It takes no input.
: _RSHSP-STATUS-REGION-ROW ( row -- next-row )
    _RSHSP-STATUS-N @ 0= IF 0 _RSHSP-STATUS-REGION ! EXIT THEN
    _RSHSP-ROW-ID @ DUP _RSHSP-STATUS-REGION ! OVER _RTE-IR.ID ! 1 _RSHSP-ROW-ID +!
    _RSHSP-P @ _RTHP.COLS @ OVER _RTE-IR.COLS !
    _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.ROWS !
    _RSHSP-M @ SHM.END-COL @ OVER _RTE-IR.CLIP-X ! _RSHSP-SR @ OVER _RTE-IR.CLIP-Y !
    _RSHSP-P @ _RTHP.COLS @ _RSHSP-M @ SHM.END-COL @ - OVER _RTE-IR.CLIP-COLS !
    _RSHSP-STATUS-H OVER _RTE-IR.CLIP-ROWS !
    _RSHSP-CONTENT-Z @ 1+ OVER _RTE-IR.Z !
    RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR OVER _RTE-IR.FLAGS !
    96 + ;

: _RSHSP-DIV-REGION-ROW ( row -- next-row )
    _RSHSP-DIV-N @ 0= IF 0 _RSHSP-DIV-REGION ! EXIT THEN
    _RSHSP-ROW-ID @ DUP _RSHSP-DIV-REGION ! OVER _RTE-IR.ID ! 1 _RSHSP-ROW-ID +!
    _RSHSP-P @ _RTHP.COLS @ OVER _RTE-IR.COLS !
    _RSHSP-P @ _RTHP.ROWS @ OVER _RTE-IR.ROWS !
    _RSHSP-DC @ OVER _RTE-IR.CLIP-X ! _RSHSP-DR @ OVER _RTE-IR.CLIP-Y !
    1 OVER _RTE-IR.CLIP-COLS ! _RSHSP-TB-H OVER _RTE-IR.CLIP-ROWS !
    _RSHSP-CONTENT-Z @ 1+ OVER _RTE-IR.Z !
    RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR OVER _RTE-IR.FLAGS !
    96 + ;

: _RSHSP-CATALOG! ( -- )
    RTE-REGION-CATALOG-SIZE _RSHSP-PTAKE _RSHSP-CATALOG !
    _RSHSP-P @ _RTHP.OWNER @ _RSHSP-CATALOG @ _RTE-RC.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ _RSHSP-CATALOG @ _RTE-RC.GENERATION !
    _RSHSP-P @ _RTHP.COLS @ _RSHSP-CATALOG @ _RTE-RC.SURFACE-COLS !
    _RSHSP-P @ _RTHP.ROWS @ _RSHSP-CATALOG @ _RTE-RC.SURFACE-ROWS !
    _RSHSP-DIALOGS? IF _RSHSP-OV-N @ ELSE 0 THEN _RSHSP-MODAL-N !
    0 _RSHSP-SCREEN-N ! _RSHSP-DIALOGS? IF
        _RSHSP-N @ 0 ?DO
            I _RSHSP-ENTRY _RSHSP-OVERLAY-PANE? IF 1 _RSHSP-SCREEN-N +! THEN
        LOOP
    THEN
    _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @
    _RSHSP-RESULT @ RSHPL-RESULT.REGIONS @ _RSHSP-ADD 1 _RSHSP-ADD
    _RSHSP-MODAL-N @ _RSHSP-ADD _RSHSP-SCREEN-N @ _RSHSP-ADD
    _RSHSP-PROMPT-N @ _RSHSP-ADD _RSHSP-NOTICE-N @ _RSHSP-ADD
    _RSHSP-STATUS-N @ _RSHSP-ADD _RSHSP-DIV-N @ _RSHSP-ADD _RSHSP-REGION-N !
    _RSHSP-REGION-N @ 96 _RSHSP-MUL _RSHSP-PTAKE _RSHSP-OUT !
    _RSHSP-OUT @ _RSHSP-CATALOG @ _RTE-RC.REGIONS-A !
    _RSHSP-REGION-N @ 96 * _RSHSP-CATALOG @ _RTE-RC.REGIONS-U !
    _RSHSP-P @ _RTHP.REGION @ _RSHSP-OUT @ _RTE-IR.ID !
    _RSHSP-P @ _RTHP.COLS @ _RSHSP-OUT @ _RTE-IR.COLS !
    _RSHSP-P @ _RTHP.ROWS @ _RSHSP-OUT @ _RTE-IR.ROWS !
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-FEATURES@ RTE-F-CHROME AND IF
        -4 _RSHSP-OUT @ _RTE-IR.Z !
        RTE-REGION-VISIBLE RTE-REGION-GROUND OR _RSHSP-OUT @ _RTE-IR.FLAGS !
    ELSE
        -2 _RSHSP-OUT @ _RTE-IR.Z !
        RTE-REGION-VISIBLE _RSHSP-OUT @ _RTE-IR.FLAGS !
    THEN
    _RSHSP-SRC-REGIONS @ _RSHSP-OUT @ 96 +
        _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ 96 * MOVE
    _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ 0 ?DO
        _RSHSP-OUT @ I 1+ 96 * + _RSHSP-INSTRUMENT-CLIP!
    LOOP
    _RSHSP-REGIONS @ _RSHSP-OUT @ _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ 1+ 96 * +
        _RSHSP-RESULT @ RSHPL-RESULT.REGIONS @ 96 * MOVE
    _RSHSP-FIRST-REGION @ _RSHSP-RESULT @ RSHPL-RESULT.REGIONS @ + _RSHSP-ROW-ID !
    _RSHSP-OUT @ _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ 1+
        _RSHSP-RESULT @ RSHPL-RESULT.REGIONS @ + 96 * +
        _RSHSP-SCREEN-ROWS _RSHSP-PROMPT-REGION-ROW _RSHSP-NOTICE-REGION-ROW
        _RSHSP-STATUS-REGION-ROW _RSHSP-DIV-REGION-ROW _RSHSP-MODAL-ROWS DROP
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-FEATURES@ RTE-F-CHROME AND IF
        _RSHSP-MAP-U @ RSHMM-ENTRY-SIZE / 0 ?DO
            _RSHSP-MAP @ I RSHMM-ENTRY-SIZE * +
            DUP RSHMM.SOURCE-INDEX @ _RSHSP-ENTRY _RSHSP-OVERLAY-PANE? 0= IF
                RSHMM.CONTENT-REGION @ _RSHSP-REGION@
                DUP _RTE-IR.FLAGS @ RTE-REGION-GROUND OR SWAP _RTE-IR.FLAGS !
            ELSE DROP THEN
        LOOP
    THEN
    _RSHSP-CATALOG @ RTE-REGION-CATALOG-VALID? _RSHSP-CHECK
    _RSHSP-P @ _RTHP.CONTROL-COUNT @ _RSHSP-P @ _RTHP.STATIC-COUNT @ _RSHSP-ADD
    _RSHSP-N @ _RSHSP-ADD 6 _RSHSP-ADD _RSHSP-PROMPT-N @ _RSHSP-ADD
    _RSHSP-NOTICE-N @ _RSHSP-ADD _RSHSP-STATUS-N @ _RSHSP-ADD
    _RSHSP-DIV-N @ _RSHSP-ADD _RSHSP-FAMILY-CAP !
    \ The family vector grows in the scratch block, since only the end of
    \ the build knows how many families there are; the batch takes it then.
    _RSHSP-FAMILY-CAP @ RTE-FAMILY-ENTRY-SIZE _RSHSP-MUL _RSHSP-TAKE _RSHSP-FAMILIES !
    0 _RSHSP-FAMILY-N !
    RTE-FAMILY-BATCH-SIZE _RSHSP-PTAKE _RSHSP-BATCH !
    RTE-FAMILY-ADMISSION-SIZE _RSHSP-TAKE _RSHSP-ADMISSION ! ;

\ A new family starts with a copied catalog row.  The shell's own items and
\ their text are copied into the part, the text in item order, so the part
\ holds no source's storage.
: _RSHSP-FAMILY! ( kind -- )
    _RSHSP-KIND !
    _RSHSP-FAMILY-N @ _RSHSP-FAMILY-CAP @ U< _RSHSP-CHECK
    _RSHSP-FAMILIES @ _RSHSP-FAMILY-N @ RTE-FAMILY-ENTRY-SIZE * + _RSHSP-FAMILY !
    1 _RSHSP-FAMILY-N +!
    _RSHSP-KIND @ _RSHSP-FAMILY @ _RTE-FE.KIND !
    _RSHSP-KIND @ RTE-FAMILY-PLAN-SIZE DUP _RSHSP-FAMILY @ _RTE-FE.PLAN-U !
        _RSHSP-PTAKE DUP _RSHSP-PLAN ! _RSHSP-FAMILY @ _RTE-FE.PLAN-A !
    _RSHSP-CATALOG @ _RSHSP-PLAN @ 32 MOVE ;
: _RSHSP-PLAN-REGION! ( id -- )
    _RSHSP-REGION@ _RSHSP-PLAN @ 32 + 88 MOVE ;
: _RSHSP-PLAN-ITEMS! ( a u -- )
    _RSHSP-PLAN @ _RTE-CP.ITEMS-U ! _RSHSP-PLAN @ _RTE-CP.ITEMS-A ! ;
: _RSHSP-FAMILY-BYTES! ( a u -- )
    _RSHSP-ZSPAN _RSHSP-FAMILY @ _RTE-FE.BYTES-U ! _RSHSP-FAMILY @ _RTE-FE.BYTES-A ! ;
: _RSHSP-DENSE! ( pointer-field -- )
    DUP 8 + @ DUP IF
        _RSHSP-TEMP ! DUP @ _RSHSP-DENSE-AT @ _RSHSP-TEMP @ MOVE
        _RSHSP-DENSE-AT @ SWAP ! _RSHSP-TEMP @ _RSHSP-DENSE-AT +!
    ELSE 2DROP THEN ;
: _RSHSP-TEXT-MEASURE ( items n stride -- bytes )
    _RSHSP-STRIDE ! _RSHSP-COUNT ! _RSHSP-ITEM ! 0
    _RSHSP-COUNT @ 0 ?DO
        _RSHSP-KIND @ RTE-FAMILY-CONTROL = IF
            _RSHSP-ITEM @ _RTE-CONTROL.LABEL-U @ _RSHSP-ADD
            _RSHSP-ITEM @ _RTE-CONTROL.SHORTCUT-U @ _RSHSP-ADD
            _RSHSP-ITEM @ _RTE-CONTROL.CONTENT-U @ _RSHSP-ADD
        ELSE
            _RSHSP-ITEM @ _RTE-STATIC.LABEL-U @ _RSHSP-ADD
            _RSHSP-ITEM @ _RTE-STATIC.VALUE-U @ _RSHSP-ADD
        THEN _RSHSP-STRIDE @ _RSHSP-ITEM +!
    LOOP ;
\ A run of the pending bank's controls or statics becomes a family in REGION
\ as the records lie: each takes the region, and the family's text is the
\ span of the bank's copy their texts fill, every byte of it one of theirs,
\ as a batch needs.  The bank keeps a document's menu text in its
\ snapshot's record order, so the texts need not lie in item order.  Text
\ the run's texts do not fill refuses the batch.
VARIABLE _RSHSP-BR-LOW VARIABLE _RSHSP-BR-HIGH VARIABLE _RSHSP-BR-USED
: _RSHSP-BR-TEXT ( field -- )
    DUP 8 + @ DUP 0= IF 2DROP EXIT THEN
    DUP _RSHSP-BR-USED +!
    SWAP @ DUP _RSHSP-BR-LOW @ U< IF DUP _RSHSP-BR-LOW ! THEN
    + DUP _RSHSP-BR-HIGH @ U> IF _RSHSP-BR-HIGH ! ELSE DROP THEN ;
: _RSHSP-BANK-RUN ( a n kind region -- )
    _RSHSP-REGION ! _RSHSP-FAMILY! _RSHSP-COUNT ! _RSHSP-START !
    _RSHSP-REGION @ _RSHSP-PLAN-REGION!
    _RSHSP-KIND @ RTE-FAMILY-ITEM-SIZE _RSHSP-STRIDE !
    _RSHSP-START @ _RSHSP-COUNT @ _RSHSP-STRIDE @ _RSHSP-MUL _RSHSP-PLAN-ITEMS!
    -1 _RSHSP-BR-LOW ! 0 _RSHSP-BR-HIGH ! 0 _RSHSP-BR-USED !
    _RSHSP-COUNT @ 0 ?DO
        _RSHSP-START @ I _RSHSP-STRIDE @ * + _RSHSP-ITEM !
        _RSHSP-KIND @ RTE-FAMILY-CONTROL = IF
            _RSHSP-REGION @ _RSHSP-ITEM @ _RTE-CONTROL.REGION !
            _RSHSP-ITEM @ _RTE-CONTROL.LABEL-A _RSHSP-BR-TEXT
            _RSHSP-ITEM @ _RTE-CONTROL.SHORTCUT-A _RSHSP-BR-TEXT
            _RSHSP-ITEM @ _RTE-CONTROL.CONTENT-A _RSHSP-BR-TEXT
        ELSE
            _RSHSP-REGION @ _RSHSP-ITEM @ _RTE-STATIC.REGION !
            _RSHSP-ITEM @ _RTE-STATIC.LABEL-A _RSHSP-BR-TEXT
            _RSHSP-ITEM @ _RTE-STATIC.VALUE-A _RSHSP-BR-TEXT
        THEN
    LOOP
    _RSHSP-BR-USED @ 0= IF 0 0 _RSHSP-FAMILY-BYTES! EXIT THEN
    _RSHSP-BR-HIGH @ _RSHSP-BR-LOW @ - _RSHSP-BR-USED @ = _RSHSP-CHECK
    _RSHSP-BR-LOW @ _RSHSP-BR-USED @ _RSHSP-FAMILY-BYTES! ;
: _RSHSP-COPY-RUN ( a n kind region -- )
    _RSHSP-REGION ! _RSHSP-FAMILY! _RSHSP-COUNT ! _RSHSP-START !
    _RSHSP-REGION @ _RSHSP-PLAN-REGION!
    _RSHSP-KIND @ RTE-FAMILY-ITEM-SIZE _RSHSP-STRIDE !
    _RSHSP-START @ _RSHSP-COUNT @ _RSHSP-STRIDE @ _RSHSP-MUL
        DUP _RSHSP-BYTES ! _RSHSP-PCOPY _RSHSP-OUT !
    _RSHSP-OUT @ _RSHSP-BYTES @ _RSHSP-PLAN-ITEMS!
    _RSHSP-OUT @ _RSHSP-COUNT @ _RSHSP-STRIDE @ _RSHSP-TEXT-MEASURE
        DUP _RSHSP-BYTES ! _RSHSP-PTAKE _RSHSP-START !
    _RSHSP-START @ _RSHSP-DENSE-AT !
    _RSHSP-COUNT @ 0 ?DO
        _RSHSP-OUT @ I _RSHSP-STRIDE @ * + _RSHSP-ITEM !
        _RSHSP-KIND @ RTE-FAMILY-CONTROL = IF
            _RSHSP-REGION @ _RSHSP-ITEM @ _RTE-CONTROL.REGION !
            _RSHSP-ITEM @ _RTE-CONTROL.LABEL-A _RSHSP-DENSE!
            _RSHSP-ITEM @ _RTE-CONTROL.SHORTCUT-A _RSHSP-DENSE!
            _RSHSP-ITEM @ _RTE-CONTROL.CONTENT-A _RSHSP-DENSE!
        ELSE
            _RSHSP-REGION @ _RSHSP-ITEM @ _RTE-STATIC.REGION !
            _RSHSP-ITEM @ _RTE-STATIC.LABEL-A _RSHSP-DENSE!
            _RSHSP-ITEM @ _RTE-STATIC.VALUE-A _RSHSP-DENSE!
        THEN
    LOOP
    _RSHSP-START @ _RSHSP-BYTES @ _RSHSP-FAMILY-BYTES! ;
\ An overlay with a modal region goes there, and any other control of an
\ overlay pane's document to that pane's modal region; any other control
\ goes to the content region of its document's pane.
: _RSHSP-ROOT-MEMBER ( index -- region )
    _RSHSP-MODAL-N @ 0 ?DO
        I _RSHSP-OV @ OVER = IF DROP I _RSHSP-OV 16 + @ UNLOOP EXIT THEN
    LOOP
    _RSHSP-SRC-ATTACHMENT _RSHSP-MEMBER@
    DUP RSHMM.SOURCE-INDEX @ _RSHSP-SCREEN-REGION ?DUP IF NIP EXIT THEN
    RSHMM.CONTENT-REGION @ ;
\ A dialog widget's button goes where its dialog does: the overlay of its
\ pane.
: _RSHSP-CONTROL-MEMBER ( index -- region )
    DUP _RSHSP-SRC-KIND RTE-CONTROL-BUTTON =
    OVER _RSHSP-SRC-SOURCE UDLSN-SOURCE-OVERLAY = AND IF
        _RSHSP-SRC-ATTACHMENT _RSHSP-DOCUMENT-SLOT _RSHSP-SLOT-PANE
        _RSHSP-PANE-OVERLAY DUP _RSHSP-CHECK @
        DUP _RSHSP-SRC-KIND RTE-CONTROL-DIALOG = _RSHSP-CHECK
    THEN
    _RSHSP-ROOT-MEMBER ;
\ Desk's prompt as a FIELD: its field's FDC1 on a root across the hidden
\ taskbar row.
: _RSHSP-PROMPT-CONTROL ( -- )
    _RSHSP-PROMPT-N @ 0= IF EXIT THEN
    _RSHSP-PROMPT-A @ _RSHSP-PROMPT-U @ UFLDC-BYTES UFLDC-S-OK = _RSHSP-CHECK
    DUP _RSHSP-TAKE _RSHSP-OUT !
    _RSHSP-PROMPT-A @ _RSHSP-PROMPT-U @ _RSHSP-OUT @ 3 PICK UFLDC-PACK
        UFLDC-S-OK = _RSHSP-CHECK OVER = _RSHSP-CHECK
    RTE-CONTROL-SIZE _RSHSP-TAKE >R
    _RSHSP-P @ _RTHP.OWNER @ R@ _RTE-CONTROL.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ R@ _RTE-CONTROL.GENERATION !
    _RSHSP-PROMPT-ID @ R@ _RTE-CONTROL.ID !
    RTE-CONTROL-FIELD R@ _RTE-CONTROL.KIND !
    _RSHSP-PROMPT-A @ UFLD-STATE@ _RTHP-FF-STATE R@ _RTE-CONTROL.STATE !
    _RSHSP-P @ _RTHP.ROWS @ DUP R@ _RTE-CONTROL.ROOT-HEIGHT !
        _RSHSP-PROMPT-H - R@ _RTE-CONTROL.ROW !
    _RSHSP-PROMPT-H R@ _RTE-CONTROL.HEIGHT !
    _RSHSP-P @ _RTHP.COLS @ DUP R@ _RTE-CONTROL.ROOT-WIDTH ! R@ _RTE-CONTROL.WIDTH !
    _RSHSP-PROMPT-A @ UFLD-LABEL@ R@ _RTE-CONTROL.LABEL-U ! R@ _RTE-CONTROL.LABEL-A !
    _RSHSP-OUT @ R@ _RTE-CONTROL.CONTENT-A ! R@ _RTE-CONTROL.CONTENT-U !
    _RSHSP-PROMPT-A @ DUP UFLD-UTF8-BYTES@ SWAP UFLD-LABEL-BYTES@ -
        R@ _RTE-CONTROL.CONTENT-UTF8 !
    R> 1 RTE-FAMILY-CONTROL _RSHSP-PROMPT-REGION @ _RSHSP-COPY-RUN ;
\ The app shell's notice as a DIALOG: its model's DLG1 on a root where the
\ notice lies, its title the label.
: _RSHSP-NOTICE-CONTROL ( -- )
    _RSHSP-NOTICE-N @ 0= IF EXIT THEN
    _RSHSP-NOTICE-A @ _RSHSP-NOTICE-U @ UDLGC-DIALOG-BYTES 0= _RSHSP-CHECK
    DUP _RSHSP-TAKE _RSHSP-OUT !
    _RSHSP-NOTICE-A @ _RSHSP-NOTICE-U @ _RSHSP-OUT @ 3 PICK UDLGC-DIALOG-PACK
        0= _RSHSP-CHECK OVER = _RSHSP-CHECK
    RTE-CONTROL-SIZE _RSHSP-TAKE >R
    _RSHSP-P @ _RTHP.OWNER @ R@ _RTE-CONTROL.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ R@ _RTE-CONTROL.GENERATION !
    _RSHSP-NOTICE-ID @ R@ _RTE-CONTROL.ID !
    RTE-CONTROL-DIALOG R@ _RTE-CONTROL.KIND !
    RTE-CONTROL-VISIBLE R@ _RTE-CONTROL.STATE !
    _RSHSP-NR @ R@ _RTE-CONTROL.ROW ! _RSHSP-NC @ R@ _RTE-CONTROL.COL !
    _RSHSP-NH @ R@ _RTE-CONTROL.HEIGHT ! _RSHSP-NW @ R@ _RTE-CONTROL.WIDTH !
    _RSHSP-P @ _RTHP.ROWS @ R@ _RTE-CONTROL.ROOT-HEIGHT !
    _RSHSP-P @ _RTHP.COLS @ R@ _RTE-CONTROL.ROOT-WIDTH !
    _RSHSP-NOTICE-A @ UDLG-TITLE@ _RSHSP-ZSPAN
        R@ _RTE-CONTROL.LABEL-U ! R@ _RTE-CONTROL.LABEL-A !
    _RSHSP-OUT @ R@ _RTE-CONTROL.CONTENT-A ! R@ _RTE-CONTROL.CONTENT-U !
    _RSHSP-NOTICE-A @ UDLG-MESSAGE-BYTES@ R@ _RTE-CONTROL.CONTENT-UTF8 !
    R> 1 RTE-FAMILY-CONTROL _RSHSP-NOTICE-REGION @ _RSHSP-COPY-RUN ;
: _RSHSP-APP-CONTROLS ( -- )
    0 _RSHSP-I ! BEGIN _RSHSP-I @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ U< WHILE
        _RSHSP-I @ _RSHSP-CONTROL-MEMBER _RSHSP-MEMBER !
        _RSHSP-I @ _RSHSP-J !
        -1 _RSHSP-RUN !
        BEGIN _RSHSP-J @ _RSHSP-P @ _RTHP.CONTROL-COUNT @ U< _RSHSP-RUN @ AND WHILE
            _RSHSP-J @ _RSHSP-CONTROL-MEMBER _RSHSP-MEMBER @ <> IF 0 _RSHSP-RUN !
            ELSE 1 _RSHSP-J +! THEN
        REPEAT
        _RSHSP-SRC-CONTROLS @ _RSHSP-I @ RTE-CONTROL-SIZE * +
        _RSHSP-J @ _RSHSP-I @ - RTE-FAMILY-CONTROL _RSHSP-MEMBER @ _RSHSP-BANK-RUN
        _RSHSP-J @ _RSHSP-I !
    REPEAT
    _RSHSP-SHELL-CONTROLS @ IF
        \ Both canonical roots belong to the planner's one taskbar region.
        \ Refuse a changed planner contract before COPY-RUN rewrites regions.
        _RSHSP-SHELL-CONTROLS @ 0 ?DO
            _RSHSP-CONTROLS @ I RTE-CONTROL-SIZE * + _RTE-CONTROL.REGION @
            _RSHSP-CONTROLS @ _RTE-CONTROL.REGION @ = _RSHSP-CHECK
        LOOP
        _RSHSP-CONTROLS @ _RSHSP-SHELL-CONTROLS @ RTE-FAMILY-CONTROL
        _RSHSP-CONTROLS @ _RTE-CONTROL.REGION @ _RSHSP-COPY-RUN
    THEN
    _RSHSP-PROMPT-CONTROL _RSHSP-NOTICE-CONTROL ;
: _RSHSP-STATICS ( -- )
    _RSHSP-P @ _RTHP.STATIC-COUNT @ 0 ?DO
        _RSHSP-SRC-STATIC-CORR @ I _RTHP-STATIC-CORR-SIZE * + @
            _RSHSP-MEMBER@ RSHMM.CONTENT-REGION @ _RSHSP-MEMBER !
        _RSHSP-SRC-STATICS @ I RTE-STATIC-SIZE * +
            1 RTE-FAMILY-STATIC _RSHSP-MEMBER @ _RSHSP-BANK-RUN
    LOOP ;

\ Desk's status as a STATUS_FIELD: its model's label, value, severity and
\ emphasis on a root where it lies.
: _RSHSP-STATUS-STATIC ( -- )
    _RSHSP-STATUS-N @ 0= IF EXIT THEN
    RTE-STATIC-SIZE _RSHSP-TAKE >R
    _RSHSP-P @ _RTHP.OWNER @ R@ _RTE-STATIC.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ R@ _RTE-STATIC.GENERATION !
    _RSHSP-STATUS-ID @ R@ _RTE-STATIC.ID !
    RTE-STATIC-STATUS-FIELD R@ _RTE-STATIC.KIND !
    -1 R@ _RTE-STATIC.VISIBLE !
    _RSHSP-SR @ R@ _RTE-STATIC.ROW ! _RSHSP-SC @ R@ _RTE-STATIC.COL !
    _RSHSP-STATUS-H R@ _RTE-STATIC.HEIGHT ! _RSHSP-SW @ R@ _RTE-STATIC.WIDTH !
    _RSHSP-P @ _RTHP.ROWS @ R@ _RTE-STATIC.ROOT-HEIGHT !
    _RSHSP-P @ _RTHP.COLS @ R@ _RTE-STATIC.ROOT-WIDTH !
    _RSHSP-STATUS-A @ USF-LABEL-COLS@ R@ _RTE-STATIC.LABEL-COLS !
    _RSHSP-STATUS-A @ USF-SEVERITY@ R@ _RTE-STATIC.SEVERITY !
    _RSHSP-STATUS-A @ USF-FLAGS@ USF-F-EMPHASIZED AND 0<> R@ _RTE-STATIC.EMPHASIZED !
    _RSHSP-STATUS-A @ USF-LABEL@ _RSHSP-ZSPAN
        R@ _RTE-STATIC.LABEL-U ! R@ _RTE-STATIC.LABEL-A !
    _RSHSP-STATUS-A @ USF-VALUE@ _RSHSP-ZSPAN
        R@ _RTE-STATIC.VALUE-U ! R@ _RTE-STATIC.VALUE-A !
    R> 1 RTE-FAMILY-STATIC _RSHSP-STATUS-REGION @ _RSHSP-COPY-RUN ;

\ Desk's taskbar divider as a vertical DIVIDER static in its own 1x1 region.
: _RSHSP-DIV-STATIC ( -- )
    _RSHSP-DIV-N @ 0= IF EXIT THEN
    RTE-STATIC-SIZE _RSHSP-TAKE >R
    _RSHSP-P @ _RTHP.OWNER @ R@ _RTE-STATIC.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ R@ _RTE-STATIC.GENERATION !
    _RSHSP-DIV-ID @ R@ _RTE-STATIC.ID !
    RTE-STATIC-DIVIDER R@ _RTE-STATIC.KIND !
    -1 R@ _RTE-STATIC.VISIBLE !
    _RSHSP-DR @ R@ _RTE-STATIC.ROW ! _RSHSP-DC @ R@ _RTE-STATIC.COL !
    _RSHSP-TB-H R@ _RTE-STATIC.HEIGHT ! 1 R@ _RTE-STATIC.WIDTH !
    _RSHSP-P @ _RTHP.ROWS @ R@ _RTE-STATIC.ROOT-HEIGHT !
    _RSHSP-P @ _RTHP.COLS @ R@ _RTE-STATIC.ROOT-WIDTH !
    R> 1 RTE-FAMILY-STATIC _RSHSP-DIV-REGION @ _RSHSP-COPY-RUN ;

: _RSHSP-SERIES ( -- )
    _RSHSP-P @ _RTHP.SERIES-COUNT @ 0= IF EXIT THEN
    RTE-FAMILY-SERIES _RSHSP-FAMILY!
    _RSHSP-P @ _RTHP.SERIES-PLAN _RSHSP-PLAN @ RTE-SERIES-PLAN-SIZE MOVE
    _RSHSP-SRC-SERIES @ _RSHSP-PLAN @ _RTE-SRP.ITEMS-A !
    _RSHSP-P @ _RTHP.SERIES-COUNT @ RTE-SERIES-SIZE * _RSHSP-PLAN @ _RTE-SRP.ITEMS-U !
    _RSHSP-SRC-SAMPLES @ _RSHSP-SRC-SAMPLES-U @ _RSHSP-FAMILY-BYTES! ;
: _RSHSP-INSTRUMENTS ( -- )
    _RSHSP-P @ _RTHP.INSTRUMENT-COUNT @ 0= IF EXIT THEN
    RTE-FAMILY-INSTRUMENT _RSHSP-FAMILY!
    _RSHSP-P @ _RTHP.INSTRUMENT-PLAN _RSHSP-PLAN @ RTE-INSTRUMENT-PLAN-SIZE MOVE
    \ Family source spans are pairwise disjoint. Copy the normalized rows
    \ rather than borrowing the catalog's overlapping region subspan.
    _RSHSP-P @ _RTHP.INSTRUMENT-REGION-COUNT @ 96 *
        DUP _RSHSP-PLAN @ _RTE-IP.REGIONS-U !
    _RSHSP-CATALOG @ _RTE-RC.REGIONS-A @ 96 + SWAP
        _RSHSP-PCOPY _RSHSP-PLAN @ _RTE-IP.REGIONS-A !
    _RSHSP-SRC-INSTRUMENTS @ _RSHSP-OUT !
    _RSHSP-OUT @ _RSHSP-PLAN @ _RTE-IP.ITEMS-A !
    _RSHSP-P @ _RTHP.INSTRUMENT-COUNT @ 0 ?DO
        _RSHSP-OUT @ I RTE-INSTRUMENT-SIZE * + _RSHSP-ITEM !
        _RSHSP-SRC-INSTRUMENT-CORR @ I RUIP-CORRELATION-SIZE * +
            RUIP-CORRELATION-ATTACHMENT@ _RSHSP-MEMBER@ _RSHSP-MEMBER !
        _RSHSP-ITEM @ _RTE-INSTRUMENT.REGION @ _RSHSP-REGION@ _RSHSP-REGION !
        _RSHSP-REGION @ _RTE-IR.FLAGS @ RTE-REGION-CLIPPED AND _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.Z @ -3 > _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.Z @ _RSHSP-CONTENT-Z @ < _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.CLIP-Y @ _RSHSP-MEMBER @ RSHMM.ROW @ >= _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-MEMBER @ RSHMM.COL @ >= _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.CLIP-Y @ _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @ +
            _RSHSP-MEMBER @ RSHMM.ROW @ _RSHSP-MEMBER @ RSHMM.HEIGHT @ + <= _RSHSP-CHECK
        _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ +
            _RSHSP-MEMBER @ RSHMM.COL @ _RSHSP-MEMBER @ RSHMM.WIDTH @ + <= _RSHSP-CHECK
    LOOP
    _RSHSP-SRC-UNITS @ _RSHSP-SRC-UNITS-U @ _RSHSP-FAMILY-BYTES! ;
\ The planner's panes, and their titles, which fill the first bytes of its
\ text, come into the part, each title at the same place in the copy.
: _RSHSP-PANE-FAMILY ( -- )
    _RSHSP-RESULT @ RSHPL-RESULT.PANES @ 0= IF EXIT THEN
    RTE-FAMILY-PANE _RSHSP-FAMILY!
    _RSHSP-PANES @ _RTE-PANE.REGION @ _RSHSP-PLAN-REGION!
    _RSHSP-PANES @ _RSHSP-RESULT @ RSHPL-RESULT.PANES @ RTE-PANE-SIZE *
        DUP _RSHSP-BYTES ! _RSHSP-PCOPY _RSHSP-OUT !
    _RSHSP-OUT @ _RSHSP-BYTES @ _RSHSP-PLAN-ITEMS!
    _RSHSP-TEXT @ _RSHSP-RESULT @ RSHPL-RESULT.PANE-UTF8 @ _RSHSP-PCOPY _RSHSP-START !
    _RSHSP-RESULT @ RSHPL-RESULT.PANES @ 0 ?DO
        _RSHSP-OUT @ I RTE-PANE-SIZE * + _RTE-PANE.TITLE-A
        DUP 8 + @ IF DUP @ _RSHSP-TEXT @ - _RSHSP-START @ + SWAP ! ELSE DROP THEN
    LOOP
    _RSHSP-START @ _RSHSP-RESULT @ RSHPL-RESULT.PANE-UTF8 @ _RSHSP-FAMILY-BYTES! ;

\ Existing menu claims remain a nonopaque prefix. Shell claims and the pane
\ exclusion rectangles appended after them are opaque, exact source geometry.
: _RSHSP-CLAIM-RECT ( index row col h w -- )
    _RSHSP-BYTES ! _RSHSP-COUNT ! _RSHSP-START ! _RSHSP-TEMP ! _RSHSP-J !
    _RSHSP-M @ SHM.OWNER-ID @ _RSHSP-P @ _RTHP.SOURCE-GEN @ 1
    _RSHSP-J @ _RSHSP-J @ 1+ 0
    _RSHSP-TEMP @ _RSHSP-START @ _RSHSP-TEMP @ _RSHSP-COUNT @ +
    _RSHSP-START @ _RSHSP-BYTES @ +
    _RSHSP-CLAIM-BANK @ _RSHSP-CLAIM-U @ + RUCL-ADMITTED-RECTANGLE!
        RUCL-S-OK = _RSHSP-CHECK
    RUCL-CLAIM-SIZE _RSHSP-CLAIM-U +! ;
\ The planner's claims of one KIND, the panes' chrome or the taskbar's bands.
: _RSHSP-PLANNER-CLAIMS ( kind -- )
    _RSHSP-RESULT @ RSHPL-RESULT.CLAIMS @ 0 ?DO
        _RSHSP-CLAIMS @ I RSHPL-CLAIM-SIZE * + _RSHSP-ITEM !
        _RSHSP-ITEM @ RSHPL-CLAIM.KIND @ OVER = IF
            I _RSHSP-ITEM @ RSHPL-CLAIM.ROW @ _RSHSP-ITEM @ RSHPL-CLAIM.COL @
            _RSHSP-ITEM @ RSHPL-CLAIM.HEIGHT @ _RSHSP-ITEM @ RSHPL-CLAIM.WIDTH @
                _RSHSP-CLAIM-RECT
        THEN
    LOOP DROP ;
\ The bank holds the producer's claims, then the taskbar's, the prompt's,
\ the notice's and the status field's, which every plan excludes; then the
\ panes' chrome, which an overlay pane lies over and the rest exclude; then
\ every pane's content, which the residue of the whole surface excludes.
: _RSHSP-GLYPH-WORK ( -- )
    _RSHSP-P @ _RTHP.CLAIMS-USED @
    _RSHSP-RESULT @ RSHPL-RESULT.CLAIMS @ _RSHSP-N @ _RSHSP-ADD _RSHSP-PROMPT-N @ _RSHSP-ADD
        _RSHSP-NOTICE-N @ _RSHSP-ADD _RSHSP-STATUS-N @ _RSHSP-ADD
        _RSHSP-DIV-N @ _RSHSP-ADD RUCL-CLAIM-SIZE _RSHSP-MUL
        _RSHSP-ADD DUP _RSHSP-BYTES ! _RSHSP-TAKE _RSHSP-CLAIM-BANK !
    _RSHSP-P @ _RTHP.CLAIMS-A @ _RSHSP-CLAIM-BANK @ _RSHSP-P @ _RTHP.CLAIMS-USED @ MOVE
    _RSHSP-P @ _RTHP.CLAIMS-USED @ _RSHSP-CLAIM-U !
    RSHPL-CLAIM-TASKBAR _RSHSP-PLANNER-CLAIMS
    _RSHSP-PROMPT-N @ IF
        _RSHSP-N @ _RSHSP-P @ _RTHP.ROWS @ _RSHSP-PROMPT-H - 0
        _RSHSP-PROMPT-H _RSHSP-P @ _RTHP.COLS @ _RSHSP-CLAIM-RECT
    THEN
    _RSHSP-NOTICE-N @ IF
        _RSHSP-N @ 1+ _RSHSP-NR @ _RSHSP-NC @ _RSHSP-NH @ _RSHSP-NW @ _RSHSP-CLAIM-RECT
    THEN
    _RSHSP-STATUS-N @ IF
        _RSHSP-N @ 2 + _RSHSP-SR @ _RSHSP-SC @ _RSHSP-STATUS-H _RSHSP-SW @ _RSHSP-CLAIM-RECT
    THEN
    _RSHSP-DIV-N @ IF
        _RSHSP-N @ 3 + _RSHSP-DR @ _RSHSP-DC @ _RSHSP-TB-H 1 _RSHSP-CLAIM-RECT
    THEN
    _RSHSP-CLAIM-U @ _RSHSP-OVERLAY-CLAIM-U !
    RSHPL-CLAIM-PANE _RSHSP-PLANNER-CLAIMS
    _RSHSP-CLAIM-U @ _RSHSP-BASE-CLAIM-U !
    _RSHSP-N @ 0 ?DO I _RSHSP-ENTRY DUP SHME.KIND @ SHM-K-PANE = IF
        I SWAP _RSHSP-CONTENT-RECT _RSHSP-CLAIM-RECT ELSE DROP THEN LOOP
    _RSHSP-P @ _RTHP.ROWS @ 1+ 8 _RSHSP-MUL _RSHSP-TAKE _RSHSP-HEADS !
    _RSHSP-CLAIM-U @ RUCL-CLAIM-SIZE / 2 _RSHSP-MUL RGRP-EVENT-SIZE _RSHSP-MUL
        DUP _RSHSP-EVENTS-U ! _RSHSP-TAKE _RSHSP-EVENTS !
    _RSHSP-P @ _RTHP.COLS @ 1+ 16 _RSHSP-MUL _RSHSP-TAKE _RSHSP-DIFF !
    RGRP-REQUEST-SIZE _RSHSP-TAKE _RSHSP-GQ ! ;

: _RSHSP-GLYPH-SCAN-RECT ( -- )
    _RSHSP-REGION @ _RTE-IR.FLAGS @ RTE-REGION-CLIPPED AND IF
        _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-GX0 !
        _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ _RSHSP-GW !
        _RSHSP-REGION @ _RTE-IR.CLIP-Y @ DUP _RSHSP-GY0 !
        _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @ + _RSHSP-GY1 !
    ELSE
        _RSHSP-REGION @ _RTE-IR.X @ 0 MAX _RSHSP-GX0 !
        _RSHSP-REGION @ _RTE-IR.X @ _RSHSP-REGION @ _RTE-IR.COLS @ +
            _RSHSP-P @ _RTHP.COLS @ MIN _RSHSP-GX0 @ - 0 MAX _RSHSP-GW !
        _RSHSP-REGION @ _RTE-IR.Y @ 0 MAX _RSHSP-GY0 !
        _RSHSP-REGION @ _RTE-IR.Y @ _RSHSP-REGION @ _RTE-IR.ROWS @ +
            _RSHSP-P @ _RTHP.ROWS @ MIN _RSHSP-GY0 @ MAX _RSHSP-GY1 !
    THEN ;

\ Plan the clip GCX GCY GCW GCH under flags GCF, appending after the GCOUNT
\ runs and GUSED text bytes already assembled for the region.
: _RSHSP-GLYPH-PLAN ( -- )
    _RSHSP-GQ @ RGRP-REQUEST-CLEAR
    _RSHSP-P @ _RTHP.OWNER @ _RSHSP-P @ _RTHP.OWNER-GEN @
    _RSHSP-REGION @ _RTE-IR.ID @ _RSHSP-GBASE @ _RSHSP-GCOUNT @ _RSHSP-ADD
        _RSHSP-GQ @ RGRP-REQUEST-IDENTITY!
    _RSHSP-P @ _RTHP.COLS @ _RSHSP-P @ _RTHP.ROWS @
    _RSHSP-REGION @ _RTE-IR.X @ _RSHSP-REGION @ _RTE-IR.Y @
    _RSHSP-REGION @ _RTE-IR.COLS @ _RSHSP-REGION @ _RTE-IR.ROWS @
    _RSHSP-GCX @ _RSHSP-GCY @ _RSHSP-GCW @ _RSHSP-GCH @
    _RSHSP-REGION @ _RTE-IR.Z @ _RSHSP-GCF @
    0 _RSHSP-GQ @ RGRP-REQUEST-REGION!
    _RSHSP-P @ _RTHP.LIMITS RTE-LIMITS-GLYPH-RUN-BYTES@ _RSHSP-GQ @ RGRP-REQUEST-LIMIT!
    _RSHSP-CLAIM-BANK @ _RSHSP-CLAIM-U @ _RSHSP-GQ @ RGRP-REQUEST-CLAIMS!
    _RSHSP-HEADS @ _RSHSP-P @ _RTHP.ROWS @ 1+ 8 *
    _RSHSP-EVENTS @ _RSHSP-EVENTS-U @
    _RSHSP-DIFF @ _RSHSP-P @ _RTHP.COLS @ 1+ 16 *
    _RSHSP-GQ @ RGRP-REQUEST-WORK!
    _RSHSP-PLAN @ RTE-GLYPH-RUN-PLAN-SIZE
    _RSHSP-GITEMS @ _RSHSP-GCOUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * +
        _RSHSP-GSLOTS @ _RSHSP-GCOUNT @ - RTE-GLYPH-RUN-PLAN-ITEM-SIZE *
    _RSHSP-GREFS @ _RSHSP-GCOUNT @ 16 * +
        _RSHSP-GSLOTS @ _RSHSP-GCOUNT @ - 16 *
    _RSHSP-GTEXT @ _RSHSP-GUSED @ + _RSHSP-GLIMIT @ _RSHSP-GUSED @ -
    _RSHSP-GQ @ RGRP-REQUEST-OUTPUT!
    \ MENU-CLAIMS already counts records; CLAIMS-USED is the byte extent.
    _RSHSP-PBACK @ _RSHSP-PRESIDUE @ _RSHSP-PCOLS @ _RSHSP-PROWS @
    _RSHSP-P @ _RTHP.MENU-CLAIMS @ 0
    _RSHSP-GQ @ _RGRP-BUILD-PAIRED-WITH-REFERENCE RGRP-S-OK = _RSHSP-CHECK
    DROP 2DROP
    \ The planner's text offsets start at its own output; rebase them.
    OVER 0 ?DO
        _RSHSP-GUSED @ _RSHSP-GREFS @ _RSHSP-GCOUNT @ I + 16 * + +!
    LOOP
    _RSHSP-GUSED +! _RSHSP-GCOUNT +! ;

\ Row reuse for a DELTA. The producer's ROW-DAMAGE names the rows whose
\ glyphs its candidate rebuilt; every other row keeps the acknowledged
\ frame's cells, residue, menus and claims, and a DELTA keeps the shell's
\ own claims and regions. The shell's runs on such a row therefore equal
\ the acknowledged part's. Runs never span rows, so copying those rows and
\ planning only the changed bands builds the same runs as planning the
\ whole region.
: _RSHSP-GLYPH-ACTIVE? ( -- flag )
    0 _RSHSP-GA-N ! 0 _RSHSP-GA-I ! 0 _RSHSP-GA-TEXT-U ! 0 _RSHSP-GA-REFS-U !
    _RSHSP-REUSE @ 0= IF 0 EXIT THEN
    _RSHSP-P @ _RTHP.ROW-DAMAGE-A @ 0= IF 0 EXIT THEN
    _RSHSP-P @ _RTHP.ROW-DAMAGE-U @ _RSHSP-P @ _RTHP.ROWS @ U< IF 0 EXIT THEN
    _RSHSP-REGION @ _RTE-IR.ID @ _RSHSP-DBATCH @ _RTE-FB.CATALOG-A @
        RTE-REGION-CATALOG-FIND ?DUP 0= IF 0 EXIT THEN
    96 _RSHSP-REGION @ 96 COMPARE IF 0 EXIT THEN
    _RSHSP-DBATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        _RSHSP-DBATCH @ _RTE-FB.FAMILIES-A @ I RTE-FAMILY-ENTRY-SIZE * +
        DUP _RTE-FE.KIND @ RTE-FAMILY-GLYPH =
        OVER _RTE-FE.PLAN-A @ _RTE-LP.REGION-ID @ _RSHSP-REGION @ _RTE-IR.ID @ = AND IF
            DUP _RTE-FE.REFS-A @ _RSHSP-GA-REFS !
            DUP _RTE-FE.REFS-U @ _RSHSP-GA-REFS-U !
            DUP _RTE-FE.BYTES-A @ _RSHSP-GA-TEXT !
            DUP _RTE-FE.BYTES-U @ _RSHSP-GA-TEXT-U !
            RTE-FAMILY-ITEMS@ RTE-GLYPH-RUN-PLAN-ITEM-SIZE / SWAP _RSHSP-GA-ITEMS !
            \ Visible runs come first, in row order; tombstones follow.
            0 ?DO
                _RSHSP-GA-ITEMS @ I RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RTE-LPI.VISIBLE @
                0= IF LEAVE THEN 1 _RSHSP-GA-N +!
            LOOP -1 UNLOOP EXIT
        THEN DROP
    LOOP -1 ;
: _RSHSP-GLYPH-COPY ( index -- )
    DUP RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RSHSP-GA-ITEMS @ + _RSHSP-GA-ITEM !
    16 * _RSHSP-GA-REFS @ + _RSHSP-GA-REF !
    _RSHSP-GCOUNT @ _RSHSP-GSLOTS @ U< 0= IF RTE-S-CAPACITY THROW THEN
    _RSHSP-GA-REF @ 8 + @ _RSHSP-GA-ITEM @ _RTE-LPI.TEXT-CAPACITY @ = _RSHSP-CHECK
    _RSHSP-GA-REF @ @ _RSHSP-GA-REF @ 8 + @ _RSHSP-ADD
        _RSHSP-GA-TEXT-U @ U> 0= _RSHSP-CHECK
    _RSHSP-GUSED @ _RSHSP-GA-REF @ 8 + @ _RSHSP-ADD
        _RSHSP-GLIMIT @ U> IF RTE-S-CAPACITY THROW THEN
    _RSHSP-GITEMS @ _RSHSP-GCOUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RSHSP-NEW !
    _RSHSP-GA-ITEM @ _RSHSP-NEW @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE MOVE
    _RSHSP-GBASE @ _RSHSP-GCOUNT @ _RSHSP-ADD _RSHSP-NEW @ _RTE-LPI.OBJECT !
    _RSHSP-GA-TEXT @ _RSHSP-GA-REF @ @ +
        _RSHSP-GTEXT @ _RSHSP-GUSED @ + _RSHSP-GA-REF @ 8 + @ MOVE
    _RSHSP-GREFS @ _RSHSP-GCOUNT @ 16 * + _RSHSP-NEW !
    _RSHSP-GUSED @ _RSHSP-NEW @ ! _RSHSP-GA-REF @ 8 + @ _RSHSP-NEW @ 8 + !
    _RSHSP-GA-REF @ 8 + @ _RSHSP-GUSED +! 1 _RSHSP-GCOUNT +! ;
: _RSHSP-GLYPH-ROW@ ( index -- row )
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RSHSP-GA-ITEMS @ + _RTE-LPI.ROW @
    _RSHSP-REGION @ _RTE-IR.Y @ + ;
: _RSHSP-GLYPH-ROW-COPY ( -- )
    BEGIN _RSHSP-GA-I @ _RSHSP-GA-N @ U<
        IF _RSHSP-GA-I @ _RSHSP-GLYPH-ROW@ _RSHSP-GR @ < ELSE 0 THEN
    WHILE 1 _RSHSP-GA-I +! REPEAT
    BEGIN _RSHSP-GA-I @ _RSHSP-GA-N @ U<
        IF _RSHSP-GA-I @ _RSHSP-GLYPH-ROW@ _RSHSP-GR @ = ELSE 0 THEN
    WHILE _RSHSP-GA-I @ _RSHSP-GLYPH-COPY 1 _RSHSP-GA-I +! REPEAT ;
: _RSHSP-ROW-DAMAGED? ( -- flag ) _RSHSP-P @ _RTHP.ROW-DAMAGE-A @ _RSHSP-GR @ + C@ 0<> ;
: _RSHSP-GLYPH-ROWS ( -- )
    _RSHSP-GX0 @ _RSHSP-GCX ! _RSHSP-GW @ _RSHSP-GCW !
    _RSHSP-REGION @ _RTE-IR.FLAGS @ RTE-REGION-CLIPPED OR _RSHSP-GCF !
    _RSHSP-GY0 @ _RSHSP-GR !
    BEGIN _RSHSP-GR @ _RSHSP-GY1 @ < WHILE
        _RSHSP-ROW-DAMAGED? IF
            _RSHSP-GR @ _RSHSP-GCY !
            BEGIN _RSHSP-GR @ _RSHSP-GY1 @ < IF _RSHSP-ROW-DAMAGED? ELSE 0 THEN
            WHILE 1 _RSHSP-GR +! REPEAT
            _RSHSP-GR @ _RSHSP-GCY @ - _RSHSP-GCH ! _RSHSP-GLYPH-PLAN
        ELSE _RSHSP-GLYPH-ROW-COPY 1 _RSHSP-GR +! THEN
    REPEAT ;
\ A reused region none of whose rows is damaged keeps the acknowledged
\ runs whole.  Copied row by row, every one of them would come, in its
\ order, since a family's visible runs lie in the rows its region scans,
\ in row order.  Their text would come whole at the same offsets: every
\ family lays its text down in run order from its start, each reference
\ following the one before with its run's bytes, which the batch check
\ requires, and its tombstones hold none.  So the runs, their references
\ and the text are each copied in one block, and each run takes the
\ region's next identity, as a copy row by row numbers it.  With
\ every-frame checks on, the acknowledged part was checked whole before
\ the DELTA began (_RSHSP-ACTIVE-INTACT?).
VARIABLE _RSHSP-DIAG-REGIONS-KEPT
: _RSHSP-GLYPH-KEEP ( -- )
    _RSHSP-GA-N @ _RSHSP-GSLOTS @ U> IF RTE-S-CAPACITY THROW THEN
    _RSHSP-GA-TEXT-U @ _RSHSP-GLIMIT @ U> IF RTE-S-CAPACITY THROW THEN
    _RSHSP-GA-N @ 16 * _RSHSP-GA-REFS-U @ U> 0= _RSHSP-CHECK
    _RSHSP-GA-ITEMS @ _RSHSP-GITEMS @ _RSHSP-GA-N @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * MOVE
    _RSHSP-GA-N @ 0 ?DO
        _RSHSP-GBASE @ I + _RSHSP-GITEMS @ I RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RTE-LPI.OBJECT !
    LOOP
    _RSHSP-GA-REFS @ _RSHSP-GREFS @ _RSHSP-GA-N @ 16 * MOVE
    _RSHSP-GA-TEXT @ _RSHSP-GTEXT @ _RSHSP-GA-TEXT-U @ MOVE
    _RSHSP-GA-N @ _RSHSP-GCOUNT ! _RSHSP-GA-TEXT-U @ _RSHSP-GUSED !
    1 _RSHSP-DIAG-REGIONS-KEPT +! ;
\ The slots a reused region's runs can take: the acknowledged visible runs
\ its unchanged rows copy, and on each changed row one for every scanned
\ cell, the most the planner makes there. The acknowledged runs of changed
\ rows are counted too, as slack. The count never exceeds one slot a cell,
\ the reservation of a region planned whole, so the build runs out of room
\ exactly where it did with that reservation.  GA-DAMAGED records whether
\ any scanned row is damaged.
: _RSHSP-GLYPH-SLOTS ( -- slots )
    0 _RSHSP-GA-DAMAGED ! _RSHSP-GA-N @
    _RSHSP-GY0 @ _RSHSP-GR !
    BEGIN _RSHSP-GR @ _RSHSP-GY1 @ < WHILE
        _RSHSP-ROW-DAMAGED? IF _RSHSP-GW @ + -1 _RSHSP-GA-DAMAGED ! THEN
        1 _RSHSP-GR +!
    REPEAT
    _RSHSP-GCELLS @ MIN ;
: _RSHSP-GLYPH-HEADER ( -- )
    _RSHSP-PLAN @ RTE-GLYPH-RUN-PLAN-SIZE 0 FILL
    _RSHSP-P @ _RTHP.OWNER @ _RSHSP-PLAN @ _RTE-LP.OWNER !
    _RSHSP-P @ _RTHP.OWNER-GEN @ _RSHSP-PLAN @ _RTE-LP.GENERATION !
    _RSHSP-P @ _RTHP.COLS @ _RSHSP-PLAN @ _RTE-LP.SURFACE-COLS !
    _RSHSP-P @ _RTHP.ROWS @ _RSHSP-PLAN @ _RTE-LP.SURFACE-ROWS !
    _RSHSP-REGION @ _RTE-IR.ID @ _RSHSP-PLAN @ _RTE-LP.REGION-ID !
    _RSHSP-REGION @ _RTE-IR.X @ _RSHSP-PLAN @ _RTE-LP.REGION-X !
    _RSHSP-REGION @ _RTE-IR.Y @ _RSHSP-PLAN @ _RTE-LP.REGION-Y !
    _RSHSP-REGION @ _RTE-IR.COLS @ _RSHSP-PLAN @ _RTE-LP.REGION-COLS !
    _RSHSP-REGION @ _RTE-IR.ROWS @ _RSHSP-PLAN @ _RTE-LP.REGION-ROWS !
    _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-PLAN @ _RTE-LP.CLIP-X !
    _RSHSP-REGION @ _RTE-IR.CLIP-Y @ _RSHSP-PLAN @ _RTE-LP.CLIP-Y !
    _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ _RSHSP-PLAN @ _RTE-LP.CLIP-COLS !
    _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @ _RSHSP-PLAN @ _RTE-LP.CLIP-ROWS !
    _RSHSP-REGION @ _RTE-IR.Z @ _RSHSP-PLAN @ _RTE-LP.REGION-Z !
    _RSHSP-REGION @ _RTE-IR.FLAGS @ _RSHSP-PLAN @ _RTE-LP.REGION-FLAGS !
    _RSHSP-GITEMS @ _RSHSP-PLAN @ _RTE-LP.ITEMS-A !
    _RSHSP-GCOUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RSHSP-PLAN @ _RTE-LP.ITEMS-U ! ;
\ Shadow check of row reuse (frame-shadow.f).  A region whose unchanged rows
\ were copied from the acknowledged part is also planned whole, as a START
\ plans it, into a scratch block.  The counts, runs, text and references
\ must be the same, as items 4R to 4R+3 for region R.  The reused result is
\ then the one the region keeps, as it is with the check off.
VARIABLE _RSHSP-SG-A
VARIABLE _RSHSP-SG-U
VARIABLE _RSHSP-SG-HEAD
VARIABLE _RSHSP-SG-ITEMS
VARIABLE _RSHSP-SG-TEXT
VARIABLE _RSHSP-SG-REFS
VARIABLE _RSHSP-SG-SLOTS
VARIABLE _RSHSP-SG-COUNT
VARIABLE _RSHSP-SG-USED
VARIABLE _RSHSP-SG-CX
VARIABLE _RSHSP-SG-CY
VARIABLE _RSHSP-SG-CW
VARIABLE _RSHSP-SG-CH
VARIABLE _RSHSP-SG-CF
VARIABLE _RSHSP-SG-ITEM

: _RSHSP-SG-KEEP  ( -- )
    _RSHSP-GITEMS @ _RSHSP-SG-ITEMS ! _RSHSP-GTEXT @ _RSHSP-SG-TEXT !
    _RSHSP-GREFS @ _RSHSP-SG-REFS ! _RSHSP-GSLOTS @ _RSHSP-SG-SLOTS !
    _RSHSP-GCOUNT @ _RSHSP-SG-COUNT ! _RSHSP-GUSED @ _RSHSP-SG-USED !
    _RSHSP-GCX @ _RSHSP-SG-CX ! _RSHSP-GCY @ _RSHSP-SG-CY !
    _RSHSP-GCW @ _RSHSP-SG-CW ! _RSHSP-GCH @ _RSHSP-SG-CH !
    _RSHSP-GCF @ _RSHSP-SG-CF ! ;

: _RSHSP-SG-PUT-BACK  ( -- )
    _RSHSP-SG-ITEMS @ _RSHSP-GITEMS ! _RSHSP-SG-TEXT @ _RSHSP-GTEXT !
    _RSHSP-SG-REFS @ _RSHSP-GREFS ! _RSHSP-SG-SLOTS @ _RSHSP-GSLOTS !
    _RSHSP-SG-COUNT @ _RSHSP-GCOUNT ! _RSHSP-SG-USED @ _RSHSP-GUSED !
    _RSHSP-SG-CX @ _RSHSP-GCX ! _RSHSP-SG-CY @ _RSHSP-GCY !
    _RSHSP-SG-CW @ _RSHSP-GCW ! _RSHSP-SG-CH @ _RSHSP-GCH !
    _RSHSP-SG-CF @ _RSHSP-GCF ! ;

\ Plan the whole region into the scratch block, as the region's START
\ would; a refusal counts as a plan of no length, which differs.
: _RSHSP-SG-PLAN  ( -- )
    _RSHSP-GCELLS @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE *
    _RSHSP-GCELLS @ 16 * + _RSHSP-GLIMIT @ 7 + -8 AND + 4 CELLS +
        _RSHSP-SG-A _RSHSP-SG-U FSHD-GROW
    DUP 0= IF DROP FSHD-SKIP EXIT THEN
    DUP _RSHSP-SG-HEAD ! 4 CELLS +
    DUP _RSHSP-GITEMS ! _RSHSP-GCELLS @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * +
    DUP _RSHSP-GREFS ! _RSHSP-GCELLS @ 16 * +
    _RSHSP-GTEXT !
    _RSHSP-GCELLS @ _RSHSP-GSLOTS !
    0 _RSHSP-GCOUNT ! 0 _RSHSP-GUSED !
    _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-GCX !
    _RSHSP-REGION @ _RTE-IR.CLIP-Y @ _RSHSP-GCY !
    _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ _RSHSP-GCW !
    _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @ _RSHSP-GCH !
    _RSHSP-REGION @ _RTE-IR.FLAGS @ _RSHSP-GCF !
    _RSHSP-SG-COUNT @ _RSHSP-SG-HEAD @ !
    _RSHSP-SG-USED @ _RSHSP-SG-HEAD @ CELL+ !
    ['] _RSHSP-GLYPH-PLAN CATCH IF
        -1 -1
    ELSE
        _RSHSP-GCOUNT @ _RSHSP-GUSED @
    THEN
    _RSHSP-SG-HEAD @ 3 CELLS + ! _RSHSP-SG-HEAD @ 2 CELLS + !
    _RSHSP-REGION @ _RTE-IR.ID @ 4 * _RSHSP-SG-ITEM !
    _RSHSP-SG-HEAD @ 2 CELLS _RSHSP-SG-HEAD @ 2 CELLS + 2 CELLS
        _RSHSP-SG-ITEM @ FSHD-STAGE-SHELL-GLYPHS FSHD-SAME? 0= IF EXIT THEN
    _RSHSP-SG-ITEMS @ _RSHSP-SG-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE *
    _RSHSP-GITEMS @ _RSHSP-SG-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE *
        _RSHSP-SG-ITEM @ 1+ FSHD-STAGE-SHELL-GLYPHS FSHD-SAME? DROP
    _RSHSP-SG-TEXT @ _RSHSP-SG-USED @ _RSHSP-GTEXT @ _RSHSP-SG-USED @
        _RSHSP-SG-ITEM @ 2 + FSHD-STAGE-SHELL-GLYPHS FSHD-SAME? DROP
    _RSHSP-SG-REFS @ _RSHSP-SG-COUNT @ 16 * _RSHSP-GREFS @ _RSHSP-SG-COUNT @ 16 *
        _RSHSP-SG-ITEM @ 3 + FSHD-STAGE-SHELL-GLYPHS FSHD-SAME? DROP ;

: _RSHSP-SH-GLYPH  ( -- )
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ FSHD-DRAW !
    _RSHSP-SG-KEEP
    _RSHSP-SG-PLAN
    _RSHSP-SG-PUT-BACK ;

\ How many runs a glyph family's arrays hold: its own, and in a DELTA's
\ build as many as the frame on screen's glyph family of the same region,
\ which the identity mapping pairs it with, so that the tombstones it adds
\ are written where the runs lie.  The family is found by its region, not
\ its place: the applications' families before it may come and go.
: _RSHSP-GLYPH-ROOM ( -- n )
    _RSHSP-GCOUNT @ _RSHSP-DBATCH @ ?DUP 0= IF EXIT THEN
    DUP _RTE-FB.FAMILIES-A @ SWAP _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        DUP I RTE-FAMILY-ENTRY-SIZE * +
        DUP _RTE-FE.KIND @ RTE-FAMILY-GLYPH =
        OVER _RTE-FE.PLAN-A @ _RTE-LP.REGION-ID @
            _RSHSP-REGION @ _RTE-IR.ID @ = AND IF
            NIP RTE-FAMILY-ITEMS@ NIP RTE-GLYPH-RUN-PLAN-ITEM-SIZE / MAX
            UNLOOP EXIT
        THEN DROP
    LOOP DROP ;
: _RSHSP-GLYPH ( region -- )
    _RSHSP-REGION !
    _RSHSP-PCURSOR @ _RSHSP-SAVED !
    RTE-FAMILY-GLYPH _RSHSP-FAMILY!
    _RSHSP-REGION @ _RTE-IR.FLAGS @ RTE-REGION-CLIPPED AND IF
        _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @
    ELSE _RSHSP-P @ _RTHP.COLS @ _RSHSP-P @ _RTHP.ROWS @ THEN
        _RSHSP-MUL DUP _RSHSP-GCELLS ! _RSHSP-GSLOTS !
    \ A region planned whole can take a slot for every cell; a reused one
    \ takes what its rows can. Text keeps its limit of four bytes a cell in
    \ both: a character of several scalars can take more, so a changed row's
    \ text has no smaller bound.
    _RSHSP-GLYPH-ACTIVE? DUP IF
        _RSHSP-GLYPH-SCAN-RECT _RSHSP-GLYPH-SLOTS _RSHSP-GSLOTS !
    THEN
    \ The slots lie in the screen producer's glyph banks, sized for every
    \ cell of the surface, which hold no plan of its own while the shell is
    \ installed; only the runs planned come into the batch.
    _RSHSP-GSLOTS @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RSHSP-MUL
        _RSHSP-P @ _RTHP.GLYPH-ITEMS-U @ U> 0= _RSHSP-CHECK
    _RSHSP-GSLOTS @ 16 _RSHSP-MUL _RSHSP-P @ _RTHP.GLYPH-REFS-U @ U> 0= _RSHSP-CHECK
    _RSHSP-P @ _RTHP.GLYPH-ITEMS-A @ _RSHSP-GITEMS !
    _RSHSP-GCELLS @ 4 _RSHSP-MUL
        _RSHSP-P @ _RTHP.GLYPH-TEXT-U @ MIN _RSHSP-GLIMIT !
    _RSHSP-P @ _RTHP.GLYPH-TEXT-A @ _RSHSP-GTEXT !
    _RSHSP-P @ _RTHP.GLYPH-REFS-A @ _RSHSP-GREFS !
    0 _RSHSP-GCOUNT ! 0 _RSHSP-GUSED ! _RSHSP-NEXT-ID @ _RSHSP-GBASE !
    IF
        _RSHSP-GA-DAMAGED @ IF _RSHSP-GLYPH-ROWS ELSE _RSHSP-GLYPH-KEEP THEN
        FSHD? IF _RSHSP-SH-GLYPH THEN
    ELSE
        _RSHSP-REGION @ _RTE-IR.CLIP-X @ _RSHSP-GCX !
        _RSHSP-REGION @ _RTE-IR.CLIP-Y @ _RSHSP-GCY !
        _RSHSP-REGION @ _RTE-IR.CLIP-COLS @ _RSHSP-GCW !
        _RSHSP-REGION @ _RTE-IR.CLIP-ROWS @ _RSHSP-GCH !
        _RSHSP-REGION @ _RTE-IR.FLAGS @ _RSHSP-GCF !
        _RSHSP-GLYPH-PLAN
    THEN
    _RSHSP-GCOUNT @ 0= IF
        -1 _RSHSP-FAMILY-N +! _RSHSP-SAVED @ _RSHSP-PCURSOR ! EXIT
    THEN
    _RSHSP-GBASE @ _RSHSP-GCOUNT @ _RSHSP-ADD _RSHSP-NEXT-ID !
    \ The runs planned come into the part from the glyph banks: items,
    \ text, then references, the order the batch lists a family's spans
    \ in, so the admission's pairwise span check takes one pass.
    _RSHSP-GLYPH-ROOM _RSHSP-COUNT !
    _RSHSP-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RSHSP-MUL _RSHSP-PTAKE
        _RSHSP-GITEMS @ OVER _RSHSP-GCOUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * MOVE
        _RSHSP-GITEMS !
    _RSHSP-GLYPH-HEADER
    _RSHSP-GTEXT @ _RSHSP-GUSED @ _RSHSP-PCOPY _RSHSP-GUSED @ _RSHSP-FAMILY-BYTES!
    _RSHSP-COUNT @ 16 _RSHSP-MUL _RSHSP-PTAKE
        _RSHSP-GREFS @ OVER _RSHSP-GCOUNT @ 16 * MOVE
        _RSHSP-FAMILY @ _RTE-FE.REFS-A !
    _RSHSP-GCOUNT @ 16 * _RSHSP-FAMILY @ _RTE-FE.REFS-U ! ;
: _RSHSP-GLYPHS-BODY ( -- )
    _RSHSP-GLYPH-WORK
    _RSHSP-P @ _RTHP.REGION @ _RSHSP-REGION@ _RSHSP-GLYPH
    _RSHSP-GCOUNT @ 0=
    _RSHSP-CATALOG @ _RTE-RC.REGIONS-A @ _RTE-IR.FLAGS @ RTE-REGION-GROUND AND 0=
    AND IF
        _RSHSP-CATALOG @ _RTE-RC.REGIONS-A @ DUP 96 + SWAP
            _RSHSP-CATALOG @ _RTE-RC.REGIONS-U @ 96 - MOVE
        -96 _RSHSP-CATALOG @ _RTE-RC.REGIONS-U +!
    THEN
    \ An ordinary pane's content leaves out the overlay panes above it,
    \ whose own content regions hold those cells, chrome beneath included.
    _RSHSP-BASE-CLAIM-U @ _RSHSP-CLAIM-U !
    _RSHSP-N @ 0 ?DO I _RSHSP-ENTRY DUP _RSHSP-OVERLAY-PANE? IF
        I SWAP _RSHSP-CONTENT-RECT _RSHSP-CLAIM-RECT ELSE DROP THEN LOOP
    _RSHSP-CLAIM-U @ _RSHSP-UNDER-CLAIM-U !
    _RSHSP-MAP-U @ RSHMM-ENTRY-SIZE / 0 ?DO
        _RSHSP-MAP @ I RSHMM-ENTRY-SIZE * +
        DUP RSHMM.SOURCE-INDEX @ _RSHSP-ENTRY _RSHSP-OVERLAY-PANE? IF
            _RSHSP-OVERLAY-CLAIM-U ELSE _RSHSP-UNDER-CLAIM-U THEN @ _RSHSP-CLAIM-U !
        RSHMM.CONTENT-REGION @ _RSHSP-REGION@ _RSHSP-GLYPH
    LOOP ;
\ Every planner request, claim, work and output span lies in the screen
\ producer's scratch block or in its glyph banks, in its arena, so one proof
\ that each is disjoint from screen storage covers every planner call made
\ under this one borrow of the projection planes.  The banks then hold the
\ shell's slots, so the producer holds no plan of its own for any draw.
: _RSHSP-GLYPHS-IN-PLANES ( back-a residue-a cols rows draw-generation residue-dirty? -- )
    2DROP _RSHSP-PROWS ! _RSHSP-PCOLS ! _RSHSP-PRESIDUE ! _RSHSP-PBACK !
    0 _RSHSP-P @ _RTHP.GLYPH-DRAW !
    _RSHSP-P @ DUP _RTHP.XSCRATCH-A @ SWAP _RTHP.XSCRATCH-U @ SCR-STORAGE-DISJOINT?
    _RSHSP-P @ DUP _RTHP.ARENA-A @ SWAP _RTHP.ARENA-U @ SCR-STORAGE-DISJOINT? AND
    IF ['] _RSHSP-GLYPHS-BODY CATCH ELSE RTE-S-UNAVAILABLE THEN
    0 _RSHSP-PBACK ! 0 _RSHSP-PRESIDUE !
    ?DUP IF THROW THEN ;
: _RSHSP-GLYPHS ( -- ) ['] _RSHSP-GLYPHS-IN-PLANES SCR-WITH-PROJECTION-PLANES ;

VARIABLE _RSHSP-NEXT-REGION VARIABLE _RSHSP-NEXT-OBJECT
VARIABLE _RSHSP-V-T VARIABLE _RSHSP-V-B VARIABLE _RSHSP-V-CAP
VARIABLE _RSHSP-V-U VARIABLE _RSHSP-V-BATCH VARIABLE _RSHSP-V-CAT
VARIABLE _RSHSP-V-ENTRY VARIABLE _RSHSP-V-PLAN
VARIABLE _RSHSP-V-OBJECT VARIABLE _RSHSP-V-STRIDE
: _RSHSP-IN-PART? ( a u -- flag )
    DUP 0= IF DROP 0= EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    \ The applications' items lie in the bank that names the part.
    OVER _RSHSP-V-T @ _RTHP-PACKED@ >R U< 0= IF
        2DUP + R@ _RSHSP-V-T @ _RTHP-PACK-A + U> 0= IF R> DROP 2DROP -1 EXIT THEN
    THEN R> DROP
    OVER _RSHSP-V-B @ RSHSP-PART-HEADER-SIZE + U< IF 2DROP 0 EXIT THEN
    + _RSHSP-V-B @ _RSHSP-V-U @ + U> 0= ;
: _RSHSP-OFFSET-SPAN? ( offset bytes -- flag )
    DUP 0= IF DROP 0= EXIT THEN
    OVER RSHSP-PART-HEADER-SIZE U< IF 2DROP 0 EXIT THEN
    OVER _RSHSP-V-U @ U> IF 2DROP 0 EXIT THEN
    _RSHSP-V-U @ ROT - U> 0= ;
: _RSHSP-PART-GRAPH? ( -- flag )
    _RSHSP-V-B @ RSHSP-PART.BATCH @ DUP 7 AND IF DROP 0 EXIT THEN
    DUP RTE-FAMILY-BATCH-SIZE _RSHSP-OFFSET-SPAN? 0= IF DROP 0 EXIT THEN
    _RSHSP-V-B @ + _RSHSP-V-BATCH !
    _RSHSP-V-BATCH @ _RTE-FB.CATALOG-U @ RTE-REGION-CATALOG-SIZE <> IF 0 EXIT THEN
    _RSHSP-V-BATCH @ _RTE-FB.CATALOG-A @ DUP RTE-REGION-CATALOG-SIZE
        _RSHSP-IN-PART? 0= IF DROP 0 EXIT THEN _RSHSP-V-CAT !
    _RSHSP-V-CAT @ DUP _RTE-RC.REGIONS-A @ SWAP _RTE-RC.REGIONS-U @
        _RSHSP-IN-PART? 0= IF 0 EXIT THEN
    _RSHSP-V-BATCH @ DUP _RTE-FB.FAMILIES-A @ SWAP _RTE-FB.FAMILIES-U @
        _RSHSP-IN-PART? 0= IF 0 EXIT THEN
    _RSHSP-V-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE MOD IF 0 EXIT THEN
    _RSHSP-V-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        _RSHSP-V-BATCH @ _RTE-FB.FAMILIES-A @ I RTE-FAMILY-ENTRY-SIZE * + _RSHSP-V-ENTRY !
        _RSHSP-V-ENTRY @ _RTE-FE.KIND @ RTE-FAMILY-PLAN-SIZE DUP 0= IF DROP 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ _RTE-FE.PLAN-U @ <> IF 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ DUP _RTE-FE.PLAN-A @ SWAP _RTE-FE.PLAN-U @
            _RSHSP-IN-PART? 0= IF 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ RTE-FAMILY-ITEMS@ _RSHSP-IN-PART? 0= IF 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ DUP _RTE-FE.BYTES-A @ SWAP _RTE-FE.BYTES-U @
            _RSHSP-IN-PART? 0= IF 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ DUP _RTE-FE.REFS-A @ SWAP _RTE-FE.REFS-U @
            _RSHSP-IN-PART? 0= IF 0 UNLOOP EXIT THEN
        _RSHSP-V-ENTRY @ RTE-FAMILY-REGIONS@ _RSHSP-IN-PART? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    _RSHSP-V-BATCH @ RTE-FAMILY-BATCH-VALID? ;
: _RSHSP-PART-FRONTIERS? ( -- flag )
    _RSHSP-V-CAT @ _RTE-RC.REGIONS-U @ 96 U< IF 0 EXIT THEN
    _RSHSP-V-CAT @ DUP _RTE-RC.REGIONS-A @ SWAP _RTE-RC.REGIONS-U @ + 96 - _RTE-IR.ID @
        1 _RTHP-U32+? 0= IF DROP 0 EXIT THEN
    _RSHSP-V-B @ RSHSP-PART.NEXT-REGION @ <> IF 0 EXIT THEN
    0 _RSHSP-V-OBJECT !
    _RSHSP-V-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        _RSHSP-V-BATCH @ _RTE-FB.FAMILIES-A @ I RTE-FAMILY-ENTRY-SIZE * + _RSHSP-V-ENTRY !
        _RSHSP-V-ENTRY @ _RTE-FE.KIND @ RTE-FAMILY-SERIES <> IF
            _RSHSP-V-ENTRY @ _RTE-FE.KIND @ RTE-FAMILY-ITEM-SIZE _RSHSP-V-STRIDE !
            _RSHSP-V-ENTRY @ RTE-FAMILY-ITEMS@ _RSHSP-V-STRIDE @ / 0 ?DO
                DUP I _RSHSP-V-STRIDE @ * +
                _RSHSP-V-ENTRY @ _RTE-FE.KIND @ RTE-FAMILY-GLYPH <> IF 16 + THEN
                @ DUP _RTHP-U32? 0= IF DROP DROP 0 UNLOOP UNLOOP EXIT THEN
                _RSHSP-V-OBJECT @ MAX _RSHSP-V-OBJECT !
            LOOP DROP
        THEN
    LOOP
    _RSHSP-V-OBJECT @ 1 _RTHP-U32+? 0= IF DROP 0 EXIT THEN
    _RSHSP-V-B @ RSHSP-PART.NEXT-OBJECT @ = ;

\ The model, correlations, actions and membership the part names lie apart
\ from one another and from every span of its batch.
VARIABLE _RSHSP-V-MA VARIABLE _RSHSP-V-MU
: _RSHSP-META@ ( index -- a u )
    16 * 8 + _RSHSP-V-B @ + DUP @ _RSHSP-V-B @ + SWAP 8 + @ ;
: _RSHSP-META-APART? ( -- flag )
    4 0 DO
        I _RSHSP-META@ DUP 0= IF 2DROP ELSE
            _RSHSP-V-MU ! _RSHSP-V-MA !
            I 0 ?DO
                _RSHSP-V-MA @ _RSHSP-V-MU @ I _RSHSP-META@ MSPAN-OVERLAP? IF
                    0 UNLOOP UNLOOP EXIT
                THEN
            LOOP
            _RSHSP-V-BATCH @ RTE-FAMILY-BATCH-SPAN-COUNT 0 ?DO
                _RSHSP-V-MA @ _RSHSP-V-MU @ I _RSHSP-V-BATCH @ RTE-FAMILY-BATCH-SPAN@
                    MSPAN-OVERLAP? IF 0 UNLOOP UNLOOP EXIT THEN
            LOOP
        THEN
    LOOP -1 ;
\ BANK, one of the screen producer's target banks, names a whole part of the
\ shell's: one at the start of an extension block, each of its spans inside
\ it, past its header, or in the bank, apart from every other, its model
\ and batch whole, and its catalog, batch and frontiers those of the frame
\ the bank records.  The part need not be dense.
: _RSHSP-PART-VALID? ( bank -- flag )
    DUP _RSHSP-V-T ! _RTHP-XBLOCK@ _RSHSP-V-U ! _RSHSP-V-B !
    _RSHSP-V-B @ _RSHSP-P @ _RTHP-XBLOCK-CAPACITY
        DUP RSHSP-PART-HEADER-SIZE U< IF DROP 0 EXIT THEN _RSHSP-V-CAP !
    _RSHSP-V-U @ DUP RSHSP-PART-HEADER-SIZE U< SWAP _RSHSP-V-CAP @ U> OR IF 0 EXIT THEN
    _RSHSP-V-U @ DUP 7 AND SWAP _RTHP-U32? 0= OR IF 0 EXIT THEN
    _RSHSP-V-T @ _RTHP-TB.DRAW @ 0=
    _RSHSP-V-T @ _RTHP-TB.OWNER @ 0= OR
    _RSHSP-V-T @ _RTHP-TB.GENERATION @ 0= OR IF 0 EXIT THEN
    72 8 DO
        _RSHSP-V-B @ I + DUP @ SWAP 8 + @
        2DUP _RSHSP-OFFSET-SPAN? 0= IF 2DROP 0 UNLOOP EXIT THEN
        DROP 7 AND IF 0 UNLOOP EXIT THEN
    16 +LOOP
    _RSHSP-V-B @ RSHSP-PART.CORRELATIONS-U @ RSHPL-CORRELATION-SIZE MOD
    _RSHSP-V-B @ RSHSP-PART.MEMBERSHIP-U @ RSHMM-ENTRY-SIZE MOD OR IF 0 EXIT THEN
    _RSHSP-V-B @ RSHSP-PART.MODEL @ _RSHSP-V-B @ +
    _RSHSP-V-B @ RSHSP-PART.MODEL-U @ SHSN-FROZEN-VALIDATE SHSN-S-OK <> IF 0 EXIT THEN
    _RSHSP-PART-GRAPH? 0= IF 0 EXIT THEN
    _RSHSP-V-B @ DUP RSHSP-PART.MODEL @ + SHM.PROMPT-U @ 0<>
        _RSHSP-V-B @ RSHSP-PART.PROMPT @ 0<> <> IF 0 EXIT THEN
    _RSHSP-V-B @ DUP RSHSP-PART.MODEL @ +
    DUP SHM.WIDTH @ _RSHSP-V-CAT @ _RTE-RC.SURFACE-COLS @ <>
    SWAP SHM.HEIGHT @ _RSHSP-V-CAT @ _RTE-RC.SURFACE-ROWS @ <> OR IF 0 EXIT THEN
    _RSHSP-META-APART? 0= IF 0 EXIT THEN
    _RSHSP-PART-FRONTIERS? 0= IF 0 EXIT THEN
    _RSHSP-V-CAT @ _RTE-RC.OWNER @ _RSHSP-V-T @ _RTHP-TB.OWNER @ <>
    _RSHSP-V-CAT @ _RTE-RC.GENERATION @ _RSHSP-V-T @ _RTHP-TB.GENERATION @ <> OR
    _RSHSP-V-BATCH @ _RTE-FB.SURFACE-GENERATION @ _RSHSP-V-T @ _RTHP-TB.DRAW @ <> OR 0= ;

\ SOURCE's BYTES, written into the part, which OFFSET-FIELD then names.
: _RSHSP-PACK ( source bytes offset-field -- )
    >R DUP R@ 8 + !
    DUP IF _RSHSP-PCOPY _RSHSP-PART-OFFSET R> ! ELSE 2DROP 0 R> ! THEN ;
\ A build writes the shell's part where it is kept, in the extension block
\ the frame on screen does not name, after the pending bank dropped its
\ part, so a part a bank names is never written again, and later uses
\ compare its identities only.  The part holds the batch the preflight
\ admitted and the model the shell snapshot validated, so it is checked
\ once more only with every-frame checks on.  The batch's graph was checked
\ by the preflight at the end of BUILD-BATCH, and nothing since has changed
\ what that check reads.  A START finishes right after it.  A DELTA's
\ identity mapping rewrites the shell's own identities, which the graph
\ check reads only as a pane's, nonzero before and after, and extends a
\ glyph family's items and references into the room the build left after
\ them, which no other span holds, with canonical tombstones that have no
\ text and whose references continue the family's text at its end.  The
\ applications' items and their text stay in the pending bank, which the
\ part points at and which is kept, sealed and retired with it.
\ FINISH writes the planner's correlations, actions and membership into the
\ part at their used sizes, after the identity mapping renumbered them, and
\ fills in the header; the pending bank then names the part, which makes
\ it the frame's.
: _RSHSP-FINISH ( -- )
    _RSHSP-M @ _RSHSP-PART-OFFSET _RSHSP-PART @ RSHSP-PART.MODEL !
    _RSHSP-MU @ _RSHSP-PART @ RSHSP-PART.MODEL-U !
    _RSHSP-CORR @ _RSHSP-RESULT @ RSHPL-RESULT.CORRELATIONS @ RSHPL-CORRELATION-SIZE *
        _RSHSP-PART @ RSHSP-PART.CORRELATIONS _RSHSP-PACK
    _RSHSP-ACTIONS @ _RSHSP-RESULT @ RSHPL-RESULT.ACTION-BYTES @
        _RSHSP-PART @ RSHSP-PART.ACTIONS _RSHSP-PACK
    _RSHSP-MAP @ _RSHSP-MAP-U @ _RSHSP-PART @ RSHSP-PART.MEMBERSHIP _RSHSP-PACK
    _RSHSP-BATCH @ _RSHSP-PART-OFFSET _RSHSP-PART @ RSHSP-PART.BATCH !
    _RSHSP-NEXT-REGION @ _RSHSP-PART @ RSHSP-PART.NEXT-REGION !
    _RSHSP-NEXT-OBJECT @ _RSHSP-PART @ RSHSP-PART.NEXT-OBJECT !
    _RSHSP-PROMPT-ID @ _RSHSP-PART @ RSHSP-PART.PROMPT !
    _RSHSP-PART @ _RSHSP-PCURSOR @ _RSHSP-PART-OFFSET _RSHSP-P @ _RTHP-XBLOCK!
    CHK-EVERY-FRAME? IF
        _RSHSP-P @ _RTHP.TARGET-PENDING @ _RSHSP-PART-VALID?
            _RSHSP-PARTS-DAMAGED CHK-NAME _RSHSP-CHECK
    THEN ;
\ Diagnostics: complete preparations refused, and the last refusal's status
\ and where it happened (_RSHSP-PSTAGE: 1 target, 2 snapshot,
\ 3 model bounds, 4 geometry, 5 model proof, 6 catalog, 7 families, 8 glyph
\ runs, 9 preflight).
VARIABLE _RSHSP-DIAG-PREPARE-REFUSALS VARIABLE _RSHSP-DIAG-PREPARE-STATUS
VARIABLE _RSHSP-DIAG-PREPARE-STAGE VARIABLE _RSHSP-PSTAGE
: _RSHSP-BUILD-BATCH ( -- )
    1 _RSHSP-PSTAGE !
    _RSHSP-P @ _RTHP.TARGET-PENDING @ _RSHSP-CHECK
    _RSHSP-SCRATCH! _RSHSP-PART-START
    2 _RSHSP-PSTAGE !
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-SNAPSHOT-FOR@
        SHSN-S-OK = _RSHSP-CHECK _RSHSP-MU ! _RSHSP-M !
    3 _RSHSP-PSTAGE !
    _RSHSP-M @ SHM.COUNT @ _RSHSP-N !
    4 _RSHSP-PSTAGE !
    _RSHSP-M @ SHM.WIDTH @ _RSHSP-P @ _RTHP.COLS @ = _RSHSP-CHECK
    _RSHSP-M @ SHM.HEIGHT @ _RSHSP-P @ _RTHP.ROWS @ = _RSHSP-CHECK
    _RSHSP-M @ _RSHSP-MU @ _RSHSP-PCOPY _RSHSP-M !
    \ The shell snapshot validated these bytes when it published them, so
    \ the copy is validated again only with every-frame checks on; the band
    \ helpers, the planner and the membership builder below skip it either
    \ way.  Nothing writes it afterwards.
    5 _RSHSP-PSTAGE !
    CHK-EVERY-FRAME? IF
        _RSHSP-M @ _RSHSP-MU @ SHSN-FROZEN-VALIDATE SHSN-S-OK =
            _RSHSP-MODEL-DAMAGED CHK-NAME _RSHSP-CHECK
    THEN
    6 _RSHSP-PSTAGE !
    _RSHSP-ALLOCATE-PLAN _RSHSP-CATALOG!
    7 _RSHSP-PSTAGE !
    _RSHSP-APP-CONTROLS _RSHSP-SERIES _RSHSP-INSTRUMENTS _RSHSP-STATICS
    _RSHSP-STATUS-STATIC _RSHSP-DIV-STATIC _RSHSP-PANE-FAMILY
    8 _RSHSP-PSTAGE !
    _RSHSP-GLYPHS
    9 _RSHSP-PSTAGE !
    _RSHSP-FAMILIES @ _RSHSP-FAMILY-N @ RTE-FAMILY-ENTRY-SIZE * _RSHSP-PCOPY _RSHSP-FAMILIES !
    1 _RSHSP-BATCH @ _RTE-FB.ABI !
    _RSHSP-CATALOG @ _RSHSP-BATCH @ _RTE-FB.CATALOG-A !
    RTE-REGION-CATALOG-SIZE _RSHSP-BATCH @ _RTE-FB.CATALOG-U !
    _RSHSP-FAMILIES @ _RSHSP-BATCH @ _RTE-FB.FAMILIES-A !
    _RSHSP-FAMILY-N @ RTE-FAMILY-ENTRY-SIZE * _RSHSP-BATCH @ _RTE-FB.FAMILIES-U !
    _RSHSP-P @ _RTHP.ATTEMPT @ _RSHSP-BATCH @ _RTE-FB.ATTEMPT !
    _RSHSP-P @ _RTHP.SOURCE-GEN @ _RSHSP-BATCH @ _RTE-FB.SOURCE-GENERATION !
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-BATCH @ _RTE-FB.SURFACE-GENERATION !
    \ The batch lies in the free extension block and the pending bank,
    \ proved apart from the engine's storage when they were lent, and its
    \ spans are laid out apart, so the proved preflight proves them so again
    \ only with every-frame checks on.
    \ A START's batch is admitted.  A DELTA's keeps the catalog and families
    \ of the frame on screen, which the terminal admitted, and its emission
    \ sends only the items that differ from that frame's, each checked in
    \ full by the engine as it is sent, so in normal mode it is not admitted
    \ again.  With every-frame checks on it is, which checks how the shell
    \ built it, and a batch found malformed names the shell's batch
    \ (check-mode.f).  Its items keep the identities of the frame on screen,
    \ which need not lie together or ascend once controls came or went, so
    \ it is admitted as a DELTA's batch.  A DELTA too large for the
    \ terminal's space fails as it is sent and goes out as a START, whose
    \ admission asks for the space.
    _RSHSP-DBATCH @ IF CHK-EVERY-FRAME? 0= IF EXIT THEN THEN
    _RSHSP-BATCH @ _RSHSP-ADMISSION @ _RSHSP-S @ _RSHSP.SHELL @
        _RSHSP-DBATCH @ IF _RTE-FAMILY-BATCH-DELTA-PREFLIGHT-PROVED
        ELSE _RTE-FAMILY-BATCH-PREFLIGHT-PROVED THEN
    DUP RTE-S-INVALID = _RSHSP-DBATCH @ 0<> AND IF
        S" the shell's batch" CHK-DAMAGED
    THEN
    DUP IF THROW ELSE DROP THEN ;
\ A complete START candidate defines every region and object with the
\ fresh identities its admission reserved.
: _RSHSP-BUILD ( -- )
    0 _RSHSP-REUSE ! 0 _RSHSP-DBATCH ! _RSHSP-SOURCE-TARGET _RSHSP-BUILD-BATCH
    _RSHSP-ADMISSION @ _RTE-FA.LAST-REGION @ 1 _RSHSP-ADD _RSHSP-NEXT-REGION !
    _RSHSP-ADMISSION @ _RTE-FA.OBJECT-LAST @ 1 _RSHSP-ADD _RSHSP-NEXT-OBJECT !
    _RSHSP-FINISH ;

\ Full caller capacities are protected, including the screen producer's
\ extension blocks, which the shell builds its parts in.  Guards precede every
\ constructor store and are repeated before a new preparation.
CREATE _RSHSP-SPANS 64 ALLOT
VARIABLE _RSHSP-LIVE-PROOF
VARIABLE _RSHSP-IA VARIABLE _RSHSP-IU VARIABLE _RSHSP-ISOURCE VARIABLE _RSHSP-ISHELL
: _RSHSP-4DROP ( x x x x -- ) 2DROP 2DROP ;
: _RSHSP-SPAN! ( a u i -- ) 16 * _RSHSP-SPANS + >R R@ 8 + ! R> ! ;
: _RSHSP-SPAN@ ( i -- a u ) 16 * _RSHSP-SPANS + DUP @ SWAP 8 + @ ;
\ RUHA's storage proof: a RUHA span lies apart from all four sidecar spans.
: _RSHSP-APART? ( a u -- flag )
    4 0 DO
        2DUP I _RSHSP-SPAN@ MSPAN-OVERLAP? IF 2DROP 0 UNLOOP EXIT THEN
    LOOP 2DROP -1 ;
: _RSHSP-EXTERNAL? ( a u -- flag )
    _RSHSP-IU ! _RSHSP-IA !
    _RSHSP-IA @ _RSHSP-IU @ _RSHSP-P @ RTHP-SIZE MSPAN-OVERLAP? IF 0 EXIT THEN
    _RSHSP-IA @ _RSHSP-IU @ _RSHSP-P @ DUP _RTHP.ARENA-A @ SWAP _RTHP.ARENA-U @
        MSPAN-OVERLAP? IF 0 EXIT THEN
    _RSHSP-IA @ _RSHSP-IU @ _RSHSP-ISHELL @ RTE-SHELL-FACADE-SIZE MSPAN-OVERLAP? IF 0 EXIT THEN
    _RSHSP-IA @ _RSHSP-IU @ _RSHSP-P @ _RTHP.FACADE @ RTE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    \ The live predicate covers the source's banks, the screen, UIDL and the
    \ shell's live owners (shell-snapshot.md).
    _RSHSP-LIVE-PROOF @ IF
        _RSHSP-IA @ _RSHSP-IU @ _RSHSP-ISOURCE @ SHSN-LIVE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    ELSE
        _RSHSP-IA @ _RSHSP-IU @ _RSHSP-ISOURCE @ SHSN-SOURCE-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    THEN -1 ;
\ The screen producer's scratch block as span 1 and its extension blocks as
\ spans 2 and 3: each none, while the producer has not grown it, or a span
\ of its own.
: _RSHSP-BLOCK-SPANS? ( -- flag )
    _RSHSP-P @ DUP _RTHP.XSCRATCH-A @ SWAP _RTHP.XSCRATCH-U @
        DUP IF 2DUP _RSHSP-SPAN? 0= IF 2DROP 0 EXIT THEN THEN 1 _RSHSP-SPAN!
    _RSHSP-P @ DUP _RTHP.XBLOCK0-A @ SWAP _RTHP.XBLOCK0-U @
        DUP IF 2DUP _RSHSP-SPAN? 0= IF 2DROP 0 EXIT THEN THEN 2 _RSHSP-SPAN!
    _RSHSP-P @ DUP _RTHP.XBLOCK1-A @ SWAP _RTHP.XBLOCK1-U @
        DUP IF 2DUP _RSHSP-SPAN? 0= IF 2DROP 0 EXIT THEN THEN 3 _RSHSP-SPAN!
    -1 ;
\ The caller has checked each span that holds bytes with _RSHSP-SPAN? just
\ before.  RUHA's storage is proved apart from all of them in one proof,
\ which builds RUHA's span set once rather than once per sidecar span.
: _RSHSP-SPANS? ( -- flag )
    4 0 DO
        I _RSHSP-SPAN@ DUP IF
            _RSHSP-EXTERNAL? 0= IF 0 UNLOOP EXIT THEN
            I 0 ?DO I _RSHSP-SPAN@ _RSHSP-IA @ _RSHSP-IU @ MSPAN-OVERLAP? IF
                0 UNLOOP UNLOOP EXIT THEN LOOP
        ELSE 2DROP THEN
    LOOP
    _RSHSP-P @ _RTHP.ADAPTER @ ['] _RSHSP-APART? _RUHA-SAFE-PROVE? ;
: _RSHSP-HEADER? ( sidecar -- flag )
    DUP RSHSP-SIZE _RSHSP-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RSHSP.MAGIC @ _RSHSP-MAGIC <>
    OVER _RSHSP.SIZE @ RSHSP-SIZE <> OR
    OVER _RSHSP.SELF @ 2 PICK <> OR IF DROP 0 EXIT THEN
    DUP _RSHSP.PRODUCER @ RTHP-SIZE _RSHSP-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RSHSP.SOURCE @ SHSN-SIZE _RSHSP-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _RSHSP.SHELL @ RTE-SHELL-FACADE-SIZE _RSHSP-SPAN? 0= IF DROP 0 EXIT THEN
    DROP -1 ;
\ The sidecar, and the producer, source and shell it names, for one
\ dispatch.
: _RSHSP-BIND ( sidecar -- )
    DUP _RSHSP-S !
    DUP _RSHSP.PRODUCER @ _RSHSP-P !
    DUP _RSHSP.SOURCE @ _RSHSP-ISOURCE !
    _RSHSP.SHELL @ _RSHSP-ISHELL ! ;
\ Whether SIDECAR, and the producer it names, are the records they say they
\ are: on a cell, with their own magic, size and address.
: _RSHSP-NAMED? ( sidecar -- flag )
    DUP 0= OVER 7 AND OR IF DROP 0 EXIT THEN
    DUP _RSHSP.MAGIC @ _RSHSP-MAGIC <>
    OVER _RSHSP.SIZE @ RSHSP-SIZE <> OR
    OVER _RSHSP.SELF @ 2 PICK <> OR IF DROP 0 EXIT THEN
    _RSHSP.PRODUCER @
    DUP 0= OVER 7 AND OR IF DROP 0 EXIT THEN
    DUP _RTHP.MAGIC @ _RTHP-MAGIC <>
    OVER _RTHP.SIZE @ RTHP-SIZE <> OR
    OVER _RTHP.SELF @ 2 PICK <> OR IF DROP 0 EXIT THEN
    DROP -1 ;
\ The caller has checked the header before its first store.  The header
\ proves the sidecar, producer, source and shell spans with _RSHSP-SPAN?, a
\ pure function of each span, so they are not checked again.
: _RSHSP-AUTHORITY? ( sidecar -- flag )
    _RSHSP-BIND
    _RSHSP-P @ DUP _RTHP.MAGIC @ _RTHP-MAGIC <>
    OVER _RTHP.SIZE @ RTHP-SIZE <> OR
    OVER _RTHP.SELF @ 2 PICK <> OR IF DROP 0 EXIT THEN DROP
    _RSHSP-P @ DUP _RTHP.ARENA-A @ SWAP _RTHP.ARENA-U @ _RSHSP-SPAN? 0= IF 0 EXIT THEN
    _RSHSP-P @ _RTHP.FACADE @ RTE-VALID? 0= IF 0 EXIT THEN
    _RSHSP-P @ _RTHP.ADAPTER @ RUHA-VALID? 0= IF 0 EXIT THEN
    _RSHSP-ISOURCE @ SHSN-VALID? 0= IF 0 EXIT THEN
    _RSHSP-ISHELL @ RTE-SHELL-VALID? 0= IF 0 EXIT THEN
    _RSHSP-ISHELL @ _RTE-SH.BASE @ _RSHSP-P @ _RTHP.FACADE @ <> IF 0 EXIT THEN
    _RSHSP-S @ RSHSP-SIZE 0 _RSHSP-SPAN!
    _RSHSP-BLOCK-SPANS? 0= IF 0 EXIT THEN
    _RSHSP-SPANS? ;
: RSHSP-VALID? ( sidecar -- flag )
    DUP _RSHSP-HEADER? 0= IF DROP 0 EXIT THEN
    0 _RSHSP-LIVE-PROOF ! _RSHSP-AUTHORITY? ;

\ The screen producer's bank of the frame on screen, and the shell's part
\ of the frame a bank names, or 0.
: _RSHSP-ACTIVE-BANK ( -- bank|0 ) _RSHSP-P @ _RTHP.TARGET-ACTIVE @ ;
: _RSHSP-PART-OF ( bank|0 -- part|0 ) DUP IF _RTHP-TB.XBLOCK @ THEN ;
: _RSHSP-ACTIVE-PART ( -- part|0 ) _RSHSP-ACTIVE-BANK _RSHSP-PART-OF ;
: _RSHSP-PENDING-PART ( -- part|0 ) _RSHSP-P @ _RTHP.TARGET-PENDING @ _RSHSP-PART-OF ;
: _RSHSP-FRONTIERS! ( part -- )
    \ Hidden acknowledged objects have consumed their IDs even when a newer
    \ draw supersedes them before reveal. Base projection may reserve more
    \ IDs than the shell projection, so neither frontier may move backwards.
    DUP RSHSP-PART.NEXT-REGION @
    _RSHSP-P @ _RTHP.NEXT-REGION @ MAX _RSHSP-P @ _RTHP.NEXT-REGION !
    RSHSP-PART.NEXT-OBJECT @
    _RSHSP-P @ _RTHP.NEXT-OBJECT @ MAX _RSHSP-P @ _RTHP.NEXT-OBJECT ! ;
\ START-ACK advances the producer's frontiers from the ones the part records,
\ so it first checks them against the part's regions and objects again.
: _RSHSP-PART-FRONTIERS-OF? ( part -- flag )
    DUP _RSHSP-V-B ! DUP RSHSP-PART.BATCH @ + DUP _RSHSP-V-BATCH !
    _RTE-FB.CATALOG-A @ _RSHSP-V-CAT ! _RSHSP-PART-FRONTIERS? ;
: _RSHSP-START-ACK ( -- status )
    _RSHSP-PENDING-PART ?DUP IF
        DUP _RSHSP-PART-FRONTIERS-OF? 0= IF DROP RTE-S-INVALID EXIT THEN
        _RSHSP-FRONTIERS!
    THEN
    RTE-S-OK ;
\ The screen producer has made the pending bank the frame on screen, with
\ the part it names.
: _RSHSP-PUBLISH ( -- )
    _RSHSP-ACTIVE-PART ?DUP IF _RSHSP-FRONTIERS! THEN ;
\ The shell's part of the frame on screen is current: the frame's draw is
\ the screen's last and its owner the producer's, and the part's model is
\ the shell's snapshot for that draw.  A frame with no part of the shell's
\ is current as far as the shell can tell.
: _RSHSP-CURRENT? ( -- flag )
    _RSHSP-ACTIVE-BANK DUP _RSHSP-PART-OF DUP 0= IF 2DROP -1 EXIT THEN _RSHSP-PART !
    DUP _RTHP-TB.DRAW @ SCR-DRAW-GENERATION@ <>
    OVER _RTHP-TB.OWNER @ _RSHSP-P @ _RTHP.OWNER @ <> OR
    OVER _RTHP-TB.GENERATION @ _RSHSP-P @ _RTHP.OWNER-GEN @ <> OR IF DROP 0 EXIT THEN
    _RTHP-TB.DRAW @ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-SNAPSHOT-FOR@
        SHSN-S-OK <> IF 2DROP 0 EXIT THEN
    _RSHSP-PART @ RSHSP-PART.MODEL @ _RSHSP-PART @ +
    _RSHSP-PART @ RSHSP-PART.MODEL-U @ COMPARE 0= ;
\ ---------------------------------------------------------------------
\  Storage that follows the candidate
\ ---------------------------------------------------------------------
\ A build that ran out of the screen producer's scratch block, or of room in
\ the extension block it builds the part in, has the producer take a larger
\ block from its memory source and runs again: what it needed and half
\ again.  Neither block holds anything another step reads: the scratch
\ block is rebuilt by every candidate, and STAGE builds only in the
\ extension block no bank names.  The producer proves a new block apart from its own
\ storage; every dispatch proves the rest again.  A refusal leaves the
\ shell's part CELL, and the producer's fallback record keeps the bytes
\ asked for and held.
\ Diagnostics: blocks grown.
VARIABLE _RSHSP-DIAG-GROWTHS

\ After a build: a CAPACITY refusal whose storage grew is built again.
: _RSHSP-GROW ( status -- status' again? )
    DUP RTE-S-CAPACITY <> IF 0 EXIT THEN
    _RSHSP-S @ _RSHSP.SCRATCH-USED @ _RSHSP-P @ _RTHP.XSCRATCH-U @ U> IF
        _RSHSP-S @ _RSHSP.SCRATCH-USED @ _RSHSP-P @ _RTHP-XSCRATCH-GROW
    ELSE
        _RSHSP-S @ _RSHSP.PART-BYTES @ _RSHSP-PART-CAP @ U> 0= IF 0 EXIT THEN
        _RSHSP-S @ _RSHSP.PART-BYTES @ _RSHSP-P @ _RTHP-XBLOCK-GROW
    THEN
    DUP RTE-S-OK <> IF NIP 0 EXIT THEN DROP
    1 _RSHSP-DIAG-GROWTHS +! -1 ;

\ The pending bank drops any part it named, and BUILD-XT runs, again each
\ time a block it ran out of grew; it builds the shell's part in the
\ extension block the frame on screen does not name, and the pending bank
\ names it.  A build that fails leaves the pending bank naming none.
: _RSHSP-STAGE ( build-xt -- status )
    >R
    _RSHSP-P @ _RTHP-XBLOCK-DROP
    BEGIN
        _RSHSP-P @ _RTHP-XBLOCK-FREE _RSHSP-PART-CAP ! _RSHSP-PART !
        R@ CATCH _RSHSP-GROW
    WHILE DROP REPEAT
    R> DROP
    \ A batch that could not be finished gave the pending bank's items the
    \ regions of its panes; the bank is the producer's own again.
    DUP IF
        _RSHSP-P @ _RTHP-XBLOCK-DROP
        _RSHSP-P @ _RTHP.TARGET-PENDING @ ?DUP IF _RTHP-BANK-OWN-REGIONS THEN EXIT
    THEN DROP RTE-S-OK ;
: _RSHSP-PREPARE ( -- status )
    0 _RSHSP-PSTAGE !
    ['] _RSHSP-BUILD _RSHSP-STAGE
    DUP RTE-S-OK = IF EXIT THEN
    1 _RSHSP-DIAG-PREPARE-REFUSALS +! DUP _RSHSP-DIAG-PREPARE-STATUS !
    _RSHSP-PSTAGE @ _RSHSP-DIAG-PREPARE-STAGE ! ;

\ The controls the shell adds after the applications' controls, counted
\ once those are lowered (RTHPX-PLAN) so the screen producer numbers its
\ instruments, statics and runs past them: the taskbars' with their tasks
\ and launchers, Desk's prompt and the notice.  The count comes from the
\ model for the draw, its notice and its bands, as the plan PREPARE builds
\ does, and the planner counts them before it numbers anything.  Panes add
\ no control, so no pane's eligibility is asked.
: _RSHSP-COUNT-CONTROLS-BODY ( -- )
    _RSHSP-SCRATCH! 0 _RSHSP-S @ _RSHSP.PART-BYTES !
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-SNAPSHOT-FOR@
        SHSN-S-OK = _RSHSP-CHECK _RSHSP-MU ! _RSHSP-M !
    _RSHSP-M @ SHM.WIDTH @ _RSHSP-P @ _RTHP.COLS @ = _RSHSP-CHECK
    _RSHSP-M @ SHM.HEIGHT @ _RSHSP-P @ _RTHP.ROWS @ = _RSHSP-CHECK
    _RSHSP-M @ _RSHSP-MU @ _RSHSP-COPY _RSHSP-M !
    _RSHSP-M @ SHM.COUNT @ _RSHSP-N !
    _RSHSP-M @ SHM-PROMPT@ NIP 0<> 1 AND _RSHSP-PROMPT-N !
    _RSHSP-NOTICE! _RSHSP-BANDS!
    RSHPL-REQUEST-SIZE _RSHSP-TAKE _RSHSP-Q !
    _RSHSP-M @ _RSHSP-MU @ _RSHSP-M @ SHM.OWNER-ID @
    _RSHSP-P @ _RTHP.SOURCE-DRAW @ 0 0 _RSHSP-BANDS @ _RSHSP-Q @ RSHPL-REQUEST-SOURCE!
    _RSHSP-P @ _RTHP.OWNER @ _RSHSP-P @ _RTHP.OWNER-GEN @ 1 1 1
        _RSHSP-Q @ RSHPL-REQUEST-IDENTITY!
    -3 0 1 _RSHSP-Q @ RSHPL-REQUEST-Z!
    _RSHSP-Q @ _RSHPL-CONTROLS-PROVED RSHPL-S-OK = _RSHSP-CHECK
    _RSHSP-PROMPT-N @ + _RSHSP-NOTICE-N @ + _RSHSP-P @ _RTHP.SHELL-CONTROLS ! ;
: _RSHSP-COUNT-CONTROLS ( -- status )
    BEGIN ['] _RSHSP-COUNT-CONTROLS-BODY CATCH _RSHSP-GROW WHILE DROP REPEAT
    ?DUP IF EXIT THEN RTE-S-OK ;

\ ---------------------------------------------------------------------
\  Shell DELTA
\ ---------------------------------------------------------------------
\ A changed draw whose shell layout matches the acknowledged part becomes a
\ retained DELTA instead of a complete START. The candidate is built as
\ usual, after the base producer has given its controls their acknowledged
\ identities. Every other item then takes the identity of the acknowledged
\ item in the same place: regions, the taskbar, panes, statics, instruments
\ and series by position, and residual glyph runs slot by slot within each
\ region. A region with fewer runs keeps its extra slots as invisible empty
\ runs; a region with more runs defines them with identities above every one
\ already used. Any other difference in shape leaves the draw to a START.

VARIABLE _RSHSP-DAE VARIABLE _RSHSP-DPE
VARIABLE _RSHSP-DNEXT VARIABLE _RSHSP-DN VARIABLE _RSHSP-DAN
VARIABLE _RSHSP-DPI VARIABLE _RSHSP-DAI VARIABLE _RSHSP-DP0 VARIABLE _RSHSP-DA0
VARIABLE _RSHSP-DTASK-P0 VARIABLE _RSHSP-DTASK-A0 VARIABLE _RSHSP-DTASK-N
VARIABLE _RSHSP-DPANE-P0 VARIABLE _RSHSP-DPANE-A0 VARIABLE _RSHSP-DPANE-N
VARIABLE _RSHSP-DSER-P0 VARIABLE _RSHSP-DSER-A0 VARIABLE _RSHSP-DSER-N
VARIABLE _RSHSP-DM-P0 VARIABLE _RSHSP-DM-A0 VARIABLE _RSHSP-DM-N
VARIABLE _RSHSP-DM-A VARIABLE _RSHSP-DM-B VARIABLE _RSHSP-DM-U
VARIABLE _RSHSP-DX-E VARIABLE _RSHSP-DX-MAX
\ Diagnostics: changed draws refused by the probe, preparations refused and
\ prepared, and where the last refusal happened: its stage (1 catalog,
\ 2 family shape, 3 controls, 4 statics/instruments/series/panes, 5 glyph
\ runs, 6 frontiers and finish, 7 candidate build), family index and status.
VARIABLE _RSHSP-DIAG-PROBE-REFUSALS VARIABLE _RSHSP-DIAG-REFUSALS
VARIABLE _RSHSP-DIAG-PREPARED VARIABLE _RSHSP-DIAG-STAGE
VARIABLE _RSHSP-DIAG-FAMILY VARIABLE _RSHSP-DIAG-STATUS VARIABLE _RSHSP-DSTAGE
\ How many DELTA preparations each place refused, at DSTAGE * 16 plus the
\ build's PSTAGE in stage 7 or the family's kind in stages 2 to 5, and how
\ many probes each difference of the shell models refused (_RSHSP-DM-WHY).
CREATE _RSHSP-DIAG-DELTA-WHY 128 CELLS ALLOT
_RSHSP-DIAG-DELTA-WHY 128 CELLS 0 FILL
CREATE _RSHSP-DIAG-PROBE-WHY 16 CELLS ALLOT
_RSHSP-DIAG-PROBE-WHY 16 CELLS 0 FILL
VARIABLE _RSHSP-DM-WHY

\ The acknowledged part was checked in full when it was frozen.  With
\ every-frame checks on (check-mode.f) its structure is checked again before
\ a DELTA builds on it or a click is routed through it, since a bug may have
\ written it since.  Damage that keeps the structure breaks the seal of the
\ frame's bank, which covers the part: the screen producer checks that seal
\ before the comparison every DELTA starts with, and the shell before it
\ routes a click.  A damaged part names the shell's part of the frame; the
\ draw then goes out as a START, which reads nothing from it, and the click
\ goes nowhere.
: _RSHSP-ACTIVE-INTACT? ( -- flag )
    CHK-EVERY-FRAME? 0= IF -1 EXIT THEN
    _RSHSP-ACTIVE-BANK _RSHSP-PART-VALID? _RSHSP-PARTS-DAMAGED CHK-NAME ;
\ The acknowledged part a DELTA starts from: the frame on screen has one,
\ and that frame's wire owner is the producer's.
: _RSHSP-DELTA-BASE? ( -- flag )
    _RSHSP-ACTIVE-BANK DUP 0= IF EXIT THEN
    DUP _RTHP-TB.XBLOCK @ 0=
    OVER _RTHP-TB.OWNER @ _RSHSP-P @ _RTHP.OWNER @ <> OR
    SWAP _RTHP-TB.GENERATION @ _RSHSP-P @ _RTHP.OWNER-GEN @ <> OR 0= ;

\ Two shell models are equal apart from the epoch every paint advances and
\ the field of Desk's prompt, which typing changes: the prompt is in both
\ at the same place, or in neither.  A copy's capacity and used bytes end
\ where its prompt, or the notice after it, does.  The app shell's notice,
\ which follows the prompt, is the same in both, wherever the prompt's size
\ puts it.  Desk's status, which shows only with the taskbar and so never
\ with the prompt, ends both models at the same place or neither, and its
\ value, severity and place may change.
VARIABLE _RSHSP-DM-UA
: _RSHSP-DM-RANGE= ( start end -- flag )
    OVER - >R _RSHSP-DM-A @ OVER + R@ ROT _RSHSP-DM-B @ + R> COMPARE 0= ;
\ The two models are equal apart from the epoch: as long as each other,
\ and every byte the same but the epoch's.
: _RSHSP-DM-SAME? ( -- flag )
    7 _RSHSP-DM-WHY !
    _RSHSP-DM-UA @ _RSHSP-DM-U @ <> IF 0 EXIT THEN
    8 _RSHSP-DM-WHY !
    0 0 SHM.EPOCH _RSHSP-DM-RANGE= 0= IF 0 EXIT THEN
    9 _RSHSP-DM-WHY !
    0 SHM.WIDTH _RSHSP-DM-U @ _RSHSP-DM-RANGE= ;
\ Two shell models show the same shell when they are equal apart from the
\ epoch every paint advances.
: _RSHSP-SAME-SHELL? ( a1 u1 a2 u2 -- flag )
    _RSHSP-DM-U ! _RSHSP-DM-B ! _RSHSP-DM-UA ! _RSHSP-DM-A !
    _RSHSP-DM-UA @ SHM-HEADER-SIZE U< IF 0 EXIT THEN
    _RSHSP-DM-SAME? ;
: _RSHSP-D-NOTICES= ( -- flag )
    _RSHSP-DM-A @ SHM.NOTICE-U @ ?DUP 0= IF -1 EXIT THEN
    _RSHSP-DM-A @ SHM.NOTICE-OFF @ OVER + _RSHSP-DM-UA @ U> IF DROP 0 EXIT THEN
    _RSHSP-DM-B @ SHM.NOTICE-OFF @ OVER + _RSHSP-DM-U @ U> IF DROP 0 EXIT THEN
    >R _RSHSP-DM-A @ DUP SHM.NOTICE-OFF @ + R@
    _RSHSP-DM-B @ DUP SHM.NOTICE-OFF @ + R> COMPARE 0= ;
: _RSHSP-D-MODELS= ( a1 u1 a2 u2 -- flag )
    _RSHSP-DM-U ! _RSHSP-DM-B ! _RSHSP-DM-UA ! _RSHSP-DM-A !
    1 _RSHSP-DM-WHY !
    _RSHSP-DM-UA @ SHM-HEADER-SIZE U< _RSHSP-DM-U @ SHM-HEADER-SIZE U< OR IF 0 EXIT THEN
    2 _RSHSP-DM-WHY !
    _RSHSP-DM-A @ SHM.PROMPT-OFF @ _RSHSP-DM-B @ SHM.PROMPT-OFF @ <> IF 0 EXIT THEN
    _RSHSP-DM-A @ SHM.PROMPT-OFF @ ?DUP IF
        3 _RSHSP-DM-WHY !
        DUP _RSHSP-DM-UA @ U> OVER _RSHSP-DM-U @ U> OR IF DROP 0 EXIT THEN
        0 0 SHM.CAPACITY _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.ENTRY-LIMIT 0 SHM.USED _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.OWNER-ID 0 SHM.EPOCH _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.WIDTH 0 SHM.PROMPT-U _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.NOTICE-U SHM-HEADER-SIZE _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        SHM-HEADER-SIZE SWAP _RSHSP-DM-RANGE= 0= IF 0 EXIT THEN
        4 _RSHSP-DM-WHY !
        _RSHSP-D-NOTICES= EXIT
    THEN
    5 _RSHSP-DM-WHY !
    _RSHSP-DM-A @ SHM.STATUS-OFF @ _RSHSP-DM-B @ SHM.STATUS-OFF @ <> IF 0 EXIT THEN
    _RSHSP-DM-A @ SHM.STATUS-OFF @ ?DUP IF
        6 _RSHSP-DM-WHY !
        DUP _RSHSP-DM-UA @ U> OVER _RSHSP-DM-U @ U> OR IF DROP 0 EXIT THEN
        0 0 SHM.CAPACITY _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.ENTRY-LIMIT 0 SHM.USED _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.OWNER-ID 0 SHM.EPOCH _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        0 SHM.WIDTH 0 SHM.STATUS-U _RSHSP-DM-RANGE= 0= IF DROP 0 EXIT THEN
        SHM-HEADER-SIZE SWAP _RSHSP-DM-RANGE= EXIT
    THEN
    _RSHSP-DM-SAME? ;

\ Before a changed draw is built: only a draw whose shell model matches the
\ acknowledged one can become a DELTA.  This cheap check is advisory; the
\ preparation proves the complete shape.
: _RSHSP-PROBE-MODEL? ( -- flag )
    10 _RSHSP-DM-WHY !
    _RSHSP-ACTIVE-PART DUP 0= IF EXIT THEN
    DUP RSHSP-PART.MODEL @ OVER + SWAP RSHSP-PART.MODEL-U @
    SCR-DRAW-GENERATION@ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-SNAPSHOT-FOR@
    12 _RSHSP-DM-WHY !
    SHSN-S-OK <> IF 2DROP 2DROP 0 EXIT THEN
    _RSHSP-D-MODELS= ;
: _RSHSP-DELTA-PROBE ( -- status )
    _RSHSP-PROBE-MODEL? IF RTE-S-OK EXIT THEN
    1 _RSHSP-DIAG-PROBE-REFUSALS +!
    _RSHSP-DM-WHY @ 15 MIN CELLS _RSHSP-DIAG-PROBE-WHY + 1 SWAP +!
    RTE-S-UNAVAILABLE ;

: _RSHSP-D-ID ( item -- a ) _RSHSP-KIND @ RTE-FAMILY-GLYPH <> IF 16 + THEN ;
\ An identity in [P0, P0+N) becomes the one in the same place from A0.
: _RSHSP-D-MAP ( id p0 a0 n -- id' )
    _RSHSP-DM-N ! _RSHSP-DM-A0 ! _RSHSP-DM-P0 !
    DUP _RSHSP-DM-P0 @ - DUP _RSHSP-DM-N @ U< IF NIP _RSHSP-DM-A0 @ + ELSE DROP THEN ;
\ The first of N consecutive identities held by ITEMS, or 0.
: _RSHSP-D-FIRST ( items n -- first|0 )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER _RSHSP-D-ID @ _RSHSP-TEMP !
    0 ?DO
        DUP I _RSHSP-STRIDE @ * + _RSHSP-D-ID @ _RSHSP-TEMP @ I + <> IF
            DROP 0 UNLOOP EXIT
        THEN
    LOOP DROP _RSHSP-TEMP @ ;
\ One more than the largest identity any non-series item of BATCH holds.
: _RSHSP-D-NEXT-OBJECT ( batch -- next )
    0 _RSHSP-DX-MAX !
    DUP _RTE-FB.FAMILIES-A @ SWAP _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        DUP I RTE-FAMILY-ENTRY-SIZE * + _RSHSP-DX-E !
        _RSHSP-DX-E @ _RTE-FE.KIND @ RTE-FAMILY-SERIES <> IF
            _RSHSP-DX-E @ RTE-FAMILY-ITEMS@
                _RSHSP-DX-E @ _RTE-FE.KIND @ RTE-FAMILY-ITEM-SIZE / 0 ?DO
                DUP I _RSHSP-DX-E @ _RTE-FE.KIND @ RTE-FAMILY-ITEM-SIZE * +
                _RSHSP-DX-E @ _RTE-FE.KIND @ RTE-FAMILY-GLYPH <> IF 16 + THEN @
                _RSHSP-DX-MAX @ MAX _RSHSP-DX-MAX !
            LOOP DROP
        THEN
    LOOP DROP _RSHSP-DX-MAX @ 1 _RSHSP-ADD ;
\ One more than the identity of BATCH's last region, the largest: the modal
\ regions go last in the order of their identities, and a new one takes an
\ identity past every other.
: _RSHSP-D-NEXT-REGION ( batch -- next )
    _RTE-FB.CATALOG-A @ DUP _RTE-RC.REGIONS-A @ SWAP _RTE-RC.REGIONS-U @ +
    96 - _RTE-IR.ID @ 1 _RSHSP-ADD ;

\ The catalog names the same surface as the frame on screen's, and each of
\ its regions is that frame's region of the same identity, unchanged, but
\ for the modal regions of the applications' overlays, which may come and
\ go: the family emission defines and drops them.
VARIABLE _RSHSP-DR-TO
: _RSHSP-D-ROWS ( from to -- )
    _RSHSP-DR-TO !
    DUP _RTE-RC.REGIONS-A @ SWAP _RTE-RC.REGIONS-U @ 96 / 0 ?DO
        DUP _RTE-IR.ID @ _RSHSP-DR-TO @ RTE-REGION-CATALOG-FIND ?DUP IF
            96 2 PICK 96 COMPARE 0= _RSHSP-CHECK
        ELSE DUP _RSHSP-APP-MODAL? _RSHSP-CHECK THEN
        96 +
    LOOP DROP ;
: _RSHSP-D-CATALOG ( -- )
    _RSHSP-CATALOG @ 32 _RSHSP-DBATCH @ _RTE-FB.CATALOG-A @ 32 COMPARE 0= _RSHSP-CHECK
    _RSHSP-CATALOG @ _RSHSP-DBATCH @ _RTE-FB.CATALOG-A @ _RSHSP-D-ROWS
    _RSHSP-DBATCH @ _RTE-FB.CATALOG-A @ _RSHSP-CATALOG @ _RSHSP-D-ROWS ;

\ The shell's own controls, past the applications' (_RSHSP-D-APPS).  The
\ taskbar takes the acknowledged identities in place and must be otherwise
\ unchanged, since a DELTA cannot replace it; any other family keeps the
\ identities in place.
: _RSHSP-D-CONTROLS ( -- )
    _RSHSP-DN @ _RSHSP-DAN @ = _RSHSP-CHECK
    _RSHSP-DN @ 0= IF EXIT THEN
    \ Desk's prompt takes its acknowledged identity; its field may change.
    _RSHSP-PROMPT-N @ IF
        _RSHSP-DPE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @ _RSHSP-PROMPT-REGION @ = IF
            _RSHSP-DN @ 1 = _RSHSP-CHECK
            _RSHSP-DAI @ _RTE-CONTROL.KIND @ RTE-CONTROL-FIELD = _RSHSP-CHECK
            _RSHSP-DAI @ _RTE-CONTROL.ID @
                DUP _RSHSP-PROMPT-ID ! _RSHSP-DPI @ _RTE-CONTROL.ID !
            EXIT
        THEN
    THEN
    \ The notice takes its acknowledged identity and is unchanged, as the
    \ models are equal.
    _RSHSP-NOTICE-N @ IF
        _RSHSP-DPE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @ _RSHSP-NOTICE-REGION @ = IF
            _RSHSP-DN @ 1 = _RSHSP-CHECK
            _RSHSP-DAI @ _RTE-CONTROL.KIND @ RTE-CONTROL-DIALOG = _RSHSP-CHECK
            _RSHSP-DAI @ _RTE-CONTROL.ID @
                DUP _RSHSP-NOTICE-ID ! _RSHSP-DPI @ _RTE-CONTROL.ID !
            _RSHSP-DPI @ _RSHSP-DAI @ RTE-FAMILY-CONTROL RTE-FAMILY-ITEM-SAME?
                _RSHSP-CHECK EXIT
        THEN
    THEN
    _RSHSP-DPI @ _RTE-CONTROL.KIND @ _RTE-CONTROL-TASKBAR-KIND? 0= IF
        _RSHSP-DN @ 0 ?DO
            _RSHSP-DPI @ I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @
            _RSHSP-DAI @ I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @ = _RSHSP-CHECK
        LOOP EXIT
    THEN
    _RSHSP-DPI @ _RSHSP-DN @ _RSHSP-D-FIRST DUP _RSHSP-CHECK _RSHSP-DTASK-P0 !
    _RSHSP-DAI @ _RSHSP-DN @ _RSHSP-D-FIRST DUP _RSHSP-CHECK _RSHSP-DTASK-A0 !
    _RSHSP-DN @ _RSHSP-DTASK-N !
    _RSHSP-DN @ 0 ?DO
        _RSHSP-DPI @ I RTE-CONTROL-SIZE * + _RSHSP-ITEM !
        _RSHSP-ITEM @ _RTE-CONTROL.KIND @ _RTE-CONTROL-TASKBAR-KIND? _RSHSP-CHECK
        _RSHSP-DTASK-A0 @ I + _RSHSP-ITEM @ _RTE-CONTROL.ID !
        _RSHSP-ITEM @ _RTE-CONTROL.PARENT @
            _RSHSP-DTASK-P0 @ _RSHSP-DTASK-A0 @ _RSHSP-DTASK-N @ _RSHSP-D-MAP
            _RSHSP-ITEM @ _RTE-CONTROL.PARENT !
        _RSHSP-ITEM @ _RSHSP-DAI @ I RTE-CONTROL-SIZE * + RTE-FAMILY-CONTROL
            RTE-FAMILY-ITEM-SAME? _RSHSP-CHECK
    LOOP ;

\ Statics, instruments, series and panes take the identity in place, and a
\ status field or pane may be replaced.  The applications' items lie in the
\ pending bank, where the base producer gave them their acknowledged
\ identities, so for those the place is checked; the shell's own take
\ theirs.  Instruments and series are the bank's, which the base producer's
\ comparison found unchanged.
VARIABLE _RSHSP-DBANK
: _RSHSP-D-PLACE ( -- )
    _RSHSP-DN @ _RSHSP-DAN @ = _RSHSP-CHECK
    _RSHSP-DN @ 0= IF EXIT THEN
    _RSHSP-DPI @ _RSHSP-DN @ _RSHSP-D-FIRST DUP _RSHSP-CHECK _RSHSP-DP0 !
    _RSHSP-DAI @ _RSHSP-DN @ _RSHSP-D-FIRST DUP _RSHSP-CHECK _RSHSP-DA0 !
    _RSHSP-KIND @ RTE-FAMILY-SERIES = IF
        _RSHSP-DP0 @ _RSHSP-DSER-P0 ! _RSHSP-DA0 @ _RSHSP-DSER-A0 !
        _RSHSP-DN @ _RSHSP-DSER-N !
    THEN
    _RSHSP-KIND @ RTE-FAMILY-PANE = IF
        _RSHSP-DP0 @ _RSHSP-DPANE-P0 ! _RSHSP-DA0 @ _RSHSP-DPANE-A0 !
        _RSHSP-DN @ _RSHSP-DPANE-N !
    THEN
    _RSHSP-DN @ 0 ?DO
        _RSHSP-DPI @ I _RSHSP-STRIDE @ * + _RSHSP-ITEM !
        _RSHSP-DBANK @ IF
            _RSHSP-DA0 @ I + _RSHSP-ITEM @ _RSHSP-D-ID @ = _RSHSP-CHECK
        ELSE _RSHSP-DA0 @ I + _RSHSP-ITEM @ _RSHSP-D-ID ! THEN
        _RSHSP-KIND @ RTE-FAMILY-INSTRUMENT = IF
            _RSHSP-ITEM @ _RTE-INSTRUMENT.SERIES-ID @ DUP
                _RSHSP-DSER-P0 @ _RSHSP-DSER-A0 @ _RSHSP-DSER-N @ _RSHSP-D-MAP
                = _RSHSP-CHECK
        THEN
    LOOP ;

\ The canonical unused slot: one invisible cell with no text.
: _RSHSP-D-TOMBSTONE ( item -- )
    DUP RTE-GLYPH-RUN-PLAN-ITEM-SIZE 0 FILL
    1 OVER _RTE-LPI.HEIGHT ! 1 OVER _RTE-LPI.WIDTH !
    _RSHSP-PLAN @ _RTE-LP.REGION-ROWS @ OVER _RTE-LPI.ROOT-HEIGHT !
    _RSHSP-PLAN @ _RTE-LP.REGION-COLS @ SWAP _RTE-LPI.ROOT-WIDTH ! ;
\ A glyph family's runs stay where its build laid them and take the
\ acknowledged identities slot by slot.  Past its runs, in the room the
\ build left for as many as the frame on screen's family holds, each
\ acknowledged run it no longer has becomes a tombstone.
: _RSHSP-D-GLYPHS ( -- )
    _RSHSP-DN @ _RSHSP-DAN @ MAX _RSHSP-COUNT !
    _RSHSP-DPE @ _RTE-FE.PLAN-A @ _RSHSP-PLAN !
    _RSHSP-DPE @ _RTE-FE.REFS-A @ _RSHSP-OUT !
    _RSHSP-COUNT @ 0 ?DO
        _RSHSP-DPI @ I RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RSHSP-ITEM !
        _RSHSP-OUT @ I 16 * + _RSHSP-TEMP !
        I _RSHSP-DN @ U< IF
            I _RSHSP-DAN @ U< IF
                _RSHSP-DAI @ I RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RTE-LPI.OBJECT @
            ELSE
                _RSHSP-DNEXT @ DUP 1 _RSHSP-ADD _RSHSP-DNEXT !
            THEN _RSHSP-ITEM @ _RTE-LPI.OBJECT !
        ELSE
            _RSHSP-ITEM @ _RSHSP-D-TOMBSTONE
            _RSHSP-DAI @ I RTE-GLYPH-RUN-PLAN-ITEM-SIZE * + _RTE-LPI.OBJECT @
                _RSHSP-ITEM @ _RTE-LPI.OBJECT !
            _RSHSP-DPE @ _RTE-FE.BYTES-U @ _RSHSP-TEMP @ !
        THEN
    LOOP
    _RSHSP-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RSHSP-PLAN @ _RTE-LP.ITEMS-U !
    _RSHSP-COUNT @ 16 * _RSHSP-DPE @ _RTE-FE.REFS-U ! ;

\ The leading families of BATCH whose controls lie in BANK: the
\ applications' controls, in runs of the bank's controls by region.
VARIABLE _RSHSP-AF-LO VARIABLE _RSHSP-AF-HI
: _RSHSP-APP-FAMILIES ( batch bank -- n )
    _RTHP-PACKED@ OVER + _RSHSP-AF-HI ! _RSHSP-AF-LO !
    DUP _RTE-FB.FAMILIES-A @ SWAP _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE /
    0 SWAP 0 ?DO
        OVER I RTE-FAMILY-ENTRY-SIZE * +
        DUP _RTE-FE.KIND @ RTE-FAMILY-CONTROL <> IF DROP LEAVE THEN
        RTE-FAMILY-ITEMS@ DROP _RSHSP-AF-LO @ _RSHSP-AF-HI @ WITHIN 0= IF LEAVE THEN
        1+
    LOOP NIP ;

\ The applications' controls lead both batches, and the screen producer's
\ comparison is the one comparison of them: they carry the identities it
\ gave them.  With the plan it sealed for these banks, each control it
\ defines lies at or past the producer's object frontier and every other
\ below it, and the pending bank holds the controls on screen less those
\ the plan drops and plus those it defines.  New runs then take identities
\ above the controls defined.  Without a plan both batches hold the same
\ runs of the same controls in place.
VARIABLE _RSHSP-DKP VARIABLE _RSHSP-DKA
VARIABLE _RSHSP-DA-PLAN VARIABLE _RSHSP-DA-N VARIABLE _RSHSP-DA-K
VARIABLE _RSHSP-DA-DEFINES VARIABLE _RSHSP-DA-MAX
: _RSHSP-D-APP-PLACES ( -- )
    0 _RSHSP-DA-K ! 0 _RSHSP-DA-DEFINES ! 0 _RSHSP-DA-MAX !
    _RSHSP-P @ _RTHP.TARGET-PENDING @
        DUP _RTHP-PACK-CONTROLS-A SWAP _RTHP-TB.CONTROL-COUNT @ 0 ?DO
        0 _RSHSP-DA-K @ _RSHSP-DA-N @ U< IF
            _RSHSP-DA-PLAN @ _RSHSP-DA-K @ 8 * + @ DUP 2/ I = IF
                1 AND 0<> NIP 1 _RSHSP-DA-K +!
            ELSE DROP THEN
        THEN
        DUP IF 1 _RSHSP-DA-DEFINES +! THEN
        OVER I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @
            DUP _RSHSP-DA-MAX @ MAX _RSHSP-DA-MAX !
            _RSHSP-P @ _RTHP.NEXT-OBJECT @ U< 0= = _RSHSP-CHECK
    LOOP DROP
    _RSHSP-DA-K @ _RSHSP-DA-N @ = _RSHSP-CHECK
    _RSHSP-P @ _RTHP.TARGET-ACTIVE @ _RTHP-TB.CONTROL-COUNT @
        _RSHSP-DA-DEFINES @ +
        _RSHSP-P @ _RTHP-DELTA-PLAN-DROPS@ _RSHSP-CHECK NIP -
    _RSHSP-P @ _RTHP.TARGET-PENDING @ _RTHP-TB.CONTROL-COUNT @ = _RSHSP-CHECK
    _RSHSP-DA-DEFINES @ IF
        _RSHSP-DA-MAX @ 1 _RSHSP-ADD _RSHSP-DNEXT @ MAX _RSHSP-DNEXT !
    THEN ;
: _RSHSP-D-APPS ( -- )
    _RSHSP-P @ _RTHP-DELTA-PLAN-CONTROLS@ IF
        _RSHSP-DA-N ! _RSHSP-DA-PLAN ! _RSHSP-D-APP-PLACES EXIT
    THEN 2DROP
    _RSHSP-DKP @ _RSHSP-DKA @ = _RSHSP-CHECK
    _RSHSP-DKP @ 0 ?DO
        _RSHSP-FAMILIES @ I RTE-FAMILY-ENTRY-SIZE * + DUP _RSHSP-DPE !
            RTE-FAMILY-ITEMS@ RTE-CONTROL-SIZE /
        _RSHSP-DBATCH @ _RTE-FB.FAMILIES-A @ I RTE-FAMILY-ENTRY-SIZE * +
            DUP _RSHSP-DAE ! RTE-FAMILY-ITEMS@ RTE-CONTROL-SIZE /
        ROT OVER = _RSHSP-CHECK
        _RSHSP-DPE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @
            _RSHSP-DAE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @ = _RSHSP-CHECK
        0 ?DO
            OVER I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @
            OVER I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @ = _RSHSP-CHECK
        LOOP 2DROP
    LOOP ;

: _RSHSP-D-REGION? ( -- flag )
    _RSHSP-KIND @ RTE-FAMILY-SERIES = IF -1 EXIT THEN
    _RSHSP-KIND @ RTE-FAMILY-INSTRUMENT = IF
        _RSHSP-DPE @ RTE-FAMILY-REGIONS@ _RSHSP-DAE @ RTE-FAMILY-REGIONS@ COMPARE 0= EXIT
    THEN
    _RSHSP-DPE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @
    _RSHSP-DAE @ _RTE-FE.PLAN-A @ _RTE-CP.REGION-ID @ = ;
\ The applications' families lead both batches (_RSHSP-D-APPS), and as many
\ other families follow in each, which pair in place.
: _RSHSP-D-FAMILIES ( -- )
    _RSHSP-BATCH @ _RSHSP-P @ _RTHP.TARGET-PENDING @ _RSHSP-APP-FAMILIES _RSHSP-DKP !
    _RSHSP-DBATCH @ _RSHSP-P @ _RTHP.TARGET-ACTIVE @ _RSHSP-APP-FAMILIES _RSHSP-DKA !
    _RSHSP-FAMILY-N @ _RSHSP-DKP @ -
        _RSHSP-DBATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE /
        _RSHSP-DKA @ - = _RSHSP-CHECK
    3 _RSHSP-DSTAGE ! _RSHSP-D-APPS
    _RSHSP-FAMILY-N @ _RSHSP-DKP @ - 0 ?DO
        I _RSHSP-DKP @ + DUP _RSHSP-DIAG-FAMILY ! 2 _RSHSP-DSTAGE !
        RTE-FAMILY-ENTRY-SIZE * _RSHSP-FAMILIES @ + _RSHSP-DPE !
        _RSHSP-DBATCH @ _RTE-FB.FAMILIES-A @
            I _RSHSP-DKA @ + RTE-FAMILY-ENTRY-SIZE * + _RSHSP-DAE !
        _RSHSP-DPE @ _RTE-FE.KIND @ DUP _RSHSP-KIND !
            _RSHSP-DAE @ _RTE-FE.KIND @ = _RSHSP-CHECK
        _RSHSP-D-REGION? _RSHSP-CHECK
        _RSHSP-KIND @ RTE-FAMILY-ITEM-SIZE _RSHSP-STRIDE !
        _RSHSP-DPE @ RTE-FAMILY-ITEMS@ _RSHSP-STRIDE @ / _RSHSP-DN ! _RSHSP-DPI !
        _RSHSP-DPI @ _RSHSP-P @ _RTHP.TARGET-PENDING @ _RTHP-PACKED@ OVER + WITHIN
            _RSHSP-DBANK !
        _RSHSP-DAE @ RTE-FAMILY-ITEMS@ _RSHSP-STRIDE @ / _RSHSP-DAN ! _RSHSP-DAI !
        _RSHSP-KIND @ RTE-FAMILY-CONTROL = IF 3 _RSHSP-DSTAGE ! _RSHSP-D-CONTROLS ELSE
        _RSHSP-KIND @ RTE-FAMILY-GLYPH = IF 5 _RSHSP-DSTAGE ! _RSHSP-D-GLYPHS ELSE
            4 _RSHSP-DSTAGE ! _RSHSP-D-PLACE THEN THEN
    LOOP ;

\ Taskbar correlations and pane memberships name the identities just mapped.
: _RSHSP-D-METADATA ( -- )
    _RSHSP-RESULT @ RSHPL-RESULT.CORRELATIONS @ 0 ?DO
        _RSHSP-CORR @ I RSHPL-CORRELATION-SIZE * + RSHPL-CORRELATION.ID DUP @
        _RSHSP-DTASK-P0 @ _RSHSP-DTASK-A0 @ _RSHSP-DTASK-N @ _RSHSP-D-MAP SWAP !
    LOOP
    _RSHSP-MAP-U @ RSHMM-ENTRY-SIZE / 0 ?DO
        _RSHSP-MAP @ I RSHMM-ENTRY-SIZE * + RSHMM.PANE-ID DUP @
        _RSHSP-DPANE-P0 @ _RSHSP-DPANE-A0 @ _RSHSP-DPANE-N @ _RSHSP-D-MAP SWAP !
    LOOP ;

: _RSHSP-BUILD-DELTA ( -- )
    _RSHSP-ACTIVE-PART DUP RSHSP-PART.BATCH @ + _RSHSP-DBATCH !
    \ A modal region new to the frame takes an identity past every region
    \ published, or consumed by an acknowledged hidden START.
    _RSHSP-ACTIVE-PART RSHSP-PART.NEXT-REGION @
        _RSHSP-P @ _RTHP.NEXT-REGION @ MAX _RSHSP-DMODAL-NEXT !
    7 _RSHSP-DSTAGE ! 0 _RSHSP-DIAG-FAMILY !
    \ A DELTA copies the runs of rows no draw touched, except in safe mode.
    CHK-SAFE? 0= _RSHSP-REUSE ! _RSHSP-SOURCE-TARGET _RSHSP-BUILD-BATCH
    0 _RSHSP-REUSE !
    0 _RSHSP-DTASK-N ! 0 _RSHSP-DPANE-N ! 0 _RSHSP-DSER-N !
    \ New runs take identities above every one published or consumed by an
    \ acknowledged hidden START, which the producer's frontier covers.
    _RSHSP-P @ _RTHP.NEXT-OBJECT @
    _RSHSP-ACTIVE-PART RSHSP-PART.NEXT-OBJECT @ MAX _RSHSP-DNEXT !
    1 _RSHSP-DSTAGE ! _RSHSP-D-CATALOG _RSHSP-D-FAMILIES _RSHSP-D-METADATA
    6 _RSHSP-DSTAGE !
    \ The part's frontiers are those of what it holds; publication raises
    \ the producer's to them and never lowers it, so the identity of a
    \ region or run that went stays used.
    _RSHSP-BATCH @ DUP _RSHSP-D-NEXT-REGION _RSHSP-NEXT-REGION !
    _RSHSP-D-NEXT-OBJECT _RSHSP-NEXT-OBJECT !
    _RSHSP-FINISH ;
: _RSHSP-DELTA-PREPARE ( -- status )
    0 _RSHSP-DSTAGE !
    _RSHSP-DELTA-BASE? IF _RSHSP-ACTIVE-INTACT? ELSE 0 THEN
    IF ['] _RSHSP-BUILD-DELTA _RSHSP-STAGE
    ELSE _RSHSP-P @ _RTHP-XBLOCK-DROP RTE-S-UNAVAILABLE THEN
    DUP RTE-S-OK = IF 1 _RSHSP-DIAG-PREPARED +! EXIT THEN
    1 _RSHSP-DIAG-REFUSALS +! DUP _RSHSP-DIAG-STATUS !
    _RSHSP-DSTAGE @ _RSHSP-DIAG-STAGE !
    _RSHSP-DSTAGE @ DUP 7 = IF DROP 112 _RSHSP-PSTAGE @ 15 MIN + ELSE
        DUP 2 6 WITHIN IF 16 * _RSHSP-KIND @ 15 MIN + ELSE 16 * THEN
    THEN 127 MIN CELLS _RSHSP-DIAG-DELTA-WHY + 1 SWAP +! ;
\ What the screen producer's comparison found, which the emission takes
\ rather than comparing those items again: the applications' controls that
\ came or changed, from the plan it sealed for the banks now pending and on
\ screen, those that went, and their instruments and series, which a DELTA
\ keeps unchanged.  The shell's own items and the applications' statics
\ are compared there.  The applications' families of controls take the
\ bank's records in order, so the plan's places, which ascend, fall to them
\ in turn, and once every family has been asked the whole plan has been
\ used.  Those families are the emitter's keyed ones, paired by identity,
\ since controls may come and go.  The drops' identities and then a
\ family's places, as its indexes, lie in the scratch block, which nothing
\ reads once the part is frozen; the build that froze it took a family
\ entry for each application control there, more than an index takes.
VARIABLE _RSHSP-K-PLAN VARIABLE _RSHSP-K-LEFT VARIABLE _RSHSP-K-LIST
VARIABLE _RSHSP-K-FIRST VARIABLE _RSHSP-K-END
VARIABLE _RSHSP-K-A VARIABLE _RSHSP-K-U
\ The scratch block holds the identities of the controls the plan drops,
\ then, OFFSET bytes in, the list of the family asked.
VARIABLE _RSHSP-K-OFFSET VARIABLE _RSHSP-K-DEFINE
\ The plan's controls in the bank's places FIRST to END, as indexes from
\ FIRST, doubled, with the low bit set for a control to define.  None lies
\ before FIRST, past the families already asked.
: _RSHSP-K-CONTROLS ( -- list-a n )
    _RSHSP-P @ _RTHP.XSCRATCH-A @ _RSHSP-K-OFFSET @ + DUP _RSHSP-K-LIST ! 0
    BEGIN
        _RSHSP-K-LEFT @ IF _RSHSP-K-PLAN @ @ 2/ _RSHSP-K-END @ U< ELSE 0 THEN
    WHILE
        _RSHSP-K-PLAN @ @ DUP 1 AND _RSHSP-K-DEFINE !
        2/ DUP _RSHSP-K-FIRST @ U< 0= _RSHSP-CHECK _RSHSP-K-FIRST @ -
            2* _RSHSP-K-DEFINE @ OR
        OVER 1+ 8 * _RSHSP-K-OFFSET @ +
            _RSHSP-P @ _RTHP.XSCRATCH-U @ U> 0= _RSHSP-CHECK
        OVER 8 * _RSHSP-K-LIST @ + ! 1+
        8 _RSHSP-K-PLAN +! -1 _RSHSP-K-LEFT +!
    REPEAT ;
: _RSHSP-KNOWN ( entry -- list-a n known? )
    DUP RTE-FAMILY-ITEMS@ _RSHSP-K-U ! _RSHSP-K-A !
    _RSHSP-K-A @ _RSHSP-P @ _RTHP.TARGET-PENDING @ _RTHP-PACKED@ OVER + WITHIN
        0= IF DROP 0 0 0 EXIT THEN
    _RTE-FE.KIND @
    DUP RTE-FAMILY-INSTRUMENT = OVER RTE-FAMILY-SERIES = OR IF DROP 0 0 -1 EXIT THEN
    RTE-FAMILY-CONTROL <> IF 0 0 0 EXIT THEN
    _RSHSP-K-A @ _RSHSP-P @ _RTHP.TARGET-PENDING @ _RTHP-PACK-CONTROLS-A -
        RTE-CONTROL-SIZE / DUP _RSHSP-K-FIRST !
    _RSHSP-K-U @ RTE-CONTROL-SIZE / + _RSHSP-K-END !
    _RSHSP-K-CONTROLS -1 ;
\ With a plan sealed for these banks, the emitter's keyed families are the
\ applications' controls of both batches, and the identities of the
\ controls the plan drops are written at the start of the scratch block.
\ False when the block cannot hold them.
: _RSHSP-K-KEYED ( pending-batch active-batch -- flag )
    _RSHSP-P @ _RTHP.TARGET-ACTIVE @ _RSHSP-APP-FAMILIES >R
    _RSHSP-P @ _RTHP.TARGET-PENDING @ _RSHSP-APP-FAMILIES R>
    _RSHSP-P @ _RTHP-DELTA-PLAN-DROPS@ 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP 8 * DUP _RSHSP-K-OFFSET !
        _RSHSP-P @ _RTHP.XSCRATCH-U @ U> IF 2DROP 2DROP 0 EXIT THEN
    _RSHSP-P @ _RTHP.XSCRATCH-A @ SWAP 0 ?DO
        OVER I 8 * + @
        DUP _RSHSP-P @ _RTHP.TARGET-ACTIVE @ _RTHP-TB.CONTROL-COUNT @ U< 0= IF
            DROP 2DROP 2DROP 0 UNLOOP EXIT
        THEN
        RTE-CONTROL-SIZE * _RSHSP-P @ _RTHP.TARGET-ACTIVE @ _RTHP-PACK-CONTROLS-A +
            _RTE-CONTROL.ID @
        OVER I 8 * + !
    LOOP
    NIP _RSHSP-K-OFFSET @ 8 / _RTE-FAMILY-DELTA-KEYED! -1 ;
\ Inside an open retained DELTA, send what changed since the frame on
\ screen.  Both parts were checked in full when they were frozen, and the
\ acknowledged one again, with every-frame checks on, when the DELTA was
\ prepared.  Without a plan sealed for these banks every item is compared.
: _RSHSP-DELTA-EMIT ( -- status )
    _RSHSP-PENDING-PART DUP 0= IF DROP RTE-S-UNAVAILABLE EXIT THEN
    _RSHSP-DELTA-BASE? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP RSHSP-PART.BATCH @ +
    _RSHSP-ACTIVE-PART DUP RSHSP-PART.BATCH @ +
    _RSHSP-S @ _RSHSP.SHELL @
    _RSHSP-P @ _RTHP-DELTA-PLAN-CONTROLS@ IF
        _RSHSP-K-LEFT ! _RSHSP-K-PLAN !
        2 PICK 2 PICK _RSHSP-K-KEYED 0= IF 2DROP DROP RTE-S-INVALID EXIT THEN
        ['] _RSHSP-KNOWN
    ELSE 2DROP 0 _RSHSP-K-LEFT ! 0 _RSHSP-K-OFFSET ! 0 THEN
    FSHD? IF _RSHSP-P @ _RTHP.SOURCE-DRAW @ FSHD-DRAW ! THEN
    _RTE-FAMILY-BATCH-DELTA-EMIT-PROVED
    \ Every control the plan found changed lies in a family and was replaced.
    DUP RTE-S-OK = _RSHSP-K-LEFT @ 0<> AND IF DROP RTE-S-INVALID THEN ;
\ Each dispatch checks that the sidecar and its producer are the records
\ they say they are.  With every-frame checks on it also checks the
\ sidecar's header and proves its storage apart from the records it names,
\ the engine's storage, the source's live storage and RUHA's banks, and a
\ failure names the shell producer's records (check-mode.f).  Normal mode
\ skips these: RSHSP-INIT proved the producer's blocks apart, and the
\ scratch and extension blocks that grow come from Desk's memory source,
\ whose live blocks never overlap.
: _RSHSP-DISPATCH ( event producer sidecar -- rte-status )
    DUP _RSHSP-NAMED? 0= IF DROP 2DROP RTE-S-INVALID EXIT THEN
    CHK-EVERY-FRAME? IF
        DUP _RSHSP-HEADER? _RSHSP-RECORDS-DAMAGED CHK-NAME
            0= IF DROP 2DROP RTE-S-INVALID EXIT THEN
        2 PICK RTHPX-PREPARE = 3 PICK RTHPX-DELTA-PREPARE = OR
            3 PICK RTHPX-PLAN = OR _RSHSP-LIVE-PROOF !
        DUP _RSHSP-AUTHORITY? _RSHSP-RECORDS-DAMAGED CHK-NAME
            0= IF DROP 2DROP RTE-S-INVALID EXIT THEN
    ELSE
        DUP _RSHSP-BIND
    THEN
    DROP _RSHSP-P @ <> IF DROP RTE-S-INVALID EXIT THEN
    _RSHSP-S @ _RSHSP.EXTENSION _RSHSP-P @ _RTHP.EXTENSION @ <> IF DROP RTE-S-INVALID EXIT THEN
    DUP RTHPX-PLAN = IF DROP _RSHSP-COUNT-CONTROLS EXIT THEN
    DUP RTHPX-PREPARE = IF DROP _RSHSP-PREPARE EXIT THEN
    DUP RTHPX-DELTA-PROBE = IF DROP _RSHSP-DELTA-PROBE EXIT THEN
    DUP RTHPX-DELTA-PREPARE = IF DROP _RSHSP-DELTA-PREPARE EXIT THEN
    DUP RTHPX-DELTA-EMIT = IF DROP _RSHSP-DELTA-EMIT EXIT THEN
    DUP RTHPX-EMIT = IF DROP
        _RSHSP-PENDING-PART DUP 0= IF DROP RTE-S-UNAVAILABLE EXIT THEN
        DUP RSHSP-PART.BATCH @ + _RSHSP-S @ _RSHSP.SHELL @
            RTE-FAMILY-BATCH-EMIT EXIT THEN
    \ The shell's part is the pending bank's own, so nothing is left to
    \ pair with it before it is published, or to drop when the bank drops
    \ it or retires.
    DUP RTHPX-PUBLISH-CHECK = IF DROP RTE-S-OK EXIT THEN
    DUP RTHPX-START-ACK = IF DROP _RSHSP-START-ACK EXIT THEN
    DUP RTHPX-PUBLISH = IF DROP _RSHSP-PUBLISH RTE-S-OK EXIT THEN
    DUP RTHPX-ABORT = IF DROP RTE-S-OK EXIT THEN
    DUP RTHPX-RETIRE = IF DROP RTE-S-OK EXIT THEN
    RTHPX-CURRENT = IF _RSHSP-CURRENT? IF RTE-S-OK ELSE RTE-S-UNAVAILABLE THEN EXIT THEN
    RTE-S-INVALID ;

: RSHSP-INIT
\ source shell-facade producer sidecar -- status
    DUP RSHSP-SIZE _RSHSP-SPAN? 0= IF _RSHSP-4DROP RTE-S-INVALID EXIT THEN
    OVER RTHP-SIZE _RSHSP-SPAN? 0= IF _RSHSP-4DROP RTE-S-INVALID EXIT THEN
    2 PICK RTE-SHELL-FACADE-SIZE _RSHSP-SPAN? 0= IF _RSHSP-4DROP RTE-S-INVALID EXIT THEN
    3 PICK SHSN-SIZE _RSHSP-SPAN? 0= IF _RSHSP-4DROP RTE-S-INVALID EXIT THEN
    _RSHSP-S ! _RSHSP-P ! _RSHSP-ISHELL ! _RSHSP-ISOURCE !
    _RSHSP-P @ RTHP-VALID? 0= IF RTE-S-INVALID EXIT THEN
    _RSHSP-P @ _RTHP.PHASE @ _RTHP-PH-WAIT <> IF RTE-S-UNAVAILABLE EXIT THEN
    _RSHSP-P @ _RTHP.EXTENSION @ IF RTE-S-UNAVAILABLE EXIT THEN
    _RSHSP-ISHELL @ RTE-SHELL-VALID? 0= IF RTE-S-INVALID EXIT THEN
    _RSHSP-ISHELL @ _RTE-SH.BASE @ _RSHSP-P @ _RTHP.FACADE @ <> IF RTE-S-INVALID EXIT THEN
    _RSHSP-ISOURCE @ SHSN-VALID? 0= IF RTE-S-INVALID EXIT THEN
    _RSHSP-S @ RSHSP-SIZE 0 _RSHSP-SPAN!
    _RSHSP-BLOCK-SPANS? 0= IF RTE-S-INVALID EXIT THEN
    -1 _RSHSP-LIVE-PROOF ! _RSHSP-SPANS? 0= IF RTE-S-INVALID EXIT THEN
    _RSHSP-S @ RSHSP-SIZE 0 FILL
    _RSHSP-MAGIC _RSHSP-S @ _RSHSP.MAGIC ! RSHSP-SIZE _RSHSP-S @ _RSHSP.SIZE !
    _RSHSP-S @ DUP _RSHSP.SELF !
    _RSHSP-P @ _RSHSP-S @ _RSHSP.PRODUCER !
    _RSHSP-ISOURCE @ _RSHSP-S @ _RSHSP.SOURCE !
    _RSHSP-ISHELL @ _RSHSP-S @ _RSHSP.SHELL !
    _RSHSP-S @ _RSHSP.EXTENSION DUP _RSHSP-OUT !
    _RTHP-EXTENSION-MAGIC OVER RTHPX.MAGIC ! RTHP-EXTENSION-SIZE OVER RTHPX.SIZE !
    DUP DUP RTHPX.SELF !
    _RSHSP-S @ OVER RTHPX.CONTEXT ! ['] _RSHSP-DISPATCH SWAP RTHPX.DISPATCH !
    RTE-S-OK ;
\ RSHSP-FINI ( sidecar -- )
\   Clear the shell producer.  Call it once it is uninstalled and nothing
\   will dispatch to it.  It owns no storage: the screen producer keeps the
\   parts it was given, in its own extension blocks, and its scratch block.
: RSHSP-FINI ( sidecar -- ) RSHSP-SIZE 0 FILL ;

: RSHSP-INSTALL ( sidecar -- rte-status )
    DUP RSHSP-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN
    DUP _RSHSP.EXTENSION SWAP _RSHSP.PRODUCER @ RTHP-EXTENSION-INSTALL
        SCB-S-OK = IF RTE-S-OK ELSE RTE-S-UNAVAILABLE THEN ;

\ Caller has revoked the producer/input callbacks and drained/stopped the
\ transport (the Desk APTAS-UNINSTALL boundary). No wire authority is changed.
: RSHSP-UNINSTALL-AFTER-STOP ( sidecar -- rte-status )
    DUP RSHSP-VALID? 0= IF DROP RTE-S-INVALID EXIT THEN DROP
    _RSHSP-P @ _RTHP.FACADE @ RTE-UPDATE-STATE@
        RTE-S-OK <> IF DROP RTE-S-UNAVAILABLE EXIT THEN
    RTE-UPDATE-IDLE <> IF RTE-S-WOULD-BLOCK EXIT THEN
    _RSHSP-P @ _RTHP.EXTENSION @ DUP IF
        _RSHSP-S @ _RSHSP.EXTENSION <> IF RTE-S-UNAVAILABLE EXIT THEN
        0 _RSHSP-P @ _RTHP.EXTENSION !
    ELSE DROP THEN
    RTE-S-OK ;

VARIABLE _RSHSP-INPUT-OWNER VARIABLE _RSHSP-INPUT-GEN VARIABLE _RSHSP-INPUT-ID
VARIABLE _RSHSP-INPUT-INTENT VARIABLE _RSHSP-INPUT-CONTROL VARIABLE _RSHSP-INPUT-CORR
VARIABLE _RSHSP-INPUT-MODEL VARIABLE _RSHSP-INPUT-ENTRY VARIABLE _RSHSP-INPUT-MATCHES
VARIABLE _RSHSP-INPUT-BATCH
: _RSHSP-INPUT-NONE ( -- row col revision false ) 0 0 0 0 ;
\ A click the terminal sent from the frame on screen is read against the
\ shell as the screen's last completed draw left it.  With the frame's part
\ of the shell's in _RSHSP-PART: the shell's model for that draw, when the
\ producer's owner sent the frame and no paint is open.
: _RSHSP-LIVE-MODEL ( -- model bytes found? )
    _RSHSP-ACTIVE-BANK DUP _RSHSP-PART-OF _RSHSP-PART !
    DUP _RTHP-TB.OWNER @ _RSHSP-P @ _RTHP.OWNER @ <>
    SWAP _RTHP-TB.GENERATION @ _RSHSP-P @ _RTHP.OWNER-GEN @ <> OR IF 0 0 0 EXIT THEN
    SCR-DRAW-GENERATION@ _RSHSP-S @ _RSHSP.SOURCE @ SHSN-SNAPSHOT-FOR@
    SHSN-S-OK = ;
\ The part's own copy of the shell's model, as the frame showed it.
: _RSHSP-PART-MODEL ( -- model bytes )
    _RSHSP-PART @ DUP RSHSP-PART.MODEL @ + _RSHSP-PART @ RSHSP-PART.MODEL-U @ ;
\ A click on the shell's own chrome, a task, a launcher or Desk's prompt,
\ routes through the shell's part of the frame on screen while the part
\ still shows the shell: the shell's model for the screen's last completed
\ draw is the part's apart from the epoch every paint advances.  A paint
\ since the frame that changed nothing the shell shows leaves these clicks
\ routing; while a paint is open, or once one has changed what the shell
\ shows, none routes until the terminal has the frame that shows it.  A
\ frame with no part of the shell's routes as far as the shell can tell.
: _RSHSP-ROUTES? ( -- flag )
    _RSHSP-ACTIVE-PART 0= IF -1 EXIT THEN
    _RSHSP-LIVE-MODEL 0= IF 2DROP 0 EXIT THEN
    _RSHSP-PART-MODEL _RSHSP-SAME-SHELL? ;

\ Two shell models lay out the applications' panes alike: as wide, as high
\ and as blocked, under the same owner, with the same panes in the same
\ order, each with the same key at the same place for the same instance,
\ and alike in whether it is minimized, disabled or an overlay.  Their
\ tasks, launchers, notices, prompts, status and selection may differ.
SHM-F-MINIMIZED SHM-F-DISABLED OR SHM-F-OVERLAY OR CONSTANT _RSHSP-PANE-FLAGS
\ An entry's bytes from its row through its identity.
0 SHME.ACTION 0 SHME.ROW - CONSTANT _RSHSP-PANE-BYTES
VARIABLE _RSHSP-PL-A VARIABLE _RSHSP-PL-B VARIABLE _RSHSP-PL-I VARIABLE _RSHSP-PL-J
\ The index of MODEL's first pane at INDEX or after it, or its count.
: _RSHSP-PANE-FROM ( index model -- index' )
    >R
    BEGIN DUP R@ SHM.COUNT @ < WHILE
        DUP R@ SHM-ENTRY SHME.KIND @ SHM-K-PANE = IF R> DROP EXIT THEN
        1+
    REPEAT R> DROP ;
: _RSHSP-PANE= ( entry-a entry-b -- flag )
    OVER SHME.KEY @ OVER SHME.KEY @ <> IF 2DROP 0 EXIT THEN
    OVER SHME.FLAGS @ _RSHSP-PANE-FLAGS AND
        OVER SHME.FLAGS @ _RSHSP-PANE-FLAGS AND <> IF 2DROP 0 EXIT THEN
    SHME.ROW _RSHSP-PANE-BYTES ROT SHME.ROW _RSHSP-PANE-BYTES COMPARE 0= ;
: _RSHSP-PANES-ALIKE? ( model-a model-b -- flag )
    _RSHSP-PL-B ! _RSHSP-PL-A !
    _RSHSP-PL-A @ SHM.OWNER-ID 2 CELLS _RSHSP-PL-B @ SHM.OWNER-ID 2 CELLS
        COMPARE IF 0 EXIT THEN
    _RSHSP-PL-A @ SHM.WIDTH 3 CELLS _RSHSP-PL-B @ SHM.WIDTH 3 CELLS
        COMPARE IF 0 EXIT THEN
    0 _RSHSP-PL-I ! 0 _RSHSP-PL-J !
    BEGIN
        _RSHSP-PL-I @ _RSHSP-PL-A @ _RSHSP-PANE-FROM _RSHSP-PL-I !
        _RSHSP-PL-J @ _RSHSP-PL-B @ _RSHSP-PANE-FROM _RSHSP-PL-J !
        _RSHSP-PL-I @ _RSHSP-PL-A @ SHM.COUNT @ <
        _RSHSP-PL-J @ _RSHSP-PL-B @ SHM.COUNT @ <
        2DUP <> IF 2DROP 0 EXIT THEN AND
    WHILE
        _RSHSP-PL-I @ _RSHSP-PL-A @ SHM-ENTRY
        _RSHSP-PL-J @ _RSHSP-PL-B @ SHM-ENTRY _RSHSP-PANE= 0= IF 0 EXIT THEN
        1 _RSHSP-PL-I +! 1 _RSHSP-PL-J +!
    REPEAT -1 ;
\ A click on an application's control routes through the shell's part of
\ the frame on screen while the panes the part laid out still stand: the
\ shell's model for the screen's last completed draw lays out the panes as
\ the part's does.  A notice that came or went, Desk's status or prompt, or
\ another task selected moves no pane, so the click still reaches the
\ application whose control it names, as through a frame with no part of
\ the shell's; the application then reads it against its own state.  While
\ a paint is open, or once one has moved, added or removed a pane, none
\ routes until the terminal has the frame that shows it.
: _RSHSP-STANDS? ( -- flag )
    _RSHSP-ACTIVE-PART 0= IF -1 EXIT THEN
    _RSHSP-LIVE-MODEL 0= IF 2DROP 0 EXIT THEN
    DROP _RSHSP-PART-MODEL DROP _RSHSP-PANES-ALIKE? ;
\ The control a click names, in the batch of the part it is routed
\ through: the acknowledged one, whose panes _RSHSP-STANDS? found still
\ standing.
: _RSHSP-CONTROL-FIND ( -- item|0 )
    0 _RSHSP-INPUT-MATCHES ! 0 _RSHSP-INPUT-CONTROL !
    _RSHSP-PART @ DUP RSHSP-PART.BATCH @ + _RSHSP-INPUT-BATCH !
    _RSHSP-INPUT-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        _RSHSP-INPUT-BATCH @ _RTE-FB.FAMILIES-A @ I RTE-FAMILY-ENTRY-SIZE * +
        DUP _RTE-FE.KIND @ RTE-FAMILY-CONTROL = IF
            RTE-FAMILY-ITEMS@ RTE-CONTROL-SIZE / 0 ?DO
                DUP I RTE-CONTROL-SIZE * + DUP _RTE-CONTROL.ID @ _RSHSP-INPUT-ID @ = IF
                    _RSHSP-INPUT-CONTROL ! 1 _RSHSP-INPUT-MATCHES +! ELSE DROP THEN
            LOOP DROP
        ELSE DROP THEN
    LOOP
    _RSHSP-INPUT-MATCHES @ 1 = IF _RSHSP-INPUT-CONTROL @ ELSE 0 THEN ;
: _RSHSP-CORRELATION-FIND ( -- correlation|0 )
    0 _RSHSP-INPUT-MATCHES ! 0 _RSHSP-INPUT-CORR !
    _RSHSP-PART @ RSHSP-PART.CORRELATIONS-U @ RSHPL-CORRELATION-SIZE / 0 ?DO
        _RSHSP-PART @ DUP RSHSP-PART.CORRELATIONS @ + I RSHPL-CORRELATION-SIZE * +
        DUP RSHPL-CORRELATION.ID @ _RSHSP-INPUT-ID @ = IF
            _RSHSP-INPUT-CORR ! 1 _RSHSP-INPUT-MATCHES +! ELSE DROP THEN
    LOOP
    _RSHSP-INPUT-MATCHES @ 1 = IF _RSHSP-INPUT-CORR @ ELSE 0 THEN ;
\ Desk's prompt takes positions in its value, at the first cell of its
\ value slot, against its field's revision.
: _RSHSP-PROMPT-TARGET ( -- row col revision found? )
    _RSHSP-INPUT-INTENT @ DUP RTE-INTENT-PLACE <> SWAP RTE-INTENT-EXTEND <> AND IF
        _RSHSP-INPUT-NONE EXIT
    THEN
    _RSHSP-PART @ DUP RSHSP-PART.MODEL @ + DUP SHM-PROMPT@ 0= IF
        2DROP _RSHSP-INPUT-NONE EXIT
    THEN
    SWAP SHM.HEIGHT @ OVER UFLD-HEIGHT@ - OVER UFLD-VALUE-ROW@ +
    OVER UFLD-VALUE-COLUMN@ ROT UFLD-REVISION@ -1 ;
VARIABLE _RSHSP-INPUT-ROOT VARIABLE _RSHSP-INPUT-CHILD VARIABLE _RSHSP-INPUT-SAVED-ID
: _RSHSP-TARGET-GEOMETRY? ( -- flag )
    _RSHSP-INPUT-CONTROL @ _RSHSP-INPUT-CHILD !
    _RSHSP-INPUT-ID @ _RSHSP-INPUT-SAVED-ID !
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.PARENT @ _RSHSP-INPUT-ID !
    _RSHSP-CONTROL-FIND _RSHSP-INPUT-ROOT !
    _RSHSP-INPUT-SAVED-ID @ _RSHSP-INPUT-ID !
    _RSHSP-INPUT-CHILD @ _RSHSP-INPUT-CONTROL !
    _RSHSP-INPUT-ROOT @ 0= IF 0 EXIT THEN
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.KIND @ RTE-CONTROL-TASKBAR <>
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.PARENT @ 0<> OR
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.REGION @ _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.REGION @ <> OR IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.KIND @ SHM-K-TASK = IF RTE-CONTROL-TASK ELSE RTE-CONTROL-LAUNCHER THEN
        _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.KIND @ <> IF 0 EXIT THEN
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.ORDER @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.INDEX @ <>
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.REGION @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.REGION @ <> OR
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.ROW @ _RSHSP-INPUT-ROOT @ _RTE-CONTROL.ROW @ +
        _RSHSP-INPUT-ENTRY @ SHME.ROW @ <> OR
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.COL @ _RSHSP-INPUT-ROOT @ _RTE-CONTROL.COL @ +
        _RSHSP-INPUT-ENTRY @ SHME.COL @ <> OR
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.WIDTH @ _RSHSP-INPUT-ENTRY @ SHME.WIDTH @ <> OR
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.HEIGHT @ _RSHSP-INPUT-ENTRY @ SHME.HEIGHT @ <> OR IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.KIND @ _RSHSP-INPUT-MODEL @
        _RSHSP-PART @ RSHSP-PART.MODEL-U @ RSHPL-BAND-BOUNDS
    RSHPL-S-OK <> IF 2DROP 2DROP 0 EXIT THEN
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.WIDTH @ <> IF DROP 2DROP 0 EXIT THEN
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.HEIGHT @ <> IF 2DROP 0 EXIT THEN
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.COL @ <> IF DROP 0 EXIT THEN
    _RSHSP-INPUT-ROOT @ _RTE-CONTROL.ROW @ <> IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ _RSHSP-INPUT-MODEL @ SHME-LABEL$
    _RSHSP-INPUT-CONTROL @ DUP _RTE-CONTROL.LABEL-A @ SWAP _RTE-CONTROL.LABEL-U @ COMPARE 0= ;
: _RSHSP-SHELL-TARGET? ( -- flag )
    _RSHSP-INPUT-INTENT @ RTE-INTENT-ACTIVATE <> IF 0 EXIT THEN
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.STATE @
        RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR AND
        RTE-CONTROL-VISIBLE RTE-CONTROL-ENABLED OR <> IF 0 EXIT THEN
    _RSHSP-CORRELATION-FIND DUP 0= IF DROP 0 EXIT THEN _RSHSP-INPUT-CORR !
    _RSHSP-PART @ DUP RSHSP-PART.MODEL @ + _RSHSP-INPUT-MODEL !
    _RSHSP-INPUT-MODEL @ SHM.FLAGS @ SHM-F-INPUT-BLOCKED AND IF 0 EXIT THEN
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.INDEX @
        DUP _RSHSP-INPUT-MODEL @ SHM.COUNT @ U< 0= IF DROP 0 EXIT THEN
        _RSHSP-INPUT-MODEL @ SHM-ENTRY _RSHSP-INPUT-ENTRY !
    _RSHSP-INPUT-ENTRY @ SHME.KIND @ DUP SHM-K-TASK <> SWAP SHM-K-LAUNCHER <> AND IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.KIND @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.KIND @ <>
    _RSHSP-INPUT-ENTRY @ SHME.KEY @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.KEY @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.IDENTITY @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.IDENTITY @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.OWNER-ID @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.OWNER @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.OWNER-GEN @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.GENERATION @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.ACTION @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ACTION @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.FLAGS @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.FLAGS @ <> OR IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.ROW @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ROW @ <>
    _RSHSP-INPUT-ENTRY @ SHME.COL @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.COL @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.HEIGHT @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.HEIGHT @ <> OR
    _RSHSP-INPUT-ENTRY @ SHME.WIDTH @ _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.WIDTH @ <> OR IF 0 EXIT THEN
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.SOURCE-OWNER @ _RSHSP-INPUT-MODEL @ SHM.OWNER-ID @ <>
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.SOURCE-GENERATION @ _RSHSP-INPUT-MODEL @ SHM.OWNER-GEN @ <> OR
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.EPOCH @ _RSHSP-INPUT-MODEL @ SHM.EPOCH @ <> OR
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.DRAW @ _RSHSP-ACTIVE-BANK _RTHP-TB.DRAW @ <> OR
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ATTACHMENT @ _RSHSP-INPUT-MODEL @ SHM.OWNER-ID @ <> OR IF 0 EXIT THEN
    _RSHSP-TARGET-GEOMETRY? 0= IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.FLAGS @ SHM-F-DISABLED AND IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ SHME.KIND @ SHM-K-LAUNCHER = IF
        _RSHSP-INPUT-ENTRY @ SHME.ACTION @ 0= IF 0 EXIT THEN
    THEN
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ACTION-OFFSET @
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ACTION-BYTES @ _RTHP-U32+? 0= IF DROP 0 EXIT THEN
    _RSHSP-PART @ RSHSP-PART.ACTIONS-U @ U> IF 0 EXIT THEN
    _RSHSP-INPUT-ENTRY @ _RSHSP-INPUT-MODEL @ SHME-ACTION$
    _RSHSP-PART @ DUP RSHSP-PART.ACTIONS @ +
        _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ACTION-OFFSET @ +
    _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ACTION-BYTES @ COMPARE 0= ;
: RSHSP-CONTROL-TARGET@
\ owner generation control-id intent sidecar -- row col revision found?
    DUP RSHSP-VALID? 0= IF DROP 2DROP 2DROP _RSHSP-INPUT-NONE EXIT THEN DROP
    _RSHSP-INPUT-INTENT ! _RSHSP-INPUT-ID ! _RSHSP-INPUT-GEN ! _RSHSP-INPUT-OWNER !
    _RSHSP-S @ _RSHSP.EXTENSION _RSHSP-P @ _RTHP.EXTENSION @ <> IF _RSHSP-INPUT-NONE EXIT THEN
    _RSHSP-ACTIVE-PART 0= IF
        _RSHSP-INPUT-OWNER @ _RSHSP-INPUT-GEN @ _RSHSP-INPUT-ID @ _RSHSP-INPUT-INTENT @
        _RSHSP-P @ RTHP-CONTROL-TARGET@ EXIT THEN
    _RSHSP-STANDS? 0= IF _RSHSP-INPUT-NONE EXIT THEN
    _RSHSP-ACTIVE-INTACT? 0= IF _RSHSP-INPUT-NONE EXIT THEN
    _RSHSP-P @ _RTHP-ACTIVE-SEALED? 0= IF _RSHSP-INPUT-NONE EXIT THEN
    _RSHSP-INPUT-OWNER @ _RSHSP-ACTIVE-BANK _RTHP-TB.OWNER @ <>
    _RSHSP-INPUT-GEN @ _RSHSP-ACTIVE-BANK _RTHP-TB.GENERATION @ <> OR IF _RSHSP-INPUT-NONE EXIT THEN
    _RSHSP-CONTROL-FIND DUP 0= IF DROP _RSHSP-INPUT-NONE EXIT THEN _RSHSP-INPUT-CONTROL !
    \ The shell's own chrome routes only while the shell shows what the
    \ frame showed.
    _RSHSP-PART @ RSHSP-PART.PROMPT @ ?DUP IF
        _RSHSP-INPUT-ID @ = IF
            _RSHSP-ROUTES? IF _RSHSP-PROMPT-TARGET ELSE _RSHSP-INPUT-NONE THEN EXIT
        THEN
    THEN
    _RSHSP-INPUT-CONTROL @ _RTE-CONTROL.KIND @ DUP RTE-CONTROL-TASK = SWAP RTE-CONTROL-LAUNCHER = OR IF
        _RSHSP-ROUTES? 0= IF _RSHSP-INPUT-NONE EXIT THEN
        _RSHSP-SHELL-TARGET? 0= IF _RSHSP-INPUT-NONE EXIT THEN
        _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.ROW @
        _RSHSP-INPUT-CORR @ RSHPL-CORRELATION.COL @ _RSHSP-INPUT-MODEL @ SHM.EPOCH @ -1 EXIT
    THEN
    _RSHSP-INPUT-OWNER @ _RSHSP-INPUT-GEN @ _RSHSP-INPUT-ID @ _RSHSP-INPUT-INTENT @
    _RSHSP-P @ RTHP-CONTROL-TARGET@ ;

HERE _RSHSP-OWNED-LIMIT !
