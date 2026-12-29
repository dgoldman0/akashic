\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  daybook.f - Daily planner, tasks, events, and notes
\ =====================================================================
\  Durable data is stored in /daybook.md using a small Markdown dialect:
\    - [ ] 2026-07-10 | unfinished task
\    - [x] 2026-07-10 | finished task
\    - 2026-07-10 09:30 | timed event
\    > 2026-07-10 | note
\
\  Inside Desk, F4 shows the automations Desk runs for Daybook
\  (automation-view.f).
\
\  Entry: DAYBOOK-ENTRY ( desc -- )  for Desk
\         DAYBOOK-RUN   ( -- )       standalone
\ =====================================================================

PROVIDED akashic-tui-daybook

REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/text-grid.f
REQUIRE ../../widgets/list.f
REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widget.f
REQUIRE ../../../utils/fs/vfs.f
REQUIRE ../../../utils/fs/vfs-access.f
REQUIRE ../../../utils/fs/vfs-replace.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../utils/system-tz.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/construction.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/lens-binding.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../interop/resource-session.f
REQUIRE automation-view.f
REQUIRE planner.f
REQUIRE reminder-create.f
REQUIRE resident.f
REQUIRE ../../../utils/clipboard.f

86400 CONSTANT _DB-SECONDS-DAY
96    CONSTANT _DB-MAX-ENTRIES
120   CONSTANT _DB-TEXT-CAP
160   CONSTANT _DB-ENTRY-SZ
32768 CONSTANT _DB-IO-CAP

72 CONSTANT _DB-WIDE-MIN-WIDTH
14 CONSTANT _DB-WIDE-MIN-HEIGHT
25 CONSTANT _DB-CALENDAR-WIDTH
10 CONSTANT _DB-CALENDAR-HEIGHT
 8 CONSTANT _DB-GRID-ROWS
 7 CONSTANT _DB-GRID-COLUMNS
 1 CONSTANT _DB-GRID-ROOT-KEY
 1 CONSTANT _DB-GRID-TITLE-KEY
 2 CONSTANT _DB-GRID-WEEKDAY-KEY-BASE
 9 CONSTANT _DB-GRID-DATE-KEY-BIAS
32 CONSTANT _DB-GRID-TITLE-CAP

\ Gregorian months carry one title, seven weekday headers, and at most 42
\ grid dates (up to six full Monday-Sunday weeks including adjacent-month
\ days).  A 32-byte title covers the longest month plus a signed cell year.
32 USCOL-TEXT-ITEM-BYTES CONSTANT _DB-GRID-TITLE-ITEM-CAP
 2 USCOL-TEXT-ITEM-BYTES CONSTANT _DB-GRID-SHORT-ITEM-CAP
USCOL-TEXT-FIXED-SIZE _DB-GRID-TITLE-ITEM-CAP +
    49 _DB-GRID-SHORT-ITEM-CAP * + CONSTANT _DB-GRID-BANK-CAP
50 8 * CONSTANT _DB-GRID-WORK-CAP

1 CONSTANT _DB-K-TASK
2 CONSTANT _DB-K-EVENT
3 CONSTANT _DB-K-NOTE

0 CONSTANT _DB-PRM-NONE
1 CONSTANT _DB-PRM-TASK
2 CONSTANT _DB-PRM-EVENT
3 CONSTANT _DB-PRM-NOTE
4 CONSTANT _DB-PRM-REMINDER-WHEN
5 CONSTANT _DB-PRM-REMINDER-REPEAT
6 CONSTANT _DB-PRM-REMINDER-ZONE
7 CONSTANT _DB-PRM-DEFAULT-ZONE
8 CONSTANT _DB-PRM-AGENT-MINUTES
9 CONSTANT _DB-PRM-AGENT-REPLY

\ What the automations show: their list; a page of a new Agent run, a
\ choice its model makes or its prompt; or a schedule's details.
0 CONSTANT _DB-PAGE-LIST
1 CONSTANT _DB-PAGE-CHOICE
2 CONSTANT _DB-PAGE-PROMPT
3 CONSTANT _DB-PAGE-DETAILS
\ A new Agent run's prompt starts with this much room, which doubles as
\ the prompt needs.
64 CONSTANT _DB-PE-START

0 CONSTANT _DB-L-S-OK
1 CONSTANT _DB-L-S-MISSING
2 CONSTANT _DB-L-S-IO
3 CONSTANT _DB-L-S-TOO-LARGE
4 CONSTANT _DB-L-S-INVALID
5 CONSTANT _DB-L-S-CAPACITY
6 CONSTANT _DB-L-S-TEXT
7 CONSTANT _DB-L-S-RECOVERY
8 CONSTANT _DB-L-S-STALE
9 CONSTANT _DB-L-S-SHARED

1001 CONSTANT _DB-W-S-SHARED

 0 CONSTANT _DB-E-KIND
 8 CONSTANT _DB-E-DONE
16 CONSTANT _DB-E-DATE
24 CONSTANT _DB-E-MINUTE
32 CONSTANT _DB-E-TEXT-U
40 CONSTANT _DB-E-TEXT

VARIABLE _DB-CURRENT-STATE
0 _DB-CURRENT-STATE !
VARIABLE _DB-CURRENT-INSTANCE
0 _DB-CURRENT-INSTANCE !
CMP-LAYOUT-BEGIN

_DB-CURRENT-STATE _DB-MAX-ENTRIES _DB-ENTRY-SZ * CMP-FIELD: _DB-ENTRIES
_DB-CURRENT-STATE CMP-CELL: _DB-COUNT
_DB-CURRENT-STATE CMP-CELL: _DB-SELECTED-DATE
_DB-CURRENT-STATE CMP-CELL: _DB-TODAY-CACHE
_DB-CURRENT-STATE CMP-CELL: _DB-SELECTED
_DB-CURRENT-STATE CMP-CELL: _DB-DIRTY
_DB-CURRENT-STATE CMP-CELL: _DB-VIEW-DIRTY
_DB-CURRENT-STATE VFA-SCOPE-SIZE CMP-FIELD: _DB-LOAD-SCOPE
_DB-CURRENT-STATE VREPL-SIZE CMP-FIELD: _DB-REPLACE
_DB-CURRENT-STATE CMP-CELL: _DB-DISCARD-ARMED
_DB-CURRENT-STATE CMP-CELL: _DB-SOURCE-BLOCKED
_DB-CURRENT-STATE CMP-CELL: _DB-SAVE-STALE

\ A Daybook instance is either a standalone VFS client or a session onto the
\ activation-local semantic owner.  Service pointers are borrowed; identity,
\ reference, and binding state are copied into the instance allocation.
_DB-CURRENT-STATE RSES-SIZE CMP-FIELD: _DB-RESOURCE-SESSION
_DB-CURRENT-STATE CMP-CELL: _DB-CAPTURE-HOP

_DB-CURRENT-STATE CMP-CELL: _DB-E-BODY
_DB-CURRENT-STATE CMP-CELL: _DB-E-SBAR
_DB-CURRENT-STATE CMP-CELL: _DB-E-SBAR-DATE
_DB-CURRENT-STATE CMP-CELL: _DB-E-SBAR-STATE

_DB-CURRENT-STATE 40 CMP-FIELD: _DB-PANEL
_DB-CURRENT-STATE CMP-CELL: _DB-PANEL-RGN
_DB-CURRENT-STATE CMP-CELL: _DB-GRID-WIDGET

\ The agenda is a list in sections, one per kind of entry.  Each row is a
\ heading, coded as the negated kind, or the index of an entry of the
\ selected day.
_DB-CURRENT-STATE CMP-CELL: _DB-AGENDA
_DB-CURRENT-STATE CMP-CELL: _DB-AGENDA-RGN
_DB-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _DB-AGENDA-COLUMNS
_DB-CURRENT-STATE 16 CMP-FIELD: _DB-AGENDA-HDR-DATE
_DB-CURRENT-STATE 16 CMP-FIELD: _DB-AGENDA-HDR-CNT
_DB-CURRENT-STATE CMP-CELL: _DB-AGENDA-HDR-CNT-U
_DB-CURRENT-STATE CMP-CELL: _DB-ROW-N
_DB-CURRENT-STATE _DB-MAX-ENTRIES 3 + CELLS CMP-FIELD: _DB-ROWS
_DB-CURRENT-STATE CMP-CELL: _DB-GRID-RGN
_DB-CURRENT-STATE CMP-CELL: _DB-GRID-ACTIVE-A
_DB-CURRENT-STATE CMP-CELL: _DB-GRID-ACTIVE-U
_DB-CURRENT-STATE _DB-GRID-BANK-CAP CMP-FIELD: _DB-GRID-BANK-A
_DB-CURRENT-STATE _DB-GRID-BANK-CAP CMP-FIELD: _DB-GRID-BANK-B
_DB-CURRENT-STATE USCOL-BUILDER-SIZE CMP-FIELD: _DB-GRID-BUILDER
_DB-CURRENT-STATE _DB-GRID-WORK-CAP CMP-FIELD: _DB-GRID-WORK
_DB-CURRENT-STATE USCOL-SUMMARY-SIZE CMP-FIELD: _DB-GRID-SUMMARY
_DB-CURRENT-STATE _DB-GRID-TITLE-CAP CMP-FIELD: _DB-GRID-TITLE

_DB-CURRENT-STATE CMP-CELL: _DB-PROMPT
_DB-CURRENT-STATE CMP-CELL: _DB-PROMPT-RGN
_DB-CURRENT-STATE CMP-CELL: _DB-PROMPT-MODE

_DB-CURRENT-STATE _DB-IO-CAP CMP-FIELD: _DB-IO-BUF
_DB-CURRENT-STATE CMP-CELL: _DB-IO-U
_DB-CURRENT-STATE 16 CMP-FIELD: _DB-DATE-BUF
_DB-CURRENT-STATE 96 CMP-FIELD: _DB-STATUS-BUF
_DB-CURRENT-STATE CMP-CELL: _DB-STATUS-U

\ The body shows the calendar or, inside Desk, the automations.  The view
\ borrows the automation service Desk lends.
_DB-CURRENT-STATE CMP-CELL: _DB-AUTOMATIONS-SHOWN
_DB-CURRENT-STATE DBAV-SIZE CMP-FIELD: _DB-AV
_DB-CURRENT-STATE CMP-CELL: _DB-AV-LIST
_DB-CURRENT-STATE CMP-CELL: _DB-AV-RGN
_DB-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _DB-AV-COLUMNS
\ The key of the selected row, kept across rebuilds.
_DB-CURRENT-STATE CMP-CELL: _DB-AV-KEYSEL
\ The row a delete prompt names.
_DB-CURRENT-STATE CMP-CELL: _DB-AV-DOOMED
\ The approval note the status line shows, to see it change.
_DB-CURRENT-STATE CMP-CELL: _DB-AV-ASK-SHOWN
\ The zone prompt's label, which names the default zone and stays put
\ while the prompt shows.
_DB-CURRENT-STATE 32 TZ-STRING-MAX + CMP-FIELD: _DB-RN-LABEL
_DB-CURRENT-STATE CMP-CELL: _DB-RN-LABEL-U
\ What the prompts make: a reminder or an Agent run.
_DB-CURRENT-STATE CMP-CELL: _DB-CREATING
\ A new Agent run's pages: which shows, the kind of choice, the list of
\ choices, and the prompt's text area over a buffer that grows as the
\ prompt is typed.  Escape once with a prompt typed arms its discard.
_DB-CURRENT-STATE CMP-CELL: _DB-AV-PAGE
_DB-CURRENT-STATE CMP-CELL: _DB-AV-KIND
_DB-CURRENT-STATE CMP-CELL: _DB-CH-LIST
_DB-CURRENT-STATE CMP-CELL: _DB-CH-RGN
_DB-CURRENT-STATE CMP-CELL: _DB-PE-TXTA
_DB-CURRENT-STATE CMP-CELL: _DB-PE-RGN
_DB-CURRENT-STATE CMP-CELL: _DB-PE-BUF
_DB-CURRENT-STATE CMP-CELL: _DB-PE-CAP
_DB-CURRENT-STATE CMP-CELL: _DB-PE-ARMED
\ A schedule's details: a list of cards, each a fact's label and text.
_DB-CURRENT-STATE CMP-CELL: _DB-DT-LIST
_DB-CURRENT-STATE CMP-CELL: _DB-DT-RGN
_DB-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _DB-DT-COLUMNS

\ Score-guided day planner view (F5), lazily backed by planner.f.
48 CONSTANT _DB-PL-MAX-ROWS
_DB-CURRENT-STATE CMP-CELL: _DB-PLANNER-SHOWN
_DB-CURRENT-STATE CMP-CELL: _DB-PLANNER
_DB-CURRENT-STATE CMP-CELL: _DB-PL-RAW
_DB-CURRENT-STATE CMP-CELL: _DB-PL-LIST
_DB-CURRENT-STATE CMP-CELL: _DB-PL-RGN
_DB-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _DB-PL-COLUMNS
_DB-CURRENT-STATE CMP-CELL: _DB-PL-ROW-N
_DB-CURRENT-STATE _DB-PL-MAX-ROWS CELLS CMP-FIELD: _DB-PL-ROW-KIND
_DB-CURRENT-STATE _DB-PL-MAX-ROWS CELLS CMP-FIELD: _DB-PL-ROW-DATA
_DB-CURRENT-STATE 160 CMP-FIELD: _DB-PL-C0-BUF
_DB-CURRENT-STATE CMP-CELL: _DB-PL-C0-U
_DB-CURRENT-STATE 64 CMP-FIELD: _DB-PL-C1-BUF
_DB-CURRENT-STATE CMP-CELL: _DB-PL-C1-U
_DB-CURRENT-STATE 48 CMP-FIELD: _DB-PL-HDR-R
_DB-CURRENT-STATE CMP-CELL: _DB-PL-HDR-R-U

CMP-LAYOUT-SIZE CONSTANT _DB-STATE-SIZE

\ Private compatibility accessors keep the Daybook model code readable while
\ the retained discovery, exact binding, and request lifecycle live in RSES.
: _DB-RESOURCE-MODE       ( -- a ) _DB-RESOURCE-SESSION RSES.MODE ;
: _DB-SHARED-REF          ( -- ref ) _DB-RESOURCE-SESSION RSES.REF ;
: _DB-SHARED-BIND         ( -- bind ) _DB-RESOURCE-SESSION RSES.BIND ;
: _DB-SHARED-SNAPSHOT-CAP ( -- a ) _DB-RESOURCE-SESSION RSES.SNAPSHOT ;
: _DB-SHARED-REPLACE-CAP  ( -- a ) _DB-RESOURCE-SESSION RSES.REPLACE ;
: _DB-SHARED-REQUEST      ( -- a ) _DB-RESOURCE-SESSION RSES.REQUEST ;

VARIABLE _DB-SHARED-ADVANCE-XT
' LBIND-ADVANCE _DB-SHARED-ADVANCE-XT !

: _DB-SHARED-ADVANCE  ( request context binding -- status )
    _DB-SHARED-ADVANCE-XT @ EXECUTE ;

: _DB-ACTIVATE  ( instance -- )
    DUP _DB-CURRENT-INSTANCE !
    CINST-STATE _DB-CURRENT-STATE ! ;

: _DB-SHARED-BLOCK!  ( -- )
    _DB-RESOURCE-SESSION RSES-HELD? IF
        RSES-M-STALE
    ELSE
        RSES-M-BLOCKED
    THEN _DB-RESOURCE-MODE !
    -1 _DB-SOURCE-BLOCKED ! ;

: _DB-SHARED-REFRESH  ( -- status )
    _DB-RESOURCE-SESSION RSES-REFRESH ;

: _DB-SHARED-INIT  ( -- )
    0 _DB-CAPTURE-HOP !
    S" org.akashic.resource.daybook" _DB-CURRENT-INSTANCE @
        _DB-RESOURCE-SESSION RSES-INIT DROP
    ['] _DB-SHARED-ADVANCE _DB-RESOURCE-SESSION RSES.ADVANCE-XT !
    _DB-RESOURCE-MODE @ DUP RSES-M-BLOCKED =
        SWAP RSES-M-STALE = OR IF
        -1 _DB-SOURCE-BLOCKED !
    ELSE
        0 _DB-SOURCE-BLOCKED !
    THEN ;

: _DB-SHARED-FINI  ( -- )
    0 _DB-CAPTURE-HOP !
    \ Desk frees applet component state after this callback returns, so a
    \ retryable pool release must complete while the embedded token is live.
    BEGIN
        _DB-RESOURCE-SESSION RSES-FINI
        DUP RSES-S-RELEASE =
    WHILE
        DROP YIELD?
    REPEAT
    RSES-S-OK <> IF RSES-S-INVALID THROW THEN ;

: _DB-ENTRY  ( index -- addr )
    _DB-ENTRY-SZ * _DB-ENTRIES + ;

: _DB-NOW-DAY  ( -- epoch )
    DT-NOW-S DUP SYSTZ-UTC>LOCAL 0= IF NIP ELSE DROP THEN
    _DB-SECONDS-DAY / _DB-SECONDS-DAY * ;

: _DB-TODAY  ( -- epoch )
    _DB-TODAY-CACHE @ ?DUP IF EXIT THEN _DB-NOW-DAY ;

: _DB-REFRESH-TODAY  ( -- changed? )
    _DB-NOW-DAY DUP _DB-TODAY-CACHE @ = IF DROP 0 EXIT THEN
    _DB-TODAY-CACHE ! -1 ;

: _DB-CLEAR  ( -- )
    _DB-ENTRIES _DB-MAX-ENTRIES _DB-ENTRY-SZ * 0 FILL
    0 _DB-COUNT !
    0 _DB-SELECTED ! ;

VARIABLE _DB-A-KIND
VARIABLE _DB-A-DONE
VARIABLE _DB-A-DATE
VARIABLE _DB-A-MINUTE
VARIABLE _DB-A-TEXT-A
VARIABLE _DB-A-TEXT-U
VARIABLE _DB-A-N
VARIABLE _DB-A-ENTRY

VARIABLE _DB-TV-A
VARIABLE _DB-TV-U
VARIABLE _DB-TV-OK

: _DB-TEXT-VALID?  ( addr len -- flag )
    _DB-TV-U ! _DB-TV-A !
    _DB-TV-U @ 0< _DB-TV-U @ _DB-TEXT-CAP > OR IF 0 EXIT THEN
    _DB-TV-U @ 0> _DB-TV-A @ 0= AND IF 0 EXIT THEN
    _DB-TV-A @ _DB-TV-U @ UTF8-VALID? 0= IF 0 EXIT THEN
    -1 _DB-TV-OK !
    _DB-TV-U @ 0 ?DO
        _DB-TV-A @ I + C@ DUP 10 = SWAP 13 = OR IF
            0 _DB-TV-OK !
        THEN
    LOOP
    _DB-TV-OK @ ;

: _DB-ADD  ( kind done date minute text-a text-u -- index | -1 )
    _DB-A-TEXT-U ! _DB-A-TEXT-A ! _DB-A-MINUTE !
    _DB-A-DATE ! _DB-A-DONE ! _DB-A-KIND !
    _DB-COUNT @ _DB-MAX-ENTRIES >= IF -1 EXIT THEN
    _DB-A-TEXT-A @ _DB-A-TEXT-U @ _DB-TEXT-VALID? 0= IF -1 EXIT THEN
    _DB-COUNT @ DUP _DB-ENTRY _DB-A-ENTRY !
    _DB-A-KIND @   _DB-A-ENTRY @ _DB-E-KIND + !
    _DB-A-DONE @   _DB-A-ENTRY @ _DB-E-DONE + !
    _DB-A-DATE @   _DB-A-ENTRY @ _DB-E-DATE + !
    _DB-A-MINUTE @ _DB-A-ENTRY @ _DB-E-MINUTE + !
    _DB-A-TEXT-U @ _DB-A-N !
    _DB-A-N @ _DB-A-ENTRY @ _DB-E-TEXT-U + !
    _DB-A-TEXT-A @ _DB-A-ENTRY @ _DB-E-TEXT + _DB-A-N @ CMOVE
    1 _DB-COUNT +! ;

VARIABLE _DB-N-A
VARIABLE _DB-N-U
VARIABLE _DB-N-ACC
VARIABLE _DB-N-OK

: _DB-FIXED-NUM  ( addr digits -- n flag )
    _DB-N-U ! _DB-N-A ! 0 _DB-N-ACC ! -1 _DB-N-OK !
    _DB-N-U @ 0 ?DO
        _DB-N-A @ I + C@
        DUP [CHAR] 0 < OVER [CHAR] 9 > OR IF
            DROP 0 _DB-N-OK !
        ELSE
            [CHAR] 0 - _DB-N-ACC @ 10 * + _DB-N-ACC !
        THEN
    LOOP
    _DB-N-ACC @ _DB-N-OK @ ;

VARIABLE _DB-P-A
VARIABLE _DB-P-U
VARIABLE _DB-P-Y
VARIABLE _DB-P-M
VARIABLE _DB-P-D
VARIABLE _DB-P-H
VARIABLE _DB-P-MIN

: _DB-PARSE-DATE  ( addr len -- epoch flag )
    _DB-P-U ! _DB-P-A !
    _DB-P-U @ 10 < IF 0 0 EXIT THEN
    _DB-P-A @ 4 + C@ [CHAR] - <> IF 0 0 EXIT THEN
    _DB-P-A @ 7 + C@ [CHAR] - <> IF 0 0 EXIT THEN
    _DB-P-A @ 4 _DB-FIXED-NUM 0= IF DROP 0 0 EXIT THEN _DB-P-Y !
    _DB-P-A @ 5 + 2 _DB-FIXED-NUM 0= IF DROP 0 0 EXIT THEN _DB-P-M !
    _DB-P-A @ 8 + 2 _DB-FIXED-NUM 0= IF DROP 0 0 EXIT THEN _DB-P-D !
    _DB-P-Y @ 1970 < IF 0 0 EXIT THEN
    _DB-P-M @ 1 < _DB-P-M @ 12 > OR IF 0 0 EXIT THEN
    _DB-P-D @ 1 < IF 0 0 EXIT THEN
    _DB-P-Y @ _DB-P-M @ DT-MONTH-DAYS
    DUP IF 2DROP 0 0 EXIT THEN DROP
    _DB-P-D @ SWAP > IF 0 0 EXIT THEN
    _DB-P-Y @ _DB-P-M @ _DB-P-D @ DT-YMD>EPOCH-S
    DUP IF 2DROP 0 0 EXIT THEN DROP -1 ;

: _DB-PARSE-TIME  ( addr len -- minute flag )
    _DB-P-U ! _DB-P-A !
    _DB-P-U @ 5 < IF 0 0 EXIT THEN
    _DB-P-A @ 2 + C@ [CHAR] : <> IF 0 0 EXIT THEN
    _DB-P-A @ 2 _DB-FIXED-NUM 0= IF DROP 0 0 EXIT THEN _DB-P-H !
    _DB-P-A @ 3 + 2 _DB-FIXED-NUM 0= IF DROP 0 0 EXIT THEN _DB-P-MIN !
    _DB-P-H @ 23 > _DB-P-MIN @ 59 > OR IF 0 0 EXIT THEN
    _DB-P-H @ 60 * _DB-P-MIN @ + -1 ;

VARIABLE _DB-LINE-A
VARIABLE _DB-LINE-U
VARIABLE _DB-LINE-DATE
VARIABLE _DB-LINE-TIME
VARIABLE _DB-LINE-DONE
VARIABLE _DB-LINE-KIND
VARIABLE _DB-LINE-TEXT-A
VARIABLE _DB-LINE-TEXT-U
VARIABLE _DB-PARSE-ERROR
VARIABLE _DB-PARSE-COUNT
VARIABLE _DB-PARSE-HEADER
VARIABLE _DB-PARSE-COMMIT

: _DB-LINE-TEXT!  ( addr len -- flag )
    2DUP _DB-TEXT-VALID? 0= IF
        2DROP _DB-L-S-TEXT _DB-PARSE-ERROR ! 0 EXIT
    THEN
    _DB-LINE-TEXT-U ! _DB-LINE-TEXT-A ! -1 ;

: _DB-PARSE-TASK?  ( -- flag )
    _DB-LINE-U @ 19 < IF 0 EXIT THEN
    _DB-LINE-A @ C@ [CHAR] - <> IF 0 EXIT THEN
    _DB-LINE-A @ 1+ C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 2 + C@ [CHAR] [ <> IF 0 EXIT THEN
    _DB-LINE-A @ 4 + C@ [CHAR] ] <> IF 0 EXIT THEN
    _DB-LINE-A @ 5 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 16 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 17 + C@ [CHAR] | <> IF 0 EXIT THEN
    _DB-LINE-A @ 18 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 3 + C@ DUP [CHAR] x = IF
        DROP -1 _DB-LINE-DONE !
    ELSE BL <> IF 0 EXIT THEN 0 _DB-LINE-DONE ! THEN
    _DB-LINE-A @ 6 + 10 _DB-PARSE-DATE
    0= IF DROP 0 EXIT THEN _DB-LINE-DATE !
    _DB-LINE-A @ 19 + _DB-LINE-U @ 19 - _DB-LINE-TEXT! 0= IF
        0 EXIT
    THEN
    _DB-K-TASK _DB-LINE-KIND ! -1 _DB-LINE-TIME !
    -1 ;

: _DB-PARSE-EVENT?  ( -- flag )
    _DB-LINE-U @ 21 < IF 0 EXIT THEN
    _DB-LINE-A @ C@ [CHAR] - <> IF 0 EXIT THEN
    _DB-LINE-A @ 1+ C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 12 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 18 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 19 + C@ [CHAR] | <> IF 0 EXIT THEN
    _DB-LINE-A @ 20 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 2 + 10 _DB-PARSE-DATE
    0= IF DROP 0 EXIT THEN _DB-LINE-DATE !
    _DB-LINE-A @ 13 + 5 _DB-PARSE-TIME
    0= IF DROP 0 EXIT THEN _DB-LINE-TIME !
    _DB-LINE-A @ 21 + _DB-LINE-U @ 21 - _DB-LINE-TEXT! 0= IF
        0 EXIT
    THEN
    _DB-K-EVENT _DB-LINE-KIND ! 0 _DB-LINE-DONE !
    -1 ;

: _DB-PARSE-NOTE?  ( -- flag )
    _DB-LINE-U @ 15 < IF 0 EXIT THEN
    _DB-LINE-A @ C@ [CHAR] > <> IF 0 EXIT THEN
    _DB-LINE-A @ 1+ C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 12 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 13 + C@ [CHAR] | <> IF 0 EXIT THEN
    _DB-LINE-A @ 14 + C@ BL <> IF 0 EXIT THEN
    _DB-LINE-A @ 2 + 10 _DB-PARSE-DATE
    0= IF DROP 0 EXIT THEN _DB-LINE-DATE !
    _DB-LINE-A @ 15 + _DB-LINE-U @ 15 - _DB-LINE-TEXT! 0= IF
        0 EXIT
    THEN
    _DB-K-NOTE _DB-LINE-KIND ! 0 _DB-LINE-DONE ! -1 _DB-LINE-TIME !
    -1 ;

: _DB-ACCEPT-LINE  ( -- flag )
    _DB-PARSE-COUNT @ _DB-MAX-ENTRIES >= IF
        _DB-L-S-CAPACITY _DB-PARSE-ERROR ! 0 EXIT
    THEN
    _DB-PARSE-COMMIT @ IF
        _DB-LINE-KIND @ _DB-LINE-DONE @ _DB-LINE-DATE @
        _DB-LINE-TIME @ _DB-LINE-TEXT-A @ _DB-LINE-TEXT-U @ _DB-ADD
        0< IF _DB-L-S-INVALID _DB-PARSE-ERROR ! 0 EXIT THEN
    THEN
    1 _DB-PARSE-COUNT +! -1 ;

: _DB-PARSE-LINE  ( addr len -- flag )
    _DB-LINE-U ! _DB-LINE-A !
    _DB-LINE-U @ 0> IF
        _DB-LINE-A @ _DB-LINE-U @ + 1- C@ 13 = IF -1 _DB-LINE-U +! THEN
    THEN
    _DB-LINE-U @ 0= IF -1 EXIT THEN
    _DB-LINE-A @ _DB-LINE-U @ S" # Daybook" STR-STR= IF
        _DB-PARSE-HEADER @ _DB-PARSE-COUNT @ 0<> OR IF
            _DB-L-S-INVALID _DB-PARSE-ERROR ! 0 EXIT
        THEN
        -1 _DB-PARSE-HEADER ! -1 EXIT
    THEN
    _DB-PARSE-HEADER @ 0= IF
        _DB-L-S-INVALID _DB-PARSE-ERROR ! 0 EXIT
    THEN
    _DB-PARSE-TASK? IF _DB-ACCEPT-LINE EXIT THEN
    _DB-PARSE-EVENT? IF _DB-ACCEPT-LINE EXIT THEN
    _DB-PARSE-NOTE? IF _DB-ACCEPT-LINE EXIT THEN
    _DB-PARSE-ERROR @ 0= IF _DB-L-S-INVALID _DB-PARSE-ERROR ! THEN
    0 ;

VARIABLE _DB-LOAD-POS
VARIABLE _DB-LOAD-START

: _DB-SCAN-FILE  ( commit? -- status )
    _DB-PARSE-COMMIT !
    0 _DB-PARSE-ERROR ! 0 _DB-PARSE-COUNT ! 0 _DB-PARSE-HEADER !
    _DB-IO-BUF _DB-IO-U @ UTF8-VALID? 0= IF _DB-L-S-INVALID EXIT THEN
    0 _DB-LOAD-POS ! 0 _DB-LOAD-START !
    BEGIN _DB-LOAD-POS @ _DB-IO-U @ < WHILE
        _DB-IO-BUF _DB-LOAD-POS @ + C@ 10 = IF
            _DB-IO-BUF _DB-LOAD-START @ +
            _DB-LOAD-POS @ _DB-LOAD-START @ - _DB-PARSE-LINE 0= IF
                _DB-PARSE-ERROR @ EXIT
            THEN
            _DB-LOAD-POS @ 1+ _DB-LOAD-START !
        THEN
        1 _DB-LOAD-POS +!
    REPEAT
    _DB-LOAD-START @ _DB-IO-U @ < IF
        _DB-IO-BUF _DB-LOAD-START @ +
        _DB-IO-U @ _DB-LOAD-START @ - _DB-PARSE-LINE 0= IF
            _DB-PARSE-ERROR @ EXIT
        THEN
    THEN
    _DB-PARSE-HEADER @ 0= IF _DB-L-S-INVALID EXIT THEN
    _DB-L-S-OK ;

: _DB-PARSE-FILE  ( -- status )
    0 _DB-SCAN-FILE DUP IF EXIT THEN DROP
    _DB-CLEAR
    -1 _DB-SCAN-FILE ;

VARIABLE _DB-LOAD-STATUS

: _DB-READ-FILE-BODY  ( -- )
    _DB-REPLACE VREPL-TARGET$ VFS-FF-READ _DB-LOAD-SCOPE VFA-SCOPE-OPEN?
    DUP IF
        VFS-IOR-REASON VFS-R-NOENT = IF
            _DB-L-S-MISSING
        ELSE
            _DB-L-S-IO
        THEN
        _DB-LOAD-STATUS ! DROP EXIT
    THEN
    DROP
    _DB-IO-BUF _DB-IO-CAP ROT VFA-READ-FILE?
    DUP IF
        VFS-IOR-REASON VFS-R-OVERFLOW = IF
            _DB-L-S-TOO-LARGE
        ELSE
            _DB-L-S-IO
        THEN
        _DB-LOAD-STATUS ! DROP EXIT
    THEN
    DROP _DB-IO-U !
    _DB-L-S-OK _DB-LOAD-STATUS ! ;

: _DB-READ-FILE  ( -- status )
    _DB-L-S-IO _DB-LOAD-STATUS !
    ['] _DB-READ-FILE-BODY _DB-LOAD-SCOPE VFA-SCOPE-CALL
    OR IF _DB-L-S-IO ELSE _DB-LOAD-STATUS @ THEN ;

: _DB-RECOVER  ( -- status )
    _DB-REPLACE VREPL-RECOVER
    DUP VREPL-S-OK = IF DROP _DB-L-S-OK EXIT THEN
    DUP VREPL-S-ROLLED-BACK = IF DROP _DB-L-S-OK EXIT THEN
    VREPL-S-COMMITTED-CLEANUP = IF _DB-L-S-OK ELSE _DB-L-S-RECOVERY THEN ;

: _DB-LOAD-DIRECT  ( -- status )
    _DB-RECOVER DUP IF -1 _DB-SOURCE-BLOCKED ! EXIT THEN DROP
    _DB-READ-FILE DUP _DB-L-S-MISSING = IF
        DROP _DB-CLEAR 0 _DB-SOURCE-BLOCKED ! _DB-L-S-OK EXIT
    THEN
    DUP IF -1 _DB-SOURCE-BLOCKED ! EXIT THEN DROP
    _DB-PARSE-FILE DUP IF -1 ELSE 0 THEN _DB-SOURCE-BLOCKED ! ;

VARIABLE _DB-SL-A
VARIABLE _DB-SL-U

VARIABLE _DB-SRQ-CAP
VARIABLE _DB-SRQ-PRINCIPAL

: _DB-SHARED-REQUEST!  ( capability principal -- status )
    _DB-SRQ-PRINCIPAL ! _DB-SRQ-CAP !
    _DB-SRQ-CAP @ _DB-SRQ-PRINCIPAL @ _DB-RESOURCE-SESSION RSES-PREPARE ;

: _DB-SHARED-SNAPSHOT  ( -- status )
    _DB-SHARED-REFRESH DUP IF
        DUP RSES-S-STALE = IF
            DROP _DB-L-S-STALE EXIT
        THEN
        DROP _DB-SHARED-BLOCK! _DB-L-S-SHARED EXIT
    THEN DROP
    _DB-SHARED-SNAPSHOT-CAP @ CPRINC-USER _DB-SHARED-REQUEST!
    DUP IF DROP _DB-SHARED-BLOCK! _DB-L-S-SHARED EXIT THEN DROP
    \ LBIND stamps identity; this operation still chooses null arguments.
    _DB-SHARED-REQUEST @ CBR.ARGS CV-NULL!
    _DB-RESOURCE-SESSION RSES-DISPATCH
    DUP CBUS-S-STALE-REVISION = IF DROP _DB-L-S-STALE EXIT THEN
    DUP IF DROP _DB-L-S-IO EXIT THEN DROP
    _DB-SHARED-REQUEST @ CBR.RESULT
    DUP CV-LEN@ _DB-SL-U ! CV-DATA@ _DB-SL-A !
    _DB-SL-U @ DUP 0< SWAP _DB-IO-CAP > OR IF
        _DB-L-S-TOO-LARGE EXIT
    THEN
    _DB-SL-U @ 0> _DB-SL-A @ 0= AND IF _DB-L-S-IO EXIT THEN
    _DB-SL-A @ _DB-IO-BUF _DB-SL-U @ CMOVE
    _DB-SL-U @ _DB-IO-U !
    _DB-L-S-OK ;

: _DB-LOAD-SHARED  ( -- status )
    _DB-SHARED-SNAPSHOT DUP IF
        -1 _DB-SOURCE-BLOCKED ! EXIT
    THEN DROP
    _DB-IO-U @ 0= IF
        _DB-CLEAR 0 _DB-SOURCE-BLOCKED ! _DB-L-S-OK EXIT
    THEN
    _DB-PARSE-FILE DUP IF -1 ELSE 0 THEN _DB-SOURCE-BLOCKED ! ;

: _DB-LOAD  ( -- status )
    _DB-RESOURCE-MODE @ CASE
        RSES-M-ACTIVE OF _DB-LOAD-SHARED ENDOF
        RSES-M-STALE OF _DB-LOAD-SHARED ENDOF
        RSES-M-BLOCKED OF
            -1 _DB-SOURCE-BLOCKED ! _DB-L-S-SHARED
        ENDOF
        _DB-LOAD-DIRECT SWAP
    ENDCASE ;

VARIABLE _DB-APP-A
VARIABLE _DB-APP-U
VARIABLE _DB-APP-N

: _DB-IO-RESET  ( -- )  0 _DB-IO-U ! ;

: _DB-IO-APPEND  ( addr len -- )
    _DB-APP-U ! _DB-APP-A !
    _DB-IO-CAP _DB-IO-U @ - 0 MAX _DB-APP-U @ MIN _DB-APP-N !
    _DB-APP-A @ _DB-IO-BUF _DB-IO-U @ + _DB-APP-N @ CMOVE
    _DB-APP-N @ _DB-IO-U +! ;

: _DB-IO-CHAR  ( c -- )
    _DB-IO-U @ _DB-IO-CAP < IF
        _DB-IO-BUF _DB-IO-U @ + C! 1 _DB-IO-U +!
    ELSE DROP THEN ;

: _DB-IO-2D  ( n -- )
    DUP 10 / [CHAR] 0 + _DB-IO-CHAR
    10 MOD [CHAR] 0 + _DB-IO-CHAR ;

VARIABLE _DB-SER-E

: _DB-SERIALIZE-ENTRY  ( entry -- )
    _DB-SER-E !
    _DB-SER-E @ _DB-E-KIND + @ CASE
        _DB-K-TASK OF
            S" - [" _DB-IO-APPEND
            _DB-SER-E @ _DB-E-DONE + @ IF [CHAR] x ELSE BL THEN _DB-IO-CHAR
            S" ] " _DB-IO-APPEND
        ENDOF
        _DB-K-EVENT OF S" - " _DB-IO-APPEND ENDOF
        _DB-K-NOTE OF S" > " _DB-IO-APPEND ENDOF
    ENDCASE
    _DB-SER-E @ _DB-E-DATE + @ _DB-DATE-BUF 16 DT-DATE-S DROP
    _DB-DATE-BUF SWAP _DB-IO-APPEND
    _DB-SER-E @ _DB-E-KIND + @ _DB-K-EVENT = IF
        BL _DB-IO-CHAR
        _DB-SER-E @ _DB-E-MINUTE + @ DUP 60 / _DB-IO-2D
        [CHAR] : _DB-IO-CHAR 60 MOD _DB-IO-2D
    THEN
    S"  | " _DB-IO-APPEND
    _DB-SER-E @ _DB-E-TEXT +
    _DB-SER-E @ _DB-E-TEXT-U + @ _DB-IO-APPEND
    10 _DB-IO-CHAR ;

: _DB-SERIALIZE  ( -- )
    _DB-IO-RESET
    S" # Daybook" _DB-IO-APPEND 10 _DB-IO-CHAR 10 _DB-IO-CHAR
    _DB-COUNT @ 0 ?DO I _DB-ENTRY _DB-SERIALIZE-ENTRY LOOP ;

VARIABLE _DB-SAVE-IOR

: _DB-WRITE-DIRECT  ( -- ior )
    _DB-SOURCE-BLOCKED @ IF _DB-L-S-RECOVERY EXIT THEN
    _DB-IO-BUF _DB-IO-U @ _DB-REPLACE VREPL-REPLACE
    DUP VREPL-S-OK = IF DROP 0 EXIT THEN
    DUP VREPL-S-COMMITTED-CLEANUP = IF DROP 0 EXIT THEN ;

: _DB-WRITE-SHARED  ( -- ior )
    0 _DB-SAVE-STALE !
    _DB-SOURCE-BLOCKED @ IF _DB-W-S-SHARED EXIT THEN
    _DB-SHARED-REPLACE-CAP @
    _DB-CAPTURE-HOP @ IF CPRINC-COMPONENT ELSE CPRINC-USER THEN
    _DB-SHARED-REQUEST! DUP IF
        DROP _DB-SHARED-BLOCK! _DB-W-S-SHARED EXIT
    THEN DROP
    _DB-CAPTURE-HOP @ IF
        \ This approval is a bounded implementation hop inside the already
        \ authorized daybook.task.capture handler.  It is not delegation:
        \ general derived authority does not exist yet.
        _DB-SHARED-REQUEST @ CBR-APPROVE
    THEN
    _DB-IO-BUF _DB-IO-U @ _DB-SHARED-REQUEST @ CBR.ARGS CV-STRING!
    IF _DB-W-S-SHARED EXIT THEN
    _DB-RESOURCE-SESSION RSES-DISPATCH
    DUP CBUS-S-STALE-REVISION = IF
        DROP -1 _DB-SAVE-STALE ! CBUS-S-STALE-REVISION EXIT
    THEN
    DUP IF EXIT THEN DROP
    _DB-RESOURCE-SESSION RSES-ADVANCE DUP IF
        \ The owner has already committed and advanced.  Never report this as
        \ an unsaved failure or roll a captured entry back.  Invalidate the
        \ local session, preserve the committed model, and require an explicit
        \ reload before another write.
        DROP -1 _DB-SOURCE-BLOCKED ! 0 EXIT
    THEN DROP
    0 ;

: _DB-WRITE  ( -- ior )
    0 _DB-SAVE-STALE !
    _DB-RESOURCE-MODE @ CASE
        RSES-M-ACTIVE OF _DB-WRITE-SHARED ENDOF
        RSES-M-STALE OF _DB-W-S-SHARED ENDOF
        RSES-M-BLOCKED OF _DB-W-S-SHARED ENDOF
        _DB-WRITE-DIRECT SWAP
    ENDCASE ;

: _DB-DAY-COUNT  ( -- n )
    0
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY _DB-E-DATE + @ _DB-SELECTED-DATE @ = IF 1+ THEN
    LOOP ;

VARIABLE _DB-KC-KIND
: _DB-KIND-COUNT  ( kind -- n )
    _DB-KC-KIND ! 0
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY DUP _DB-E-DATE + @ _DB-SELECTED-DATE @ =
        SWAP _DB-E-KIND + @ _DB-KC-KIND @ = AND IF 1+ THEN
    LOOP ;

: _DB-CLAMP-SELECTION  ( -- )
    _DB-DAY-COUNT DUP 0= IF DROP 0 _DB-SELECTED ! EXIT THEN
    1- _DB-SELECTED @ MIN 0 MAX _DB-SELECTED ! ;

VARIABLE _DB-NTH-WANT
VARIABLE _DB-NTH-SEEN
VARIABLE _DB-NTH-KIND

: _DB-NTH-IN-KIND  ( kind -- entry | 0 )
    _DB-NTH-KIND !
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY DUP _DB-E-DATE + @ _DB-SELECTED-DATE @ =
        OVER _DB-E-KIND + @ _DB-NTH-KIND @ = AND IF
            _DB-NTH-SEEN @ _DB-NTH-WANT @ = IF UNLOOP EXIT THEN
            1 _DB-NTH-SEEN +!
        THEN DROP
    LOOP 0 ;

: _DB-SELECTED-ENTRY  ( -- entry | 0 )
    _DB-SELECTED @ _DB-NTH-WANT ! 0 _DB-NTH-SEEN !
    _DB-K-EVENT _DB-NTH-IN-KIND ?DUP IF EXIT THEN
    _DB-K-TASK  _DB-NTH-IN-KIND ?DUP IF EXIT THEN
    _DB-K-NOTE  _DB-NTH-IN-KIND ;

VARIABLE _DB-ST-A
VARIABLE _DB-ST-U
VARIABLE _DB-ST-N

: _DB-ST-RESET  ( -- ) 0 _DB-STATUS-U ! ;
: _DB-ST-APPEND  ( addr len -- )
    _DB-ST-U ! _DB-ST-A !
    96 _DB-STATUS-U @ - 0 MAX _DB-ST-U @ MIN _DB-ST-N !
    _DB-ST-A @ _DB-STATUS-BUF _DB-STATUS-U @ + _DB-ST-N @ CMOVE
    _DB-ST-N @ _DB-STATUS-U +! ;

\ What the status bar says while the automations show: on a new Agent
\ run's page how to work it; otherwise their note, where an approval
\ asked for stands, or how to work them.
: _DB-AV-HINT  ( -- address length )
    _DB-AV-PAGE @ _DB-PAGE-CHOICE = IF S" Enter choose  Esc cancel" EXIT THEN
    _DB-AV-PAGE @ _DB-PAGE-PROMPT = IF
        _DB-PE-ARMED @ IF S" Esc again discards" EXIT THEN
        S" Ctrl+S create  Esc cancel" EXIT
    THEN
    _DB-AV DBAV-NOTE DUP 0= IF 2DROP _DB-AV DBAV-ASK-NOTE THEN
    DUP IF EXIT THEN 2DROP
    _DB-AV-PAGE @ _DB-PAGE-DETAILS = IF S" R run  Y approve  X cancel  Esc back" EXIT THEN
    S" R run  Y approve  X cancel  P pause  A archive  Esc calendar" ;

: _DB-AV-STATUS  ( -- )
    _DB-AV DBAV-ASK-NOTE DROP _DB-AV-ASK-SHOWN !
    _DB-E-SBAR-DATE @ ?DUP IF S" text" S" Automations" UTUI-SET-ATTR THEN
    _DB-E-SBAR-STATE @ ?DUP IF S" text" _DB-AV-HINT UTUI-SET-ATTR THEN ;

: _DB-PL-STATUS  ( -- )
    _DB-E-SBAR-DATE @ ?DUP IF S" text" S" Day Planner" UTUI-SET-ATTR THEN
    _DB-E-SBAR-STATE @ ?DUP IF
        S" text" S" A apply  R alt  P prefer  W reset  Esc calendar"
        UTUI-SET-ATTR
    THEN ;

: _DB-UPDATE-STATUS  ( -- )
    _DB-AUTOMATIONS-SHOWN @ IF _DB-AV-STATUS EXIT THEN
    _DB-PLANNER-SHOWN @ IF _DB-PL-STATUS EXIT THEN
    _DB-SELECTED-DATE @ _DB-DATE-BUF 16 DT-DATE-S 2DROP
    _DB-E-SBAR-DATE @ ?DUP IF
        S" text" _DB-DATE-BUF 10 UTUI-SET-ATTR
    THEN
    _DB-ST-RESET
    _DB-DAY-COUNT NUM>STR _DB-ST-APPEND
    S"  entries  |  " _DB-ST-APPEND
    _DB-RESOURCE-MODE @ RSES-M-BLOCKED = IF
        S" Shared resource blocked"
    ELSE _DB-SOURCE-BLOCKED @ IF
        S" Source blocked"
    ELSE
        _DB-DIRTY @ IF S" Unsaved" ELSE S" Saved" THEN
    THEN THEN
    _DB-ST-APPEND
    _DB-E-SBAR-STATE @ ?DUP IF
        S" text" _DB-STATUS-BUF _DB-STATUS-U @ UTUI-SET-ATTR
    THEN ;

DEFER _DB-GRID-REBUILD-D
' NOOP IS _DB-GRID-REBUILD-D
DEFER _DB-AGENDA-SYNC-D
' NOOP IS _DB-AGENDA-SYNC-D

: _DB-INVALIDATE  ( -- )
    _DB-GRID-REBUILD-D
    _DB-AGENDA-SYNC-D
    _DB-PANEL WDG-DIRTY
    _DB-UPDATE-STATUS ;

: _DB-SAVE  ( -- ior )
    _DB-SERIALIZE _DB-WRITE DUP _DB-SAVE-IOR !
    0= IF 0 _DB-DIRTY ! 0 _DB-DISCARD-ARMED ! THEN
    _DB-INVALIDATE
    _DB-SAVE-IOR @ ;

: _DB-TOUCH  ( -- )
    _DB-CURRENT-INSTANCE @ ?DUP IF CINST-TOUCH THEN ;

: _DB-SAVE-ERROR-TOAST  ( -- )
    _DB-SAVE-STALE @ IF
        S" Daybook changed elsewhere; reload before saving"
        3000 ASHELL-TOAST-WARNING
    ELSE _DB-RESOURCE-MODE @ RSES-M-BLOCKED = IF
        S" Shared Daybook resource is unavailable; saving is blocked"
        3000 ASHELL-TOAST-WARNING
    ELSE _DB-SOURCE-BLOCKED @ IF
        S" Reload a valid Daybook source before saving" 2600 ASHELL-TOAST-WARNING
    ELSE _DB-RESOURCE-MODE @ RSES-M-DIRECT =
         _DB-SAVE-IOR @ VREPL-S-READ-ONLY = AND IF
        S" Daybook's place is read-only" 2600 ASHELL-TOAST-WARNING
    ELSE
        S" Daybook save failed" 2200 ASHELL-TOAST-ERROR
    THEN THEN THEN THEN ;

: _DB-COMMIT  ( -- )
    -1 _DB-DIRTY ! 0 _DB-DISCARD-ARMED !
    _DB-SAVE IF
        _DB-SAVE-ERROR-TOAST
    ELSE
        _DB-TOUCH
    THEN ;

: _DB-MONTH-NAME  ( month -- addr len )
    CASE
        1 OF S" January" ENDOF 2 OF S" February" ENDOF
        3 OF S" March" ENDOF 4 OF S" April" ENDOF
        5 OF S" May" ENDOF 6 OF S" June" ENDOF
        7 OF S" July" ENDOF 8 OF S" August" ENDOF
        9 OF S" September" ENDOF 10 OF S" October" ENDOF
        11 OF S" November" ENDOF 12 OF S" December" ENDOF
        S" Month" ROT
    ENDCASE ;

\ =====================================================================
\  Canonical calendar TEXT_GRID model
\ =====================================================================

VARIABLE _DB-G-DEST
VARIABLE _DB-G-U
VARIABLE _DB-G-YEAR
VARIABLE _DB-G-MONTH
VARIABLE _DB-G-DAY
VARIABLE _DB-G-DAYS
VARIABLE _DB-G-FIRST-EPOCH
VARIABLE _DB-G-WEEKDAY
VARIABLE _DB-G-ROW
VARIABLE _DB-G-COLUMN
VARIABLE _DB-G-EPOCH
VARIABLE _DB-G-STATE
VARIABLE _DB-G-TEXT-A
VARIABLE _DB-G-TEXT-U
VARIABLE _DB-G-TITLE-U
VARIABLE _DB-G-YEAR-A
VARIABLE _DB-G-YEAR-U
VARIABLE _DB-G-LAYOUT-ROW
VARIABLE _DB-G-LAYOUT-COLUMN

: _DB-WIDE-LAYOUT?  ( width height -- flag )
    SWAP _DB-WIDE-MIN-WIDTH >=
    SWAP _DB-WIDE-MIN-HEIGHT >= AND ;

: _DB-GRID-DATE-KEY  ( epoch -- key )
    _DB-SECONDS-DAY / _DB-GRID-DATE-KEY-BIAS + ;

: _DB-GRID-WEEKDAY  ( column -- address bytes )
    CASE
        0 OF S" Mo" ENDOF
        1 OF S" Tu" ENDOF
        2 OF S" We" ENDOF
        3 OF S" Th" ENDOF
        4 OF S" Fr" ENDOF
        5 OF S" Sa" ENDOF
        6 OF S" Su" ENDOF
        S" ?" ROT
    ENDCASE ;

: _DB-GRID-TITLE!  ( -- flag )
    _DB-G-MONTH @ _DB-MONTH-NAME _DB-G-TEXT-U ! _DB-G-TEXT-A !
    _DB-G-YEAR @ NUM>STR _DB-G-YEAR-U ! _DB-G-YEAR-A !
    _DB-G-TEXT-U @ 1+ _DB-G-YEAR-U @ +
        DUP _DB-GRID-TITLE-CAP > IF DROP 0 EXIT THEN
    _DB-G-TITLE-U !
    _DB-G-TEXT-A @ _DB-GRID-TITLE _DB-G-TEXT-U @ MOVE
    BL _DB-GRID-TITLE _DB-G-TEXT-U @ + C!
    _DB-G-YEAR-A @ _DB-GRID-TITLE _DB-G-TEXT-U @ 1+ +
        _DB-G-YEAR-U @ MOVE
    -1 ;

: _DB-GRID-MONTH-METRICS?  ( -- flag )
    _DB-SELECTED-DATE @ DT-EPOCH-S>YMD
    DUP IF 2DROP 2DROP 0 EXIT THEN DROP
    _DB-G-DAY ! _DB-G-MONTH ! _DB-G-YEAR !
    _DB-G-YEAR @ _DB-G-MONTH @ DT-MONTH-DAYS
    DUP IF 2DROP 0 EXIT THEN DROP _DB-G-DAYS !
    _DB-G-YEAR @ _DB-G-MONTH @ 1 DT-YMD>EPOCH-S
    DUP IF 2DROP 0 EXIT THEN DROP DUP _DB-G-FIRST-EPOCH !
    DT-WEEKDAY DROP 1- _DB-G-WEEKDAY !      \ Monday-first column
    _DB-GRID-TITLE! ;

: _DB-GRID-INACTIVE  ( -- address )
    _DB-GRID-ACTIVE-A @ _DB-GRID-BANK-A = IF
        _DB-GRID-BANK-B
    ELSE
        _DB-GRID-BANK-A
    THEN ;

: _DB-GRID-EMIT-TITLE  ( -- status )
    _DB-GRID-TITLE-KEY 0 0 1 _DB-GRID-COLUMNS
        USCOL-ROLE-ROW-HEADER 0
        _DB-GRID-TITLE _DB-G-TITLE-U @ _DB-GRID-BUILDER
        USCOL-TEXT-ITEM ;

: _DB-GRID-EMIT-WEEKDAYS  ( -- status )
    _DB-GRID-COLUMNS 0 DO
        I _DB-GRID-WEEKDAY-KEY-BASE + 1 I 1 1
            USCOL-ROLE-COLUMN-HEADER 0
            I _DB-GRID-WEEKDAY _DB-GRID-BUILDER
            USCOL-TEXT-ITEM
        DUP USCOL-S-OK <> IF UNLOOP EXIT THEN DROP
    LOOP
    USCOL-S-OK ;

: _DB-DAY-HAS-ENTRY?  ( epoch-s -- flag )
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY _DB-E-DATE + @ OVER = IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

\ Adjacent-month dates outside datetime.f's 1970..9999 epoch range (such as
\ leading cells in January 1970 or trailing cells in December 9999) are
\ omitted rather than failing the calendar rebuild or colliding with header
\ item keys.
: _DB-GRID-EMIT-ADJ  ( epoch row col -- status )
    _DB-G-COLUMN ! _DB-G-ROW ! DUP _DB-G-EPOCH !
    DT-EPOCH-S>YMD IF 2DROP DROP USCOL-S-OK EXIT THEN
    NIP NIP NUM>STR _DB-G-TEXT-U ! _DB-G-TEXT-A !
    _DB-G-EPOCH @ _DB-GRID-DATE-KEY
        _DB-G-ROW @ _DB-G-COLUMN @ 1 1
        USCOL-ROLE-CONTENT USCOL-ITEM-UNAVAILABLE
        _DB-G-TEXT-A @ _DB-G-TEXT-U @ _DB-GRID-BUILDER
        USCOL-TEXT-ITEM ;

: _DB-GRID-EMIT-DATES  ( -- status )
    _DB-G-WEEKDAY @ 0 ?DO
        _DB-G-FIRST-EPOCH @ _DB-G-WEEKDAY @ I - _DB-SECONDS-DAY * -
        2 I _DB-GRID-EMIT-ADJ
        DUP USCOL-S-OK <> IF UNLOOP EXIT THEN DROP
    LOOP
    _DB-G-DAYS @ 1+ 1 DO
        _DB-G-WEEKDAY @ I 1- + DUP
        7 / 2 + _DB-G-ROW !
        7 MOD _DB-G-COLUMN !
        _DB-G-FIRST-EPOCH @ I 1- _DB-SECONDS-DAY * +
            DUP _DB-G-EPOCH !
        DUP _DB-TODAY-CACHE @ = IF USCOL-ITEM-CURRENT ELSE 0 THEN
        SWAP _DB-DAY-HAS-ENTRY? IF USCOL-ITEM-MARKED OR THEN
            _DB-G-STATE !
        I NUM>STR _DB-G-TEXT-U ! _DB-G-TEXT-A !
        _DB-G-EPOCH @ _DB-GRID-DATE-KEY
            _DB-G-ROW @ _DB-G-COLUMN @ 1 1
            USCOL-ROLE-CONTENT _DB-G-STATE @
            _DB-G-TEXT-A @ _DB-G-TEXT-U @ _DB-GRID-BUILDER
            USCOL-TEXT-ITEM
        DUP USCOL-S-OK <> IF UNLOOP EXIT THEN DROP
    LOOP
    _DB-G-WEEKDAY @ _DB-G-DAYS @ + DUP 7 MOD ?DUP IF
        7 SWAP - 0 ?DO
            _DB-G-FIRST-EPOCH @ _DB-G-DAYS @ I + _DB-SECONDS-DAY * +
            OVER I + DUP 7 / 2 + SWAP 7 MOD
            _DB-GRID-EMIT-ADJ
            DUP USCOL-S-OK <> IF NIP UNLOOP EXIT THEN DROP
        LOOP
    THEN DROP
    USCOL-S-OK ;

: _DB-GRID-REBUILD  ( -- status )
    _DB-GRID-WIDGET @ 0= IF USCOL-S-UNAVAILABLE EXIT THEN
    _DB-GRID-MONTH-METRICS? 0= IF USCOL-S-INVALID EXIT THEN
    _DB-GRID-INACTIVE DUP _DB-G-DEST !
        _DB-GRID-BANK-CAP _DB-GRID-BUILDER USCOL-BUILDER-INIT
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    USCOL-F-TEXT-GRID _DB-GRID-ROOT-KEY
        0 0 _DB-CALENDAR-HEIGHT _DB-CALENDAR-WIDTH
        USCOL-STATE-VISIBLE USCOL-STATE-ENABLED OR
        _DB-GRID-BUILDER USCOL-TEXT-BEGIN
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    USCOL-CONTENT-READ-ONLY _DB-GRID-ROWS _DB-GRID-COLUMNS
        0 0 _DB-GRID-ROWS _DB-GRID-COLUMNS
        _DB-GRID-BUILDER USCOL-TEXT-SHAPE
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-SELECTED-DATE @ _DB-GRID-DATE-KEY 0 0 0
        _DB-GRID-BUILDER USCOL-TEXT-POSITIONS
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-GRID-EMIT-TITLE DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-GRID-EMIT-WEEKDAYS DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-GRID-EMIT-DATES DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-GRID-BUILDER USCOL-TEXT-END
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-GRID-BUILDER USCOL-BUILDER-FINISH
    DUP USCOL-S-OK <> IF NIP EXIT THEN DROP _DB-G-U !
    _DB-G-DEST @ _DB-G-U @
        _DB-GRID-WORK _DB-GRID-WORK-CAP _DB-GRID-SUMMARY
        _DB-GRID-WIDGET @ TGRID-BIND
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    _DB-G-DEST @ _DB-GRID-ACTIVE-A !
    _DB-G-U @ _DB-GRID-ACTIVE-U !
    USCOL-S-OK ;

: _DB-GRID-REBUILD!  ( -- )
    _DB-GRID-WIDGET @ ?DUP IF
        DROP _DB-GRID-REBUILD USCOL-S-OK <>
            ABORT" daybook: calendar grid rebuild"
    THEN ;

' _DB-GRID-REBUILD! IS _DB-GRID-REBUILD-D

: _DB-GRID-LAYOUT  ( -- )
    _DB-PANEL-RGN @ DUP RGN-ROW _DB-G-LAYOUT-ROW !
    RGN-COL _DB-G-LAYOUT-COLUMN !
    _DB-G-LAYOUT-ROW @ _DB-G-LAYOUT-COLUMN @
        _DB-CALENDAR-HEIGHT _DB-CALENDAR-WIDTH _DB-GRID-RGN @
        RGN-BOUNDS! ;

: _DB-GRID-SELECTED  ( item-key widget -- )
    DROP _DB-GRID-DATE-KEY-BIAS - _DB-SECONDS-DAY *
    _DB-SELECTED-DATE !
    0 _DB-SELECTED ! _DB-TOUCH _DB-INVALIDATE ;

VARIABLE _DB-DW
VARIABLE _DB-DH

VARIABLE _DB-AGENDA-COL
VARIABLE _DB-AGENDA-W

\ --- Agenda rows ---

CREATE _DB-ROWS-NEW _DB-MAX-ENTRIES 3 + CELLS ALLOT
VARIABLE _DB-RB-N

: _DB-RB+  ( code -- )  _DB-RB-N @ CELLS _DB-ROWS-NEW + ! 1 _DB-RB-N +! ;

\ A kind's heading, then its entries on the selected day in entry order.
: _DB-RB-KIND  ( kind -- )
    DUP NEGATE _DB-RB+
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY DUP _DB-E-DATE + @ _DB-SELECTED-DATE @ =
        SWAP _DB-E-KIND + @ 2 PICK = AND IF I _DB-RB+ THEN
    LOOP
    DROP ;

\ _DB-ROWS-REBUILD ( -- changed? )   The rows of the selected day, and
\   whether they differ from the list's.  A day without entries has none.
: _DB-ROWS-REBUILD  ( -- changed? )
    0 _DB-RB-N !
    _DB-DAY-COUNT IF
        _DB-K-EVENT _DB-RB-KIND
        _DB-K-TASK _DB-RB-KIND
        _DB-K-NOTE _DB-RB-KIND
    THEN
    _DB-RB-N @ _DB-ROW-N @ = IF
        _DB-ROWS-NEW _DB-RB-N @ CELLS _DB-ROWS _DB-RB-N @ CELLS
        COMPARE 0= IF FALSE EXIT THEN
    THEN
    _DB-ROWS-NEW _DB-ROWS _DB-RB-N @ CELLS CMOVE
    _DB-RB-N @ _DB-ROW-N !
    TRUE ;

: _DB-ROW  ( index -- code )  CELLS _DB-ROWS + @ ;

\ _DB-ORDER-OF ( row -- n )   An entry row's place in the day's order.
: _DB-ORDER-OF  ( row -- n )
    0 SWAP 0 ?DO I _DB-ROW 0< 0= IF 1+ THEN LOOP ;

\ _DB-ROW-OF ( n -- row|-1 )   The row of the day's Nth entry.
: _DB-ROW-OF  ( n -- row|-1 )
    _DB-ROW-N @ 0 ?DO
        I _DB-ROW 0< 0= IF
            DUP 0= IF DROP I UNLOOP EXIT THEN
            1-
        THEN
    LOOP
    DROP -1 ;

\ The list's callbacks may run while another instance is active.
: _DB-AGENDA-ROW  ( index widget -- code )
    LST-CONTEXT@ _DB-ACTIVATE _DB-ROW ;

\ Headings are keyed by their kind, entries by 16 plus their index.
: _DB-AGENDA-KEY  ( index widget -- key )
    _DB-AGENDA-ROW DUP 0< IF NEGATE ELSE 16 + THEN ;

: _DB-AGENDA-FLAGS  ( index widget -- flags )
    _DB-AGENDA-ROW DUP 0< IF DROP LST-ROW-SECTION EXIT THEN
    _DB-ENTRY DUP _DB-E-KIND + @ _DB-K-TASK <> IF DROP 0 EXIT THEN
    _DB-E-DONE + @ IF
        LST-ROW-CHECKABLE LST-ROW-CHECKED OR
    ELSE
        LST-ROW-CHECKABLE
    THEN ;

CREATE _DB-TIME-BUF 5 ALLOT

: _DB-TIME$  ( minute -- addr len )
    DUP 60 / DUP 10 / [CHAR] 0 + _DB-TIME-BUF C!
    10 MOD [CHAR] 0 + _DB-TIME-BUF 1+ C!
    [CHAR] : _DB-TIME-BUF 2 + C!
    60 MOD DUP 10 / [CHAR] 0 + _DB-TIME-BUF 3 + C!
    10 MOD [CHAR] 0 + _DB-TIME-BUF 4 + C!
    _DB-TIME-BUF 5 ;

: _DB-HEADING$  ( kind -- addr len )
    CASE
        _DB-K-EVENT OF S" SCHEDULE" ENDOF
        _DB-K-TASK OF S" TASKS" ENDOF
        S" NOTES" ROT
    ENDCASE ;

\ Columns: an entry's text, then an event's time.
: _DB-AGENDA-FIELD  ( index column widget -- addr len )
    ROT SWAP _DB-AGENDA-ROW SWAP                  ( code column )
    OVER 0< IF
        IF DROP 0 0 EXIT THEN
        NEGATE _DB-HEADING$ EXIT
    THEN
    SWAP _DB-ENTRY SWAP                           ( entry column )
    IF
        DUP _DB-E-KIND + @ _DB-K-EVENT <> IF DROP 0 0 EXIT THEN
        _DB-E-MINUTE + @ _DB-TIME$ EXIT
    THEN
    DUP _DB-E-TEXT + SWAP _DB-E-TEXT-U + @ ;

: _DB-AGENDA-COLUMNS-INIT  ( -- )
    _DB-AGENDA-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _DB-AGENDA-COLUMNS LST-COLUMN-KIND + !
    LST-NUMBER-COLUMN _DB-AGENDA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    5 _DB-AGENDA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-WIDTH + ! ;

: _DB-AGENDA-HEADER-SYNC  ( -- )
    _DB-SELECTED-DATE @ _DB-AGENDA-HDR-DATE 16 DT-DATE-S 2DROP
    _DB-AGENDA-HDR-DATE _DB-AGENDA-COLUMNS LST-COLUMN-LABEL-A + !
    10 _DB-AGENDA-COLUMNS LST-COLUMN-LABEL-U + !
    _DB-DAY-COUNT NUM>STR 16 MIN DUP _DB-AGENDA-HDR-CNT-U !
    _DB-AGENDA-HDR-CNT SWAP MOVE
    _DB-AGENDA-HDR-CNT _DB-AGENDA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-A + !
    _DB-AGENDA-HDR-CNT-U @ _DB-AGENDA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-U + ! ;

\ A change the panel shows, without rebuilding the calendar or the rows.
: _DB-VIEW-CHANGED  ( -- )  _DB-PANEL WDG-DIRTY ;

: _DB-AGENDA-SELECTED  ( index widget -- )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-ORDER-OF _DB-SELECTED !
    _DB-VIEW-CHANGED ;

\ Checking a task's box, like opening it, marks it done or not done.
: _DB-AGENDA-CHECKED  ( index widget -- )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-ROW DUP 0< IF DROP EXIT THEN
    _DB-ENTRY DUP _DB-E-KIND + @ _DB-K-TASK <> IF DROP EXIT THEN
    _DB-E-DONE + DUP @ 0= SWAP !
    _DB-COMMIT ;

\ _DB-AGENDA-SYNC ( -- )   Give the list the day's rows when they change,
\   and keep its selection on the selected entry.
: _DB-AGENDA-SYNC  ( -- )
    _DB-AGENDA @ 0= IF EXIT THEN
    _DB-AGENDA-HEADER-SYNC
    _DB-ROWS-REBUILD IF
        _DB-ROW-N @ _DB-AGENDA @ LST-ROWS!
    ELSE
        _DB-AGENDA @ LST-REFRESH
    THEN
    _DB-SELECTED @ _DB-ROW-OF DUP 0< IF DROP EXIT THEN
    _DB-AGENDA @ LST-SELECT ;

' _DB-AGENDA-SYNC IS _DB-AGENDA-SYNC-D

: _DB-DRAW-AGENDA  ( -- )
    253 234 0 DRW-STYLE!
    32 0 _DB-AGENDA-COL @ _DB-DH @ _DB-AGENDA-W @ DRW-FILL-RECT
    _DB-AGENDA @ ?DUP IF
        _DB-PANEL-RGN @ DUP RGN-ROW SWAP RGN-COL _DB-AGENDA-COL @ +
            _DB-DH @ _DB-AGENDA-W @ _DB-AGENDA-RGN @ RGN-BOUNDS!
        253 234 0 DRW-STYLE! DRW-STYLE-SAVE
        _DB-PANEL-RGN @ WDG-DRAW-IN
    THEN ;

\ --- Reminders ---
\ The list's callbacks may run while another instance is active.

: _DB-AV-KEY  ( index widget -- key )
    LST-CONTEXT@ _DB-ACTIVATE _DB-AV DBAV-KEY ;

\ Columns: a reminder's title, then when it fires or how a firing went.
: _DB-AV-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _DB-ACTIVATE
    IF _DB-AV DBAV-DETAIL ELSE _DB-AV DBAV-TITLE THEN ;

: _DB-AV-FLAGS  ( index widget -- flags )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-AV DBAV-ROW DROP DBAV-HEADING = IF LST-ROW-SECTION ELSE 0 THEN ;

: _DB-AV-COLUMNS-INIT  ( -- )
    _DB-AV-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _DB-AV-COLUMNS LST-COLUMN-KIND + !
    S" Automations"
        _DB-AV-COLUMNS LST-COLUMN-LABEL-U + !
        _DB-AV-COLUMNS LST-COLUMN-LABEL-A + !
    LST-TEXT-COLUMN _DB-AV-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    32 _DB-AV-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-WIDTH + ! ;

: _DB-AV-SELECTED  ( index widget -- )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-AV DBAV-KEY _DB-AV-KEYSEL !
    _DB-VIEW-CHANGED ;

\ _DB-AV-SYNC ( -- )   Give the list the reminders' rows when the store
\   changed, and keep the selection on the row it was on.
: _DB-AV-SYNC  ( -- )
    _DB-AV-LIST @ 0= IF EXIT THEN
    _DB-AV DBAV-STALE? 0= IF EXIT THEN
    _DB-AV DBAV-REBUILD IF
        S" Automations could not be listed" 2400 ASHELL-TOAST-ERROR
    THEN
    _DB-AV DBAV-COUNT@ _DB-AV-LIST @ LST-ROWS!
    _DB-AV DBAV-NOTE
        _DB-AV-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-U + !
        _DB-AV-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-A + !
    _DB-AV DBAV-NOTE NIP 0= IF
        S" No automations"
    ELSE 0 0 THEN _DB-AV-LIST @ LST-EMPTY-TEXT!
    _DB-AV DBAV-COUNT@ 0 ?DO
        I _DB-AV DBAV-KEY _DB-AV-KEYSEL @ = IF
            I _DB-AV-LIST @ LST-SELECT UNLOOP EXIT
        THEN
    LOOP ;

\ Say what a status of the automations means, with its meaning.
: _DB-AV-SAY  ( status ms -- )
    OVER DBAV-SEVERITY >R >R DBAV-MESSAGE R> R> ASHELL-NOTICE ;

\ After an action: say what went wrong, and show the reminders as they
\ now are.
: _DB-AV-DONE  ( status -- )
    ?DUP IF 2400 _DB-AV-SAY THEN
    _DB-AV-SYNC _DB-VIEW-CHANGED ;

: _DB-AV-SELECTION  ( -- index )
    _DB-AV-LIST @ ?DUP IF LST-SELECTED ELSE -1 THEN ;

: _DB-AV-REVIEW  ( -- ) _DB-AV-SELECTION _DB-AV DBAV-REVIEW _DB-AV-DONE ;
: _DB-AV-RUN-NOW  ( -- ) _DB-AV-SELECTION _DB-AV DBAV-RUN-NOW _DB-AV-DONE ;
: _DB-AV-CANCEL  ( -- ) _DB-AV-SELECTION _DB-AV DBAV-CANCEL _DB-AV-DONE ;
\ Asks Desk's user to approve the selected Agent run; the status line
\ then says where that stands.
: _DB-AV-ASK  ( -- )
    _DB-AV-SELECTION _DB-AV DBAV-ASK _DB-AV-DONE _DB-UPDATE-STATUS ;
: _DB-AV-PAUSE  ( -- ) _DB-AV-SELECTION _DB-AV DBAV-PAUSE _DB-AV-DONE ;
: _DB-AV-ARCHIVE  ( -- ) _DB-AV-SELECTION _DB-AV DBAV-ARCHIVE _DB-AV-DONE ;

: _DB-AV-TOGGLE-ARCHIVED  ( -- )
    _DB-AV DBAV-ARCHIVED@ 0= _DB-AV DBAV-ARCHIVED!
    _DB-AV DBAV-ARCHIVED@ IF
        S" Showing archived automations" ELSE S" Hiding archived automations"
    THEN 1600 ASHELL-TOAST
    _DB-AV-SYNC _DB-VIEW-CHANGED ;

\ The details' cards: a fact's label, then its text, which wraps.
: _DB-DT-KEY  ( index widget -- key ) DROP 1+ ;

: _DB-DT-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _DB-ACTIVATE
    IF _DB-AV DBAV-FACT-TEXT ELSE _DB-AV DBAV-FACT-LABEL THEN ;

: _DB-DT-COLUMNS-INIT  ( -- )
    _DB-DT-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _DB-DT-COLUMNS LST-COLUMN-KIND + !
    _DB-DT-COLUMNS LST-COLUMN-SIZE +
        LST-TEXT-COLUMN OVER LST-COLUMN-KIND + !
        LST-COLUMN-WRAP SWAP LST-COLUMN-FLAGS + ! ;

\ The details' cards as the facts now are.
: _DB-DT-SYNC  ( -- )
    _DB-DT-LIST @ ?DUP IF _DB-AV DBAV-FACTS@ SWAP LST-ROWS! THEN
    _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ The details of the schedule row INDEX shows.
: _DB-DT-SHOW  ( index -- )
    _DB-AV DBAV-OPEN ?DUP IF
        2400 _DB-AV-SAY _DB-AV-SYNC _DB-VIEW-CHANGED EXIT
    THEN
    _DB-PAGE-DETAILS _DB-AV-PAGE !
    _DB-DT-SYNC ;

\ Opening a schedule shows its details; opening a firing or a run marks
\ it reviewed.
: _DB-AV-OPENED  ( index widget -- )
    LST-CONTEXT@ _DB-ACTIVATE
    DUP _DB-AV DBAV-SCHEDULE? IF _DB-DT-SHOW EXIT THEN
    DUP _DB-AV DBAV-ROW DROP DBAV-ITEM <> IF DROP EXIT THEN
    _DB-AV DBAV-REVIEW _DB-AV-DONE ;

DEFER _DB-AV-ASK-DELETE-D
' NOOP IS _DB-AV-ASK-DELETE-D

: _DB-SHOW-AUTOMATIONS  ( -- )
    0 _DB-PLANNER-SHOWN !
    -1 _DB-AUTOMATIONS-SHOWN !
    _DB-AV-SYNC _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

: _DB-SHOW-CALENDAR  ( -- )
    0 _DB-AUTOMATIONS-SHOWN !
    0 _DB-PLANNER-SHOWN !
    _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ --- Score-guided Day Planner (F5) ---

1 CONSTANT _DB-PL-RK-SEC
2 CONSTANT _DB-PL-RK-SLOT
3 CONSTANT _DB-PL-RK-UNPL
4 CONSTANT _DB-PL-RK-WEIGHT

: _DB-PL-C0-RST  ( -- )  0 _DB-PL-C0-U ! ;
: _DB-PL-C0+  ( a u -- )
    160 _DB-PL-C0-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _DB-PL-C0-BUF _DB-PL-C0-U @ + SWAP MOVE R> _DB-PL-C0-U +! ;

: _DB-PL-C1-RST  ( -- )  0 _DB-PL-C1-U ! ;
: _DB-PL-C1+  ( a u -- )
    64 _DB-PL-C1-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _DB-PL-C1-BUF _DB-PL-C1-U @ + SWAP MOVE R> _DB-PL-C1-U +! ;

: _DB-PL-HR-RST  ( -- )  0 _DB-PL-HDR-R-U ! ;
: _DB-PL-HR+  ( a u -- )
    48 _DB-PL-HDR-R-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _DB-PL-HDR-R _DB-PL-HDR-R-U @ + SWAP MOVE R> _DB-PL-HDR-R-U +! ;

: _DB-PL-PUSH-ROW  ( kind data -- )
    _DB-PL-ROW-N @ _DB-PL-MAX-ROWS >= IF 2DROP EXIT THEN
    _DB-PL-ROW-N @ CELLS >R
    _DB-PL-ROW-DATA R@ + !
    _DB-PL-ROW-KIND R> + !
    1 _DB-PL-ROW-N +! ;

: _DB-PL-ENSURE  ( -- ok? )
    _DB-PLANNER @ IF -1 EXIT THEN
    DBP-MEASURE ALLOCATE IF DROP 0 EXIT THEN
    DUP _DB-PL-RAW !
    DBP-MEASURE
    _DB-CURRENT-INSTANCE @ CINST.ID @ DUP 1 < IF DROP 1 THEN
    _DB-CURRENT-INSTANCE @ CINST.GENERATION @ DUP 1 < IF DROP 1 THEN
    DBP-INIT DBP-S-OK <> IF
        DROP
        _DB-PL-RAW @ ?DUP IF FREE 0 _DB-PL-RAW ! THEN
        0 EXIT
    THEN
    _DB-PLANNER !
    -1 ;

: _DB-PL-SYNC-ROWS  ( -- )
    0 _DB-PL-ROW-N !
    _DB-PLANNER @ 0= IF EXIT THEN
    _DB-PL-RK-SEC 0 _DB-PL-PUSH-ROW
    _DB-PLANNER @ DBP-SLOT-COUNT 0 ?DO
        _DB-PL-RK-SLOT I _DB-PL-PUSH-ROW
    LOOP
    _DB-PLANNER @ DBP-UNPLACED-COUNT DUP 0> IF
        _DB-PL-RK-SEC 1 _DB-PL-PUSH-ROW
        0 ?DO
            _DB-PL-RK-UNPL I _DB-PL-PUSH-ROW
        LOOP
    ELSE
        DROP
    THEN
    _DB-PL-RK-SEC 2 _DB-PL-PUSH-ROW
    DBP-NUM-FEATURES 0 ?DO
        _DB-PL-RK-WEIGHT I _DB-PL-PUSH-ROW
    LOOP
    _DB-PL-HR-RST
    S" Score " _DB-PL-HR+
    _DB-PLANNER @ DBP-SCORE@ NUM>STR _DB-PL-HR+
    _DB-PLANNER @ DBP-ALT-AVAILABLE? IF
        S"  (alt " _DB-PL-HR+
        _DB-PLANNER @ DBP-ALT-SCORE@ NUM>STR _DB-PL-HR+
        S" )" _DB-PL-HR+
    THEN
    _DB-PL-HDR-R _DB-PL-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-A + !
    _DB-PL-HDR-R-U @ _DB-PL-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-LABEL-U + !
    _DB-PL-LIST @ ?DUP IF
        _DB-PL-ROW-N @ SWAP LST-ROWS!
    THEN ;

VARIABLE _DB-PL-E

: _DB-PL-REBUILD  ( -- ok? )
    _DB-PL-ENSURE 0= IF 0 EXIT THEN
    _DB-PLANNER @ DBP-RESET-DAY
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY DUP _DB-PL-E !
        _DB-E-DATE + @ _DB-SELECTED-DATE @ = IF
            _DB-PL-E @ _DB-E-KIND + @ _DB-K-EVENT = IF
                _DB-PL-E @ _DB-E-MINUTE + @
                _DB-PL-E @ _DB-E-TEXT + _DB-PL-E @ _DB-E-TEXT-U + @
                DBP-PARSE-TASK-HINTS DROP 2DROP
                _DB-PLANNER @ DBP-ADD-BUSY DROP
            THEN
            _DB-PL-E @ _DB-E-KIND + @ _DB-K-TASK =
            _DB-PL-E @ _DB-E-DONE + @ 0= AND IF
                I
                _DB-PL-E @ _DB-E-TEXT + _DB-PL-E @ _DB-E-TEXT-U + @
                _DB-PLANNER @ DBP-ADD-TASK DROP
            THEN
        THEN
    LOOP
    _DB-PLANNER @ DBP-PLAN DBP-S-OK <> IF 0 EXIT THEN
    _DB-PL-SYNC-ROWS
    -1 ;

: _DB-PL-KEY  ( index widget -- key )
    LST-CONTEXT@ _DB-ACTIVATE
    DUP _DB-PL-ROW-N @ >= IF DROP 1 EXIT THEN
    CELLS DUP _DB-PL-ROW-KIND + @ 16 LSHIFT
    SWAP _DB-PL-ROW-DATA + @ OR 1+ ;

: _DB-PL-FLAGS  ( index widget -- flags )
    LST-CONTEXT@ _DB-ACTIVATE
    DUP _DB-PL-ROW-N @ >= IF DROP 0 EXIT THEN
    CELLS _DB-PL-ROW-KIND + @ _DB-PL-RK-SEC = IF LST-ROW-SECTION ELSE 0 THEN ;

VARIABLE _DB-PLF-COL
VARIABLE _DB-PLF-KIND
VARIABLE _DB-PLF-DATA
VARIABLE _DB-PLF-EIDX
VARIABLE _DB-PLF-START
VARIABLE _DB-PLF-DUR

: _DB-PL-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-PLF-COL !
    DUP _DB-PL-ROW-N @ >= IF DROP 0 0 EXIT THEN
    CELLS DUP _DB-PL-ROW-KIND + @ _DB-PLF-KIND !
    _DB-PL-ROW-DATA + @ _DB-PLF-DATA !
    _DB-PLF-KIND @ CASE
        _DB-PL-RK-SEC OF
            _DB-PLF-COL @ IF 0 0 EXIT THEN
            _DB-PLF-DATA @ CASE
                0 OF S" PROPOSED SCHEDULE" ENDOF
                1 OF S" UNPLACED TASKS" ENDOF
                >R S" PLANNER WEIGHTS" R>
            ENDCASE EXIT
        ENDOF
        _DB-PL-RK-SLOT OF
            _DB-PLANNER @ 0= IF 0 0 EXIT THEN
            _DB-PLF-DATA @ _DB-PLANNER @ DBP-SLOT@ 0= IF
                DROP 2DROP 0 0 EXIT
            THEN
            _DB-PLF-DUR ! _DB-PLF-START ! _DB-PLF-EIDX !
            _DB-PLF-COL @ IF
                _DB-PL-C1-RST
                _DB-PLF-START @ _DB-TIME$ _DB-PL-C1+
                S" -" _DB-PL-C1+
                _DB-PLF-START @ _DB-PLF-DUR @ + _DB-TIME$ _DB-PL-C1+
                S"  (" _DB-PL-C1+
                _DB-PLF-DUR @ NUM>STR _DB-PL-C1+
                S" m)" _DB-PL-C1+
                _DB-PL-C1-BUF _DB-PL-C1-U @ EXIT
            THEN
            _DB-PLF-EIDX @ _DB-COUNT @ U< 0= IF 0 0 EXIT THEN
            _DB-PLF-EIDX @ _DB-ENTRY
            DUP _DB-E-TEXT + SWAP _DB-E-TEXT-U + @ EXIT
        ENDOF
        _DB-PL-RK-UNPL OF
            _DB-PLANNER @ 0= IF 0 0 EXIT THEN
            _DB-PLF-DATA @ _DB-PLANNER @ DBP-UNPLACED@ 0= IF
                2DROP 0 0 EXIT
            THEN
            _DB-PLF-DUR ! _DB-PLF-EIDX !
            _DB-PLF-COL @ IF
                _DB-PL-C1-RST
                S" unplaced (" _DB-PL-C1+
                _DB-PLF-DUR @ NUM>STR _DB-PL-C1+
                S" m)" _DB-PL-C1+
                _DB-PL-C1-BUF _DB-PL-C1-U @ EXIT
            THEN
            _DB-PLF-EIDX @ _DB-COUNT @ U< 0= IF 0 0 EXIT THEN
            _DB-PLF-EIDX @ _DB-ENTRY
            DUP _DB-E-TEXT + SWAP _DB-E-TEXT-U + @ EXIT
        ENDOF
        _DB-PL-RK-WEIGHT OF
            _DB-PLF-COL @ IF
                _DB-PL-C1-RST
                S" w=" _DB-PL-C1+
                _DB-PLANNER @ IF
                    _DB-PLF-DATA @ _DB-PLANNER @ DBP-WEIGHT@ NUM>STR _DB-PL-C1+
                THEN
                _DB-PL-C1-BUF _DB-PL-C1-U @ EXIT
            THEN
            _DB-PLF-DATA @ DBP-FEAT-NAME EXIT
        ENDOF
    ENDCASE
    0 0 ;

: _DB-PL-COLUMNS-INIT  ( -- )
    _DB-PL-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _DB-PL-COLUMNS LST-COLUMN-KIND + !
    S" Day Planner"
        _DB-PL-COLUMNS LST-COLUMN-LABEL-U + !
        _DB-PL-COLUMNS LST-COLUMN-LABEL-A + !
    LST-TEXT-COLUMN _DB-PL-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    26 _DB-PL-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-WIDTH + ! ;

VARIABLE _DBP-DU-MIN
VARIABLE _DBP-DU-A
VARIABLE _DBP-DU-U
VARIABLE _DBP-AP-ADDED
VARIABLE _DBP-AP-EIDX
VARIABLE _DBP-AP-START
VARIABLE _DBP-AP-TA
VARIABLE _DBP-AP-TU

: _DB-PL-DUP-EVENT?  ( minute text-a text-u -- flag )
    _DBP-DU-U ! _DBP-DU-A ! _DBP-DU-MIN !
    _DB-COUNT @ 0 ?DO
        I _DB-ENTRY
        DUP _DB-E-KIND + @ _DB-K-EVENT =
        OVER _DB-E-DATE + @ _DB-SELECTED-DATE @ = AND
        OVER _DB-E-MINUTE + @ _DBP-DU-MIN @ = AND IF
            DUP _DB-E-TEXT + SWAP _DB-E-TEXT-U + @
            _DBP-DU-A @ _DBP-DU-U @ STR-STR= IF
                TRUE UNLOOP EXIT
            THEN
        ELSE
            DROP
        THEN
    LOOP
    FALSE ;

: _DB-PL-APPLY  ( -- )
    _DB-PLANNER @ 0= IF
        S" Open the day planner first (F5)" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-PLANNER @ DBP-SLOT-COUNT 0= IF
        S" No planned tasks to apply" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    0 _DBP-AP-ADDED !
    _DB-PLANNER @ DBP-SLOT-COUNT 0 ?DO
        I _DB-PLANNER @ DBP-SLOT@ IF
            DROP _DBP-AP-START ! _DBP-AP-EIDX !
            _DBP-AP-EIDX @ _DB-COUNT @ U< IF
                _DBP-AP-EIDX @ _DB-ENTRY
                DUP _DB-E-TEXT + _DBP-AP-TA !
                _DB-E-TEXT-U + @ _DBP-AP-TU !
                _DBP-AP-START @ _DBP-AP-TA @ _DBP-AP-TU @
                _DB-PL-DUP-EVENT? 0= IF
                    _DB-K-EVENT 0 _DB-SELECTED-DATE @ _DBP-AP-START @
                    _DBP-AP-TA @ _DBP-AP-TU @ _DB-ADD
                    0< 0= IF 1 _DBP-AP-ADDED +! THEN
                THEN
            THEN
        ELSE
            DROP 2DROP
        THEN
    LOOP
    _DBP-AP-ADDED @ 0> IF
        _DB-COMMIT
        _DB-SHOW-CALENDAR
        S" Planned schedule applied" 1800 ASHELL-TOAST
    ELSE
        S" Planned schedule already in agenda" 1800 ASHELL-TOAST
    THEN ;

: _DB-PL-ALT  ( -- )
    _DB-PLANNER @ 0= IF
        S" Open the day planner first (F5)" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-PLANNER @ DBP-ALT-AVAILABLE? 0= IF
        S" No alternative schedule available" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    TRUE _DB-PLANNER @ DBP-FEEDBACK DROP
    _DB-PLANNER @ DBP-SWAP-ALT DROP
    _DB-PL-SYNC-ROWS _DB-VIEW-CHANGED _DB-UPDATE-STATUS
    S" Switched to alternative plan; weights updated" 2000 ASHELL-TOAST ;

: _DB-PL-PREFER  ( -- )
    _DB-PLANNER @ 0= IF
        S" Open the day planner first (F5)" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-PLANNER @ DBP-ALT-AVAILABLE? 0= IF
        S" No alternative schedule to compare against" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    FALSE _DB-PLANNER @ DBP-FEEDBACK IF
        _DB-PL-SYNC-ROWS _DB-VIEW-CHANGED
        S" Preference learned; weights updated" 2000 ASHELL-TOAST
    ELSE
        S" Weights already favor this schedule" 1800 ASHELL-TOAST
    THEN ;

: _DB-PL-RESET-WEIGHTS  ( -- )
    _DB-PL-ENSURE 0= IF
        S" Day planner unavailable" 2000 ASHELL-TOAST-ERROR EXIT
    THEN
    _DB-PLANNER @ DBP-RESET-WEIGHTS
    _DB-PLANNER-SHOWN @ IF
        _DB-PL-REBUILD DROP
        _DB-VIEW-CHANGED _DB-UPDATE-STATUS
    THEN
    S" Planner weights reset to defaults" 1800 ASHELL-TOAST ;

: _DB-SHOW-PLANNER  ( -- )
    _DB-PL-REBUILD 0= IF
        S" Could not build day plan" 2200 ASHELL-TOAST-ERROR EXIT
    THEN
    0 _DB-AUTOMATIONS-SHOWN !
    -1 _DB-PLANNER-SHOWN !
    _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ Whether a pointer event falls in region RGN.
: _DB-POINTER-IN?  ( event rgn -- flag )
    SWAP 16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    ROT
    DUP RGN-COL ROT SWAP - OVER RGN-W U< >R
    DUP RGN-ROW ROT SWAP - SWAP RGN-H U<
    R> AND ;

: _DB-DRAW-PLANNER  ( -- )
    253 234 0 DRW-STYLE!
    32 0 0 _DB-DH @ _DB-DW @ DRW-FILL-RECT
    _DB-PL-LIST @ ?DUP IF
        _DB-PANEL-RGN @ DUP RGN-ROW SWAP RGN-COL
            _DB-DH @ _DB-DW @ _DB-PL-RGN @ RGN-BOUNDS!
        253 234 0 DRW-STYLE! DRW-STYLE-SAVE
        _DB-PANEL-RGN @ WDG-DRAW-IN
    THEN ;

: _DB-PL-HANDLE  ( event -- consumed? )
    _DB-PL-LIST @ 0= IF DROP 0 EXIT THEN
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-PL-RGN @ _DB-POINTER-IN? 0= IF DROP 0 EXIT THEN
        _DB-PL-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ESC = IF DROP _DB-SHOW-CALENDAR -1 EXIT THEN
        _DB-PL-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @ CASE
                [CHAR] a OF _DB-PL-APPLY -1 EXIT ENDOF
                [CHAR] r OF _DB-PL-ALT -1 EXIT ENDOF
                [CHAR] p OF _DB-PL-PREFER -1 EXIT ENDOF
                [CHAR] w OF _DB-PL-RESET-WEIGHTS -1 EXIT ENDOF
            ENDCASE
            0 EXIT
        THEN
    THEN
    DROP 0 ;

: _DB-AV-POINTER?  ( event -- flag ) _DB-AV-RGN @ _DB-POINTER-IN? ;

\ The automations' pages draw and take keys through these, which come
\ after the prompts a new Agent run's pages use.
DEFER _DB-PAGE-DRAW-D  ( -- )
' NOOP IS _DB-PAGE-DRAW-D
: _DB-PAGE-HANDLE-NONE  ( event -- consumed? ) DROP 0 ;
DEFER _DB-PAGE-HANDLE-D  ( event -- consumed? )
' _DB-PAGE-HANDLE-NONE IS _DB-PAGE-HANDLE-D

\ Keys in the automations: the list moves and opens; P pauses or resumes,
\ A archives or brings back, H shows or hides archived ones, Delete asks
\ to delete, R runs an Agent run now, Y asks Desk to approve it, X
\ cancels its run in progress, and Escape goes back to the calendar.
: _DB-AV-HANDLE  ( event -- consumed? )
    _DB-AV-PAGE @ IF _DB-PAGE-HANDLE-D EXIT THEN
    _DB-AV-LIST @ 0= IF DROP 0 EXIT THEN
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-AV-POINTER? 0= IF DROP 0 EXIT THEN
        _DB-AV-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ESC = IF DROP _DB-SHOW-CALENDAR -1 EXIT THEN
        DUP 8 + @ KEY-DEL = IF DROP _DB-AV-ASK-DELETE-D -1 EXIT THEN
        _DB-AV-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @ CASE
                [CHAR] p OF _DB-AV-PAUSE -1 EXIT ENDOF
                [CHAR] a OF _DB-AV-ARCHIVE -1 EXIT ENDOF
                [CHAR] h OF _DB-AV-TOGGLE-ARCHIVED -1 EXIT ENDOF
                [CHAR] r OF _DB-AV-RUN-NOW -1 EXIT ENDOF
                [CHAR] y OF _DB-AV-ASK -1 EXIT ENDOF
                [CHAR] x OF _DB-AV-CANCEL -1 EXIT ENDOF
                BL OF _DB-AV-REVIEW -1 EXIT ENDOF
            ENDCASE
            0 EXIT
        THEN
    THEN
    DROP 0 ;

\ The automations fill the body: a header with any note on their state,
\ then the list; or a page of a new Agent run.
: _DB-DRAW-AUTOMATIONS  ( -- )
    _DB-AV-PAGE @ IF _DB-PAGE-DRAW-D EXIT THEN
    253 234 0 DRW-STYLE!
    32 0 0 _DB-DH @ _DB-DW @ DRW-FILL-RECT
    _DB-AV-LIST @ ?DUP IF
        _DB-PANEL-RGN @ DUP RGN-ROW SWAP RGN-COL
            _DB-DH @ _DB-DW @ _DB-AV-RGN @ RGN-BOUNDS!
        253 234 0 DRW-STYLE! DRW-STYLE-SAVE
        _DB-PANEL-RGN @ WDG-DRAW-IN
    THEN ;

: _DB-PANEL-DRAW  ( widget -- )
    DUP WDG-REGION RGN-W _DB-DW !
    WDG-REGION RGN-H _DB-DH !
    _DB-AUTOMATIONS-SHOWN @ IF _DB-DRAW-AUTOMATIONS DRW-STYLE-RESET EXIT THEN
    _DB-PLANNER-SHOWN @ IF _DB-DRAW-PLANNER DRW-STYLE-RESET EXIT THEN
    _DB-DW @ _DB-DH @ _DB-WIDE-LAYOUT? IF
        _DB-CALENDAR-WIDTH 1+ _DB-AGENDA-COL !
        _DB-DW @ _DB-AGENDA-COL @ - _DB-AGENDA-W !
        _DB-GRID-LAYOUT
        _DB-GRID-WIDGET @ WDG-DRAW
        _DB-PANEL-RGN @ RGN-USE
        253 234 0 DRW-STYLE!
        32 _DB-CALENDAR-HEIGHT 0 _DB-DH @ _DB-CALENDAR-HEIGHT - 0 MAX
            _DB-CALENDAR-WIDTH DRW-FILL-RECT
        32 0 _DB-CALENDAR-WIDTH _DB-DH @ 1 DRW-FILL-RECT
    ELSE
        0 _DB-AGENDA-COL ! _DB-DW @ _DB-AGENDA-W !
    THEN
    _DB-DRAW-AGENDA
    DRW-STYLE-RESET ;

: _DB-MOVE-DATE  ( days -- )
    _DB-SECONDS-DAY * _DB-SELECTED-DATE +!
    0 _DB-SELECTED ! _DB-TOUCH _DB-INVALIDATE ;

\ One wheel step over the calendar moves the selected date a week, like
\ PgUp and PgDn, and the calendar follows it into the next month.
7 CONSTANT _DB-WHEEL-DAYS

: _DB-GRID-SCROLLED  ( steps widget -- )
    DROP _DB-WHEEL-DAYS * _DB-MOVE-DATE ;

: _DB-TOGGLE-SELECTED  ( -- )
    _DB-SELECTED-ENTRY ?DUP 0= IF EXIT THEN
    DUP _DB-E-KIND + @ _DB-K-TASK <> IF DROP EXIT THEN
    DUP _DB-E-DONE + DUP @ 0= SWAP ! DROP
    _DB-COMMIT ;

VARIABLE _DB-DEL-E
VARIABLE _DB-DEL-I

: _DB-DELETE-SELECTED  ( -- )
    _DB-SELECTED-ENTRY DUP 0= IF DROP EXIT THEN _DB-DEL-E !
    _DB-DEL-E @ _DB-ENTRIES - _DB-ENTRY-SZ / _DB-DEL-I !
    _DB-COUNT @ _DB-DEL-I @ - 1- DUP 0> IF
        _DB-DEL-E @ _DB-ENTRY-SZ + _DB-DEL-E @ ROT _DB-ENTRY-SZ * CMOVE
    ELSE DROP THEN
    -1 _DB-COUNT +!
    _DB-CLAMP-SELECTION
    _DB-COMMIT ;

VARIABLE _DB-H-WIDGET

\ A pointer event belongs to the calendar when its cell lies on the grid.
: _DB-GRID-POINTER?  ( event -- flag )
    16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    _DB-GRID-WIDGET @ WDG-REGION
    DUP RGN-COL ROT SWAP - OVER RGN-W U< >R
    DUP RGN-ROW ROT SWAP - SWAP RGN-H U<
    R> AND ;

\ The agenda takes pointer input over its rows, including a renderer's item
\ events, which arrive at its first cell.
: _DB-AGENDA-POINTER?  ( event -- flag )
    16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    _DB-AGENDA-RGN @
    DUP RGN-COL ROT SWAP - OVER RGN-W U< >R
    DUP RGN-ROW ROT SWAP - SWAP RGN-H U<
    R> AND ;

: _DB-AGENDA-HANDLE?  ( event -- consumed? )
    _DB-AGENDA @ 0= IF DROP 0 EXIT THEN
    _DB-DAY-COUNT 0= IF DROP 0 EXIT THEN
    DUP @ KEY-T-MOUSE <> IF DROP 0 EXIT THEN
    DUP _DB-AGENDA-POINTER? 0= IF DROP 0 EXIT THEN
    _DB-AGENDA @ WDG-HANDLE ;

: _DB-GRID-HANDLE?  ( event -- consumed? )
    _DB-GRID-WIDGET @ 0= IF DROP 0 EXIT THEN
    _DB-PANEL-RGN @ RGN-W _DB-PANEL-RGN @ RGN-H
        _DB-WIDE-LAYOUT? 0= IF DROP 0 EXIT THEN
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-GRID-POINTER? 0= IF DROP 0 EXIT THEN
        _DB-GRID-WIDGET @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL <> IF DROP 0 EXIT THEN
    DUP 8 + @ DUP KEY-LEFT = SWAP KEY-RIGHT = OR 0= IF DROP 0 EXIT THEN
    _DB-GRID-WIDGET @ WDG-HANDLE ;

: _DB-PANEL-HANDLE  ( event widget -- consumed? )
    _DB-H-WIDGET !
    _DB-AUTOMATIONS-SHOWN @ IF _DB-AV-HANDLE EXIT THEN
    _DB-PLANNER-SHOWN @ IF _DB-PL-HANDLE EXIT THEN
    DUP _DB-GRID-HANDLE? IF DROP -1 EXIT THEN
    DUP _DB-AGENDA-HANDLE? IF DROP -1 EXIT THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ DUP KEY-UP = SWAP KEY-DOWN = OR IF
            _DB-AGENDA @ ?DUP IF WDG-HANDLE DROP ELSE DROP THEN -1 EXIT
        THEN
        8 + @ CASE
            KEY-LEFT OF -1 _DB-MOVE-DATE -1 EXIT ENDOF
            KEY-RIGHT OF 1 _DB-MOVE-DATE -1 EXIT ENDOF
            KEY-PGUP OF -7 _DB-MOVE-DATE -1 EXIT ENDOF
            KEY-PGDN OF 7 _DB-MOVE-DATE -1 EXIT ENDOF
            KEY-HOME OF _DB-TODAY _DB-SELECTED-DATE ! 0 _DB-SELECTED ! _DB-TOUCH _DB-INVALIDATE -1 EXIT ENDOF
            KEY-ENTER OF _DB-TOGGLE-SELECTED -1 EXIT ENDOF
            KEY-DEL OF _DB-DELETE-SELECTED -1 EXIT ENDOF
        ENDCASE
        0 EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @ CASE
                BL OF _DB-TOGGLE-SELECTED -1 EXIT ENDOF
                [CHAR] t OF _DB-TODAY _DB-SELECTED-DATE ! 0 _DB-SELECTED ! _DB-TOUCH _DB-INVALIDATE -1 EXIT ENDOF
            ENDCASE
            0 EXIT
        THEN
    THEN
    DROP 0 ;

: _DB-PANEL-INIT  ( rgn -- )
    DUP _DB-PANEL-RGN !
    _DB-PANEL 30 ROT
    ['] _DB-PANEL-DRAW ['] _DB-PANEL-HANDLE WDG-INIT ;

VARIABLE _DB-SHOW-MODE
VARIABLE _DB-SHOW-LA
VARIABLE _DB-SHOW-LU

: _DB-SHOW-PROMPT  ( mode label-a label-u -- )
    _DB-SHOW-LU ! _DB-SHOW-LA ! _DB-SHOW-MODE !
    _DB-PROMPT @ 0= IF EXIT THEN
    _DB-SHOW-MODE @ _DB-PROMPT-MODE !
    _DB-SHOW-LA @ _DB-SHOW-LU @ 0 0 _DB-PROMPT @ PRM-SHOW ;

: _DB-DO-NEW-EVENT ( elem -- ) DROP _DB-PRM-EVENT S" Event (HH:MM title):" _DB-SHOW-PROMPT ;
: _DB-DO-NEW-NOTE  ( elem -- ) DROP _DB-PRM-NOTE S" New note:" _DB-SHOW-PROMPT ;

\ Deleting an automation asks first: it is gone for good.  The row is
\ kept while the question shows; if the automations change meanwhile,
\ the delete does nothing and says so.
: _DB-AV-DELETE-CONFIRMED  ( confirmed? context -- )
    DROP IF _DB-AV-DOOMED @ _DB-AV DBAV-DELETE _DB-AV-DONE THEN ;

: _DB-AV-ASK-DELETE  ( -- )
    _DB-AV-SELECTION DUP _DB-AV DBAV-SCHEDULE? 0= IF
        DROP S" Select an automation to delete" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-AV-DOOMED !
    S" Delete the selected automation?" S" Delete"
        ['] _DB-AV-DELETE-CONFIRMED 0 DLG-CONFIRM 0= IF
        S" Nothing was deleted" 1800 ASHELL-TOAST-WARNING
    THEN ;

' _DB-AV-ASK-DELETE IS _DB-AV-ASK-DELETE-D

\ A new reminder takes three prompts: when and its title, how it repeats,
\ and its zone.  Each wrong answer says why and asks again.
: _DB-RN-WHEN  ( -- )
    _DB-PRM-REMINDER-WHEN
    _DB-CREATING @ DBAS-ACTION-AGENT = IF
        S" Agent run (HH:MM or YYYY-MM-DD HH:MM, then title):"
    ELSE
        S" Reminder (HH:MM or YYYY-MM-DD HH:MM, then title):"
    THEN _DB-SHOW-PROMPT ;

: _DB-RN-REPEAT  ( -- )
    _DB-PRM-REMINDER-REPEAT
    S" Repeat (once, daily, weekdays, weekly, monthly, yearly):"
    _DB-SHOW-PROMPT ;

: _DB-RN-LABEL+  ( addr len -- )
    32 TZ-STRING-MAX + _DB-RN-LABEL-U @ - MIN 0 MAX
    TUCK _DB-RN-LABEL _DB-RN-LABEL-U @ + SWAP MOVE _DB-RN-LABEL-U +! ;

: _DB-RN-ZONE  ( -- )
    0 _DB-RN-LABEL-U !
    S" Zone (Enter for " _DB-RN-LABEL+
    _DB-AV DBAV-DEFAULT-ZONE$ _DB-RN-LABEL+
    S" ):" _DB-RN-LABEL+
    _DB-PRM-REMINDER-ZONE _DB-RN-LABEL _DB-RN-LABEL-U @ _DB-SHOW-PROMPT ;

\ A create shows the automations, and waits while a new Agent run's page
\ shows.
\ Closes a schedule's details, if they show.
: _DB-DT-CLOSE  ( -- )
    _DB-AV-PAGE @ _DB-PAGE-DETAILS <> IF EXIT THEN
    _DB-AV DBAV-SHUT _DB-PAGE-LIST _DB-AV-PAGE !
    _DB-AV-SYNC _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ Whether a new Agent run's page shows.
: _DB-AR-PAGE?  ( -- flag )
    _DB-AV-PAGE @ DUP _DB-PAGE-CHOICE = SWAP _DB-PAGE-PROMPT = OR ;

: _DB-CREATE-READY?  ( -- flag )
    _DB-AV DBAV-SERVICE? 0= IF
        S" Automations run inside Desk" 2000 ASHELL-TOAST-WARNING 0 EXIT
    THEN
    _DB-AUTOMATIONS-SHOWN @ 0= IF _DB-SHOW-AUTOMATIONS THEN
    _DB-AR-PAGE? IF
        S" Finish or cancel the new Agent run first" 2000 ASHELL-TOAST-WARNING 0 EXIT
    THEN
    _DB-DT-CLOSE -1 ;

: _DB-RN-START  ( -- )
    _DB-CREATE-READY? 0= IF EXIT THEN
    DBAS-ACTION-REMINDER _DB-AV DBAV-BEGIN ?DUP IF
        2400 _DB-AV-SAY EXIT
    THEN
    DBAS-ACTION-REMINDER _DB-CREATING !
    _DB-RN-WHEN ;

: _DB-RN-DEFAULT-ZONE  ( -- )
    _DB-AV DBAV-SERVICE? 0= IF
        S" Automations run inside Desk" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-PRM-DEFAULT-ZONE S" Zone for new automations (POSIX TZ):"
    _DB-SHOW-PROMPT ;

\ ---------------------------------------------------------------------
\  A new Agent run
\ ---------------------------------------------------------------------
\  It takes the reminder's three prompts, then a page for each choice its
\  model offers, two prompts for its limits, and a page for its prompt.
\  Escape on a page leaves the new Agent run; with a prompt typed it asks
\  again first.  Ctrl+S creates it, and Desk's user is asked to approve
\  it.

: _DB-AR-MINUTES  ( -- )
    _DB-PRM-AGENT-MINUTES S" Minutes it may run:" _DB-SHOW-PROMPT ;

: _DB-AR-REPLY  ( -- )
    _DB-PRM-AGENT-REPLY S" Bytes of its reply it keeps:" _DB-SHOW-PROMPT ;

\ Back to the automations' list.
: _DB-AR-LIST  ( -- )
    _DB-PAGE-LIST _DB-AV-PAGE ! 0 _DB-PE-ARMED !
    _DB-AV-SYNC _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ The page of the choices of KIND.
: _DB-AR-CHOOSE  ( kind -- )
    _DB-AV-KIND !
    _DB-PAGE-CHOICE _DB-AV-PAGE !
    _DB-CH-LIST @ ?DUP IF
        _DB-AV-KIND @ _DB-AV DBAV-CHOICES OVER LST-ROWS!
        0 SWAP LST-SELECT
    THEN
    _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

: _DB-CH-KEY  ( index widget -- key )
    LST-CONTEXT@ _DB-ACTIVATE 1+ _DB-AV-KIND @ 16 LSHIFT OR ;

: _DB-CH-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _DB-ACTIVATE DROP _DB-AV-KIND @ _DB-AV DBAV-CHOICE$ ;

\ A choice made, the next the model offers, or the limits.
: _DB-CH-OPENED  ( index widget -- )
    LST-CONTEXT@ _DB-ACTIVATE
    _DB-AV-KIND @ _DB-AV DBAV-CHOOSE ?DUP IF 2400 _DB-AV-SAY EXIT THEN
    _DB-AV-KIND @ _DB-AV DBAV-NEXT-KIND ?DUP IF _DB-AR-CHOOSE EXIT THEN
    _DB-AR-LIST _DB-AR-MINUTES ;

\ The prompt emptied, back in the room it starts with.
: _DB-PE-RESET  ( -- )
    _DB-PE-TXTA @ TXTA-CLEAR 0 _DB-PE-ARMED !
    _DB-PE-CAP @ _DB-PE-START > 0= IF EXIT THEN
    _DB-PE-START ALLOCATE IF DROP EXIT THEN
    DUP _DB-PE-START _DB-PE-TXTA @ TXTA-BUFFER! DROP
    _DB-PE-BUF @ FREE _DB-PE-BUF ! _DB-PE-START _DB-PE-CAP ! ;

\ The page of the prompt.
: _DB-AR-EDIT  ( -- )
    _DB-PE-TXTA @ 0= IF EXIT THEN
    _DB-PE-RESET
    _DB-PAGE-PROMPT _DB-AV-PAGE !
    _DB-VIEW-CHANGED _DB-UPDATE-STATUS ;

\ Room in the prompt's buffer for U more bytes: when it lacks them, a
\ buffer twice as large, or as large as the text needs, holding the same
\ text.  False when there is no memory for it.
: _DB-PE-ROOM  ( u -- ok? )
    _DB-PE-TXTA @ TXTA-LENGTH +
    DUP _DB-PE-CAP @ > 0= IF DROP -1 EXIT THEN
    _DB-PE-CAP @ 2 * MAX                       ( capacity )
    DUP ALLOCATE IF 2DROP 0 EXIT THEN          ( capacity buffer )
    _DB-PE-BUF @ OVER _DB-PE-TXTA @ TXTA-LENGTH MOVE
    2DUP SWAP _DB-PE-TXTA @ TXTA-BUFFER! DROP
    _DB-PE-BUF @ FREE
    _DB-PE-BUF ! _DB-PE-CAP ! -1 ;

: _DB-PE-NOROOM  ( -- )
    S" Not enough memory for a longer prompt" 2400 ASHELL-TOAST-ERROR ;

\ Ctrl+S: the prompt completes the Agent run, which is created, and
\ Desk's user is asked to approve it.
: _DB-PE-FINISH  ( -- )
    _DB-PE-BUF @ _DB-PE-TXTA @ TXTA-LENGTH _DB-AV DBAV-PROMPT!
    ?DUP 0= IF _DB-AV DBAV-CREATE THEN
    ?DUP IF 2600 _DB-AV-SAY EXIT THEN
    _DB-PE-RESET _DB-AR-LIST
    _DB-AV DBAV-ASK-CREATED ?DUP IF
        2600 _DB-AV-SAY
    ELSE
        S" Agent run created; approve it in Desk" 2400 ASHELL-TOAST
    THEN
    _DB-UPDATE-STATUS ;

\ Escape leaves the new Agent run, after asking again when a prompt is
\ typed.
: _DB-PE-ESCAPE  ( -- )
    _DB-PE-TXTA @ TXTA-LENGTH 0<> _DB-PE-ARMED @ 0= AND IF
        -1 _DB-PE-ARMED ! _DB-UPDATE-STATUS EXIT
    THEN
    _DB-PE-RESET _DB-AR-LIST
    S" Agent run not created" 1600 ASHELL-TOAST-ERROR ;

: _DB-PE-UNCOPIED  ( -- )
    S" Not enough memory to copy the selection" 2400 ASHELL-TOAST-ERROR ;

\ The selection goes to the clipboard; a copy memory refuses is told, and
\ a cut then deletes nothing.
: _DB-PE-COPY  ( -- )
    _DB-PE-TXTA @ TXTA-GET-SEL DUP 0= IF 2DROP EXIT THEN
    CLIP-COPY IF _DB-PE-UNCOPIED THEN ;

: _DB-PE-CUT  ( -- )
    _DB-PE-TXTA @ TXTA-GET-SEL DUP 0= IF 2DROP EXIT THEN
    CLIP-COPY IF _DB-PE-UNCOPIED EXIT THEN
    _DB-PE-TXTA @ TXTA-DEL-SEL DROP ;

: _DB-PE-PASTE  ( -- )
    CLIP-PASTE DUP 0= IF 2DROP EXIT THEN
    DUP _DB-PE-ROOM 0= IF 2DROP _DB-PE-NOROOM EXIT THEN
    _DB-PE-TXTA @ TXTA-INS-STR ;

\ Any key but Escape takes back an armed discard.
: _DB-PE-DISARM  ( -- )
    _DB-PE-ARMED @ IF 0 _DB-PE-ARMED ! _DB-UPDATE-STATUS THEN ;

\ Keys on the prompt's page: Escape leaves, Ctrl+S creates, Ctrl+C, X and
\ V copy, cut and paste, and the rest edit the prompt, room made first
\ for what they insert.
: _DB-PE-HANDLE  ( event -- consumed? )
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-PE-RGN @ _DB-POINTER-IN? 0= IF DROP 0 EXIT THEN
        _DB-PE-TXTA @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ESC = IF DROP _DB-PE-ESCAPE -1 EXIT THEN
        _DB-PE-DISARM
        DUP 8 + @ KEY-ENTER = IF
            1 _DB-PE-ROOM 0= IF DROP _DB-PE-NOROOM -1 EXIT THEN
        THEN
        _DB-PE-TXTA @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        _DB-PE-DISARM
        DUP 16 + @ KEY-MOD-CTRL AND IF
            DUP 8 + @ CASE
                [CHAR] s OF DROP _DB-PE-FINISH -1 EXIT ENDOF
                [CHAR] c OF DROP _DB-PE-COPY -1 EXIT ENDOF
                [CHAR] x OF DROP _DB-PE-CUT -1 EXIT ENDOF
                [CHAR] v OF DROP _DB-PE-PASTE -1 EXIT ENDOF
            ENDCASE
            _DB-PE-TXTA @ WDG-HANDLE EXIT
        THEN
        4 _DB-PE-ROOM 0= IF DROP _DB-PE-NOROOM -1 EXIT THEN
        _DB-PE-TXTA @ WDG-HANDLE EXIT
    THEN
    DROP 0 ;

\ Keys on a choice's page: Escape leaves the new Agent run; the list
\ moves, and Enter chooses.
: _DB-CH-HANDLE  ( event -- consumed? )
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-CH-RGN @ _DB-POINTER-IN? 0= IF DROP 0 EXIT THEN
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ESC = IF
            DROP _DB-AR-LIST S" Agent run not created" 1600 ASHELL-TOAST-ERROR -1 EXIT
        THEN
    THEN
    _DB-CH-LIST @ WDG-HANDLE ;

\ A key a page takes redraws it: its list's selection, the prompt's text
\ and caret live in widgets the body only draws.
\ The details follow the store: read again when it changed, and closed
\ when the schedule is gone.
: _DB-DT-REFRESH  ( -- )
    _DB-AV DBAV-OPENED-STALE? 0= IF EXIT THEN
    _DB-AV DBAV-REREAD ?DUP IF
        2400 _DB-AV-SAY _DB-DT-CLOSE EXIT
    THEN
    _DB-DT-SYNC ;

: _DB-DT-DONE  ( status -- )
    ?DUP IF 2400 _DB-AV-SAY THEN
    _DB-DT-REFRESH _DB-UPDATE-STATUS ;

\ Keys on a schedule's details: Escape returns to the list; R runs the
\ Agent run now, Y asks Desk to approve it, and X cancels its run in
\ progress; the rest move through the details.
: _DB-DT-HANDLE  ( event -- consumed? )
    DUP @ KEY-T-MOUSE = IF
        DUP _DB-DT-RGN @ _DB-POINTER-IN? 0= IF DROP 0 EXIT THEN
        _DB-DT-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ESC = IF DROP _DB-DT-CLOSE -1 EXIT THEN
        _DB-DT-LIST @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            DUP 8 + @ CASE
                [CHAR] r OF DROP _DB-AV DBAV-OPENED-RUN-NOW _DB-DT-DONE -1 EXIT ENDOF
                [CHAR] y OF DROP _DB-AV DBAV-OPENED-ASK _DB-DT-DONE -1 EXIT ENDOF
                [CHAR] x OF DROP _DB-AV DBAV-OPENED-CANCEL _DB-DT-DONE -1 EXIT ENDOF
            ENDCASE
        THEN
    THEN
    DROP 0 ;

: _DB-PAGE-HANDLE  ( event -- consumed? )
    _DB-AV-PAGE @ CASE
        _DB-PAGE-CHOICE OF _DB-CH-HANDLE ENDOF
        _DB-PAGE-DETAILS OF _DB-DT-HANDLE ENDOF
        >R _DB-PE-HANDLE R>
    ENDCASE
    DUP IF _DB-VIEW-CHANGED THEN ;
' _DB-PAGE-HANDLE IS _DB-PAGE-HANDLE-D

\ The prompt page's heading, which names the document the run reads.
CREATE _DB-HEAD-BUF RCON-TITLE-MAX 64 + ALLOT  VARIABLE _DB-HEAD-U
: _DB-HEAD+  ( address length -- )
    TUCK _DB-HEAD-BUF _DB-HEAD-U @ + SWAP MOVE _DB-HEAD-U +! ;
: _DB-PROMPT-HEADING  ( -- address length )
    _DB-AV DBAV-DOCUMENT? 0= IF S" New Agent run: its prompt" EXIT THEN
    0 _DB-HEAD-U ! S" New Agent run reading " _DB-HEAD+
    _DB-AV DBAV-DOCUMENT$ _DB-HEAD+ S" : its prompt" _DB-HEAD+
    _DB-HEAD-BUF _DB-HEAD-U @ ;

: _DB-PAGE-HEADING  ( -- address length )
    _DB-AV-PAGE @ _DB-PAGE-DETAILS = IF S" Automation details" EXIT THEN
    _DB-AV-PAGE @ _DB-PAGE-PROMPT = IF _DB-PROMPT-HEADING EXIT THEN
    _DB-AV-KIND @ CASE
        DBAV-MODEL-KIND OF S" New Agent run: the model it uses" ENDOF
        DBAV-EFFORT-KIND OF S" New Agent run: the model's effort" ENDOF
        DBAV-TIER-KIND OF S" New Agent run: the model's tier" ENDOF
        >R S" New Agent run: how much the model says" R>
    ENDCASE ;

\ A page: what it shows, then the list of choices or details, or the
\ prompt.
: _DB-PAGE-DRAW  ( -- )
    253 234 0 DRW-STYLE!
    32 0 0 _DB-DH @ _DB-DW @ DRW-FILL-RECT
    255 234 1 DRW-STYLE!
    _DB-PAGE-HEADING 0 2 DRW-TEXT
    239 234 0 DRW-STYLE!
    9472 1 1 _DB-DW @ 2 - DRW-HLINE
    _DB-AV-PAGE @ CASE
        _DB-PAGE-CHOICE OF _DB-CH-LIST @ _DB-CH-RGN @ ENDOF
        _DB-PAGE-DETAILS OF _DB-DT-LIST @ _DB-DT-RGN @ ENDOF
        >R _DB-PE-TXTA @ _DB-PE-RGN @
        _DB-PE-TXTA @ ?DUP IF WDG-FOCUS-SET THEN R>
    ENDCASE                                    ( widget rgn )
    OVER 0= IF 2DROP EXIT THEN
    >R _DB-PANEL-RGN @ DUP RGN-ROW 2 + SWAP RGN-COL
        _DB-DH @ 2 - 0 MAX _DB-DW @ R> RGN-BOUNDS!
    253 234 0 DRW-STYLE! DRW-STYLE-SAVE
    _DB-PANEL-RGN @ WDG-DRAW-IN ;
' _DB-PAGE-DRAW IS _DB-PAGE-DRAW-D

\ Ctrl+G: a new Agent run.  The Agent's models are fetched first, so a
\ create the Agent offers nothing for never starts.  A run Library sends
\ reads one exact version of a document, named before the steps begin.
: _DB-AR-BEGIN  ( locator|0 -- )
    _DB-CREATE-READY? 0= IF DROP EXIT THEN
    DBAS-ACTION-AGENT _DB-AV DBAV-BEGIN ?DUP 0= IF _DB-AV DBAV-MODELS-FETCH THEN
    ?DUP IF NIP 2400 _DB-AV-SAY EXIT THEN
    ?DUP IF _DB-AV DBAV-DOCUMENT! ?DUP IF 2400 _DB-AV-SAY EXIT THEN THEN
    DBAS-ACTION-AGENT _DB-CREATING !
    _DB-RN-WHEN ;

: _DB-AR-START  ( -- ) 0 _DB-AR-BEGIN ;

\ Ctrl+N makes something new in the view that shows: a task beside the
\ calendar, a reminder beside the reminders.
: _DB-DO-NEW-TASK  ( elem -- )
    DROP _DB-AUTOMATIONS-SHOWN @ IF _DB-RN-START EXIT THEN
    _DB-PRM-TASK S" New task:" _DB-SHOW-PROMPT ;

VARIABLE _DB-SUB-A
VARIABLE _DB-SUB-U
VARIABLE _DB-SUB-MODE
VARIABLE _DB-SUB-MINUTE

: _DB-SELECT-NEW-TASK  ( -- )
    _DB-K-EVENT _DB-KIND-COUNT
    _DB-K-TASK _DB-KIND-COUNT + 1- 0 MAX _DB-SELECTED ! ;

: _DB-ADD-FAILED-TOAST  ( -- )
    S" Entry is too long or Daybook is full" 2400 ASHELL-TOAST-WARNING ;

: _DB-LOAD-ERROR-TOAST  ( status -- )
    DUP _DB-L-S-STALE = IF
        DROP S" Daybook changed while reloading; reload again"
        2800 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _DB-L-S-SHARED = IF
        DROP S" Shared Daybook resource is unavailable; saving is blocked"
        3200 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP _DB-L-S-TOO-LARGE = IF
        DROP S" Daybook source exceeds 32 KiB; current entries kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _DB-L-S-RECOVERY = IF
        DROP S" Daybook recovery failed; current entries kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _DB-L-S-INVALID = IF
        DROP S" Daybook source is invalid; current entries kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _DB-L-S-CAPACITY = IF
        DROP S" Daybook source has more than 96 entries; current entries kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    _DB-L-S-TEXT = IF
        S" Daybook source has text over 120 bytes; current entries kept"
    ELSE
        S" Daybook read failed; current entries kept"
    THEN
    3000 ASHELL-TOAST-ERROR ;

: _DB-RELOAD-NOW  ( -- )
    _DB-LOAD DUP IF
        _DB-LOAD-ERROR-TOAST
    ELSE
        DROP 0 _DB-DIRTY ! 0 _DB-DISCARD-ARMED !
        _DB-CLAMP-SELECTION _DB-TOUCH _DB-INVALIDATE
        S" Daybook reloaded" 1400 ASHELL-TOAST
    THEN ;

: _DB-RELOAD-CONFIRMED  ( confirmed? context -- )
    DROP IF _DB-RELOAD-NOW THEN ;

\ The reminder prompts' answers.  An empty repeat or zone is an answer.
: _DB-RN-SUBMIT  ( -- )
    _DB-SUB-MODE @ _DB-PRM-REMINDER-WHEN = IF
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-WHEN! ?DUP IF
            2600 _DB-AV-SAY _DB-RN-WHEN
        ELSE
            _DB-RN-REPEAT
        THEN EXIT
    THEN
    _DB-SUB-MODE @ _DB-PRM-REMINDER-REPEAT = IF
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-REPEAT! ?DUP IF
            2600 _DB-AV-SAY _DB-RN-REPEAT
        ELSE
            _DB-RN-ZONE
        THEN EXIT
    THEN
    _DB-SUB-MODE @ _DB-PRM-REMINDER-ZONE = IF
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-ZONE! ?DUP IF
            2600 _DB-AV-SAY _DB-RN-ZONE EXIT
        THEN
        _DB-CREATING @ DBAS-ACTION-AGENT = IF DBAV-MODEL-KIND _DB-AR-CHOOSE EXIT THEN
        _DB-AV DBAV-CREATE ?DUP IF
            2600 _DB-AV-SAY
        ELSE
            S" Reminder created" 1800 ASHELL-TOAST
        THEN
        _DB-AV-SYNC EXIT
    THEN
    _DB-SUB-MODE @ _DB-PRM-AGENT-MINUTES = IF
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-MINUTES! ?DUP IF
            2600 _DB-AV-SAY _DB-AR-MINUTES
        ELSE
            _DB-AR-REPLY
        THEN EXIT
    THEN
    _DB-SUB-MODE @ _DB-PRM-AGENT-REPLY = IF
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-REPLY! ?DUP IF
            2600 _DB-AV-SAY _DB-AR-REPLY
        ELSE
            _DB-AR-EDIT
        THEN EXIT
    THEN
    _DB-SUB-MODE @ _DB-PRM-DEFAULT-ZONE = IF
        _DB-SUB-U @ 0= IF EXIT THEN
        _DB-SUB-A @ _DB-SUB-U @ _DB-AV DBAV-DEFAULT-ZONE! ?DUP IF
            DUP 2600 _DB-AV-SAY
            DBAO-S-ZONE = IF _DB-RN-DEFAULT-ZONE THEN
        ELSE
            S" New automations start in that zone" 1800 ASHELL-TOAST
        THEN
    THEN ;

: _DB-RN-MODE?  ( mode -- flag )
    _DB-PRM-REMINDER-WHEN _DB-PRM-AGENT-REPLY 1+ WITHIN ;

: _DB-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT _DB-SUB-U ! _DB-SUB-A !
    \ The direct-paint prompt has just gone inactive.  Repaint the UIDL
    \ status owner so it clears the whole overlaid row before any early exit.
    _DB-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _DB-PROMPT-MODE @ _DB-SUB-MODE !
    _DB-PRM-NONE _DB-PROMPT-MODE !
    _DB-SUB-MODE @ _DB-RN-MODE? IF
        _DB-RN-SUBMIT
        _DB-PROMPT @ PRM-ACTIVE? 0= IF
            _DB-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
        THEN
        _DB-INVALIDATE EXIT
    THEN
    _DB-SUB-U @ 0= IF _DB-INVALIDATE EXIT THEN
    _DB-SUB-MODE @ CASE
        _DB-PRM-TASK OF
            _DB-K-TASK 0 _DB-SELECTED-DATE @ -1
            _DB-SUB-A @ _DB-SUB-U @ _DB-ADD
            DUP 0< IF DROP _DB-ADD-FAILED-TOAST
            ELSE DROP _DB-SELECT-NEW-TASK _DB-COMMIT THEN
        ENDOF
        _DB-PRM-EVENT OF
            _DB-SUB-U @ 6 < IF
                S" Use HH:MM followed by a title" 2200 ASHELL-TOAST-WARNING
            ELSE
                _DB-SUB-A @ 5 _DB-PARSE-TIME
                0= IF
                    DROP S" Invalid event time" 2200 ASHELL-TOAST-WARNING
                ELSE
                    _DB-SUB-MINUTE !
                    _DB-K-EVENT 0 _DB-SELECTED-DATE @ _DB-SUB-MINUTE @
                    _DB-SUB-A @ 6 + _DB-SUB-U @ 6 - _DB-ADD
                    DUP 0< IF DROP _DB-ADD-FAILED-TOAST
                    ELSE
                        DROP _DB-K-EVENT _DB-KIND-COUNT 1- 0 MAX
                        _DB-SELECTED ! _DB-COMMIT
                    THEN
                THEN
            THEN
        ENDOF
        _DB-PRM-NOTE OF
            _DB-K-NOTE 0 _DB-SELECTED-DATE @ -1
            _DB-SUB-A @ _DB-SUB-U @ _DB-ADD
            DUP 0< IF DROP _DB-ADD-FAILED-TOAST
            ELSE
                DROP _DB-DAY-COUNT 1- 0 MAX _DB-SELECTED ! _DB-COMMIT
            THEN
        ENDOF
    ENDCASE
    _DB-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _DB-INVALIDATE ;

: _DB-PROMPT-CANCEL  ( prompt -- )
    DROP _DB-PRM-NONE _DB-PROMPT-MODE !
    _DB-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _DB-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _DB-INVALIDATE ;

: _DB-DO-SAVE  ( elem -- )
    DROP
    _DB-AUTOMATIONS-SHOWN @ _DB-AV-PAGE @ _DB-PAGE-PROMPT = AND IF
        _DB-PE-FINISH EXIT
    THEN
    _DB-SAVE IF
        _DB-SAVE-ERROR-TOAST
    ELSE
        S" Daybook saved" 1600 ASHELL-TOAST
    THEN ;

: _DB-DO-RELOAD  ( elem -- )
    DROP _DB-DIRTY @ 0= IF _DB-RELOAD-NOW EXIT THEN
    S" Reload Daybook and discard unsaved changes?" S" Discard"
        ['] _DB-RELOAD-CONFIRMED 0 DLG-CONFIRM DROP ;

: _DB-DO-TOGGLE ( elem -- ) DROP _DB-TOGGLE-SELECTED ;
: _DB-DO-DELETE ( elem -- )
    DROP _DB-AUTOMATIONS-SHOWN @ IF _DB-AV-ASK-DELETE ELSE _DB-DELETE-SELECTED THEN ;
: _DB-DO-TODAY  ( elem -- ) DROP _DB-TODAY _DB-SELECTED-DATE ! 0 _DB-SELECTED ! _DB-TOUCH _DB-INVALIDATE ;
: _DB-DO-PREVIOUS ( elem -- ) DROP -1 _DB-MOVE-DATE ;
: _DB-DO-NEXT ( elem -- ) DROP 1 _DB-MOVE-DATE ;
: _DB-DO-QUIT ( elem -- ) DROP ASHELL-QUIT ;
: _DB-DO-ABOUT ( elem -- ) DROP S" Daybook - tasks, events, and daily notes" 2600 ASHELL-TOAST ;

\ F4 switches between the calendar and the reminders.  The Reminders menu
\ works on the reminders, showing them first.
: _DB-DO-AUTOMATIONS  ( elem -- )
    DROP _DB-AUTOMATIONS-SHOWN @ IF _DB-SHOW-CALENDAR ELSE _DB-SHOW-AUTOMATIONS THEN ;
: _DB-DO-PLANNER  ( elem -- )
    DROP _DB-PLANNER-SHOWN @ IF _DB-SHOW-CALENDAR ELSE _DB-SHOW-PLANNER THEN ;
: _DB-DO-PLAN-APPLY  ( elem -- ) DROP _DB-PL-APPLY ;
: _DB-DO-PLAN-ALT  ( elem -- ) DROP _DB-PL-ALT ;
: _DB-DO-PLAN-PREFER  ( elem -- ) DROP _DB-PL-PREFER ;
: _DB-DO-PLAN-RESET  ( elem -- ) DROP _DB-PL-RESET-WEIGHTS ;
\ An automations action from the menu acts on the list's selection,
\ after closing the details of it, and waits while a new Agent run's page
\ shows.
: _DB-AV-MENU  ( xt -- )
    _DB-AUTOMATIONS-SHOWN @ 0= IF DROP _DB-SHOW-AUTOMATIONS EXIT THEN
    _DB-AR-PAGE? IF
        DROP S" Finish or cancel the new Agent run first" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _DB-DT-CLOSE EXECUTE ;
: _DB-DO-AV-REVIEW  ( elem -- ) DROP ['] _DB-AV-REVIEW _DB-AV-MENU ;
: _DB-DO-AV-RUN  ( elem -- ) DROP ['] _DB-AV-RUN-NOW _DB-AV-MENU ;
: _DB-DO-AV-ASK  ( elem -- ) DROP ['] _DB-AV-ASK _DB-AV-MENU ;
: _DB-DO-AV-CANCEL  ( elem -- ) DROP ['] _DB-AV-CANCEL _DB-AV-MENU ;
: _DB-DO-AV-PAUSE  ( elem -- ) DROP ['] _DB-AV-PAUSE _DB-AV-MENU ;
: _DB-DO-AV-ARCHIVE  ( elem -- ) DROP ['] _DB-AV-ARCHIVE _DB-AV-MENU ;
: _DB-DO-AV-DELETE  ( elem -- ) DROP ['] _DB-AV-ASK-DELETE _DB-AV-MENU ;
: _DB-DO-AV-ARCHIVED  ( elem -- ) DROP ['] _DB-AV-TOGGLE-ARCHIVED _DB-AV-MENU ;
: _DB-DO-AV-NEW  ( elem -- ) DROP _DB-RN-START ;
: _DB-DO-AR-NEW  ( elem -- ) DROP _DB-AR-START ;
: _DB-DO-AV-ZONE  ( elem -- ) DROP _DB-RN-DEFAULT-ZONE ;

VARIABLE _DB-SOURCE-REQ
VARIABLE _DB-INIT-LOAD-STATUS
VARIABLE _DB-SOURCE-VALUE

: _DB-SOURCE-VALUE!  ( value -- status )
    _DB-SOURCE-VALUE !
    _DB-RESOURCE-MODE @ CASE
        RSES-M-ACTIVE OF
            _DB-SHARED-BIND _DB-SHARED-REF LBIND-REF DUP IF
                DROP IRES-S-INVALID EXIT
            THEN DROP
            _DB-SHARED-REF _DB-SOURCE-VALUE @ IRES-RREF!
        ENDOF
        RSES-M-STALE OF IRES-S-INVALID ENDOF
        RSES-M-BLOCKED OF IRES-S-INVALID ENDOF
        S" /daybook.md" _DB-CURRENT-INSTANCE @ CINST-HOME
            _DB-SOURCE-VALUE @ IRES-PLACE! SWAP
    ENDCASE ;

: _DB-SOURCE-COMPLETE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF
        S" Could not route the Daybook source" 2000 ASHELL-TOAST-ERROR
    THEN
    CBR-FREE ;

: _DB-POST-SOURCE-INTENT  ( intent-a intent-u -- )
    CBR-NEW DUP IF
        2DROP 2DROP S" Could not allocate source request" 1800 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP _DB-SOURCE-REQ !
    CPRINC-COMPONENT _DB-SOURCE-REQ @ CBR.PRINCIPAL !
    _DB-SOURCE-REQ @ CBR.ARGS _DB-SOURCE-VALUE! IF
        2DROP _DB-SOURCE-REQ @ CBR-FREE
        _DB-RESOURCE-MODE @ DUP RSES-M-BLOCKED =
            SWAP RSES-M-STALE = OR IF
            S" Shared Daybook resource is unavailable" 2200 ASHELL-TOAST-WARNING
        THEN EXIT
    THEN
    ['] _DB-SOURCE-COMPLETE _DB-SOURCE-REQ @ CBR.COMPLETE-XT !
    _DB-SOURCE-REQ @ _DB-CURRENT-INSTANCE @ CINST-POST-INTENT
    DUP CBUS-S-OK <> IF
        DROP _DB-SOURCE-REQ @ CBR-FREE
        S" Source routing is unavailable outside Desk" 1800 ASHELL-TOAST-WARNING
    ELSE DROP THEN ;

: _DB-DO-EDIT-SOURCE  ( elem -- )
    DROP S" resource.open" _DB-POST-SOURCE-INTENT ;

: _DB-DO-REVEAL-SOURCE  ( elem -- )
    DROP S" resource.reveal" _DB-POST-SOURCE-INTENT ;

: DAYBOOK-INIT-CB  ( instance -- )
    _DB-ACTIVATE
    \ Launch rollback may call shutdown after any later step throws.
    _DB-RESOURCE-SESSION RSES-CLEAR
    0 _DB-AV DBAV-INIT
    0 _DB-AV-LIST ! 0 _DB-AV-RGN ! 0 _DB-AUTOMATIONS-SHOWN ! 0 _DB-AV-KEYSEL !
    0 _DB-PLANNER-SHOWN ! 0 _DB-PLANNER ! 0 _DB-PL-RAW !
    0 _DB-PL-LIST ! 0 _DB-PL-RGN ! 0 _DB-PL-ROW-N !
    0 _DB-AV-PAGE ! 0 _DB-CH-LIST ! 0 _DB-CH-RGN ! 0 _DB-PE-ARMED !
    0 _DB-PE-TXTA ! 0 _DB-PE-RGN ! 0 _DB-PE-BUF ! 0 _DB-PE-CAP !
    0 _DB-DT-LIST ! 0 _DB-DT-RGN !
    0 _DB-PROMPT ! 0 _DB-PROMPT-RGN ! _DB-PRM-NONE _DB-PROMPT-MODE !
    0 _DB-GRID-WIDGET ! 0 _DB-GRID-RGN !
    0 _DB-AGENDA ! 0 _DB-AGENDA-RGN ! 0 _DB-ROW-N !
    0 _DB-GRID-ACTIVE-A ! 0 _DB-GRID-ACTIVE-U !
    0 _DB-DIRTY ! 0 _DB-DISCARD-ARMED ! 0 _DB-SOURCE-BLOCKED !
    0 _DB-SAVE-STALE !
    _DB-NOW-DAY DUP _DB-TODAY-CACHE ! _DB-SELECTED-DATE !
    _DB-SHARED-INIT
    \ Inside Desk the reminders are Desk's to run and Daybook's to show.
    S" org.akashic.daybook.automations" _DB-CURRENT-INSTANCE @ CINST-SERVICE
        _DB-AV DBAV-INIT
    \ On its own, Daybook keeps /daybook.md in its home.
    _DB-RESOURCE-MODE @ RSES-M-DIRECT = IF
        S" /daybook.md" _DB-CURRENT-INSTANCE @ CINST-HOME DUP PLACE-WRITABLE?
            _DB-REPLACE PLACE-VREPL!
        0<> ABORT" daybook: its home cannot keep /daybook.md"
        _DB-REPLACE VREPL.VFS @ _DB-LOAD-SCOPE VFA-SCOPE-INIT
        0<> ABORT" daybook: access scope initialization failed"
    THEN
    S" daybook-body" UTUI-BY-ID _DB-E-BODY !
    S" sbar" UTUI-BY-ID _DB-E-SBAR !
    S" sbar-date" UTUI-BY-ID _DB-E-SBAR-DATE !
    S" sbar-state" UTUI-BY-ID _DB-E-SBAR-STATE !
    _DB-LOAD _DB-INIT-LOAD-STATUS !

    _DB-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _DB-PROMPT-RGN !
        \ The prompt's input grows with what is typed or opened in it.
        0 0 PRM-NEW DUP _DB-PROMPT ! DUP PRM-GROWS!
        ['] _DB-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _DB-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _DB-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW _DB-PANEL-INIT
        _DB-PANEL-RGN @ 0 0 _DB-CALENDAR-HEIGHT _DB-CALENDAR-WIDTH
            RGN-SUB DUP _DB-GRID-RGN !
        \ The agenda's region is placed each time the panel draws.
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-AGENDA-RGN !
        ['] _DB-AGENDA-KEY ['] _DB-AGENDA-FIELD LST-NEW DUP _DB-AGENDA !
        _DB-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        _DB-AGENDA-COLUMNS-INIT
        _DB-AGENDA-COLUMNS 2 2 PICK LST-COLUMNS!
        S" No entries for this day" 2 PICK LST-EMPTY-TEXT!
        ['] _DB-AGENDA-FLAGS OVER LST-ROW-FLAGS!
        ['] _DB-AGENDA-SELECTED OVER LST-ON-SELECT
        ['] _DB-AGENDA-CHECKED OVER LST-ON-CHECK
        ['] _DB-AGENDA-CHECKED SWAP LST-ON-OPEN
        0 _DB-ROW-N !
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-AV-RGN !
        ['] _DB-AV-KEY ['] _DB-AV-FIELD LST-NEW DUP _DB-AV-LIST !
        _DB-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        _DB-AV-COLUMNS-INIT
        _DB-AV-COLUMNS 2 2 PICK LST-COLUMNS!
        ['] _DB-AV-FLAGS OVER LST-ROW-FLAGS!
        ['] _DB-AV-SELECTED OVER LST-ON-SELECT
        ['] _DB-AV-OPENED SWAP LST-ON-OPEN
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-CH-RGN !
        ['] _DB-CH-KEY ['] _DB-CH-FIELD LST-NEW DUP _DB-CH-LIST !
        _DB-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        ['] _DB-CH-OPENED SWAP LST-ON-OPEN
        _DB-PE-START ALLOCATE 0<> ABORT" daybook: prompt buffer"
        DUP _DB-PE-BUF ! _DB-PE-START _DB-PE-CAP !
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-PE-RGN !
        SWAP _DB-PE-START TXTA-NEW _DB-PE-TXTA !
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-DT-RGN !
        ['] _DB-DT-KEY ['] _DB-DT-FIELD LST-NEW DUP _DB-DT-LIST !
        _DB-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        LST-CARDS LST-LOG OR LST-UNTRUSTED OR OVER LST-MODE!
        _DB-DT-COLUMNS-INIT _DB-DT-COLUMNS 2 ROT LST-COLUMNS!
        _DB-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _DB-PL-RGN !
        ['] _DB-PL-KEY ['] _DB-PL-FIELD LST-NEW DUP _DB-PL-LIST !
        _DB-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        _DB-PL-COLUMNS-INIT
        _DB-PL-COLUMNS 2 2 PICK LST-COLUMNS!
        ['] _DB-PL-FLAGS OVER LST-ROW-FLAGS!
        S" No open tasks to plan for this day" ROT LST-EMPTY-TEXT!
        _DB-GRID-LAYOUT
        TGRID-NEW DUP _DB-GRID-WIDGET !
        ['] _DB-GRID-SELECTED OVER TGRID-ON-SELECT
        ['] _DB-GRID-SCROLLED SWAP TGRID-ON-SCROLL
        _DB-GRID-REBUILD USCOL-S-OK <>
            ABORT" daybook: initial calendar grid"
        _DB-PANEL _DB-E-BODY @ UTUI-WIDGET-SET
    THEN
    S" save" ['] _DB-DO-SAVE UTUI-DO!
    S" reload" ['] _DB-DO-RELOAD UTUI-DO!
    S" new-task" ['] _DB-DO-NEW-TASK UTUI-DO!
    S" new-event" ['] _DB-DO-NEW-EVENT UTUI-DO!
    S" new-note" ['] _DB-DO-NEW-NOTE UTUI-DO!
    S" toggle" ['] _DB-DO-TOGGLE UTUI-DO!
    S" delete" ['] _DB-DO-DELETE UTUI-DO!
    S" today" ['] _DB-DO-TODAY UTUI-DO!
    S" previous-day" ['] _DB-DO-PREVIOUS UTUI-DO!
    S" next-day" ['] _DB-DO-NEXT UTUI-DO!
    S" quit" ['] _DB-DO-QUIT UTUI-DO!
    S" about" ['] _DB-DO-ABOUT UTUI-DO!
    S" edit-source" ['] _DB-DO-EDIT-SOURCE UTUI-DO!
    S" reveal-source" ['] _DB-DO-REVEAL-SOURCE UTUI-DO!
    S" automations" ['] _DB-DO-AUTOMATIONS UTUI-DO!
    S" planner" ['] _DB-DO-PLANNER UTUI-DO!
    S" plan-apply" ['] _DB-DO-PLAN-APPLY UTUI-DO!
    S" plan-alt" ['] _DB-DO-PLAN-ALT UTUI-DO!
    S" plan-prefer" ['] _DB-DO-PLAN-PREFER UTUI-DO!
    S" plan-reset-weights" ['] _DB-DO-PLAN-RESET UTUI-DO!
    S" automation-review" ['] _DB-DO-AV-REVIEW UTUI-DO!
    S" automation-run" ['] _DB-DO-AV-RUN UTUI-DO!
    S" automation-ask" ['] _DB-DO-AV-ASK UTUI-DO!
    S" automation-cancel" ['] _DB-DO-AV-CANCEL UTUI-DO!
    S" automation-pause" ['] _DB-DO-AV-PAUSE UTUI-DO!
    S" automation-archive" ['] _DB-DO-AV-ARCHIVE UTUI-DO!
    S" automation-delete" ['] _DB-DO-AV-DELETE UTUI-DO!
    S" automation-archived" ['] _DB-DO-AV-ARCHIVED UTUI-DO!
    S" reminder-new" ['] _DB-DO-AV-NEW UTUI-DO!
    S" agent-run-new" ['] _DB-DO-AR-NEW UTUI-DO!
    S" automation-zone" ['] _DB-DO-AV-ZONE UTUI-DO!
    _DB-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _DB-CLAMP-SELECTION _DB-AGENDA-SYNC _DB-UPDATE-STATUS
    _DB-INIT-LOAD-STATUS @ ?DUP IF _DB-LOAD-ERROR-TOAST THEN ;

: DAYBOOK-EVENT-CB  ( event instance -- consumed? )
    _DB-ACTIVATE
    _DB-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    \ Pointer input is the prompt's or UIDL's; the panel gets it through UIDL.
    DUP @ KEY-T-MOUSE = IF DROP 0 EXIT THEN
    _UTUI-MENU-OPEN @ IF DROP 0 EXIT THEN
    _DB-PANEL WDG-HANDLE ;

: DAYBOOK-PAINT-CB  ( instance -- )
    _DB-ACTIVATE
    _DB-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _DB-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _DB-PROMPT @ PRM-SET-BOUNDS THEN
    _DB-PROMPT @ WDG-DRAW ;

: DAYBOOK-TICK-CB  ( instance -- )
    _DB-ACTIVATE
    _DB-REFRESH-TODAY IF -1 _DB-VIEW-DIRTY ! THEN
    \ Automations fire, and approvals are answered, in Desk's tick; show
    \ what changed.  A tick runs while Daybook has nothing to draw, so a
    \ change touches the instance, which has Desk draw it.
    _DB-AUTOMATIONS-SHOWN @ IF
        _DB-AV DBAV-STALE? IF
            _DB-AV-SYNC _DB-VIEW-CHANGED _DB-UPDATE-STATUS _DB-TOUCH
        THEN
        _DB-AV DBAV-ASK-NOTE DROP _DB-AV-ASK-SHOWN @ <> IF
            _DB-UPDATE-STATUS _DB-TOUCH
        THEN
        _DB-AV-PAGE @ _DB-PAGE-DETAILS = IF
            _DB-AV DBAV-OPENED-STALE? IF _DB-DT-REFRESH _DB-TOUCH THEN
        THEN
    THEN
    _DB-VIEW-DIRTY @ IF
        0 _DB-VIEW-DIRTY !
        _DB-INVALIDATE _DB-TOUCH
    THEN ;

: _DB-CLOSE-CONFIRMED  ( confirmed? context -- )
    DROP IF -1 _DB-DISCARD-ARMED ! ASHELL-QUIT THEN ;

\ Unsaved changes defer the close to a question; agreeing to discard them
\ asks to close again, and that close goes ahead.
: DAYBOOK-REQUEST-CLOSE-CB  ( reason instance -- decision )
    SWAP DROP _DB-ACTIVATE
    \ A new Agent run's typed prompt is not lost to a close.
    _DB-AV-PAGE @ _DB-PAGE-PROMPT = IF
        _DB-PE-TXTA @ TXTA-LENGTH IF
            S" Finish or cancel the new Agent run before closing" 2400 ASHELL-TOAST-WARNING
            APP-CLOSE-D-CANCEL EXIT
        THEN
    THEN
    _DB-DIRTY @ 0= IF
        0 _DB-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    _DB-DISCARD-ARMED @ IF
        0 _DB-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    _DB-PROMPT @ ?DUP IF PRM-ACTIVE? ELSE 0 THEN IF
        S" Finish or cancel the current Daybook prompt before closing"
        2400 ASHELL-TOAST-WARNING
        APP-CLOSE-D-CANCEL EXIT
    THEN
    S" Close Daybook and discard unsaved changes?" S" Discard"
        ['] _DB-CLOSE-CONFIRMED 0 DLG-CONFIRM
    IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN ;

: DAYBOOK-SHUTDOWN-CB  ( instance -- )
    _DB-ACTIVATE
    \ The exact pool lease lives inside this component state.  Release it
    \ before any UI teardown that can throw during close or launch rollback.
    _DB-SHARED-FINI
    _DB-REPLACE VREPL-FINI DROP
    _DB-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _DB-PROMPT @ ?DUP IF PRM-FREE THEN
    _DB-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _DB-GRID-WIDGET @ ?DUP IF TGRID-FREE THEN
    _DB-GRID-RGN @ ?DUP IF RGN-FREE THEN
    _DB-AGENDA @ ?DUP IF LST-FREE THEN
    _DB-AGENDA-RGN @ ?DUP IF RGN-FREE THEN
    _DB-AV-LIST @ ?DUP IF LST-FREE THEN
    _DB-AV-RGN @ ?DUP IF RGN-FREE THEN
    _DB-CH-LIST @ ?DUP IF LST-FREE THEN
    _DB-CH-RGN @ ?DUP IF RGN-FREE THEN
    _DB-PE-TXTA @ ?DUP IF TXTA-FREE THEN
    _DB-PE-RGN @ ?DUP IF RGN-FREE THEN
    _DB-PE-BUF @ ?DUP IF FREE THEN
    _DB-DT-LIST @ ?DUP IF LST-FREE THEN
    _DB-DT-RGN @ ?DUP IF RGN-FREE THEN
    _DB-PLANNER @ ?DUP IF DBP-CLOSE THEN
    _DB-PL-RAW @ ?DUP IF FREE THEN
    _DB-PL-LIST @ ?DUP IF LST-FREE THEN
    _DB-PL-RGN @ ?DUP IF RGN-FREE THEN
    _DB-AV DBAV-FREE
    0 _DB-AV-LIST ! 0 _DB-AV-RGN ! 0 _DB-AV-PAGE !
    0 _DB-PLANNER-SHOWN ! 0 _DB-PLANNER ! 0 _DB-PL-RAW !
    0 _DB-PL-LIST ! 0 _DB-PL-RGN ! 0 _DB-PL-ROW-N !
    0 _DB-CH-LIST ! 0 _DB-CH-RGN ! 0 _DB-PE-TXTA ! 0 _DB-PE-RGN !
    0 _DB-PE-BUF ! 0 _DB-PE-CAP ! 0 _DB-DT-LIST ! 0 _DB-DT-RGN !
    _DB-PANEL-RGN @ ?DUP IF RGN-FREE THEN
    0 _DB-PROMPT ! 0 _DB-PROMPT-RGN !
    0 _DB-GRID-WIDGET ! 0 _DB-GRID-RGN !
    0 _DB-AGENDA ! 0 _DB-AGENDA-RGN ! 0 _DB-ROW-N !
    0 _DB-GRID-ACTIVE-A ! 0 _DB-GRID-ACTIVE-U !
    0 _DB-PANEL-RGN ! ;

CREATE _DB-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _DB-AGENDA-SCHEMA CS-SIZE ALLOT
CREATE _DB-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _DB-INT-SCHEMA CS-SIZE ALLOT
5 CONSTANT _DB-CAP-COUNT
CREATE DAYBOOK-CAPS _DB-CAP-COUNT CAP-DESC * ALLOT
CREATE _DB-CAP-BUILDER CAPB-SIZE ALLOT
: DAYBOOK-CAP-CAPTURE  ( -- cap ) DAYBOOK-CAPS ;
: DAYBOOK-CAP-SOURCE   ( -- cap ) DAYBOOK-CAPS CAP-DESC + ;
: DAYBOOK-CAP-AGENDA   ( -- cap ) DAYBOOK-CAPS CAP-DESC 2 * + ;
: DAYBOOK-CAP-AGENT-RUN  ( -- cap ) DAYBOOK-CAPS CAP-DESC 3 * + ;
: DAYBOOK-CAP-REMINDER  ( -- cap ) DAYBOOK-CAPS CAP-DESC 4 * + ;
\ The one intent Daybook takes: agent-run.schedule, a new Agent run that
\ reads the exact document version it carries.
CREATE DAYBOOK-INTENTS CINT-DESC-SIZE ALLOT

VARIABLE _DBCH-A
VARIABLE _DBCH-U
VARIABLE _DBCH-REQ
VARIABLE _DBCH-COUNT-BEFORE
VARIABLE _DBCH-DIRTY-BEFORE
VARIABLE _DBCH-DISCARD-BEFORE
VARIABLE _DBCH-INDEX
VARIABLE _DBCH-PERSIST-THROW

: _DBCH-PERSIST-CALL  ( -- )
    _DB-SERIALIZE _DB-WRITE _DB-SAVE-IOR ! ;

: _DB-CAP-CAPTURE-HANDLER  ( request instance -- status )
    _DB-ACTIVATE
    DUP _DBCH-REQ !
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@ _DBCH-U ! _DBCH-A !
    _DB-COUNT @ _DBCH-COUNT-BEFORE !
    _DB-DIRTY @ _DBCH-DIRTY-BEFORE !
    _DB-DISCARD-ARMED @ _DBCH-DISCARD-BEFORE !
    _DB-K-TASK 0 _DB-SELECTED-DATE @ -1 _DBCH-A @ _DBCH-U @ _DB-ADD
    DUP 0< IF DROP DROP CBUS-S-BUSY EXIT THEN
    DUP _DBCH-INDEX !
    OVER CBR.RESULT CV-INT!
    DROP
    -1 _DB-DIRTY ! 0 _DB-DISCARD-ARMED !
    -1 _DB-CAPTURE-HOP !
    ['] _DBCH-PERSIST-CALL CATCH _DBCH-PERSIST-THROW !
    0 _DB-CAPTURE-HOP !
    _DBCH-PERSIST-THROW @ IF
        _DB-W-S-SHARED
    ELSE
        _DB-SAVE-IOR @
    THEN
    DUP 0= IF 0 _DB-DIRTY ! 0 _DB-DISCARD-ARMED ! THEN
    -1 _DB-VIEW-DIRTY !
    DUP IF
        _DBCH-INDEX @ _DB-ENTRY _DB-ENTRY-SZ 0 FILL
        _DBCH-COUNT-BEFORE @ _DB-COUNT !
        _DBCH-DIRTY-BEFORE @ _DB-DIRTY !
        _DBCH-DISCARD-BEFORE @ _DB-DISCARD-ARMED !
        _DBCH-REQ @ CBR.RESULT CV-FREE
        S" Daybook persistence failed" ROT _DBCH-REQ @ CBR-ERROR!
        CBUS-S-FAILED
    ELSE
        DROP CBUS-S-OK
    THEN ;

: _DB-CAP-SOURCE-HANDLER  ( request instance -- status )
    _DB-ACTIVATE
    DUP CBR.RESULT _DB-SOURCE-VALUE!
    IF DROP CBUS-S-FAILED ELSE DROP CBUS-S-OK THEN ;

: _DB-CAP-AGENDA-HANDLER  ( request instance -- status )
    _DB-ACTIVATE
    _DB-SERIALIZE
    _DB-IO-BUF _DB-IO-U @ ROT CBR.RESULT CV-STRING!
    IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

\ The steps of a new Agent run that reads the document the request names.
CREATE _DB-AR-LOCATOR QLOC-SIZE ALLOT
: _DB-CAP-AGENT-RUN-HANDLER  ( request instance -- status )
    _DB-ACTIVATE
    CBR.ARGS _DB-AR-LOCATOR QLOC-VALUE@ QLOC-S-OK <> IF CBUS-S-INVALID EXIT THEN
    _DB-AR-LOCATOR _DB-AR-BEGIN CBUS-S-OK ;

\ daybook.reminder.create: a reminder from exact operands, in the
\ automations of the calendar this lens shows, the document the Practice
\ shares (reminder-create.f).  Outside Desk there are no automations, and
\ a Daybook that keeps its own document shows no calendar to name.
VARIABLE _DBRH-REQ
: _DB-REMINDER-REFUSE  ( a u status -- status )
    DUP >R _DBRH-REQ @ CBR-ERROR! R> ;

: _DB-CAP-REMINDER-HANDLER  ( request instance -- status )
    _DB-ACTIVATE _DBRH-REQ !
    S" org.akashic.daybook.automations" _DB-CURRENT-INSTANCE @ CINST-SERVICE
    DUP 0= IF
        DROP S" Reminders run inside Desk" CBUS-S-FAILED _DB-REMINDER-REFUSE EXIT
    THEN
    _DB-RESOURCE-MODE @ RSES-M-ACTIVE <>
    _DB-SHARED-BIND _DB-SHARED-REF LBIND-REF 0<> OR IF
        DROP S" Daybook shows no calendar a Practice shares" CBUS-S-NOT-FOUND
        _DB-REMINDER-REFUSE EXIT
    THEN
    >R _DBRH-REQ @ CBR.ARGS _DB-SHARED-REF RREF.ID DBSVC-NOW R> DBSVC-OWNER
        _DBRH-REQ @ CBR.RESULT DBRC-CREATE
    DUP CBUS-S-OK = IF -1 _DB-VIEW-DIRTY ! EXIT THEN
    DBRC-REASON$ ROT _DB-REMINDER-REFUSE ;

: _DB-CAP-SETUP  ( -- )
    _DB-TEXT-SCHEMA CS-INIT
    CV-T-STRING _DB-TEXT-SCHEMA CS-ALLOW!
    _DB-TEXT-CAP _DB-TEXT-SCHEMA CS-MAX-LEN!
    _DB-AGENDA-SCHEMA CS-INIT
    CV-T-STRING _DB-AGENDA-SCHEMA CS-ALLOW!
    _DB-IO-CAP _DB-AGENDA-SCHEMA CS-MAX-LEN!
    _DB-RESOURCE-SCHEMA CS-INIT
    CV-T-RESOURCE _DB-RESOURCE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _DB-RESOURCE-SCHEMA CS-MAX-LEN!
    _DB-INT-SCHEMA CS-INIT
    CV-T-INT _DB-INT-SCHEMA CS-ALLOW!
    DBRC-SETUP

    _DB-CAP-BUILDER CAPB-INIT ?DUP IF THROW THEN

    _DB-CAP-BUILDER CAPB-BEGIN ?DUP IF THROW THEN
    CAP-K-COMMAND S" daybook.task.capture" S" Capture task"
        S" Add a task to Daybook's selected date and persist it"
        _DB-CAP-BUILDER CAPB-META ?DUP IF THROW THEN
    _DB-TEXT-SCHEMA _DB-INT-SCHEMA
        CAP-E-MUTATE CAP-E-PERSIST OR CAP-F-NEEDS-TARGET
        0 CCLASS-OWNER-COMMIT _DB-CAP-BUILDER CAPB-CONTRACT
        ?DUP IF THROW THEN
    \ The task's number, as compact JSON.
    8 _DB-CAP-BUILDER CAPB-RESULT ?DUP IF THROW THEN
    ['] _DB-CAP-CAPTURE-HANDLER 0 0 _DB-CAP-BUILDER CAPB-CALLBACKS
        ?DUP IF THROW THEN
    DAYBOOK-CAP-CAPTURE _DB-CAP-BUILDER CAPB-SEAL ?DUP IF THROW THEN

    _DB-CAP-BUILDER CAPB-BEGIN ?DUP IF THROW THEN
    CAP-K-RESOURCE S" daybook.source" S" Daybook source"
        S" Read the durable Daybook source resource"
        _DB-CAP-BUILDER CAPB-META ?DUP IF THROW THEN
    0 _DB-RESOURCE-SCHEMA CAP-E-OBSERVE
        CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
        0 CCLASS-OWNER-COMMIT _DB-CAP-BUILDER CAPB-CONTRACT
        ?DUP IF THROW THEN
    IRES-VFS-URI-MAX _DB-CAP-BUILDER CAPB-RESULT ?DUP IF THROW THEN
    ['] _DB-CAP-SOURCE-HANDLER 0 0 _DB-CAP-BUILDER CAPB-CALLBACKS
        ?DUP IF THROW THEN
    DAYBOOK-CAP-SOURCE _DB-CAP-BUILDER CAPB-SEAL ?DUP IF THROW THEN

    _DB-CAP-BUILDER CAPB-BEGIN ?DUP IF THROW THEN
    CAP-K-RESOURCE S" daybook.agenda.markdown" S" Daybook agenda"
        S" Read the bounded task, event, and note source"
        _DB-CAP-BUILDER CAPB-META ?DUP IF THROW THEN
    0 _DB-AGENDA-SCHEMA CAP-E-OBSERVE
        CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        0 CCLASS-OWNER-COMMIT _DB-CAP-BUILDER CAPB-CONTRACT
        ?DUP IF THROW THEN
    CAP-RESULT-ANY _DB-CAP-BUILDER CAPB-RESULT ?DUP IF THROW THEN
    ['] _DB-CAP-AGENDA-HANDLER 0 0 _DB-CAP-BUILDER CAPB-CALLBACKS
        ?DUP IF THROW THEN
    DAYBOOK-CAP-AGENDA _DB-CAP-BUILDER CAPB-SEAL ?DUP IF THROW THEN

    _DB-CAP-BUILDER CAPB-BEGIN ?DUP IF THROW THEN
    CAP-K-COMMAND S" daybook.agent-run.new" S" New Agent run"
        S" Begin a scheduled Agent run that reads one exact document version"
        _DB-CAP-BUILDER CAPB-META ?DUP IF THROW THEN
    QLOC-VALUE-SCHEMA 0 CAP-E-NAVIGATE CAP-F-NEEDS-TARGET
        0 CCLASS-OWNER-COMMIT _DB-CAP-BUILDER CAPB-CONTRACT
        ?DUP IF THROW THEN
    \ Its answer is JSON null.
    4 _DB-CAP-BUILDER CAPB-RESULT ?DUP IF THROW THEN
    ['] _DB-CAP-AGENT-RUN-HANDLER 0 0 _DB-CAP-BUILDER CAPB-CALLBACKS
        ?DUP IF THROW THEN
    DAYBOOK-CAP-AGENT-RUN _DB-CAP-BUILDER CAPB-SEAL ?DUP IF THROW THEN

    _DB-CAP-BUILDER CAPB-BEGIN ?DUP IF THROW THEN
    CAP-K-COMMAND S" daybook.reminder.create" S" Create reminder"
        S" Create a reminder. when: YYYY-MM-DD HH:MM; zone: POSIX TZ (e.g. UTC0) or empty for default; repeat: once, daily, weekdays, weekly, monthly, or yearly."
        _DB-CAP-BUILDER CAPB-META ?DUP IF THROW THEN
    DBRC-IN-SCHEMA DBRC-OUT-SCHEMA
        CAP-E-MUTATE CAP-E-PERSIST OR CAP-F-NEEDS-TARGET
        0 CCLASS-OWNER-COMMIT _DB-CAP-BUILDER CAPB-CONTRACT
        ?DUP IF THROW THEN
    CAP-RESULT-ANY _DB-CAP-BUILDER CAPB-RESULT ?DUP IF THROW THEN
    ['] _DB-CAP-REMINDER-HANDLER 0 0 _DB-CAP-BUILDER CAPB-CALLBACKS
        ?DUP IF THROW THEN
    DAYBOOK-CAP-REMINDER _DB-CAP-BUILDER CAPB-SEAL ?DUP IF THROW THEN

    DAYBOOK-INTENTS CINT-DESC-INIT
    S" agent-run.schedule"
    DAYBOOK-INTENTS CINTD.ID-U ! DAYBOOK-INTENTS CINTD.ID-A !
    DAYBOOK-CAP-AGENT-RUN DAYBOOK-INTENTS CINTD.CAP !
    100 DAYBOOK-INTENTS CINTD.PRIORITY ! ;

CREATE DAYBOOK-COMP-DESC COMP-DESC ALLOT

: _DAYBOOK-COMP-SETUP  ( -- )
    _DB-CAP-SETUP
    DAYBOOK-COMP-DESC COMP-DESC-INIT
    \ Daybook keeps its records in its home.
    PLACES-NEED-HOME DAYBOOK-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.daybook"
    DAYBOOK-COMP-DESC COMP.ID-U ! DAYBOOK-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    DAYBOOK-COMP-DESC COMP.VERSION-U ! DAYBOOK-COMP-DESC COMP.VERSION-A !
    _DB-STATE-SIZE DAYBOOK-COMP-DESC COMP.STATE-SIZE !
    DAYBOOK-CAPS DAYBOOK-COMP-DESC COMP.CAPS-A !
    _DB-CAP-COUNT DAYBOOK-COMP-DESC COMP.CAPS-N !
    DAYBOOK-INTENTS DAYBOOK-COMP-DESC COMP.INTENTS-A !
    1 DAYBOOK-COMP-DESC COMP.INTENTS-N !
    \ Its document and reminders run while Desk does, when the Practice's
    \ manifest names Daybook (resident.f).
    DAYBOOK-RESIDENT DAYBOOK-COMP-DESC COMP.RESIDENT ! ;

: DAYBOOK-ENTRY  ( desc -- )
    _DAYBOOK-COMP-SETUP
    DUP APP-DESC-INIT
    DAYBOOK-COMP-DESC   OVER APP.COMP-DESC !
    ['] DAYBOOK-INIT-CB OVER APP.INIT-XT !
    ['] DAYBOOK-EVENT-CB OVER APP.EVENT-XT !
    ['] DAYBOOK-TICK-CB OVER APP.TICK-XT !
    \ Daybook ticks while it has nothing to draw: the day turns over, and
    \ Desk fires automations and answers approvals that the automations
    \ view shows.  A tick that finds nothing changed draws nothing.
    APP-F-TICK-WHEN-CLEAN OVER APP.FLAGS !
    ['] DAYBOOK-PAINT-CB OVER APP.PAINT-XT !
    ['] DAYBOOK-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _DB-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] DAYBOOK-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/daybook/daybook.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Daybook" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE DAYBOOK-DESC APP-DESC ALLOT

: DAYBOOK-RUN  ( -- )
    DAYBOOK-DESC DAYBOOK-ENTRY
    DAYBOOK-DESC ASHELL-RUN ;
