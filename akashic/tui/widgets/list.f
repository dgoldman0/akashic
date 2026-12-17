\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  akashic/tui/list.f — Scrollable List Widget
\ =====================================================================
\
\  A vertically scrollable list of rows, one or more columns wide, with
\  one selected row, or none after LST-DESELECT until a row is chosen.
\  The widget does not own its rows: the caller gives
\  a row count and two callbacks,
\
\    key-xt    ( index widget -- key )
\    field-xt  ( index column widget -- addr len )
\
\  Rows show in index order.  A row's key names it from draw to draw: it
\  is nonzero and unique among the rows.  Columns are a caller-owned array
\  of LST-COLUMN-SIZE records: kind (LST-TEXT-COLUMN or LST-NUMBER-COLUMN),
\  label address, label length, width in cells, 0 for a share of the rest
\  of the row, and flags (LST-COLUMN-WRAP).  With no columns the list has
\  one unlabelled text column.  When a column has a label, the region's
\  first row shows the labels, except in card mode.  Text columns are
\  left-aligned and number columns right-aligned, one cell apart.
\
\  An optional row callback, ( index widget -- flags ), marks rows with
\  LST-ROW-SECTION, LST-ROW-CHECKABLE, LST-ROW-CHECKED and LST-ROW-INERT.
\  When the first row is a section heading the list is in sections: a
\  heading starts each section, is drawn in bold across the row, and is
\  never selected, and the rows under it are indented.  A checkable row
\  shows a check box before its first column; the list reports a check to
\  its check callback and leaves the row's state to the caller.  An inert
\  row is drawn as any row and is never selected, opened or checked, as
\  text set among a list's choices is.
\
\  Up/Down/PgUp/PgDn/Home/End move the selection past headings and inert
\  rows, Enter opens it, Space checks it, a press selects the row under
\  it, opens it if it is already selected, or checks it on its check box,
\  and the wheel scrolls three screen rows.  A press or a renderer's item
\  event on a heading or an inert row chooses nothing.  A renderer's item
\  events select, open and check rows by key.
\
\  In LST-LOG mode the list is a read-only log, such as a conversation:
\  no row is ever selected, so presses and item events choose nothing, and
\  Up/Down scroll one screen row, PgUp/PgDn a page less one row, and
\  Home/End to the first and last rows.  While its view shows the last
\  screen row it follows the end as rows and lines are added.
\  LST-RECOUNT tells any list that rows were added or removed at the end
\  without moving its view, and LST-REFRESH that rows it has changed.
\
\  In LST-CARDS mode each row is a card: its first field one cell in, and
\  each other field on lines of its own, three cells in, each at most the
\  region's width less two cells, and less four (SEMANTIC-CONTENT-1).  A
\  field of a column marked LST-COLUMN-WRAP breaks into lines at that
\  width, as APT-1-TEXT Section 12 breaks text (text-lines.f), and its
\  line feeds separate paragraphs; any other field is one line, cut at
\  that width.  The view scrolls by screen rows, so a card taller than
\  the view shows part of itself.  A card is never a heading, whatever
\  the row callback says.  A checkable card shows its check box one cell
\  in on its first screen row, and its first field after the box, at
\  most the region's width less six cells.  In
\  LST-UNTRUSTED mode the text comes from outside the application, so it
\  is drawn as DRW-TEXT-UNTRUSTED draws and published without direction
\  controls.  An optional style source, ( text-a text-u map index column
\  widget -- styled? ), marks what each byte of a field means
\  (text-style.f), as a highlighter does, or returns false to leave the
\  field plain; CELL draws each meaning in the palette's look, and the
\  item view carries it as style runs.
\
\  The list publishes its shown rows, and the selected row wherever it is,
\  as a renderer-neutral item view (semantic-collections.f): CARDS in card
\  mode, with the rows of the first card above the view and its wrapping
\  columns, SECTIONS when it is in sections, a TABLE when it has more than
\  one column or a label, and a LIST otherwise.  Its text is published as
\  CELL shows it: control characters and bytes that are not UTF-8 as
\  U+FFFD, but a wrapping field's line feeds as they are.
\
\  Descriptor (header + 20 cells = 200 bytes):
\    +0..+32  widget header   type=WDG-T-LIST
\    +40      count           Number of rows
\    +48      selected        Selected row, or -1
\    +56      scroll-top      First shown row
\    +64      select-xt       ( index widget -- ) the selection moved, or 0
\    +72      open-xt         ( index widget -- ) a row was opened, or 0
\    +80      key-xt          ( index widget -- key )
\    +88      field-xt        ( index column widget -- addr len )
\    +96      columns-a       Column records, or 0
\    +104     columns-n       Column count, or 0 for one text column
\    +112     instance        Nonzero allocation-lifetime instance token
\    +120     context         Caller's context cell
\    +128     row-xt          ( index widget -- flags ), or 0
\    +136     check-xt        ( index widget -- ) a row was checked, or 0
\    +144     mode            LST-CARDS, LST-UNTRUSTED, LST-LOG
\    +152     style-xt        ( text-a text-u map index column widget -- styled? )
\    +160     scroll-row      Rows of the first shown row above the view
\    +168     follow          A log's view follows its end
\    +176     rc-a            Kept line counts of wrapping fields, or 0
\    +184     rc-n            Entries they have room for
\    +192     none            No row is selected until one is chosen
\
\  Prefix: LST- (public), _LST- (internal)
\  Provider: akashic-tui-list
\  Dependencies: widget.f, draw.f, keys.f, semantic-collections.f,
\                text-lines.f, bidi.f

PROVIDED akashic-tui-list

REQUIRE ../widget.f
REQUIRE ../draw.f
REQUIRE ../keys.f
REQUIRE ../semantic-collections.f
REQUIRE ../style-palette.f
REQUIRE ../../text/text-style.f
REQUIRE ../../text/text-lines.f
REQUIRE ../../text/bidi.f
REQUIRE ../../utils/memory-span.f

CREATE _LST-OWNED-START
VARIABLE _LST-OWNED-LIMIT
0 _LST-OWNED-LIMIT !

\ =====================================================================
\ 1. Descriptor layout
\ =====================================================================

40  CONSTANT _LST-O-COUNT
48  CONSTANT _LST-O-SEL
56  CONSTANT _LST-O-SCROLL
64  CONSTANT _LST-O-SEL-XT
72  CONSTANT _LST-O-OPEN-XT
80  CONSTANT _LST-O-KEY-XT
88  CONSTANT _LST-O-FIELD-XT
96  CONSTANT _LST-O-COLUMNS-A
104 CONSTANT _LST-O-COLUMNS-N
112 CONSTANT _LST-O-INSTANCE
120 CONSTANT _LST-O-CONTEXT
128 CONSTANT _LST-O-ROW-XT
136 CONSTANT _LST-O-CHECK-XT
144 CONSTANT _LST-O-MODE
152 CONSTANT _LST-O-STYLE-XT
160 CONSTANT _LST-O-SCROLL-ROW
168 CONSTANT _LST-O-FOLLOW
176 CONSTANT _LST-O-RC-A
184 CONSTANT _LST-O-RC-N
192 CONSTANT _LST-O-NONE
200 CONSTANT _LST-O-EMPTY-A
208 CONSTANT _LST-O-EMPTY-U
216 CONSTANT _LST-DESC-SIZE

\ Column record.
 0 CONSTANT LST-COLUMN-KIND
 8 CONSTANT LST-COLUMN-LABEL-A
16 CONSTANT LST-COLUMN-LABEL-U
24 CONSTANT LST-COLUMN-WIDTH
32 CONSTANT LST-COLUMN-FLAGS
40 CONSTANT LST-COLUMN-SIZE

\ Column kinds.  The list maps them onto its item view's column kinds, so
\ callers never name the collection model.
USCOL-IV-TEXT   CONSTANT LST-TEXT-COLUMN
USCOL-IV-NUMBER CONSTANT LST-NUMBER-COLUMN

\ Column flag: in card mode, the column's fields break into lines.
USCOL-IV-WRAP   CONSTANT LST-COLUMN-WRAP

\ Modes.
1 CONSTANT LST-CARDS            \ each row a card, one or more lines per column
2 CONSTANT LST-UNTRUSTED        \ the text comes from outside the application
4 CONSTANT LST-LOG              \ a read-only log that follows its end

\ Row flags, from the caller's optional row callback.
1 CONSTANT LST-ROW-SECTION      \ a heading that starts a section
2 CONSTANT LST-ROW-CHECKABLE    \ the row has a check box
4 CONSTANT LST-ROW-CHECKED      \ its check box is checked
8 CONSTANT LST-ROW-INERT        \ the selection passes over it

VARIABLE _LST-NEXT-INSTANCE
0 _LST-NEXT-INSTANCE !

: _LST-CLAIM-INSTANCE  ( -- token )
    _LST-NEXT-INSTANCE @ DUP -1 =
        IF DROP 1 ELSE 1+ DUP 0= IF DROP 1 THEN THEN
    DUP _LST-NEXT-INSTANCE ! ;

\ =====================================================================
\ 2. Rows and columns
\ =====================================================================

: _LST-KEY  ( index widget -- key )  DUP _LST-O-KEY-XT + @ EXECUTE ;
: _LST-FIELD  ( index column widget -- addr len )
    DUP _LST-O-FIELD-XT + @ EXECUTE ;

: _LST-NCOLS  ( widget -- n )  _LST-O-COLUMNS-N + @ 1 MAX ;

\ _LST-COLUMN ( column widget -- record|0 )   0 for the default column.
: _LST-COLUMN  ( column widget -- record|0 )
    DUP _LST-O-COLUMNS-N + @ 0= IF 2DROP 0 EXIT THEN
    _LST-O-COLUMNS-A + @ SWAP LST-COLUMN-SIZE * + ;

: _LST-COL-KIND  ( column widget -- kind )
    _LST-COLUMN ?DUP IF LST-COLUMN-KIND + @ ELSE LST-TEXT-COLUMN THEN ;

: _LST-COL-LABEL  ( column widget -- addr len )
    _LST-COLUMN ?DUP IF
        DUP LST-COLUMN-LABEL-A + @ SWAP LST-COLUMN-LABEL-U + @
    ELSE
        0 0
    THEN ;

: _LST-COL-FIXED  ( column widget -- width )
    _LST-COLUMN ?DUP IF LST-COLUMN-WIDTH + @ 0 MAX ELSE 0 THEN ;

: _LST-CARDS?  ( widget -- flag )  _LST-O-MODE + @ LST-CARDS AND 0<> ;
: _LST-UNTRUSTED?  ( widget -- flag )  _LST-O-MODE + @ LST-UNTRUSTED AND 0<> ;
: _LST-LOG?  ( widget -- flag )  _LST-O-MODE + @ LST-LOG AND 0<> ;

\ _LST-COL-WRAP? ( column widget -- flag )   Does the column wrap?  Only a
\   card's fields wrap.
: _LST-COL-WRAP?  ( column widget -- flag )
    DUP _LST-CARDS? 0= IF 2DROP 0 EXIT THEN
    _LST-COLUMN ?DUP IF LST-COLUMN-FLAGS + @ LST-COLUMN-WRAP AND 0<> EXIT THEN
    0 ;

\ _LST-WRAPS? ( widget -- flag )   Does any column wrap?
: _LST-WRAPS?  ( widget -- flag )
    DUP _LST-O-COLUMNS-N + @ 0 ?DO
        I OVER _LST-COL-WRAP? IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

\ _LST-FLAGS ( index widget -- flags )   The row callback's flags.  A card
\   is never a heading.
: _LST-FLAGS  ( index widget -- flags )
    DUP _LST-O-ROW-XT + @ 0= IF 2DROP 0 EXIT THEN
    DUP _LST-CARDS? IF
        DUP _LST-O-ROW-XT + @ EXECUTE
        LST-ROW-SECTION INVERT AND EXIT
    THEN
    DUP _LST-O-ROW-XT + @ EXECUTE ;

: _LST-SECTION?  ( index widget -- flag )
    _LST-FLAGS LST-ROW-SECTION AND 0<> ;

\ _LST-PASSED? ( index widget -- flag )   Does the selection pass over the
\   row: a heading, or an inert row?
: _LST-PASSED?  ( index widget -- flag )
    _LST-FLAGS LST-ROW-SECTION LST-ROW-INERT OR AND 0<> ;

\ _LST-SECTIONED? ( widget -- flag )   Is the first row a section heading?
: _LST-SECTIONED?  ( widget -- flag )
    DUP _LST-O-COUNT + @ 0> 0= IF DROP 0 EXIT THEN
    0 SWAP _LST-SECTION? ;

\ Before an item's first column: an indent under a heading, then a check
\ box when the row has one.
2 CONSTANT _LST-INDENT
4 CONSTANT _LST-BOX-W

\ _LST-HEADER? ( widget -- flag )   Does any column have a label?  Cards
\   show no labels.
: _LST-HEADER?  ( widget -- flag )
    DUP _LST-CARDS? IF DROP 0 EXIT THEN
    DUP _LST-O-COLUMNS-N + @ 0 ?DO
        I OVER _LST-COL-LABEL NIP IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

\ Shown rows: the region's rows below the header row, if there is one.
: _LST-BODY-TOP  ( widget -- rows )  _LST-HEADER? IF 1 ELSE 0 THEN ;
: _LST-BODY-H  ( widget -- rows )
    DUP WDG-REGION RGN-H SWAP _LST-BODY-TOP - 0 MAX ;

\ Column geometry for one draw: fixed columns keep their widths and the
\ rest of the row, less one-cell gaps, is shared among width-0 columns.
VARIABLE _LST-G-W
VARIABLE _LST-G-FLEX
VARIABLE _LST-G-FLEXN
VARIABLE _LST-G-LAST
VARIABLE _LST-G-X

: _LST-GEOMETRY  ( widget -- )
    DUP _LST-G-W !
    0 _LST-G-FLEXN ! -1 _LST-G-LAST !
    DUP WDG-REGION RGN-W OVER _LST-NCOLS 1- -
    OVER _LST-NCOLS 0 DO
        I 2 PICK _LST-COL-FIXED ?DUP IF
            -
        ELSE
            1 _LST-G-FLEXN +! I _LST-G-LAST !
        THEN
    LOOP
    0 MAX _LST-G-FLEX ! DROP ;

\ _LST-COL-WIDTH ( column -- width )
\   A fixed column's width, or an equal share of the flexible width, the
\   last flexible column taking what division leaves over.
: _LST-COL-WIDTH  ( column -- width )
    DUP _LST-G-W @ _LST-COL-FIXED ?DUP IF NIP EXIT THEN
    _LST-G-FLEX @ _LST-G-FLEXN @ /
    SWAP _LST-G-LAST @ = IF
        DROP _LST-G-FLEX @ _LST-G-FLEX @ _LST-G-FLEXN @ / _LST-G-FLEXN @ 1- * -
    THEN ;

\ =====================================================================
\ 3. Rows, the view, selection and scrolling
\ =====================================================================

\ A card's first field is one cell in, or after the check box of a
\ checkable card, and each other three; each is at most the region's
\ width less two cells, or six after a check box, and less four, and at
\ least one (SEMANTIC-CONTENT-1).
: _LST-CARD-BOX?  ( index widget -- flag )
    _LST-FLAGS LST-ROW-CHECKABLE AND 0<> ;
: _LST-CARD-X  ( index column widget -- x )
    SWAP IF 2DROP 3 EXIT THEN
    _LST-CARD-BOX? IF 1 _LST-BOX-W + ELSE 1 THEN ;
: _LST-CARD-LIMIT  ( index column widget -- cells )
    DUP WDG-REGION RGN-W >R
    SWAP IF 2DROP R> 4 - 1 MAX EXIT THEN
    _LST-CARD-BOX? IF 2 _LST-BOX-W + ELSE 2 THEN R> SWAP - 1 MAX ;

\ The text flags a laid-out field takes.
: _LST-TFLAGS  ( widget -- flags )
    _LST-UNTRUSTED? IF TROW-F-UNTRUSTED ELSE 0 THEN ;

\ One cursor breaks every wrapping field into lines.
CREATE _LST-TLN TLINES-SIZE ALLOT  _LST-TLN TLINES-INIT
VARIABLE _LST-TLN-FAILED   \ a wrapping field could not be laid out

\ A wrapping field's line count is kept with a copy of the text it was
\ counted from.  Lines follow only from the text's bytes, the width, and
\ the text flags, so a kept count stands exactly when all three are the
\ same: the bytes are compared with the copy, never trusted by address.
\ Entry ROW * columns + COLUMN of the list's array holds the field's.
 0 CONSTANT _LST-RC-LINES
 8 CONSTANT _LST-RC-WIDTH
16 CONSTANT _LST-RC-FLAGS
24 CONSTANT _LST-RC-U
32 CONSTANT _LST-RC-COPY     \ the copy, or 0 for an empty entry
40 CONSTANT _LST-RC-SIZE

VARIABLE _LST-RD-A

\ _LST-RC-DROP ( first widget -- )   Release the entries from FIRST on;
\   FIRST may lie past the array's end.
: _LST-RC-DROP  ( first widget -- )
    DUP _LST-O-RC-A + @ DUP _LST-RD-A ! 0= IF 2DROP EXIT THEN
    _LST-O-RC-N + @ SWAP 0 MAX OVER MIN ?DO
        _LST-RD-A @ I _LST-RC-SIZE * + _LST-RC-COPY +
        DUP @ ?DUP IF FREE THEN 0 SWAP !
    LOOP ;

: _LST-RC-FREE  ( widget -- )
    0 OVER _LST-RC-DROP
    DUP _LST-O-RC-A + @ ?DUP IF FREE THEN
    0 OVER _LST-O-RC-A + !  0 SWAP _LST-O-RC-N + ! ;

VARIABLE _LST-RC-W

\ _LST-RC-ENTRY ( row column widget -- entry|0 )
\   The field's entry, growing the array to hold it; 0 without memory.
: _LST-RC-ENTRY  ( row column widget -- entry|0 )
    _LST-RC-W ! SWAP _LST-RC-W @ _LST-NCOLS * +          ( slot )
    DUP _LST-RC-W @ _LST-O-RC-N + @ < IF
        _LST-RC-SIZE * _LST-RC-W @ _LST-O-RC-A + @ + EXIT
    THEN
    DUP 1+ DUP 2/ + 16 MAX                               ( slot n )
    DUP _LST-RC-SIZE * ALLOCATE IF 2DROP DROP 0 EXIT THEN
    DUP 2 PICK _LST-RC-SIZE * 0 FILL                     ( slot n new )
    _LST-RC-W @ _LST-O-RC-A + @ ?DUP IF
        OVER _LST-RC-W @ _LST-O-RC-N + @ _LST-RC-SIZE * MOVE
        _LST-RC-W @ _LST-O-RC-A + @ FREE
    THEN
    _LST-RC-W @ _LST-O-RC-A + !  _LST-RC-W @ _LST-O-RC-N + !
    _LST-RC-SIZE * _LST-RC-W @ _LST-O-RC-A + @ + ;

VARIABLE _LST-FR-I
VARIABLE _LST-FR-C
VARIABLE _LST-FR-W
VARIABLE _LST-FR-A
VARIABLE _LST-FR-U
VARIABLE _LST-FR-L
VARIABLE _LST-FR-F
VARIABLE _LST-FR-E

\ Does the entry hold the field's count, at its width and flags?
: _LST-RC-KEPT?  ( -- flag )
    _LST-FR-E @ _LST-RC-COPY + @ 0= IF 0 EXIT THEN
    _LST-FR-E @ _LST-RC-WIDTH + @ _LST-FR-L @ <> IF 0 EXIT THEN
    _LST-FR-E @ _LST-RC-FLAGS + @ _LST-FR-F @ <> IF 0 EXIT THEN
    _LST-FR-E @ _LST-RC-U + @ _LST-FR-U @ <> IF 0 EXIT THEN
    _LST-FR-E @ _LST-RC-COPY + @ _LST-FR-U @ _LST-FR-A @ _LST-FR-U @
        COMPARE 0= ;

\ Keep the count with a copy of the text; without memory, keep nothing.
: _LST-RC-KEEP  ( lines -- )
    _LST-FR-E @ _LST-RC-COPY + DUP @ ?DUP IF FREE THEN 0 SWAP !
    _LST-FR-U @ 1 MAX ALLOCATE IF 2DROP EXIT THEN        ( lines copy )
    _LST-FR-A @ OVER _LST-FR-U @ MOVE
    _LST-FR-E @ _LST-RC-COPY + !
    _LST-FR-E @ _LST-RC-LINES + !
    _LST-FR-L @ _LST-FR-E @ _LST-RC-WIDTH + !
    _LST-FR-F @ _LST-FR-E @ _LST-RC-FLAGS + !
    _LST-FR-U @ _LST-FR-E @ _LST-RC-U + ! ;

\ _LST-FIELD-ROWS ( index column widget -- rows )
\   The rows a card's field takes: one, or one for each line of a wrapping
\   field.  A field that cannot be laid out takes the rows counted before
\   it failed, at least one, and marks the failure.
: _LST-FIELD-ROWS  ( index column widget -- rows )
    _LST-FR-W ! _LST-FR-C ! _LST-FR-I !
    _LST-FR-C @ _LST-FR-W @ _LST-COL-WRAP? 0= IF 1 EXIT THEN
    _LST-FR-I @ _LST-FR-C @ _LST-FR-W @ _LST-FIELD _LST-FR-U ! _LST-FR-A !
    _LST-FR-I @ _LST-FR-C @ _LST-FR-W @ _LST-CARD-LIMIT _LST-FR-L !
    _LST-FR-W @ _LST-TFLAGS _LST-FR-F !
    _LST-FR-I @ _LST-FR-C @ _LST-FR-W @ _LST-RC-ENTRY DUP _LST-FR-E ! IF
        _LST-RC-KEPT? IF _LST-FR-E @ _LST-RC-LINES + @ EXIT THEN
    THEN
    _LST-FR-A @ _LST-FR-U @ _LST-FR-F @ BIDI-AUTO _LST-FR-L @
    _LST-TLN TLINES-COUNT 0= IF -1 _LST-TLN-FAILED ! 1 MAX EXIT THEN
    1 MAX _LST-FR-E @ IF DUP _LST-RC-KEEP THEN ;

VARIABLE _LST-RW-I
VARIABLE _LST-RW-W

\ _LST-ITEM-ROW-H ( widget -- rows )   Screen rows per non-card item row.
\   Honors negotiated SCR-LIST-ROW-HEIGHT, clamped to the body height so
\   1-row utility/chrome lists still show their row cleanly.
: _LST-ITEM-ROW-H  ( widget -- rows )
    _LST-BODY-H SCR-LIST-ROW-HEIGHT MIN 1 MAX ;

\ _LST-ROWS ( index widget -- rows )   The screen rows row INDEX takes:
\   SCR-LIST-ROW-HEIGHT (clamped to body height) for plain/table rows, and a
\   card one for each field but a wrapping one, which takes one for each of
\   its lines.
: _LST-ROWS  ( index widget -- rows )
    DUP _LST-CARDS? 0= IF NIP _LST-ITEM-ROW-H EXIT THEN
    DUP _LST-WRAPS? 0= IF NIP _LST-NCOLS EXIT THEN
    _LST-RW-W ! _LST-RW-I !
    0 _LST-RW-W @ _LST-NCOLS 0 DO
        _LST-RW-I @ I _LST-RW-W @ _LST-FIELD-ROWS +
    LOOP ;

\ _LST-UNIFORM ( widget -- rows|0 )   The screen rows every row takes, or 0
\   when wrapping fields make them differ.
: _LST-UNIFORM  ( widget -- rows|0 )
    DUP _LST-CARDS? 0= IF _LST-ITEM-ROW-H EXIT THEN
    DUP _LST-WRAPS? IF DROP 0 EXIT THEN
    _LST-NCOLS ;

\ A place is a row and one of its screen rows.  The view starts at the
\ place (scroll-top, scroll-row); its screen row is nonzero only when a
\ card is cut at the view's top.  The place (count, 0) is past the last
\ screen row.
: _LST-TOP  ( widget -- index row )
    DUP _LST-O-SCROLL + @ SWAP _LST-O-SCROLL-ROW + @ ;
: _LST-TOP!  ( index row widget -- )
    TUCK _LST-O-SCROLL-ROW + ! _LST-O-SCROLL + ! ;

\ _LST-AFTER? ( i1 r1 i2 r2 -- flag )   Is place 1 after place 2?
: _LST-AFTER?  ( i1 r1 i2 r2 -- flag )
    2SWAP >R ROT
    2DUP = IF 2DROP R> < EXIT THEN
    > NIP R> DROP ;

VARIABLE _LST-MV-W
VARIABLE _LST-MV-N
VARIABLE _LST-MV-U

\ _LST-FORWARD ( index row n widget -- index' row' )
\   The place N screen rows after (INDEX, ROW), or the place past the last.
: _LST-FORWARD  ( index row n widget -- index' row' )
    _LST-MV-W ! _LST-MV-N !
    _LST-MV-W @ _LST-UNIFORM ?DUP IF
        _LST-MV-U !
        SWAP _LST-MV-U @ * + _LST-MV-N @ +
        _LST-MV-W @ _LST-O-COUNT + @ _LST-MV-U @ * MIN
        _LST-MV-U @ /MOD SWAP EXIT
    THEN
    BEGIN
        OVER _LST-MV-W @ _LST-O-COUNT + @ < 0= IF EXIT THEN
        OVER _LST-MV-W @ _LST-ROWS OVER -             ( index row left )
        DUP _LST-MV-N @ > IF DROP _LST-MV-N @ + EXIT THEN
        _LST-MV-N @ SWAP - _LST-MV-N !
        DROP 1+ 0
    AGAIN ;

\ _LST-BACKWARD ( index row n widget -- index' row' )
\   The place N screen rows before (INDEX, ROW), or the first place.
: _LST-BACKWARD  ( index row n widget -- index' row' )
    _LST-MV-W ! _LST-MV-N !
    _LST-MV-W @ _LST-UNIFORM ?DUP IF
        _LST-MV-U !
        SWAP _LST-MV-U @ * + _LST-MV-N @ - 0 MAX
        _LST-MV-U @ /MOD SWAP EXIT
    THEN
    BEGIN
        DUP _LST-MV-N @ < 0= IF _LST-MV-N @ - EXIT THEN
        _LST-MV-N @ SWAP - _LST-MV-N !                ( index )
        DUP 0= IF 0 EXIT THEN
        1- DUP _LST-MV-W @ _LST-ROWS
    AGAIN ;

VARIABLE _LST-RB-W

\ _LST-ROWS-BEFORE ( index row widget -- rows )   Screen rows before a place.
: _LST-ROWS-BEFORE  ( index row widget -- rows )
    _LST-RB-W !
    _LST-RB-W @ _LST-UNIFORM ?DUP IF ROT * + EXIT THEN
    SWAP 0 ?DO I _LST-RB-W @ _LST-ROWS + LOOP ;

\ _LST-LAST-TOP ( widget -- index row )   The latest place the view may
\   start: from there its screen rows end with the last, or it starts at
\   the first.
: _LST-LAST-TOP  ( widget -- index row )
    >R R@ _LST-O-COUNT + @ 0 R@ _LST-BODY-H R> _LST-BACKWARD ;

VARIABLE _LST-SV-W
VARIABLE _LST-SV-I
VARIABLE _LST-SV-R
VARIABLE _LST-SV-LI
VARIABLE _LST-SV-LR

\ _LST-SCAN-VIEW ( widget -- )
\   Work out where the rows leave the view, as _LST-SV-I and _LST-SV-R,
\   without moving it: at one of a row's screen rows, and no later than
\   its latest place, where a log that follows its end stays.
: _LST-SCAN-VIEW  ( widget -- )
    _LST-SV-W !
    _LST-SV-W @ _LST-O-COUNT + @ 0= IF 0 _LST-SV-I ! 0 _LST-SV-R ! EXIT THEN
    _LST-SV-W @ _LST-O-SCROLL + @ 0 MAX
        _LST-SV-W @ _LST-O-COUNT + @ 1- MIN _LST-SV-I !
    _LST-SV-W @ _LST-O-SCROLL-ROW + @ 0 MAX
        _LST-SV-I @ _LST-SV-W @ _LST-ROWS 1- MIN _LST-SV-R !
    _LST-SV-W @ _LST-LAST-TOP _LST-SV-LR ! _LST-SV-LI !
    _LST-SV-I @ _LST-SV-R @ _LST-SV-LI @ _LST-SV-LR @ _LST-AFTER?
    _LST-SV-W @ _LST-LOG? _LST-SV-W @ _LST-O-FOLLOW + @ AND OR IF
        _LST-SV-LI @ _LST-SV-I !  _LST-SV-LR @ _LST-SV-R !
    THEN
    \ With no screen rows in the body, the latest place is past the last.
    _LST-SV-I @ _LST-SV-W @ _LST-O-COUNT + @ < 0= IF
        _LST-SV-W @ _LST-O-COUNT + @ 1- _LST-SV-I !  0 _LST-SV-R !
    THEN ;

\ _LST-SETTLE-VIEW ( widget -- )   Keep the view where the rows leave it.
: _LST-SETTLE-VIEW  ( widget -- )
    DUP _LST-SCAN-VIEW _LST-SV-I @ _LST-SV-R @ ROT _LST-TOP! ;

\ _LST-TRACK-END ( widget -- )   After the view moves, a log follows its
\   end exactly when the view is at its latest place.
: _LST-TRACK-END  ( widget -- )
    DUP _LST-LOG? 0= IF DROP EXIT THEN
    >R R@ _LST-LAST-TOP R@ _LST-TOP _LST-AFTER? 0= R> _LST-O-FOLLOW + ! ;

\ _LST-SHOW ( index widget -- )   Scroll so a row is shown.  The view
\   starts at it when it is above the view or cut at the view's top, or
\   when it has at least the body's screen rows; otherwise the view moves
\   down, if it must, until the row's last screen row is the body's last.
: _LST-SHOW  ( index widget -- )
    >R
    DUP 0< IF DROP R> DROP EXIT THEN
    DUP 0 R@ _LST-TOP _LST-AFTER? 0= IF 0 R> _LST-TOP! EXIT THEN
    DUP R@ _LST-ROWS R@ _LST-BODY-H < 0= IF 0 R> _LST-TOP! EXIT THEN
    DUP 1+ 0 R@ _LST-BODY-H R@ _LST-BACKWARD          ( index bi br )
    2DUP R@ _LST-TOP _LST-AFTER? IF R> _LST-TOP! DROP EXIT THEN
    2DROP DROP R> DROP ;

VARIABLE _LST-SN-W
VARIABLE _LST-SN-I

\ _LST-SHOWN-AT ( index row widget -- n )   How many rows a view that
\   starts at screen row ROW of row INDEX shows, from its first: the body's
\   screen rows in item mode, and in card mode the cards with a screen row
\   in the body.
: _LST-SHOWN-AT  ( index row widget -- n )
    DUP _LST-CARDS? 0= IF
        DUP _LST-ITEM-ROW-H 1 = IF NIP NIP _LST-BODY-H EXIT THEN
    THEN
    DUP _LST-SN-W ! _LST-BODY-H 0> 0= IF 2DROP 0 EXIT THEN
    NEGATE SWAP DUP _LST-SN-I !                       ( used index )
    BEGIN
        DUP _LST-SN-W @ _LST-O-COUNT + @ <
        2 PICK _LST-SN-W @ _LST-BODY-H < AND
    WHILE
        DUP _LST-SN-W @ _LST-ROWS ROT + SWAP 1+
    REPEAT
    NIP _LST-SN-I @ - ;

\ _LST-SHOWN ( widget -- n )   How many rows the view shows, from its first.
: _LST-SHOWN  ( widget -- n )  DUP _LST-TOP ROT _LST-SHOWN-AT ;

\ _LST-ITEM-AT ( y widget -- index )   The row on the body's screen row Y,
\   or the count below the last.  _LST-AT-LINE keeps which of the row's
\   screen rows Y is.
VARIABLE _LST-AT-LINE
: _LST-ITEM-AT  ( y widget -- index )
    _LST-SN-W !
    _LST-SN-W @ _LST-O-SCROLL-ROW + @ +
    _LST-SN-W @ _LST-O-SCROLL + @                     ( y index )
    BEGIN
        DUP _LST-SN-W @ _LST-O-COUNT + @ < IF
            2DUP _LST-SN-W @ _LST-ROWS < 0=
        ELSE 0 THEN
    WHILE
        DUP _LST-SN-W @ _LST-ROWS ROT SWAP - SWAP 1+
    REPEAT
    SWAP _LST-AT-LINE ! ;

VARIABLE _LST-SK-DIR

\ _LST-SEEK ( index dir widget -- index|-1 )
\   The first row from INDEX, stepping by DIR, that the selection takes.
: _LST-SEEK  ( index dir widget -- index|-1 )
    >R _LST-SK-DIR !
    BEGIN
        DUP 0< OVER R@ _LST-O-COUNT + @ < 0= OR IF
            DROP R> DROP -1 EXIT
        THEN
        DUP R@ _LST-PASSED? 0= IF R> DROP EXIT THEN
        _LST-SK-DIR @ +
    AGAIN ;

\ _LST-SEEK-NEAR ( index dir widget -- index|-1 )
\   Seek by DIR, and the other way when there is no row that way.
: _LST-SEEK-NEAR  ( index dir widget -- index|-1 )
    >R 2DUP R@ _LST-SEEK DUP 0< 0= IF NIP NIP R> DROP EXIT THEN
    DROP NEGATE R> _LST-SEEK ;

VARIABLE _LST-S-SEL

\ _LST-SCAN-SEL ( widget -- )
\   Work out the selection the rows leave, as _LST-S-SEL, without moving
\   it: none in a log, with no rows or after LST-DESELECT, else the
\   selected row within the rows and off a heading or an inert row.
: _LST-SCAN-SEL  ( widget -- )
    DUP _LST-O-COUNT + @ 0 MAX 0= OVER _LST-LOG? OR
    OVER _LST-O-NONE + @ OR IF
        DROP -1 _LST-S-SEL ! EXIT
    THEN
    DUP _LST-O-SEL + @ OVER _LST-O-COUNT + @ 1- MIN 0 MAX   ( w sel )
    2DUP SWAP _LST-PASSED? IF 1 2 PICK _LST-SEEK-NEAR THEN
    _LST-S-SEL ! DROP ;

\ _LST-SETTLE ( widget -- )
\   Keep the selection and the view where the rows leave them, as the
\   draw and the words that change the list do.
: _LST-SETTLE  ( widget -- )
    DUP _LST-O-COUNT + @ 0 MAX OVER _LST-O-COUNT + !
    DUP _LST-SCAN-SEL _LST-S-SEL @ OVER _LST-O-SEL + !
    _LST-SETTLE-VIEW ;

\ _LST-SELECT-ROW! ( index widget -- )
\   Select a row that is not a heading, show it, report a change, and
\   mark dirty.  A log only shows it.
: _LST-SELECT-ROW!  ( index widget -- )
    2DUP _LST-SHOW
    DUP _LST-LOG? IF NIP DUP _LST-TRACK-END WDG-DIRTY EXIT THEN
    0 OVER _LST-O-NONE + !
    2DUP _LST-O-SEL + @ <> IF
        2DUP _LST-O-SEL + !
        DUP _LST-O-SEL-XT + @ ?DUP IF >R 2DUP R> EXECUTE THEN
    THEN
    NIP WDG-DIRTY ;

\ _LST-SELECT-DIR! ( index dir widget -- )
\   Select the nearest row to INDEX, clamped, that is not a heading,
\   looking by DIR first.
: _LST-SELECT-DIR!  ( index dir widget -- )
    >R
    R@ _LST-O-COUNT + @ 0= IF 2DROP R> DROP EXIT THEN
    SWAP R@ _LST-O-COUNT + @ 1- MIN 0 MAX SWAP
    R@ _LST-SEEK-NEAR DUP 0< IF DROP R> DROP EXIT THEN
    R> _LST-SELECT-ROW! ;

: _LST-SELECT!  ( index widget -- )  1 SWAP _LST-SELECT-DIR! ;

\ _LST-CHECK ( index widget -- )   Report a check of a checkable row.
: _LST-CHECK  ( index widget -- )
    2DUP _LST-FLAGS LST-ROW-CHECKABLE AND 0= IF 2DROP EXIT THEN
    DUP _LST-O-CHECK-XT + @ ?DUP IF >R 2DUP R> EXECUTE THEN
    NIP WDG-DIRTY ;

\ _LST-OPEN ( widget -- )   Open the selected row.
: _LST-OPEN  ( widget -- )
    DUP _LST-O-SEL + @ DUP 0< IF 2DROP EXIT THEN
    OVER _LST-O-OPEN-XT + @ ?DUP IF >R OVER R> EXECUTE ELSE DROP THEN
    WDG-DIRTY ;

3 CONSTANT _LST-WHEEL-ROWS

\ _LST-WHEEL ( rows widget -- )
\   Scroll the view by signed screen rows without moving the selection.
: _LST-WHEEL  ( rows widget -- )
    >R
    DUP 0< IF
        R@ _LST-TOP ROT NEGATE R@ _LST-BACKWARD
    ELSE
        R@ _LST-TOP ROT R@ _LST-FORWARD
    THEN
    R@ _LST-TOP!  R@ _LST-TRACK-END  R@ _LST-SETTLE-VIEW  R> WDG-DIRTY ;

\ =====================================================================
\ 4. Draw
\ =====================================================================

VARIABLE _LST-DRW-W      \ widget during draw
VARIABLE _LST-DRW-ROW    \ local row being drawn
VARIABLE _LST-DRW-IDX    \ row index being drawn
VARIABLE _LST-DRW-COL    \ column being drawn
VARIABLE _LST-DRW-A
VARIABLE _LST-DRW-U
VARIABLE _LST-DRW-INSET  \ cells before the first column on this row
VARIABLE _LST-DRW-SECTIONED
VARIABLE _LST-DRW-FLAGS
VARIABLE _LST-DRW-FIELDS \ drawing a row's fields, not the labels
VARIABLE _LST-DRW-TOP    \ the body's screen row where the row starts
VARIABLE _LST-DRW-N      \ the screen rows it takes

\ --- Styled and untrusted text ---

\ A field's style source fills one map, grown as a field needs it.
VARIABLE _LST-SM-A    0 _LST-SM-A !
VARIABLE _LST-SM-CAP  0 _LST-SM-CAP !
VARIABLE _LST-SF-A
VARIABLE _LST-SF-U
VARIABLE _LST-SF-I
VARIABLE _LST-SF-C
VARIABLE _LST-SF-W

\ _LST-STYLE-FIELD ( addr len index column widget -- styled? )
\   Mark what the field's bytes mean, when the list has a style source and
\   memory for the map, and the source does not leave the field plain.
: _LST-STYLE-FIELD  ( addr len index column widget -- styled? )
    _LST-SF-W ! _LST-SF-C ! _LST-SF-I ! _LST-SF-U ! _LST-SF-A !
    _LST-SF-W @ _LST-O-STYLE-XT + @ 0= IF 0 EXIT THEN
    _LST-SF-U @ 0= IF 0 EXIT THEN
    _LST-SF-U @ _LST-SM-CAP @ > IF
        _LST-SF-U @ 64 MAX DUP ALLOCATE IF 2DROP 0 EXIT THEN
        _LST-SM-A @ ?DUP IF FREE THEN
        _LST-SM-A ! _LST-SM-CAP !
    THEN
    _LST-SF-A @ _LST-SF-U @ _LST-SM-A @ _LST-SF-I @ _LST-SF-C @ _LST-SF-W @
    _LST-SF-W @ _LST-O-STYLE-XT + @ EXECUTE ;

VARIABLE _LST-TX-STYLED  \ the field about to be drawn has meanings
VARIABLE _LST-TX-AT      \ where the drawn text starts in its field
0 _LST-TX-AT !

\ _LST-TX-MAP ( -- map )   The meanings of a styled field's drawn text:
\   its field's map from where the text starts.
: _LST-TX-MAP  ( -- map )  _LST-SM-A @ _LST-TX-AT @ + ;

\ _LST-PUT ( addr len row col -- )   Draw text as the list draws it:
\   styled when it has meanings, each in the default palette's look,
\   untrusted in LST-UNTRUSTED mode.
: _LST-PUT  ( addr len row col -- )
    _LST-TX-STYLED @ IF
        0 0 0 _LST-TX-MAP SPAL-DEFAULT
        _LST-DRW-W @ _LST-UNTRUSTED? IF
            DRW-TEXT-STYLED-UNTRUSTED
        ELSE
            DRW-TEXT-STYLED
        THEN
        EXIT
    THEN
    _LST-DRW-W @ _LST-UNTRUSTED? IF DRW-TEXT-UNTRUSTED ELSE DRW-TEXT THEN ;

\ _LST-PUT-ROW ( trow row col -- )   Draw a laid-out line as _LST-PUT
\   draws text.  Its layout already ignored an untrusted field's
\   direction controls.
: _LST-PUT-ROW  ( trow row col -- )
    _LST-TX-STYLED @ IF
        0 0 0 _LST-TX-MAP SPAL-DEFAULT DRW-TROW-STYLED EXIT
    THEN
    DRW-TROW ;

\ --- Rows ---

\ _LST-DRW-WIDTH ( column -- width )   The first column gives up the inset.
: _LST-DRW-WIDTH  ( column -- width )
    DUP _LST-COL-WIDTH SWAP 0= IF _LST-DRW-INSET @ - 0 MAX THEN ;

\ One cell: the text, clipped to the column.
: _LST-DRAW-TEXT  ( -- )
    _LST-DRW-A @ _LST-DRW-U @ _LST-DRW-ROW @ _LST-G-X @
    _LST-DRW-COL @ _LST-G-W @ _LST-COL-KIND LST-NUMBER-COLUMN = IF
        _LST-DRW-COL @ _LST-DRW-WIDTH DRW-TEXT-RIGHT
    ELSE
        _LST-PUT
    THEN ;

: _LST-DRAW-CELL  ( addr len -- )
    2DUP _LST-DRW-U ! _LST-DRW-A !
    _LST-DRW-FIELDS @ IF
        _LST-DRW-IDX @ _LST-DRW-COL @ _LST-DRW-W @ _LST-STYLE-FIELD
    ELSE
        2DROP 0
    THEN _LST-TX-STYLED !
    ['] _LST-DRAW-TEXT
    _LST-DRW-ROW @ _LST-G-X @ 1
    _LST-DRW-COL @ _LST-DRW-WIDTH
    DRW-WITH-CLIP ;

\ _LST-DRAW-COLUMNS ( xt -- )   For each column, xt ( column -- addr len ),
\   drawn in that column on _LST-DRW-ROW, after the row's inset.
: _LST-DRAW-COLUMNS  ( xt -- )
    _LST-DRW-INSET @ _LST-G-X !
    _LST-DRW-W @ _LST-NCOLS 0 DO
        I _LST-DRW-COL !
        I OVER EXECUTE _LST-DRAW-CELL
        I _LST-DRW-WIDTH 1+ _LST-G-X +!
    LOOP
    DROP ;

: _LST-LABEL-CB  ( column -- addr len )  _LST-DRW-W @ _LST-COL-LABEL ;
: _LST-FIELD-CB  ( column -- addr len )
    _LST-DRW-IDX @ SWAP _LST-DRW-W @ _LST-FIELD ;

\ A heading: its first field in bold across the whole row.
: _LST-HEADING-TEXT  ( -- )
    _LST-DRW-A @ _LST-DRW-U @ _LST-DRW-ROW @ 0 _LST-PUT ;

: _LST-DRAW-HEADING  ( -- )
    _LST-DRW-IDX @ 0 _LST-DRW-W @ _LST-FIELD _LST-DRW-U ! _LST-DRW-A !
    0 _LST-TX-STYLED !
    CELL-A-BOLD DRW-ATTR!
    ['] _LST-HEADING-TEXT _LST-DRW-ROW @ 0 1
        _LST-DRW-W @ WDG-REGION RGN-W DRW-WITH-CLIP ;

\ _LST-BOX-COL ( widget -- col )   Where a row's check box starts: one
\   cell in on a card.
: _LST-BOX-COL  ( widget -- col )
    DUP _LST-CARDS? IF DROP 1 EXIT THEN
    _LST-SECTIONED? IF _LST-INDENT ELSE 0 THEN ;

: _LST-DRAW-BOX  ( row col -- )
    0 _LST-TX-STYLED !
    _LST-DRW-FLAGS @ LST-ROW-CHECKED AND IF S" [x]" ELSE S" [ ]" THEN
    2SWAP DRW-TEXT ;

: _LST-DRAW-ITEM  ( -- )
    _LST-DRW-SECTIONED @ IF _LST-INDENT ELSE 0 THEN _LST-DRW-INSET !
    _LST-DRW-FLAGS @ LST-ROW-CHECKABLE AND IF
        _LST-DRW-ROW @ _LST-DRW-INSET @ _LST-DRAW-BOX
        _LST-BOX-W _LST-DRW-INSET +!
    THEN
    -1 _LST-DRW-FIELDS !
    ['] _LST-FIELD-CB _LST-DRAW-COLUMNS ;

\ A card: each field from its place on the card's screen rows, one line,
\ or a wrapping field's lines, each cut at the field's width.  A line of a
\ right-to-left paragraph starts at the field's right edge (APT-1-TEXT
\ Section 12).  Screen rows outside the body are not drawn.
VARIABLE _LST-CD-X        \ the field's first cell
VARIABLE _LST-CD-LIMIT    \ its width
VARIABLE _LST-CD-FA       \ its text
VARIABLE _LST-CD-FU
VARIABLE _LST-CD-LINE     \ the body's screen row of the line
VARIABLE _LST-CD-TROW     \ the laid-out line to draw, or 0 for bytes
VARIABLE _LST-CD-PAD      \ cells before a right-to-left line

: _LST-CD-IN-BODY?  ( -- flag )
    _LST-CD-LINE @ DUP 0< 0= SWAP _LST-DRW-W @ _LST-BODY-H < AND ;

: _LST-CD-PAINT  ( -- )
    _LST-DRW-W @ _LST-BODY-TOP _LST-CD-LINE @ +
    _LST-CD-TROW @ ?DUP IF
        SWAP _LST-CD-X @ _LST-CD-PAD @ + _LST-PUT-ROW EXIT
    THEN
    >R _LST-DRW-A @ _LST-DRW-U @ R> _LST-CD-X @ _LST-PUT ;

\ Draw the line the variables name, when it is in the body, and step down.
: _LST-CD-LINE-DRAW  ( -- )
    _LST-CD-IN-BODY? IF
        ['] _LST-CD-PAINT
        _LST-DRW-W @ _LST-BODY-TOP _LST-CD-LINE @ + _LST-CD-X @ 1
        _LST-CD-LIMIT @ DRW-WITH-CLIP
    THEN
    1 _LST-CD-LINE +! ;

: _LST-CD-SINGLE  ( -- )
    0 _LST-CD-TROW ! 0 _LST-CD-PAD ! 0 _LST-TX-AT !
    _LST-CD-FA @ _LST-DRW-A ! _LST-CD-FU @ _LST-DRW-U !
    _LST-CD-LINE-DRAW ;

\ Set up the line the cursor has read: bytes, or its laid-out row.
: _LST-CD-TAKE-LINE  ( -- )
    _LST-TLN TLINES-ROW DUP _LST-CD-TROW ! IF
        _LST-TLN TLINES-PARAGRAPH _LST-CD-FA @ - _LST-TX-AT !
        _LST-TLN TLINES-RTL? IF
            _LST-CD-LIMIT @ _LST-TLN TLINES-WIDTH - 0 MAX
        ELSE 0 THEN _LST-CD-PAD !
        EXIT
    THEN
    _LST-TLN TLINES-BYTES 2DUP _LST-DRW-U ! _LST-DRW-A !
    DROP _LST-CD-FA @ - _LST-TX-AT !
    0 _LST-CD-PAD ! ;

\ A wrapping field's lines, read until the body is full.
: _LST-CD-WRAPPED  ( -- )
    _LST-CD-FA @ _LST-CD-FU @ _LST-DRW-W @ _LST-TFLAGS BIDI-AUTO
    _LST-CD-LIMIT @ _LST-TLN TLINES-START
    BEGIN _LST-CD-LINE @ _LST-DRW-W @ _LST-BODY-H < AND WHILE
        _LST-CD-IN-BODY? IF _LST-CD-TAKE-LINE THEN
        _LST-CD-LINE-DRAW
        _LST-TLN TLINES-NEXT
    REPEAT ;

\ A checkable card's box is on its first screen row, when that is shown.
: _LST-DRAW-CARD  ( -- )
    _LST-DRW-FLAGS @ LST-ROW-CHECKABLE AND _LST-DRW-TOP @ 0< 0= AND IF
        _LST-DRW-ROW @ _LST-DRW-W @ _LST-BOX-COL _LST-DRAW-BOX
    THEN
    _LST-DRW-TOP @ _LST-CD-LINE !
    _LST-DRW-W @ _LST-NCOLS 0 DO
        _LST-CD-LINE @ _LST-DRW-W @ _LST-BODY-H < 0= IF LEAVE THEN
        _LST-DRW-IDX @ I _LST-DRW-W @ _LST-CARD-X _LST-CD-X !
        _LST-DRW-IDX @ I _LST-DRW-W @ _LST-CARD-LIMIT _LST-CD-LIMIT !
        _LST-DRW-IDX @ I _LST-DRW-W @ _LST-FIELD _LST-CD-FU ! _LST-CD-FA !
        _LST-CD-FA @ _LST-CD-FU @ _LST-DRW-IDX @ I _LST-DRW-W @
            _LST-STYLE-FIELD _LST-TX-STYLED !
        I _LST-DRW-W @ _LST-COL-WRAP? IF _LST-CD-WRAPPED ELSE _LST-CD-SINGLE THEN
    LOOP
    0 _LST-TX-AT ! ;

VARIABLE _LST-SL-FIRST

\ The selected row's screen rows in the body, in the current look.
: _LST-DRAW-SELECTION  ( widget -- )
    >R
    _LST-DRW-TOP @ 0 MAX _LST-SL-FIRST !
    32  _LST-SL-FIRST @ R@ _LST-BODY-TOP +  0
    _LST-DRW-TOP @ _LST-DRW-N @ + R@ _LST-BODY-H MIN _LST-SL-FIRST @ -
    R> WDG-REGION RGN-W DRW-FILL-RECT ;

: _LST-DRAW-EMPTY  ( widget -- )
    DUP _LST-O-EMPTY-U + @ DUP 0= IF 2DROP EXIT THEN
    _LST-CD-FU !
    DUP _LST-O-EMPTY-A + @ _LST-CD-FA !
    DUP WDG-REGION RGN-W DUP 4 > IF 2 ELSE 0 THEN DUP _LST-CD-X !
    2* - 1 MAX _LST-CD-LIMIT !
    _LST-BODY-H 1 > IF 1 ELSE 0 THEN _LST-CD-LINE !
    0 _LST-TX-STYLED !
    CELL-A-DIM DRW-ATTR!
    _LST-CD-WRAPPED
    0 _LST-TX-AT !
    DRW-STYLE-RESTORE ;

: _LST-DRAW  ( widget -- )
    DUP _LST-DRW-W !
    DUP _LST-SETTLE
    DUP _LST-GEOMETRY
    DUP _LST-SECTIONED? _LST-DRW-SECTIONED !
    DRW-STYLE-RESTORE
    32 0 0 3 PICK WDG-REGION RGN-H 4 PICK WDG-REGION RGN-W DRW-FILL-RECT
    DUP _LST-HEADER? IF
        0 _LST-DRW-ROW ! 0 _LST-DRW-INSET ! 0 _LST-DRW-FIELDS !
        CELL-A-BOLD DRW-ATTR!
        ['] _LST-LABEL-CB _LST-DRAW-COLUMNS
        DRW-STYLE-RESTORE
    THEN
    DUP _LST-O-COUNT + @ 0= IF _LST-DRAW-EMPTY EXIT THEN
    \ Rows from the view's first place, each on its screen rows, until the
    \ body is full.
    DUP _LST-O-SCROLL + @ _LST-DRW-IDX !
    DUP _LST-O-SCROLL-ROW + @ NEGATE _LST-DRW-TOP !
    BEGIN
        _LST-DRW-IDX @ OVER _LST-O-COUNT + @ <
        _LST-DRW-TOP @ 2 PICK _LST-BODY-H < AND
    WHILE
        _LST-DRW-IDX @ OVER _LST-ROWS _LST-DRW-N !
        DUP _LST-BODY-TOP _LST-DRW-TOP @ + _LST-DRW-ROW !
        _LST-DRW-IDX @ OVER _LST-FLAGS _LST-DRW-FLAGS !
        _LST-DRW-SECTIONED @ _LST-DRW-FLAGS @ LST-ROW-SECTION AND AND IF
            _LST-DRW-TOP @ 0< 0= IF _LST-DRAW-HEADING THEN
        ELSE
            _LST-DRW-IDX @ OVER _LST-O-SEL + @ = IF
                CELL-A-REVERSE DRW-ATTR!
                DUP _LST-DRAW-SELECTION
            THEN
            DUP _LST-CARDS? IF _LST-DRAW-CARD ELSE
                _LST-DRW-TOP @ 0< 0= IF _LST-DRAW-ITEM THEN
            THEN
        THEN
        DRW-STYLE-RESTORE
        _LST-DRW-N @ _LST-DRW-TOP +!  1 _LST-DRW-IDX +!
    REPEAT
    DROP ;

\ =====================================================================
\ 5. Handle
\ =====================================================================

VARIABLE _LST-HND-W   \ widget saved during handle

\ _LST-FIND-KEY ( key widget -- index|-1 )
\   A renderer names only rows it was sent: the shown rows and the
\   selected row.
VARIABLE _LST-FK-KEY
: _LST-FIND-KEY  ( key widget -- index|-1 )
    SWAP _LST-FK-KEY !
    DUP _LST-SETTLE
    DUP _LST-O-SEL + @ DUP 0< 0= IF
        DUP 2 PICK _LST-KEY _LST-FK-KEY @ = IF NIP EXIT THEN
    THEN DROP
    DUP _LST-SHOWN OVER _LST-O-COUNT + @ 2 PICK _LST-O-SCROLL + @ - MIN
    0 MAX 0 ?DO
        DUP _LST-O-SCROLL + @ I +
        DUP 2 PICK _LST-KEY _LST-FK-KEY @ = IF NIP UNLOOP EXIT THEN
        DROP
    LOOP
    DROP -1 ;

\ A heading or an inert row is never selected, opened or checked, and a
\ log chooses nothing.
: _LST-ITEM-EVENT  ( widget -- consumed? )
    DUP _LST-LOG? IF DROP -1 EXIT THEN
    KEY-MOUSE-ITEM-KEY @ OVER _LST-FIND-KEY
    DUP 0< IF 2DROP -1 EXIT THEN
    2DUP SWAP _LST-PASSED? IF 2DROP -1 EXIT THEN
    KEY-MOUSE-ITEM-ACTION @ CASE
        KEY-ITEM-SELECT OF OVER _LST-SELECT-ROW! ENDOF
        KEY-ITEM-OPEN OF OVER _LST-SELECT-ROW! DUP _LST-OPEN ENDOF
        KEY-ITEM-CHECK OF OVER _LST-CHECK ENDOF
        NIP
    ENDCASE
    DROP -1 ;

VARIABLE _LST-HND-COL    \ column of a press, relative to the region

\ _LST-BOX-HIT? ( index widget -- flag )   Is the press on the row's box?
\   A card's box is on its first screen row.
: _LST-BOX-HIT?  ( index widget -- flag )
    2DUP _LST-FLAGS LST-ROW-CHECKABLE AND 0= IF 2DROP 0 EXIT THEN
    DUP _LST-CARDS? _LST-AT-LINE @ 0<> AND IF 2DROP 0 EXIT THEN
    NIP _LST-BOX-COL _LST-HND-COL @ SWAP - _LST-BOX-W 1- U< ;

: _LST-POINTER  ( event widget -- consumed? )
    _LST-HND-W !
    DUP 8 + @ KEY-MOUSE-BUTTON CASE
        KEY-MOUSE-LEFT OF
            _LST-HND-W @ _LST-LOG? IF DROP -1 EXIT THEN
            16 + @                          \ mods = row<<16 | col
            DUP 0xFFFF AND _LST-HND-W @ WDG-REGION RGN-COL - _LST-HND-COL !
            16 RSHIFT                       \ absolute row (0-based)
            _LST-HND-W @ WDG-REGION RGN-ROW -
            _LST-HND-W @ _LST-BODY-TOP -
            DUP 0< IF DROP -1 EXIT THEN      \ the header row
            _LST-HND-W @ _LST-ITEM-AT          \ row index
            DUP _LST-HND-W @ _LST-O-COUNT + @ < IF
                DUP _LST-HND-W @ _LST-PASSED? IF DROP -1 EXIT THEN
                DUP _LST-HND-W @ _LST-BOX-HIT? IF
                    _LST-HND-W @ _LST-CHECK -1 EXIT
                THEN
                \ A press on the selected row opens it, as the second press
                \ of a double press does in a rich terminal.
                DUP _LST-HND-W @ _LST-O-SEL + @ = IF
                    DROP _LST-HND-W @ _LST-OPEN -1 EXIT
                THEN
                _LST-HND-W @ _LST-SELECT-ROW! -1 EXIT
            THEN
            DROP -1 EXIT                    \ in the list, past its rows
        ENDOF
        KEY-MOUSE-SCROLL-UP OF
            DROP _LST-WHEEL-ROWS NEGATE _LST-HND-W @ _LST-WHEEL -1 EXIT
        ENDOF
        KEY-MOUSE-SCROLL-DN OF
            DROP _LST-WHEEL-ROWS _LST-HND-W @ _LST-WHEEL -1 EXIT
        ENDOF
        KEY-MOUSE-ITEM OF DROP _LST-HND-W @ _LST-ITEM-EVENT EXIT ENDOF
    ENDCASE
    DROP 0 ;

\ A page is the body's screen rows less one, and at least one.
: _LST-PAGE  ( widget -- rows )  _LST-BODY-H 1- 1 MAX ;

\ _LST-LOG-KEYS ( code widget -- consumed? )   A log's keys scroll it.
: _LST-LOG-KEYS  ( code widget -- consumed? )
    _LST-HND-W !
    CASE
        KEY-UP OF -1 _LST-HND-W @ _LST-WHEEL -1 ENDOF
        KEY-DOWN OF 1 _LST-HND-W @ _LST-WHEEL -1 ENDOF
        KEY-PGUP OF
            _LST-HND-W @ _LST-PAGE NEGATE _LST-HND-W @ _LST-WHEEL -1
        ENDOF
        KEY-PGDN OF _LST-HND-W @ _LST-PAGE _LST-HND-W @ _LST-WHEEL -1 ENDOF
        KEY-HOME OF
            0 0 _LST-HND-W @ _LST-TOP!
            _LST-HND-W @ _LST-TRACK-END  _LST-HND-W @ _LST-SETTLE-VIEW
            _LST-HND-W @ WDG-DIRTY -1
        ENDOF
        KEY-END OF
            -1 _LST-HND-W @ _LST-O-FOLLOW + !  _LST-HND-W @ _LST-SETTLE-VIEW
            _LST-HND-W @ WDG-DIRTY -1
        ENDOF
        0 SWAP
    ENDCASE ;

: _LST-KEYS  ( code widget -- consumed? )
    DUP _LST-SETTLE
    DUP _LST-O-COUNT + @ 0= IF 2DROP 0 EXIT THEN
    DUP _LST-LOG? IF _LST-LOG-KEYS EXIT THEN
    _LST-HND-W !
    CASE
        KEY-UP OF
            _LST-HND-W @ _LST-O-SEL + @ 1- -1 _LST-HND-W @ _LST-SELECT-DIR! -1
        ENDOF
        KEY-DOWN OF
            _LST-HND-W @ _LST-O-SEL + @ 1+ 1 _LST-HND-W @ _LST-SELECT-DIR! -1
        ENDOF
        KEY-PGUP OF
            _LST-HND-W @ _LST-O-SEL + @ _LST-HND-W @ _LST-SHOWN -
            -1 _LST-HND-W @ _LST-SELECT-DIR! -1
        ENDOF
        KEY-PGDN OF
            _LST-HND-W @ _LST-O-SEL + @ _LST-HND-W @ _LST-SHOWN +
            1 _LST-HND-W @ _LST-SELECT-DIR! -1
        ENDOF
        KEY-HOME OF 0 1 _LST-HND-W @ _LST-SELECT-DIR! -1 ENDOF
        KEY-END OF
            _LST-HND-W @ _LST-O-COUNT + @ 1- -1 _LST-HND-W @ _LST-SELECT-DIR! -1
        ENDOF
        KEY-ENTER OF _LST-HND-W @ _LST-OPEN -1 ENDOF
        0 SWAP
    ENDCASE ;

\ _LST-CHAR ( event widget -- consumed? )   Space checks a checkable row.
: _LST-CHAR  ( event widget -- consumed? )
    >R
    DUP 16 + @ IF DROP R> DROP 0 EXIT THEN
    8 + @ BL <> IF R> DROP 0 EXIT THEN
    R@ _LST-SETTLE
    R@ _LST-O-SEL + @ DUP 0< IF DROP R> DROP 0 EXIT THEN
    DUP R@ _LST-FLAGS LST-ROW-CHECKABLE AND 0= IF DROP R> DROP 0 EXIT THEN
    R> _LST-CHECK -1 ;

\ _LST-HANDLE ( event widget -- consumed? )
: _LST-HANDLE  ( event widget -- consumed? )
    OVER @ KEY-T-MOUSE = IF _LST-POINTER EXIT THEN
    OVER @ KEY-T-SPECIAL = IF SWAP 8 + @ SWAP _LST-KEYS EXIT THEN
    OVER @ KEY-T-CHAR = IF _LST-CHAR EXIT THEN
    2DROP 0 ;

\ =====================================================================
\ 6. Storage authority
\ =====================================================================

\ LST-GENUINE? ( widget -- flag )
\   A live list this module made: its type, draw and handle words,
\   identity and region.  Pure and deliberately unguarded, so that UIDL and
\   the snapshots can check a mounted widget before they read it.
: LST-GENUINE?  ( widget -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _LST-DESC-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP _WDG-O-TYPE + @ WDG-T-LIST <> IF DROP 0 EXIT THEN
    DUP _WDG-O-DRAW-XT + @ ['] _LST-DRAW <> IF DROP 0 EXIT THEN
    DUP _WDG-O-HANDLE-XT + @ ['] _LST-HANDLE <> IF DROP 0 EXIT THEN
    DUP _LST-O-INSTANCE + @ 0= IF DROP 0 EXIT THEN
    WDG-REGION DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    RGN-SIZE MSPAN-NONWRAPPING? ;

\ Pure and deliberately unguarded: a caller span against the module's
\ mutable scratch.
: LST-STORAGE-DISJOINT?  ( address bytes -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    _LST-OWNED-LIMIT @ DUP _LST-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _LST-OWNED-START - >R
    _LST-OWNED-START R> MSPAN-OVERLAP? 0= ;

VARIABLE _LST-SD-A
VARIABLE _LST-SD-U
VARIABLE _LST-SD-W

\ LST-ITEM-VIEW-STORAGE-DISJOINT? ( address bytes widget -- flag )
\   A caller span against the module and one live list's descriptor,
\   region, and column records.
: LST-ITEM-VIEW-STORAGE-DISJOINT?  ( address bytes widget -- flag )
    >R
    2DUP LST-STORAGE-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    _LST-SD-U ! _LST-SD-A ! R> _LST-SD-W !
    _LST-SD-W @ LST-GENUINE? 0= IF 0 EXIT THEN
    _LST-SD-U @ 0= IF -1 EXIT THEN
    _LST-SD-A @ _LST-SD-U @
        _LST-SD-W @ _LST-DESC-SIZE MSPAN-OVERLAP? IF 0 EXIT THEN
    _LST-SD-A @ _LST-SD-U @
        _LST-SD-W @ WDG-REGION RGN-SIZE MSPAN-OVERLAP? IF 0 EXIT THEN
    _LST-SD-W @ _LST-O-COLUMNS-N + @ ?DUP IF
        LST-COLUMN-SIZE *
        _LST-SD-A @ _LST-SD-U @ ROT _LST-SD-W @ _LST-O-COLUMNS-A + @ SWAP
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    _LST-SD-W @ _LST-O-EMPTY-U + @ ?DUP IF
        _LST-SD-A @ _LST-SD-U @ ROT _LST-SD-W @ _LST-O-EMPTY-A + @ SWAP
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    -1 ;

\ =====================================================================
\ 7. Item view capture
\ =====================================================================

VARIABLE _LST-C-ROOT
VARIABLE _LST-C-DST
VARIABLE _LST-C-CAP
VARIABLE _LST-C-BUILDER
VARIABLE _LST-C-W
VARIABLE _LST-C-H
VARIABLE _LST-C-WIDTH
VARIABLE _LST-C-FIRST
VARIABLE _LST-C-ROW0
VARIABLE _LST-C-COUNT
VARIABLE _LST-C-SEL

VARIABLE _LST-C-SECTIONED
VARIABLE _LST-C-PARENT     \ key of the heading over the rows being captured
VARIABLE _LST-CR-I
VARIABLE _LST-CR-F

\ _LST-C-SECTION-OF ( index -- key )   The key of the heading over a row.
: _LST-C-SECTION-OF  ( index -- key )
    BEGIN DUP 0< 0= WHILE
        DUP _LST-C-W @ _LST-SECTION? IF _LST-C-W @ _LST-KEY EXIT THEN
        1-
    REPEAT
    DROP 0 ;

\ _LST-C-SECTION-FROM ( index -- )   Start a run of carried rows.
: _LST-C-SECTION-FROM  ( index -- )
    _LST-C-SECTIONED @ IF _LST-C-SECTION-OF _LST-C-PARENT ! ELSE DROP THEN ;

\ A field is published as CELL shows it (UTF8-SAFE-COPY), a wrapping
\ field with its line feeds, and in LST-UNTRUSTED mode each explicit
\ embedding, override or isolate as an inert stand-in that CELL's
\ untrusted layout treats alike (BIDI-INERT).  Both keep one scalar for
\ each scalar of the source, so style runs taken from it still fit.
VARIABLE _LST-CF-A
VARIABLE _LST-CF-U
VARIABLE _LST-CF-N
VARIABLE _LST-CF-COL
VARIABLE _LST-CF-DST
VARIABLE _LST-CF-KEEP

: _LST-C-RUN  ( start length meaning -- ok? )
    _LST-C-BUILDER @ USCOL-ITEMS-FIELD-RUN DROP -1 ;

: _LST-CAPTURE-FIELD  ( addr len column -- )
    _LST-CF-COL ! _LST-CF-U ! _LST-CF-A !
    _LST-CF-COL @ _LST-C-W @ _LST-COL-WRAP? IF UTF8-KEEP-LF ELSE 0 THEN
        _LST-CF-KEEP !
    _LST-CF-A @ _LST-CF-U @ _LST-CF-KEEP @ UTF8-SAFE-BYTES DUP _LST-CF-N !
    _LST-C-BUILDER @ USCOL-ITEMS-FIELD-BEGIN DROP
    ?DUP IF
        DUP _LST-CF-DST !
        >R _LST-CF-A @ _LST-CF-U @ _LST-CF-KEEP @ R> UTF8-SAFE-COPY
        _LST-C-W @ _LST-UNTRUSTED? IF _LST-CF-DST @ _LST-CF-N @ BIDI-INERT THEN
    THEN
    _LST-CF-A @ _LST-CF-U @ _LST-CR-I @ _LST-CF-COL @ _LST-C-W @
    _LST-STYLE-FIELD IF
        _LST-CF-A @ _LST-CF-U @ _LST-SM-A @ ['] _LST-C-RUN TSTY-RUNS DROP
    THEN
    _LST-C-BUILDER @ USCOL-ITEMS-FIELD-END DROP ;

: _LST-CAPTURE-FIELDS  ( n -- )
    0 ?DO
        _LST-CR-I @ I _LST-C-W @ _LST-FIELD I _LST-CAPTURE-FIELD
    LOOP ;

: _LST-C-ITEM-STATE  ( -- state )
    0
    _LST-CR-I @ _LST-C-SEL @ = IF USCOL-IV-SELECTED OR THEN
    _LST-CR-F @ LST-ROW-CHECKABLE AND IF
        USCOL-IV-CHECKABLE OR
        _LST-CR-F @ LST-ROW-CHECKED AND IF USCOL-IV-CHECKED OR THEN
    THEN ;

\ The builder latches its first failure, which USCOL-BUILDER-FINISH
\ reports, so building a row does not stop on one.  In sections a heading
\ carries its first field and every other row names its heading.
: _LST-CAPTURE-ROW  ( index -- )
    DUP _LST-CR-I !
    _LST-C-W @ _LST-FLAGS _LST-CR-F !
    _LST-C-SECTIONED @ _LST-CR-F @ LST-ROW-SECTION AND AND IF
        _LST-CR-I @ _LST-C-W @ _LST-KEY DUP _LST-C-PARENT !
        0 _LST-CR-I @ 0 0 USCOL-IV-SECTION
        _LST-C-BUILDER @ USCOL-ITEMS-ITEM-BEGIN DROP
        1 _LST-CAPTURE-FIELDS
    ELSE
        _LST-CR-I @ _LST-C-W @ _LST-KEY
        _LST-C-SECTIONED @ IF _LST-C-PARENT @ 1 ELSE 0 0 THEN
        _LST-CR-I @ SWAP
        _LST-C-ITEM-STATE USCOL-IV-ITEM
        _LST-C-BUILDER @ USCOL-ITEMS-ITEM-BEGIN DROP
        _LST-C-W @ _LST-NCOLS _LST-CAPTURE-FIELDS
    THEN
    _LST-C-BUILDER @ USCOL-ITEMS-ITEM-END DROP ;

: _LST-CAPTURE-PREFLIGHT?  ( root destination capacity builder widget -- flag )
    DUP LST-GENUINE? 0= IF 0 EXIT THEN
    4 PICK 0= IF 0 EXIT THEN
    3 PICK 3 PICK 2 PICK LST-ITEM-VIEW-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    1 PICK USCOL-BUILDER-SIZE 2 PICK
        LST-ITEM-VIEW-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    1 PICK USCOL-BUILDER-SIZE USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    3 PICK 3 PICK USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    -1 ;

: _LST-C-ROOT-STATE  ( -- state )
    0
    _LST-C-W @ WDG-VISIBLE? IF USCOL-STATE-VISIBLE OR THEN
    _LST-C-W @ WDG-DISABLED? 0= IF USCOL-STATE-ENABLED OR THEN
    _LST-C-W @ WDG-FOCUSED?
    _LST-C-W @ WDG-VISIBLE? AND
    _LST-C-W @ WDG-DISABLED? 0= AND IF USCOL-STATE-SELECTED OR THEN ;

: _LST-C-ROLE  ( -- role )
    _LST-C-W @ _LST-CARDS? IF USCOL-IV-CARDS EXIT THEN
    _LST-C-SECTIONED @ IF USCOL-IV-SECTIONS EXIT THEN
    _LST-C-W @ _LST-NCOLS 1 > _LST-C-W @ _LST-HEADER? OR
    IF USCOL-IV-TABLE ELSE USCOL-IV-LIST THEN ;

\ LST-ITEM-VIEW-CAPTURE
\   ( root-key destination capacity builder widget -- bytes status )
\   Build the list's item view with the caller's builder: copy mode with a
\   destination, exact measure mode with (0, 0).  A card list whose
\   wrapping field cannot be laid out is UNAVAILABLE, since its screen rows
\   are unknown.
: LST-ITEM-VIEW-CAPTURE
    ( root-key destination capacity builder widget -- bytes status )
    _LST-CAPTURE-PREFLIGHT? 0= IF
        2DROP 2DROP DROP 0 USCOL-S-INVALID EXIT
    THEN
    _LST-C-W ! _LST-C-BUILDER ! _LST-C-CAP !
    _LST-C-DST ! _LST-C-ROOT !
    _LST-C-DST @ _LST-C-CAP @ _LST-C-BUILDER @ USCOL-BUILDER-INIT
    DUP USCOL-S-OK <> IF 0 SWAP EXIT THEN DROP
    _LST-C-W @ WDG-REGION RGN-H DUP 0> 0= IF
        DROP 0 USCOL-S-UNAVAILABLE EXIT
    THEN _LST-C-H !
    _LST-C-W @ WDG-REGION RGN-W DUP 0> 0= IF
        DROP 0 USCOL-S-UNAVAILABLE EXIT
    THEN _LST-C-WIDTH !
    0 _LST-TLN-FAILED !
    \ The selection and the view as the rows leave them; the capture moves
    \ neither.
    _LST-C-W @ _LST-SCAN-SEL  _LST-S-SEL @ _LST-C-SEL !
    _LST-C-W @ _LST-SCAN-VIEW
    _LST-SV-I @ _LST-C-FIRST !  _LST-SV-R @ _LST-C-ROW0 !
    _LST-C-W @ _LST-O-COUNT + @ IF
        _LST-C-FIRST @ _LST-C-ROW0 @ _LST-C-W @ _LST-SHOWN-AT
        DUP 0= IF DROP 0 USCOL-S-UNAVAILABLE EXIT THEN
        _LST-C-W @ _LST-O-COUNT + @ _LST-C-FIRST @ - MIN 0 MAX _LST-C-COUNT !
    ELSE
        _LST-C-W @ _LST-BODY-H 0> 0= IF 0 USCOL-S-UNAVAILABLE EXIT THEN
        0 _LST-C-FIRST ! 0 _LST-C-ROW0 ! 0 _LST-C-COUNT !
    THEN
    _LST-C-W @ _LST-SECTIONED? _LST-C-SECTIONED !
    _LST-C-ROOT @ 0 0 _LST-C-H @ _LST-C-WIDTH @ _LST-C-ROOT-STATE
        _LST-C-BUILDER @ USCOL-ITEMS-BEGIN
    DUP USCOL-S-OK <> IF 0 SWAP EXIT THEN DROP
    _LST-C-ROLE 0 _LST-C-W @ _LST-O-COUNT + @ _LST-C-FIRST @ _LST-C-COUNT @
        _LST-C-ROW0 @
        _LST-C-BUILDER @ USCOL-ITEMS-SHAPE
    DUP USCOL-S-OK <> IF 0 SWAP EXIT THEN DROP
    _LST-C-W @ _LST-NCOLS 0 DO
        I _LST-C-W @ _LST-COL-KIND
        I _LST-C-W @ _LST-COL-WRAP? IF USCOL-IV-WRAP ELSE 0 THEN
        I _LST-C-W @ _LST-COL-LABEL
        _LST-C-BUILDER @ USCOL-ITEMS-COLUMN
        DUP USCOL-S-OK <> IF 0 SWAP UNLOOP EXIT THEN DROP
    LOOP
    \ Carried rows in index order: a selection above the view, the view,
    \ and a selection below it.
    _LST-C-SEL @ DUP 0< 0= SWAP _LST-C-FIRST @ < AND IF
        _LST-C-SEL @ DUP _LST-C-SECTION-FROM _LST-CAPTURE-ROW
    THEN
    _LST-C-FIRST @ _LST-C-SECTION-FROM
    _LST-C-COUNT @ 0 ?DO
        _LST-C-FIRST @ I + _LST-CAPTURE-ROW
    LOOP
    _LST-C-SEL @ _LST-C-FIRST @ _LST-C-COUNT @ + < 0= IF
        _LST-C-SEL @ DUP _LST-C-SECTION-FROM _LST-CAPTURE-ROW
    THEN
    _LST-C-W @ _LST-O-COUNT + @ 0= IF
        _LST-C-W @ _LST-O-EMPTY-U + @ ?DUP IF
            _LST-C-W @ _LST-O-EMPTY-A + @ SWAP
            _LST-C-BUILDER @ USCOL-ITEMS-EMPTY DROP
        THEN
    THEN
    _LST-C-BUILDER @ USCOL-ITEMS-END DROP
    _LST-TLN-FAILED @ IF 0 USCOL-S-UNAVAILABLE EXIT THEN
    _LST-C-BUILDER @ USCOL-BUILDER-FINISH ;

\ LST-ITEM-VIEW-MEASURE ( root-key builder widget -- bytes status )
: LST-ITEM-VIEW-MEASURE  ( root-key builder widget -- bytes status )
    >R >R 0 0 R> R> LST-ITEM-VIEW-CAPTURE ;

\ =====================================================================
\ 8. Constructor
\ =====================================================================

\ LST-NEW ( rgn key-xt field-xt -- widget )
\   An empty list with one text column; LST-ROWS! gives it rows.
: LST-NEW  ( rgn key-xt field-xt -- widget )
    >R >R                                  \ R: field key ; ( rgn )
    _LST-DESC-SIZE ALLOCATE
    0<> ABORT" LST-NEW: alloc failed"      \ ( rgn addr )
    DUP _LST-DESC-SIZE 0 FILL
    WDG-T-LIST     OVER _WDG-O-TYPE      + !
    SWAP           OVER _WDG-O-REGION    + !
    ['] _LST-DRAW  OVER _WDG-O-DRAW-XT   + !
    ['] _LST-HANDLE OVER _WDG-O-HANDLE-XT + !
    WDG-F-VISIBLE WDG-F-DIRTY OR
                   OVER _WDG-O-FLAGS     + !
    R>             OVER _LST-O-KEY-XT    + !
    R>             OVER _LST-O-FIELD-XT  + !
    -1             OVER _LST-O-SEL       + !
    _LST-CLAIM-INSTANCE OVER _LST-O-INSTANCE + ! ;

\ =====================================================================
\ 9. Public API
\ =====================================================================

\ LST-ROWS! ( count widget -- )
\   The rows changed: there are now COUNT, the first row that is not a
\   heading is selected, and the view is at the top.  A log selects
\   nothing and follows its end.
: LST-ROWS!  ( count widget -- )
    >R
    R@ _LST-RC-FREE
    0 MAX R@ _LST-O-COUNT + !
    -1 R@ _LST-O-SEL + !  0 R@ _LST-O-NONE + !
    R@ _LST-O-COUNT + @ R@ _LST-LOG? 0= AND IF
        0 1 R@ _LST-SEEK R@ _LST-O-SEL + !
    THEN
    0 0 R@ _LST-TOP!
    R@ _LST-LOG? R@ _LST-O-FOLLOW + !
    R> WDG-DIRTY ;

\ LST-RECOUNT ( count widget -- )
\   Rows were added or removed at the end: there are now COUNT.  The
\   selection and the view keep their places as far as the rows allow,
\   and a log that follows its end still follows it.
: LST-RECOUNT  ( count widget -- )
    >R 0 MAX DUP R@ _LST-O-COUNT + @ = IF DROP R> DROP EXIT THEN
    DUP R@ _LST-NCOLS * R@ _LST-RC-DROP
    R@ _LST-O-COUNT + ! R@ _LST-SETTLE R> WDG-DIRTY ;

\ LST-REFRESH ( widget -- )
\   The rows changed in place: the callbacks now give other text or flags
\   for rows the list has.  The selection and the view keep their places as
\   far as the rows allow, and the list shows the rows again.  A kept line
\   count is used again only for the same text, so none is dropped.
: LST-REFRESH  ( widget -- )  DUP _LST-SETTLE WDG-DIRTY ;

\ LST-COUNT ( widget -- count )
: LST-COUNT  ( widget -- count )  _LST-O-COUNT + @ ;

\ LST-COLUMNS! ( columns-a count widget -- )
\   Use COUNT caller-owned column records; 0 0 for one text column.
: LST-COLUMNS!  ( columns-a count widget -- )
    >R
    R@ _LST-RC-FREE
    DUP 0> IF R@ _LST-O-COLUMNS-N + ! ELSE DROP 0 R@ _LST-O-COLUMNS-N + ! THEN
    R@ _LST-O-COLUMNS-A + !
    R@ _LST-SETTLE
    R> WDG-DIRTY ;

\ LST-EMPTY-TEXT! ( addr len widget -- )
\   Set caller-owned placeholder text shown when the list has zero rows;
\   0 0 clears it.  Unchanged addr/len leaves the widget clean.
: LST-EMPTY-TEXT!  ( addr len widget -- )
    >R
    DUP 0> 0= IF 2DROP 0 0 THEN
    OVER R@ _LST-O-EMPTY-A + @ =
    OVER R@ _LST-O-EMPTY-U + @ = AND IF 2DROP R> DROP EXIT THEN
    R@ _LST-O-EMPTY-U + !
    R@ _LST-O-EMPTY-A + !
    R> WDG-DIRTY ;

\ LST-SELECT ( index widget -- )
\   Select a row and show it, or the next row that is not a heading.  The
\   selection callback runs if it moved.
: LST-SELECT  ( index widget -- )
    _LST-SELECT! ;

\ LST-DESELECT ( widget -- )
\   Select no row until one is chosen: by a press, a key, an item event
\   or LST-SELECT, which then runs the selection callback, whatever row
\   it chooses.  LST-ROWS! selects its first row again.
: LST-DESELECT  ( widget -- )
    DUP _LST-O-NONE + @ IF DROP EXIT THEN
    -1 OVER _LST-O-NONE + !  -1 OVER _LST-O-SEL + !  WDG-DIRTY ;

\ LST-SELECTED ( widget -- index )   The selected row, or -1.
: LST-SELECTED  ( widget -- index )  _LST-SCAN-SEL _LST-S-SEL @ ;

\ LST-ON-SELECT ( xt widget -- )   Callback ( index widget -- ).
: LST-ON-SELECT  ( xt widget -- )
    _LST-O-SEL-XT + ! ;

\ LST-ON-OPEN ( xt widget -- )   Callback ( index widget -- ) when the
\   selected row is opened by Enter or a renderer's OPEN.
: LST-ON-OPEN  ( xt widget -- )
    _LST-O-OPEN-XT + ! ;

\ LST-ROW-FLAGS! ( xt widget -- )   Row callback ( index widget -- flags ),
\   LST-ROW-SECTION, LST-ROW-CHECKABLE, LST-ROW-CHECKED and LST-ROW-INERT,
\   or 0 for none.
: LST-ROW-FLAGS!  ( xt widget -- )
    TUCK _LST-O-ROW-XT + ! DUP _LST-SETTLE WDG-DIRTY ;

\ LST-MODE! ( mode widget -- )   LST-CARDS, LST-UNTRUSTED and LST-LOG, or
\   0.  A log starts following its end.
: LST-MODE!  ( mode widget -- )
    DUP _LST-RC-FREE
    TUCK _LST-O-MODE + !
    DUP _LST-LOG? OVER _LST-O-FOLLOW + !
    DUP _LST-SETTLE WDG-DIRTY ;

\ LST-STYLE! ( xt widget -- )   Field style source ( text-a text-u map
\   index column widget -- styled? ), or 0 for plain text.
: LST-STYLE!  ( xt widget -- )
    TUCK _LST-O-STYLE-XT + ! WDG-DIRTY ;

\ LST-ON-CHECK ( xt widget -- )   Callback ( index widget -- ) when a
\   checkable row is checked or unchecked.  The caller changes the row.
: LST-ON-CHECK  ( xt widget -- )
    _LST-O-CHECK-XT + ! ;

\ LST-CONTEXT! ( context widget -- ) and LST-CONTEXT@ ( widget -- context )
: LST-CONTEXT!  ( context widget -- )
    2DUP _LST-O-CONTEXT + @ = IF 2DROP EXIT THEN
    TUCK _LST-O-CONTEXT + ! DUP _LST-SETTLE WDG-DIRTY ;
: LST-CONTEXT@  ( widget -- context )  _LST-O-CONTEXT + @ ;

\ LST-SCROLL-TO ( index widget -- )   Scroll so a row is shown.
: LST-SCROLL-TO  ( index widget -- )
    TUCK _LST-SHOW DUP _LST-TRACK-END WDG-DIRTY ;

\ LST-SCROLL-END ( widget -- )   Show the last rows; a log then follows
\   its end.  The selection does not move.
: LST-SCROLL-END  ( widget -- )
    >R R@ _LST-LAST-TOP R@ _LST-TOP!
    R@ _LST-TRACK-END R@ _LST-SETTLE-VIEW R> WDG-DIRTY ;

\ LST-SCROLL-INFO ( widget -- content-h offset visible-h )
\   Scroll parameters for a scroll container, in screen rows: all of them,
\   those above the view, and the body's.
: LST-SCROLL-INFO  ( widget -- content-h offset visible-h )
    >R R@ _LST-SCAN-VIEW
    R@ _LST-O-COUNT + @ 0 R@ _LST-ROWS-BEFORE
    _LST-SV-I @ _LST-SV-R @ R@ _LST-ROWS-BEFORE
    R> _LST-BODY-H ;

\ LST-SCROLL-SET ( offset widget -- )
\   Start the view OFFSET screen rows down, within the rows.  Does NOT
\   change the selection.
: LST-SCROLL-SET  ( offset widget -- )
    >R 0 MAX 0 0 ROT R@ _LST-FORWARD R@ _LST-TOP!
    R@ _LST-TRACK-END R@ _LST-SETTLE-VIEW R> WDG-DIRTY ;

: LST-INSTANCE@  ( widget -- token )
    DUP LST-GENUINE? 0= IF DROP 0 EXIT THEN
    _LST-O-INSTANCE + @ ;

\ The room every list's draw shares, the style map and the text cursor's
\ buffers, grows with the longest field a list drew.  It goes when a list
\ goes, and the next draw takes what it needs again.
: _LST-SHARED-FREE  ( -- )
    _LST-SM-A @ ?DUP IF FREE THEN
    0 _LST-SM-A ! 0 _LST-SM-CAP !
    _LST-TLN TLINES-FREE ;

\ LST-FREE ( widget -- )
: LST-FREE  ( widget -- )
    DUP _LST-RC-FREE FREE _LST-SHARED-FREE ;

\ =====================================================================
\ 10. Guard
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../concurrency/guard.f
GUARD _lst-guard

' LST-NEW         CONSTANT _lst-new-xt
' LST-ROWS!       CONSTANT _lst-rows-xt
' LST-RECOUNT     CONSTANT _lst-recount-xt
' LST-REFRESH     CONSTANT _lst-refresh-xt
' LST-COUNT       CONSTANT _lst-count-xt
' LST-COLUMNS!    CONSTANT _lst-columns-xt
' LST-EMPTY-TEXT! CONSTANT _lst-empty-text-xt
' LST-SELECT      CONSTANT _lst-select-xt
' LST-DESELECT    CONSTANT _lst-deselect-xt
' LST-SELECTED    CONSTANT _lst-selected-xt
' LST-ON-SELECT   CONSTANT _lst-onsel-xt
' LST-ON-OPEN     CONSTANT _lst-onopen-xt
' LST-ROW-FLAGS!  CONSTANT _lst-rowflags-xt
' LST-ON-CHECK    CONSTANT _lst-oncheck-xt
' LST-MODE!       CONSTANT _lst-mode-xt
' LST-STYLE!      CONSTANT _lst-style-xt
' LST-CONTEXT!    CONSTANT _lst-context-s-xt
' LST-CONTEXT@    CONSTANT _lst-context-g-xt
' LST-SCROLL-TO   CONSTANT _lst-scrollto-xt
' LST-SCROLL-END  CONSTANT _lst-scrollend-xt
' LST-INSTANCE@   CONSTANT _lst-instance-xt
' LST-ITEM-VIEW-CAPTURE CONSTANT _lst-capture-xt
' LST-ITEM-VIEW-MEASURE CONSTANT _lst-measure-xt
' LST-ITEM-VIEW-STORAGE-DISJOINT? CONSTANT _lst-disjoint-q-xt
' LST-FREE        CONSTANT _lst-free-xt

: LST-NEW         _lst-new-xt       _lst-guard WITH-GUARD ;
: LST-ROWS!       _lst-rows-xt      _lst-guard WITH-GUARD ;
: LST-RECOUNT     _lst-recount-xt   _lst-guard WITH-GUARD ;
: LST-REFRESH     _lst-refresh-xt   _lst-guard WITH-GUARD ;
: LST-COUNT       _lst-count-xt     _lst-guard WITH-GUARD ;
: LST-COLUMNS!    _lst-columns-xt   _lst-guard WITH-GUARD ;
: LST-EMPTY-TEXT! _lst-empty-text-xt _lst-guard WITH-GUARD ;
: LST-SELECT      _lst-select-xt    _lst-guard WITH-GUARD ;
: LST-DESELECT    _lst-deselect-xt  _lst-guard WITH-GUARD ;
: LST-SELECTED    _lst-selected-xt  _lst-guard WITH-GUARD ;
: LST-ON-SELECT   _lst-onsel-xt     _lst-guard WITH-GUARD ;
: LST-ON-OPEN     _lst-onopen-xt    _lst-guard WITH-GUARD ;
: LST-ROW-FLAGS!  _lst-rowflags-xt  _lst-guard WITH-GUARD ;
: LST-ON-CHECK    _lst-oncheck-xt   _lst-guard WITH-GUARD ;
: LST-MODE!       _lst-mode-xt      _lst-guard WITH-GUARD ;
: LST-STYLE!      _lst-style-xt     _lst-guard WITH-GUARD ;
: LST-CONTEXT!    _lst-context-s-xt _lst-guard WITH-GUARD ;
: LST-CONTEXT@    _lst-context-g-xt _lst-guard WITH-GUARD ;
: LST-SCROLL-TO   _lst-scrollto-xt  _lst-guard WITH-GUARD ;
: LST-SCROLL-END  _lst-scrollend-xt _lst-guard WITH-GUARD ;
: LST-INSTANCE@   _lst-instance-xt  _lst-guard WITH-GUARD ;
: LST-ITEM-VIEW-CAPTURE _lst-capture-xt _lst-guard WITH-GUARD ;
: LST-ITEM-VIEW-MEASURE _lst-measure-xt _lst-guard WITH-GUARD ;
: LST-ITEM-VIEW-STORAGE-DISJOINT?
    _lst-disjoint-q-xt _lst-guard WITH-GUARD ;
: LST-FREE        _lst-free-xt      _lst-guard WITH-GUARD ;
[THEN] [THEN]

CREATE _LST-OWNED-END
_LST-OWNED-END _LST-OWNED-LIMIT !
