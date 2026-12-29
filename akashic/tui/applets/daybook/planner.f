\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  planner.f - Score-guided day planner for Daybook
\ =====================================================================
\  Plans open Daybook tasks into the selected day's free gaps using
\  akashic/search/scored-search.f (SSEARCH-BEAM + SSEARCH-KERNEL-LINEAR
\  registered through chiplet-bridge.f) and deterministic on-machine
\  preference learning (SSEARCH-LEARN-MARGIN-STEP).
\
\  All search state, tile buffers, and score tables live inside a
\  caller-bounded workspace sized with DBP-MEASURE and initialized
\  with DBP-INIT.
\
\  Prefix: DBP- (public), _DBP- (internal)
\ =====================================================================

PROVIDED akashic-tui-daybook-planner

REQUIRE ../../../search/scored-search.f
REQUIRE ../../../runtime/chiplet-bridge.f
REQUIRE ../../../utils/string.f

\ =====================================================================
\  Public constants
\ =====================================================================

 480 CONSTANT DBP-DAY-START
1200 CONSTANT DBP-DAY-END
  16 CONSTANT DBP-MAX-TASKS
  32 CONSTANT DBP-MAX-BUSY
   6 CONSTANT DBP-NUM-FEATURES

   0 CONSTANT DBP-PREF-ANY
   1 CONSTANT DBP-PREF-MORNING
   2 CONSTANT DBP-PREF-AFTERNOON
   3 CONSTANT DBP-PREF-EVENING

   0 CONSTANT DBP-S-OK
   1 CONSTANT DBP-S-INVALID
   2 CONSTANT DBP-S-CAPACITY
   3 CONSTANT DBP-S-FAILED
   4 CONSTANT DBP-S-NO-ALT

\ Internal planner search bounds
1024 CONSTANT _DBP-MAX-STATES
  10 CONSTANT _DBP-MAX-CHILDREN
   6 CONSTANT _DBP-BEAM-WIDTH
  64 CONSTANT _DBP-MAX-BATCH
 128 CONSTANT _DBP-MAX-EXP
  64 CONSTANT _DBP-MARGIN

HEX
4442504C4E000001 CONSTANT _DBP-MAGIC
DECIMAL

\ =====================================================================
\  Header, record, and state layout
\ =====================================================================

  0 CONSTANT _DBP-H-MAGIC
  8 CONSTANT _DBP-H-OID
 16 CONSTANT _DBP-H-OGEN
 24 CONSTANT _DBP-H-KID
 32 CONSTANT _DBP-H-NBUSY
 40 CONSTANT _DBP-H-NTASKS
 48 CONSTANT _DBP-H-NGAPS
 56 CONSTANT _DBP-H-NSTATES
 64 CONSTANT _DBP-H-BEST-OK
 72 CONSTANT _DBP-H-BEST-SCR
 80 CONSTANT _DBP-H-ALT-OK
 88 CONSTANT _DBP-H-ALT-SCR
 96 CONSTANT _DBP-H-NSLOTS
104 CONSTANT _DBP-H-NUNPL
112 CONSTANT _DBP-H-NALTSLOTS
120 CONSTANT _DBP-H-NALTUNPL
128 CONSTANT _DBP-H-EXP
136 CONSTANT _DBP-H-GEN
144 CONSTANT _DBP-H-BATCHES
152 CONSTANT _DBP-H-WS
160 CONSTANT _DBP-H-STATES
168 CONSTANT _DBP-H-WEIGHTS
176 CONSTANT _DBP-H-BEST-FEAT
184 CONSTANT _DBP-H-ALT-FEAT
192 CONSTANT _DBP-H-BIN
200 CONSTANT _DBP-H-BOUT
208 CONSTANT _DBP-H-BUSY
216 CONSTANT _DBP-H-GAPS
224 CONSTANT _DBP-H-TASKS
232 CONSTANT _DBP-H-SLOTS
240 CONSTANT _DBP-H-UNPL
248 CONSTANT _DBP-H-ALTSLOTS
256 CONSTANT _DBP-H-ALTUNPL
264 CONSTANT _DBP-H-ALTCANDS
272 CONSTANT _DBP-H-LIN       \ SSEARCH-LINEAR-SIZE  = 40  (272..311)
312 CONSTANT _DBP-H-SCR       \ SSEARCH-SCORER-SIZE  = 48  (312..359)
360 CONSTANT _DBP-H-PROB      \ SSEARCH-PROBLEM-SIZE = 72  (360..431)
432 CONSTANT _DBP-H-BUD       \ SSEARCH-BUDGET-SIZE  = 32  (432..463)
464 CONSTANT _DBP-H-RES       \ SSEARCH-RESULT-SIZE  = 72  (464..535)
576 CONSTANT _DBP-HDR-SIZE

\ Busy / gap interval record (16 bytes)
 0 CONSTANT _DBP-IV-START
 8 CONSTANT _DBP-IV-END
16 CONSTANT _DBP-IV-SIZE

\ Task record (40 bytes)
 0 CONSTANT _DBP-TK-EIDX
 8 CONSTANT _DBP-TK-DUR
16 CONSTANT _DBP-TK-PREF
24 CONSTANT _DBP-TK-DUE
32 CONSTANT _DBP-TK-TOPIC
40 CONSTANT _DBP-TK-SIZE

\ Output slot record (24 bytes)
 0 CONSTANT _DBP-SL-EIDX
 8 CONSTANT _DBP-SL-START
16 CONSTANT _DBP-SL-DUR
24 CONSTANT _DBP-SL-SIZE

\ Unplaced task record (16 bytes)
 0 CONSTANT _DBP-UP-EIDX
 8 CONSTANT _DBP-UP-DUR
16 CONSTANT _DBP-UP-SIZE

\ Search state record (40 bytes): depth (8) + 16 x int16 start minutes (32)
 0 CONSTANT _DBP-ST-DEPTH
 8 CONSTANT _DBP-ST-STARTS
40 CONSTANT _DBP-ST-SIZE

64 CONSTANT _DBP-MAX-GAPS

\ =====================================================================
\  Low-level helpers
\ =====================================================================

: _DBP-ALIGN64  ( addr -- addr' )
    63 + 63 INVERT AND ;

: _DBP-VALID?  ( planner -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    _DBP-H-MAGIC + @ _DBP-MAGIC = ;

: _DBP-S16@  ( addr -- n )
    DUP C@ SWAP 1+ C@ 8 LSHIFT OR
    DUP 0x8000 AND IF 0xFFFF INVERT OR THEN ;

: _DBP-S16!  ( n addr -- )
    OVER 0xFF AND OVER C!
    SWAP 8 RSHIFT 0xFF AND SWAP 1+ C! ;

: _DBP-SEXT8  ( u8 -- n )
    0xFF AND DUP 0x80 AND IF 0xFF INVERT OR THEN ;

: _DBP-CLAMP-I8  ( n -- i8 )
    -128 MAX 127 MIN ;

: _DBP-STATE-ADDR  ( st-id planner -- addr )
    _DBP-H-STATES + @ SWAP _DBP-ST-SIZE * + ;

: _DBP-STATE-START@  ( task-i st-addr -- start )
    _DBP-ST-STARTS + SWAP 2 * + _DBP-S16@ ;

: _DBP-STATE-START!  ( start task-i st-addr -- )
    _DBP-ST-STARTS + SWAP 2 * + _DBP-S16! ;

: _DBP-TASK-ADDR  ( idx planner -- addr )
    _DBP-H-TASKS + @ SWAP _DBP-TK-SIZE * + ;

: _DBP-BUSY-ADDR  ( idx planner -- addr )
    _DBP-H-BUSY + @ SWAP _DBP-IV-SIZE * + ;

: _DBP-GAP-ADDR  ( idx planner -- addr )
    _DBP-H-GAPS + @ SWAP _DBP-IV-SIZE * + ;

: _DBP-SLOT-ADDR  ( idx base -- addr )
    SWAP _DBP-SL-SIZE * + ;

: _DBP-UNPL-ADDR  ( idx base -- addr )
    SWAP _DBP-UP-SIZE * + ;

\ =====================================================================
\  Feature names and default weights
\ =====================================================================

: DBP-FEAT-NAME  ( feat-idx -- addr len )
    CASE
        0 OF S" Placed"     ENDOF
        1 OF S" On time"    ENDOF
        2 OF S" Time pref"  ENDOF
        3 OF S" Compact"    ENDOF
        4 OF S" Continuity" ENDOF
        5 OF S" Early"      ENDOF
        >R S" Feature" R>
    ENDCASE ;

: _DBP-DEFAULT-WEIGHT  ( feat-idx -- w )
    CASE
        0 OF 32 ENDOF
        1 OF 24 ENDOF
        2 OF 20 ENDOF
        3 OF 14 ENDOF
        4 OF 16 ENDOF
        5 OF 10 ENDOF
        0 SWAP
    ENDCASE ;

: DBP-RESET-WEIGHTS  ( planner -- )
    DUP _DBP-VALID? 0= IF DROP EXIT THEN
    _DBP-H-WEIGHTS + @
    DUP 64 0 FILL
    DBP-NUM-FEATURES 0 ?DO
        I _DBP-DEFAULT-WEIGHT 0xFF AND OVER I + C!
    LOOP
    DROP ;

: DBP-WEIGHT@  ( feat-idx planner -- weight )
    DUP _DBP-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER DUP 0< SWAP DBP-NUM-FEATURES >= OR IF 2DROP 0 EXIT THEN
    _DBP-H-WEIGHTS + @ + C@ _DBP-SEXT8 ;

: DBP-WEIGHT!  ( weight feat-idx planner -- ok? )
    DUP _DBP-VALID? 0= IF DROP 2DROP FALSE EXIT THEN
    OVER DUP 0< SWAP DBP-NUM-FEATURES >= OR IF DROP 2DROP FALSE EXIT THEN
    _DBP-H-WEIGHTS + @ + SWAP _DBP-CLAMP-I8 0xFF AND SWAP C!
    TRUE ;

\ =====================================================================
\  Task hint parser (lossless over Daybook Markdown text)
\ =====================================================================
\  Recognizes anywhere in task text:
\    - Duration: [15m], [30m], [45m], [60m], [90m], [120m], [1h], [2h]..
\      (any [Nm] with 10<=N<=240 or [Nh] with 1<=N<=4)
\    - Time preference: @morning, @afternoon, @evening
\    - Deadline: @HH:MM (00:00..23:59)
\    - Topic hash: 32-bit FNV-1a over first non-marker ASCII word >= 3 chars

VARIABLE _DBPH-A
VARIABLE _DBPH-U
VARIABLE _DBPH-POS
VARIABLE _DBPH-DUR
VARIABLE _DBPH-PREF
VARIABLE _DBPH-DUE
VARIABLE _DBPH-TOPIC
VARIABLE _DBPH-TOK-A
VARIABLE _DBPH-TOK-U
VARIABLE _DBPH-VAL
VARIABLE _DBPH-DIGS
VARIABLE _DBPH-UNIT

: _DBP-ASCII-LOWER  ( c -- c' )
    DUP [CHAR] A >= OVER [CHAR] Z <= AND IF 32 + THEN ;

: _DBP-ALPHA?  ( c -- flag )
    _DBP-ASCII-LOWER DUP [CHAR] a >= SWAP [CHAR] z <= AND ;

: _DBP-ALNUM?  ( c -- flag )
    DUP _DBP-ALPHA? IF DROP TRUE EXIT THEN
    DUP [CHAR] 0 >= SWAP [CHAR] 9 <= AND ;

: _DBP-PARSE-BRACKET  ( addr len -- )
    DUP 4 < IF 2DROP EXIT THEN
    OVER C@ [CHAR] [ <> IF 2DROP EXIT THEN
    2DUP + 1- C@ [CHAR] ] <> IF 2DROP EXIT THEN
    \ Interior is addr+1, len-2; last interior char is unit m/h
    2DUP + 2 - C@ _DBP-ASCII-LOWER _DBPH-UNIT !
    SWAP 1+ SWAP 3 -
    DUP 1 < IF 2DROP EXIT THEN
    0 _DBPH-VAL ! 0 _DBPH-DIGS !
    0 ?DO
        DUP I + C@
        DUP [CHAR] 0 < OVER [CHAR] 9 > OR IF
            2DROP UNLOOP EXIT
        THEN
        [CHAR] 0 - _DBPH-VAL @ 10 * + _DBPH-VAL !
        1 _DBPH-DIGS +!
    LOOP
    DROP
    _DBPH-DIGS @ 0= IF EXIT THEN
    _DBPH-UNIT @ DUP [CHAR] m = IF
        DROP _DBPH-VAL @ DUP 10 >= SWAP 240 <= AND IF
            _DBPH-VAL @ _DBPH-DUR !
        THEN EXIT
    THEN
    [CHAR] h = IF
        _DBPH-VAL @ DUP 1 >= SWAP 4 <= AND IF
            _DBPH-VAL @ 60 * _DBPH-DUR !
        THEN
    THEN ;

: _DBP-CI-EQ?  ( a1 u1 a2 u2 -- flag )
    ROT OVER <> IF DROP 2DROP FALSE EXIT THEN
    0 ?DO
        OVER I + C@ _DBP-ASCII-LOWER
        OVER I + C@ _DBP-ASCII-LOWER <> IF
            2DROP FALSE UNLOOP EXIT
        THEN
    LOOP
    2DROP TRUE ;

: _DBP-2D?  ( addr -- n ok? )
    DUP C@ DUP [CHAR] 0 < OVER [CHAR] 9 > OR IF 2DROP 0 FALSE EXIT THEN
    [CHAR] 0 - 10 *
    SWAP 1+ C@ DUP [CHAR] 0 < OVER [CHAR] 9 > OR IF 2DROP 0 FALSE EXIT THEN
    [CHAR] 0 - + TRUE ;

: _DBP-PARSE-AT  ( addr len -- )
    DUP 2 < IF 2DROP EXIT THEN
    OVER C@ [CHAR] @ <> IF 2DROP EXIT THEN
    SWAP 1+ SWAP 1-
    2DUP S" morning" _DBP-CI-EQ? IF
        2DROP DBP-PREF-MORNING _DBPH-PREF ! EXIT
    THEN
    2DUP S" afternoon" _DBP-CI-EQ? IF
        2DROP DBP-PREF-AFTERNOON _DBPH-PREF ! EXIT
    THEN
    2DUP S" evening" _DBP-CI-EQ? IF
        2DROP DBP-PREF-EVENING _DBPH-PREF ! EXIT
    THEN
    \ @HH:MM deadline (5 chars)
    DUP 5 <> IF 2DROP EXIT THEN
    DROP
    DUP 2 + C@ [CHAR] : <> IF DROP EXIT THEN
    DUP _DBP-2D? 0= IF 2DROP EXIT THEN
    DUP 23 > IF 2DROP EXIT THEN
    SWAP 3 + _DBP-2D? 0= IF 2DROP EXIT THEN
    DUP 59 > IF 2DROP EXIT THEN
    SWAP 60 * + _DBPH-DUE ! ;

: _DBP-STOPWORD?  ( addr len -- flag )
    2DUP S" the" _DBP-CI-EQ? IF 2DROP TRUE EXIT THEN
    2DUP S" and" _DBP-CI-EQ? IF 2DROP TRUE EXIT THEN
    2DUP S" for" _DBP-CI-EQ? IF 2DROP TRUE EXIT THEN
    2DUP S" with" _DBP-CI-EQ? IF 2DROP TRUE EXIT THEN
    2DROP FALSE ;

: _DBP-FNV1A  ( addr len -- hash32 )
    0x811C9DC5 -ROT
    0 ?DO
        DUP I + C@ _DBP-ASCII-LOWER
        ROT XOR 0x01000193 * 0xFFFFFFFF AND SWAP
    LOOP
    DROP ;

: _DBP-TRY-TOPIC  ( addr len -- )
    _DBPH-TOPIC @ 0<> IF 2DROP EXIT THEN
    \ Strip trailing punctuation (comma, period, colon, semicolon)
    BEGIN
        DUP 0> IF 2DUP + 1- C@ _DBP-ALNUM? 0= ELSE FALSE THEN
    WHILE
        1-
    REPEAT
    DUP 3 < IF 2DROP EXIT THEN
    2DUP _DBP-STOPWORD? IF 2DROP EXIT THEN
    OVER C@ _DBP-ALPHA? 0= IF 2DROP EXIT THEN
    _DBP-FNV1A _DBPH-TOPIC ! ;

: DBP-PARSE-TASK-HINTS  ( text-a text-u -- dur-min pref due-min topic-hash )
    _DBPH-U ! _DBPH-A !
    30 _DBPH-DUR !
    DBP-PREF-ANY _DBPH-PREF !
    -1 _DBPH-DUE !
    0 _DBPH-TOPIC !
    0 _DBPH-POS !
    BEGIN
        _DBPH-POS @ _DBPH-U @ <
    WHILE
        \ Skip spaces
        BEGIN
            _DBPH-POS @ _DBPH-U @ < IF
                _DBPH-A @ _DBPH-POS @ + C@ BL <=
            ELSE FALSE THEN
        WHILE
            1 _DBPH-POS +!
        REPEAT
        _DBPH-POS @ _DBPH-U @ < IF
            _DBPH-A @ _DBPH-POS @ + _DBPH-TOK-A !
            0 _DBPH-TOK-U !
            BEGIN
                _DBPH-POS @ _DBPH-U @ < IF
                    _DBPH-A @ _DBPH-POS @ + C@ BL >
                ELSE FALSE THEN
            WHILE
                1 _DBPH-TOK-U +!
                1 _DBPH-POS +!
            REPEAT
            _DBPH-TOK-A @ C@ DUP [CHAR] [ = IF
                DROP _DBPH-TOK-A @ _DBPH-TOK-U @ _DBP-PARSE-BRACKET
            ELSE
                [CHAR] @ = IF
                    _DBPH-TOK-A @ _DBPH-TOK-U @ _DBP-PARSE-AT
                ELSE
                    _DBPH-TOK-A @ _DBPH-TOK-U @ _DBP-TRY-TOPIC
                THEN
            THEN
        THEN
    REPEAT
    _DBPH-DUR @ _DBPH-PREF @ _DBPH-DUE @ _DBPH-TOPIC @ ;

\ =====================================================================
\  Interval subtraction and candidate gap builder (synchronous scratch)
\ =====================================================================

64 CONSTANT _DBP-MAX-OCC
CREATE _DBP-OCC _DBP-MAX-OCC _DBP-IV-SIZE * ALLOT
VARIABLE _DBP-NOCC
VARIABLE _DBP-TOTAL-FREE

: _DBP-OCC-ADDR  ( idx -- addr )
    _DBP-IV-SIZE * _DBP-OCC + ;

: _DBP-OCC-ADD  ( start end -- )
    DBP-DAY-END MIN SWAP DBP-DAY-START MAX SWAP
    2DUP >= IF 2DROP EXIT THEN
    _DBP-NOCC @ _DBP-MAX-OCC >= IF 2DROP EXIT THEN
    _DBP-NOCC @ _DBP-OCC-ADDR
    TUCK _DBP-IV-END + !
    _DBP-IV-START + !
    1 _DBP-NOCC +! ;

VARIABLE _DBPS-S
VARIABLE _DBPS-E
VARIABLE _DBPS-J

: _DBP-OCC-SORT  ( -- )
    _DBP-NOCC @ 2 < IF EXIT THEN
    _DBP-NOCC @ 1 ?DO
        I _DBP-OCC-ADDR DUP _DBP-IV-START + @ _DBPS-S !
        _DBP-IV-END + @ _DBPS-E !
        I 1- _DBPS-J !
        BEGIN
            _DBPS-J @ 0< 0= IF
                _DBPS-J @ _DBP-OCC-ADDR _DBP-IV-START + @ _DBPS-S @ >
            ELSE FALSE THEN
        WHILE
            _DBPS-J @ _DBP-OCC-ADDR
            DUP _DBP-IV-START + @ _DBPS-J @ 1+ _DBP-OCC-ADDR _DBP-IV-START + !
            _DBP-IV-END + @ _DBPS-J @ 1+ _DBP-OCC-ADDR _DBP-IV-END + !
            -1 _DBPS-J +!
        REPEAT
        _DBPS-S @ _DBPS-J @ 1+ _DBP-OCC-ADDR _DBP-IV-START + !
        _DBPS-E @ _DBPS-J @ 1+ _DBP-OCC-ADDR _DBP-IV-END + !
    LOOP ;

VARIABLE _DBPG-P
VARIABLE _DBPG-ST
VARIABLE _DBPG-CUR
VARIABLE _DBPG-NG

: _DBP-COMPUTE-FREE  ( st-id planner -- n-gaps )
    _DBPG-P !
    _DBPG-P @ _DBP-STATE-ADDR _DBPG-ST !
    0 _DBP-NOCC !
    _DBPG-P @ _DBP-H-NBUSY + @ 0 ?DO
        I _DBPG-P @ _DBP-BUSY-ADDR
        DUP _DBP-IV-START + @ SWAP _DBP-IV-END + @ _DBP-OCC-ADD
    LOOP
    _DBPG-ST @ _DBP-ST-DEPTH + @ 0 ?DO
        I _DBPG-ST @ _DBP-STATE-START@
        DUP 0< 0= IF
            DUP I _DBPG-P @ _DBP-TASK-ADDR _DBP-TK-DUR + @ +
            _DBP-OCC-ADD
        ELSE
            DROP
        THEN
    LOOP
    _DBP-OCC-SORT
    DBP-DAY-START _DBPG-CUR !
    0 _DBPG-NG !
    0 _DBP-TOTAL-FREE !
    _DBP-NOCC @ 0 ?DO
        I _DBP-OCC-ADDR DUP _DBP-IV-START + @ SWAP _DBP-IV-END + @
        OVER _DBPG-CUR @ > IF
            _DBPG-NG @ _DBP-MAX-GAPS < IF
                _DBPG-CUR @ _DBPG-NG @ _DBPG-P @ _DBP-GAP-ADDR _DBP-IV-START + !
                OVER _DBPG-NG @ _DBPG-P @ _DBP-GAP-ADDR _DBP-IV-END + !
                OVER _DBPG-CUR @ - _DBP-TOTAL-FREE +!
                1 _DBPG-NG +!
            THEN
        THEN
        NIP _DBPG-CUR @ MAX _DBPG-CUR !
    LOOP
    _DBPG-CUR @ DBP-DAY-END < IF
        _DBPG-NG @ _DBP-MAX-GAPS < IF
            _DBPG-CUR @ _DBPG-NG @ _DBPG-P @ _DBP-GAP-ADDR _DBP-IV-START + !
            DBP-DAY-END _DBPG-NG @ _DBPG-P @ _DBP-GAP-ADDR _DBP-IV-END + !
            DBP-DAY-END _DBPG-CUR @ - _DBP-TOTAL-FREE +!
            1 _DBPG-NG +!
        THEN
    THEN
    _DBPG-NG @ DUP _DBPG-P @ _DBP-H-NGAPS + ! ;

\ =====================================================================
\  State allocation & SSEARCH-BEAM callbacks
\ =====================================================================

VARIABLE _DBPE-P
VARIABLE _DBPE-PARENT
VARIABLE _DBPE-CHBUF
VARIABLE _DBPE-MAXCH
VARIABLE _DBPE-DEPTH
VARIABLE _DBPE-DUR
VARIABLE _DBPE-NCAND
CREATE _DBPE-CANDS _DBP-MAX-CHILDREN CELLS ALLOT

: _DBP-CAND-ADD  ( start -- )
    _DBPE-NCAND @ _DBPE-MAXCH @ >= IF DROP EXIT THEN
    _DBPE-NCAND @ 0 ?DO
        _DBPE-CANDS I CELLS + @ OVER = IF DROP UNLOOP EXIT THEN
    LOOP
    _DBPE-CANDS _DBPE-NCAND @ CELLS + !
    1 _DBPE-NCAND +! ;

: _DBP-REM-DUR-SUM  ( from-depth planner -- sum )
    0 -ROT
    DUP _DBP-H-NTASKS + @ ROT ?DO
        I OVER _DBP-TASK-ADDR _DBP-TK-DUR + @ ROT + SWAP
    LOOP
    DROP ;

: _DBP-CLONE-CHILD  ( start parent-id planner -- child-id | -1 )
    DUP _DBP-H-NSTATES + @ _DBP-MAX-STATES >= IF
        DROP 2DROP -1 EXIT
    THEN
    DUP _DBP-H-NSTATES + @ DUP 1+ 2 PICK _DBP-H-NSTATES + !
    \ Stack: ( start parent-id planner child-id )
    DUP 2 PICK _DBP-STATE-ADDR >R
    ROT 2 PICK _DBP-STATE-ADDR R@ _DBP-ST-SIZE MOVE
    R@ _DBP-ST-DEPTH + @
    DUP 1+ R@ _DBP-ST-DEPTH + !
    \ Stack: ( start planner child-id old-depth ) R: child-addr
    3 ROLL SWAP R> _DBP-STATE-START!
    NIP ;

: _DBP-EXPAND  ( state child-buf max-children ctx -- n-children )
    _DBPE-P ! _DBPE-MAXCH ! _DBPE-CHBUF ! _DBPE-PARENT !
    _DBPE-PARENT @ _DBPE-P @ _DBP-STATE-ADDR _DBP-ST-DEPTH + @ _DBPE-DEPTH !
    _DBPE-DEPTH @ _DBPE-P @ _DBP-H-NTASKS + @ >= IF 0 EXIT THEN
    _DBPE-DEPTH @ _DBPE-P @ _DBP-TASK-ADDR _DBP-TK-DUR + @ _DBPE-DUR !
    0 _DBPE-NCAND !
    _DBPE-PARENT @ _DBPE-P @ _DBP-COMPUTE-FREE
    0 ?DO
        I _DBPE-P @ _DBP-GAP-ADDR
        DUP _DBP-IV-START + @ SWAP _DBP-IV-END + @
        \ Stack: ( gap-a gap-b )
        OVER _DBPE-DUR @ + OVER <= IF
            OVER _DBP-CAND-ADD
        THEN
        OVER 720 < IF
            720 _DBPE-DUR @ + OVER <= IF
                720 _DBP-CAND-ADD
            THEN
        THEN
        OVER 1020 < IF
            1020 _DBPE-DUR @ + OVER <= IF
                1020 _DBP-CAND-ADD
            THEN
        THEN
        2DROP
    LOOP
    \ Always allow leaving unplaced if no slot fits or remaining tasks exceed free time
    _DBPE-NCAND @ 0=
    _DBP-TOTAL-FREE @ _DBPE-DEPTH @ _DBPE-P @ _DBP-REM-DUR-SUM < OR IF
        -1 _DBP-CAND-ADD
    THEN
    0 _DBPE-NCAND @ 0 ?DO
        _DBPE-CANDS I CELLS + @
        _DBPE-PARENT @ _DBPE-P @ _DBP-CLONE-CHILD
        DUP 0< IF
            DROP UNLOOP EXIT
        THEN
        OVER CELLS _DBPE-CHBUF @ + !
        1+
    LOOP ;

\ =====================================================================
\  6-Feature Extraction (0..16 per feature, 64-byte tile row)
\ =====================================================================
\  Sorted placed-task scratch: 16 entries x 24 bytes [start, end, topic]

CREATE _DBPF-SORTED DBP-MAX-TASKS 24 * ALLOT
VARIABLE _DBPF-P
VARIABLE _DBPF-ST
VARIABLE _DBPF-ROW
VARIABLE _DBPF-NT
VARIABLE _DBPF-DEP
VARIABLE _DBPF-PLACED
VARIABLE _DBPF-ONTIME
VARIABLE _DBPF-PREFPTS
VARIABLE _DBPF-EARL
VARIABLE _DBPF-DURSUM
VARIABLE _DBPF-MAXADJ
VARIABLE _DBPF-ADJ
VARIABLE _DBPF-S
VARIABLE _DBPF-E
VARIABLE _DBPF-T
VARIABLE _DBPF-J
VARIABLE _DBPF-SPAN-S
VARIABLE _DBPF-SPAN-E
VARIABLE _DBPF-BOVL

: _DBPF-SADDR  ( idx -- addr )
    24 * _DBPF-SORTED + ;

: _DBPF-SORT-PLACED  ( -- )
    _DBPF-PLACED @ 2 < IF EXIT THEN
    _DBPF-PLACED @ 1 ?DO
        I _DBPF-SADDR DUP @ _DBPF-S ! DUP 8 + @ _DBPF-E ! 16 + @ _DBPF-T !
        I 1- _DBPF-J !
        BEGIN
            _DBPF-J @ 0< 0= IF
                _DBPF-J @ _DBPF-SADDR @ _DBPF-S @ >
            ELSE FALSE THEN
        WHILE
            _DBPF-J @ _DBPF-SADDR _DBPF-J @ 1+ _DBPF-SADDR 24 MOVE
            -1 _DBPF-J +!
        REPEAT
        _DBPF-J @ 1+ _DBPF-SADDR
        _DBPF-S @ OVER !
        _DBPF-E @ OVER 8 + !
        _DBPF-T @ SWAP 16 + !
    LOOP ;

: _DBPF-BUSY-OVERLAP  ( span-s span-e -- mins )
    _DBPF-SPAN-E ! _DBPF-SPAN-S !
    0 _DBPF-BOVL !
    _DBPF-P @ _DBP-H-NBUSY + @ 0 ?DO
        I _DBPF-P @ _DBP-BUSY-ADDR
        DUP _DBP-IV-START + @ _DBPF-SPAN-S @ MAX
        SWAP _DBP-IV-END + @ _DBPF-SPAN-E @ MIN
        SWAP - 0 MAX _DBPF-BOVL +!
    LOOP
    _DBPF-BOVL @ ;

: _DBPF-COUNT-MAX-ADJ  ( -- n )
    0 _DBPF-MAXADJ !
    _DBPF-NT @ 0 ?DO
        I _DBPF-P @ _DBP-TASK-ADDR _DBP-TK-TOPIC + @
        DUP 0<> IF
            I 0 ?DO
                I _DBPF-P @ _DBP-TASK-ADDR _DBP-TK-TOPIC + @
                OVER = IF
                    1 _DBPF-MAXADJ +! LEAVE
                THEN
            LOOP
        THEN
        DROP
    LOOP
    _DBPF-MAXADJ @ ;

: _DBP-FEATURES  ( state row-addr ctx -- )
    _DBPF-P ! _DBPF-ROW !
    _DBPF-P @ _DBP-STATE-ADDR _DBPF-ST !
    _DBPF-ROW @ 64 0 FILL
    _DBPF-P @ _DBP-H-NTASKS + @ _DBPF-NT !
    _DBPF-NT @ 1 < IF EXIT THEN
    _DBPF-ST @ _DBP-ST-DEPTH + @ _DBPF-DEP !
    0 _DBPF-PLACED !
    0 _DBPF-ONTIME !
    0 _DBPF-PREFPTS !
    0 _DBPF-EARL !
    0 _DBPF-DURSUM !

    _DBPF-DEP @ 0 ?DO
        I _DBPF-ST @ _DBP-STATE-START@
        DUP 0< 0= IF
            I _DBPF-P @ _DBP-TASK-ADDR >R
            \ Append to sorted scratch
            DUP _DBPF-PLACED @ _DBPF-SADDR !
            DUP R@ _DBP-TK-DUR + @ + _DBPF-PLACED @ _DBPF-SADDR 8 + !
            R@ _DBP-TK-TOPIC + @ _DBPF-PLACED @ _DBPF-SADDR 16 + !
            1 _DBPF-PLACED +!
            R@ _DBP-TK-DUR + @ _DBPF-DURSUM +!
            \ On-time check (due >= start + dur)
            R@ _DBP-TK-DUE + @ DUP 0< IF
                DROP 1 _DBPF-ONTIME +!
            ELSE
                OVER R@ _DBP-TK-DUR + @ + >= IF 1 _DBPF-ONTIME +! THEN
            THEN
            \ Time-of-day preference check
            R@ _DBP-TK-PREF + @ CASE
                DBP-PREF-ANY OF 1 _DBPF-PREFPTS +! ENDOF
                DBP-PREF-MORNING OF
                    DUP 720 < IF 2 _DBPF-PREFPTS +! THEN
                ENDOF
                DBP-PREF-AFTERNOON OF
                    DUP 720 >= OVER 1020 < AND IF 2 _DBPF-PREFPTS +! THEN
                ENDOF
                DBP-PREF-EVENING OF
                    DUP 1020 >= IF 2 _DBPF-PREFPTS +! THEN
                ENDOF
            ENDCASE
            \ Earliness accumulation
            DBP-DAY-END SWAP - 0 MAX _DBPF-EARL +!
            R> DROP
        ELSE
            DROP
        THEN
    LOOP

    \ Feature 0: Placed (0..16)
    _DBPF-PLACED @ 16 * _DBPF-NT @ / 16 MIN _DBPF-ROW @ 0 + C!

    \ Feature 1: On time (0..16)
    _DBPF-ONTIME @ 16 * _DBPF-NT @ / 16 MIN _DBPF-ROW @ 1 + C!

    \ Feature 2: Time pref (0..16)
    _DBPF-PREFPTS @ 8 * _DBPF-NT @ / 16 MIN _DBPF-ROW @ 2 + C!

    \ Sort placed tasks by start time for Compact & Continuity
    _DBPF-SORT-PLACED

    \ Feature 3: Compact (0..16)
    _DBPF-PLACED @ 0= IF
        0
    ELSE
        _DBPF-PLACED @ 1 = IF
            16
        ELSE
            _DBPF-PLACED @ 1- _DBPF-SADDR 8 + @
            0 _DBPF-SADDR @ -
            _DBPF-DURSUM @ -
            0 _DBPF-SADDR @ _DBPF-PLACED @ 1- _DBPF-SADDR 8 + @
            _DBPF-BUSY-OVERLAP -
            0 MAX
            16 * 360 / 16 MIN 16 SWAP -
        THEN
    THEN
    _DBPF-ROW @ 3 + C!

    \ Feature 4: Subject continuity (0..16)
    _DBPF-COUNT-MAX-ADJ DUP 0= IF
        DROP 8
    ELSE
        0 _DBPF-ADJ !
        _DBPF-PLACED @ 1 > IF
            _DBPF-PLACED @ 1- 0 ?DO
                I _DBPF-SADDR 16 + @ DUP 0<> IF
                    I 1+ _DBPF-SADDR 16 + @ = IF
                        1 _DBPF-ADJ +!
                    THEN
                ELSE
                    DROP
                THEN
            LOOP
        THEN
        _DBPF-ADJ @ 16 * SWAP / 16 MIN
    THEN
    _DBPF-ROW @ 4 + C!

    \ Feature 5: Early start (0..16)
    _DBPF-EARL @ 16 * _DBPF-NT @ 720 * / 16 MIN _DBPF-ROW @ 5 + C! ;

: _DBP-GOAL?  ( state ctx -- flag )
    TUCK _DBP-STATE-ADDR _DBP-ST-DEPTH + @
    SWAP _DBP-H-NTASKS + @ = ;

\ =====================================================================
\  Lifecycle: DBP-MEASURE, DBP-INIT, DBP-CLOSE, DBP-RESET-DAY
\ =====================================================================

: DBP-MEASURE  ( -- bytes )
    64
    _DBP-HDR-SIZE +
    64 3 * +                          \ weights, best-feat, alt-feat
    4096 256 + +                      \ batch-in (64x64) + batch-out (256)
    DBP-MAX-BUSY _DBP-IV-SIZE * +
    _DBP-MAX-GAPS _DBP-IV-SIZE * +
    DBP-MAX-TASKS _DBP-TK-SIZE * +
    DBP-MAX-TASKS _DBP-SL-SIZE * 2 * +
    DBP-MAX-TASKS _DBP-UP-SIZE * 2 * +
    _DBP-MAX-BATCH 8 * +
    64 +
    _DBP-MAX-STATES _DBP-ST-SIZE * +
    64 +
    _DBP-MAX-STATES _DBP-MAX-CHILDREN _DBP-MAX-BATCH 64 SSEARCH-WS-BYTES + ;

VARIABLE _DBPI-BUF
VARIABLE _DBPI-LEN
VARIABLE _DBPI-OID
VARIABLE _DBPI-OGEN
VARIABLE _DBPI-P
VARIABLE _DBPI-CUR
VARIABLE _DBPI-WSLEN

: DBP-INIT  ( buf bytes owner-id owner-gen -- planner status )
    _DBPI-OGEN ! _DBPI-OID ! _DBPI-LEN ! _DBPI-BUF !
    _DBPI-BUF @ 0= IF 0 DBP-S-INVALID EXIT THEN
    _DBPI-OID @ 1 < _DBPI-OGEN @ 1 < OR IF 0 DBP-S-INVALID EXIT THEN
    DBP-MEASURE _DBPI-LEN @ U> IF 0 DBP-S-CAPACITY EXIT THEN
    _DBPI-BUF @ _DBPI-LEN @ MSPAN-NONWRAPPING? 0= IF 0 DBP-S-INVALID EXIT THEN

    _DBPI-BUF @ _DBP-ALIGN64 _DBPI-P !
    _DBPI-P @ _DBP-HDR-SIZE 0 FILL
    _DBP-MAGIC  _DBPI-P @ _DBP-H-MAGIC + !
    _DBPI-OID @ _DBPI-P @ _DBP-H-OID + !
    _DBPI-OGEN @ _DBPI-P @ _DBP-H-OGEN + !

    _DBPI-P @ _DBP-HDR-SIZE + _DBPI-CUR !
    _DBPI-CUR @ _DBPI-P @ _DBP-H-WEIGHTS + !    64 _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-BEST-FEAT + !  64 _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-ALT-FEAT + !   64 _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-BIN + !      4096 _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-BOUT + !      256 _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-BUSY + !
    DBP-MAX-BUSY _DBP-IV-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-GAPS + !
    _DBP-MAX-GAPS _DBP-IV-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-TASKS + !
    DBP-MAX-TASKS _DBP-TK-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-SLOTS + !
    DBP-MAX-TASKS _DBP-SL-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-UNPL + !
    DBP-MAX-TASKS _DBP-UP-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-ALTSLOTS + !
    DBP-MAX-TASKS _DBP-SL-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-ALTUNPL + !
    DBP-MAX-TASKS _DBP-UP-SIZE * _DBPI-CUR +!
    _DBPI-CUR @ _DBPI-P @ _DBP-H-ALTCANDS + !
    _DBP-MAX-BATCH 8 * _DBPI-CUR +!
    _DBPI-CUR @ _DBP-ALIGN64 DUP _DBPI-P @ _DBP-H-STATES + !
    _DBP-MAX-STATES _DBP-ST-SIZE * + _DBP-ALIGN64 _DBPI-CUR !

    _DBPI-BUF @ _DBPI-LEN @ + _DBPI-CUR @ - _DBPI-WSLEN !
    _DBPI-CUR @ _DBPI-WSLEN @
    _DBP-MAX-STATES _DBP-MAX-CHILDREN _DBP-MAX-BATCH 64
    SSEARCH-WS-INIT
    SSEARCH-S-OK <> IF
        DROP 0 _DBPI-P @ _DBP-H-MAGIC + ! 0 DBP-S-FAILED EXIT
    THEN
    _DBPI-P @ _DBP-H-WS + !

    _DBPI-P @ DBP-RESET-WEIGHTS
    _DBPI-P @ _DBP-H-WEIGHTS + @ 1 0 SSEARCH-MODE-S8
    _DBPI-P @ _DBP-H-LIN + SSEARCH-LINEAR-INIT
    SSEARCH-S-OK <> IF
        0 _DBPI-P @ _DBP-H-MAGIC + ! 0 DBP-S-FAILED EXIT
    THEN

    \ Register SSEARCH-KERNEL-LINEAR through chiplet-bridge tile scorer registry
    ['] SSEARCH-KERNEL-LINEAR
    _DBPI-P @ _DBP-H-LIN +
    DUP SSEARCH-LINEAR-FLAGS
    _DBPI-OID @ _DBPI-OGEN @
    CHIPLET-SCORER-REGISTER
    CHIPLET-OK = IF
        DUP _DBPI-P @ _DBP-H-KID + !
        _DBPI-P @ _DBP-H-LIN + SSEARCH-LINEAR-FLAGS
        _DBPI-P @ _DBP-H-SCR + SSEARCH-SCORER-FROM-KID
    ELSE
        DROP
        0 _DBPI-P @ _DBP-H-KID + !
        ['] SSEARCH-KERNEL-LINEAR
        _DBPI-P @ _DBP-H-LIN +
        DUP SSEARCH-LINEAR-FLAGS
        _DBPI-P @ _DBP-H-SCR + SSEARCH-SCORER-FROM-XT
    THEN
    SSEARCH-S-OK <> IF
        _DBPI-P @ _DBP-H-KID + @ ?DUP IF
            _DBPI-OID @ _DBPI-OGEN @ CHIPLET-SCORER-UNREGISTER DROP
        THEN
        0 _DBPI-P @ _DBP-H-MAGIC + ! 0 DBP-S-FAILED EXIT
    THEN

    _DBPI-P @ _DBP-H-PROB + SSEARCH-PROBLEM-INIT
    ['] _DBP-EXPAND   _DBPI-P @ _DBP-H-PROB + SSEARCH-PROBLEM.EXPAND!
    ['] _DBP-FEATURES _DBPI-P @ _DBP-H-PROB + SSEARCH-PROBLEM.FEATURES!
    ['] _DBP-GOAL?    _DBPI-P @ _DBP-H-PROB + SSEARCH-PROBLEM.GOAL!
    _DBPI-P @         _DBPI-P @ _DBP-H-PROB + SSEARCH-PROBLEM.CTX!

    _DBPI-P @ DBP-S-OK ;

: DBP-CLOSE  ( planner -- )
    DUP _DBP-VALID? 0= IF DROP EXIT THEN
    DUP _DBP-H-KID + @ ?DUP IF
        OVER _DBP-H-OID + @
        2 PICK _DBP-H-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
    THEN
    0 OVER _DBP-H-KID + !
    0 SWAP _DBP-H-MAGIC + ! ;

: DBP-RESET-DAY  ( planner -- )
    DUP _DBP-VALID? 0= IF DROP EXIT THEN
    0 OVER _DBP-H-NBUSY + !
    0 OVER _DBP-H-NTASKS + !
    0 OVER _DBP-H-NGAPS + !
    0 OVER _DBP-H-NSTATES + !
    FALSE OVER _DBP-H-BEST-OK + !
    0 OVER _DBP-H-BEST-SCR + !
    FALSE OVER _DBP-H-ALT-OK + !
    0 OVER _DBP-H-ALT-SCR + !
    0 OVER _DBP-H-NSLOTS + !
    0 OVER _DBP-H-NUNPL + !
    0 OVER _DBP-H-NALTSLOTS + !
    0 OVER _DBP-H-NALTUNPL + !
    0 OVER _DBP-H-EXP + !
    0 OVER _DBP-H-GEN + !
    0 SWAP _DBP-H-BATCHES + ! ;

\ =====================================================================
\  Day inputs: DBP-ADD-BUSY, DBP-ADD-TASK
\ =====================================================================

: DBP-ADD-BUSY  ( start-min dur-min planner -- ok? )
    DUP _DBP-VALID? 0= IF DROP 2DROP FALSE EXIT THEN
    OVER 1 < IF DROP 2DROP FALSE EXIT THEN
    DUP _DBP-H-NBUSY + @ DBP-MAX-BUSY >= IF DROP 2DROP FALSE EXIT THEN
    >R
    OVER + DBP-DAY-END MIN
    SWAP DBP-DAY-START MAX SWAP
    2DUP >= IF 2DROP R> DROP TRUE EXIT THEN
    R@ _DBP-H-NBUSY + @ R@ _DBP-BUSY-ADDR
    TUCK _DBP-IV-END + !
    _DBP-IV-START + !
    1 R> _DBP-H-NBUSY + +!
    TRUE ;

VARIABLE _DBPT-P
VARIABLE _DBPT-EIDX

: DBP-ADD-TASK  ( entry-idx text-a text-u planner -- ok? )
    DUP _DBP-VALID? 0= IF DROP 2DROP DROP FALSE EXIT THEN
    DUP _DBP-H-NTASKS + @ DBP-MAX-TASKS >= IF DROP 2DROP DROP FALSE EXIT THEN
    _DBPT-P !
    ROT _DBPT-EIDX !
    DBP-PARSE-TASK-HINTS
    \ Stack: ( dur pref due topic )
    _DBPT-P @ _DBP-H-NTASKS + @ _DBPT-P @ _DBP-TASK-ADDR >R
    R@ _DBP-TK-TOPIC + !
    R@ _DBP-TK-DUE   + !
    R@ _DBP-TK-PREF  + !
    R@ _DBP-TK-DUR   + !
    _DBPT-EIDX @ R> _DBP-TK-EIDX + !
    1 _DBPT-P @ _DBP-H-NTASKS + +!
    TRUE ;

\ =====================================================================
\  Extracting sorted slots & unplaced tasks from a complete state
\ =====================================================================

VARIABLE _DBPX-P
VARIABLE _DBPX-ST
VARIABLE _DBPX-SLBASE
VARIABLE _DBPX-UPBASE
VARIABLE _DBPX-NSL
VARIABLE _DBPX-NUP
VARIABLE _DBPX-KE
VARIABLE _DBPX-KS
VARIABLE _DBPX-KD
VARIABLE _DBPX-J

: _DBP-SORT-SLOTS  ( n base -- )
    OVER 2 < IF 2DROP EXIT THEN
    SWAP 1 ?DO
        I OVER _DBP-SLOT-ADDR
        DUP _DBP-SL-EIDX + @ _DBPX-KE !
        DUP _DBP-SL-START + @ _DBPX-KS !
        _DBP-SL-DUR + @ _DBPX-KD !
        I 1- _DBPX-J !
        BEGIN
            _DBPX-J @ 0< 0= IF
                _DBPX-J @ OVER _DBP-SLOT-ADDR _DBP-SL-START + @ _DBPX-KS @ >
            ELSE FALSE THEN
        WHILE
            _DBPX-J @ OVER _DBP-SLOT-ADDR
            _DBPX-J @ 1+ 2 PICK _DBP-SLOT-ADDR
            _DBP-SL-SIZE MOVE
            -1 _DBPX-J +!
        REPEAT
        _DBPX-J @ 1+ OVER _DBP-SLOT-ADDR
        _DBPX-KE @ OVER _DBP-SL-EIDX + !
        _DBPX-KS @ OVER _DBP-SL-START + !
        _DBPX-KD @ SWAP _DBP-SL-DUR + !
    LOOP
    DROP ;

: _DBP-EXTRACT-STATE  ( st-id slots-base unpl-base planner -- n-slots n-unpl )
    _DBPX-P ! _DBPX-UPBASE ! _DBPX-SLBASE !
    _DBPX-P @ _DBP-STATE-ADDR _DBPX-ST !
    0 _DBPX-NSL ! 0 _DBPX-NUP !
    _DBPX-P @ _DBP-H-NTASKS + @ 0 ?DO
        I _DBPX-ST @ _DBP-STATE-START@
        I _DBPX-P @ _DBP-TASK-ADDR >R
        DUP 0< IF
            DROP
            _DBPX-NUP @ _DBPX-UPBASE @ _DBP-UNPL-ADDR
            R@ _DBP-TK-EIDX + @ OVER _DBP-UP-EIDX + !
            R@ _DBP-TK-DUR + @ SWAP _DBP-UP-DUR + !
            1 _DBPX-NUP +!
        ELSE
            _DBPX-NSL @ _DBPX-SLBASE @ _DBP-SLOT-ADDR
            R@ _DBP-TK-EIDX + @ OVER _DBP-SL-EIDX + !
            TUCK _DBP-SL-START + !
            R@ _DBP-TK-DUR + @ SWAP _DBP-SL-DUR + !
            1 _DBPX-NSL +!
        THEN
        R> DROP
    LOOP
    _DBPX-NSL @ _DBPX-SLBASE @ _DBP-SORT-SLOTS
    _DBPX-NSL @ _DBPX-NUP @ ;

: _DBP-STATES-SAME?  ( st1 st2 planner -- flag )
    >R
    R@ _DBP-STATE-ADDR SWAP R@ _DBP-STATE-ADDR
    R> _DBP-H-NTASKS + @ 0 ?DO
        I 2 PICK _DBP-STATE-START@
        I 2 PICK _DBP-STATE-START@ <> IF
            2DROP FALSE UNLOOP EXIT
        THEN
    LOOP
    2DROP TRUE ;

\ =====================================================================
\  Planning: DBP-PLAN (SSEARCH-BEAM + runner-up extraction)
\ =====================================================================

VARIABLE _DBPL-P
VARIABLE _DBPL-BEST
VARIABLE _DBPL-NCAND
VARIABLE _DBPL-ALT
VARIABLE _DBPL-ALTSCR

: _DBP-FIND-ALT  ( best-st planner -- )
    _DBPL-P ! _DBPL-BEST !
    FALSE _DBPL-P @ _DBP-H-ALT-OK + !
    0 _DBPL-NCAND !
    _DBPL-P @ _DBP-H-NSTATES + @ 0 ?DO
        _DBPL-NCAND @ _DBP-MAX-BATCH >= IF LEAVE THEN
        I _DBPL-P @ _DBP-STATE-ADDR _DBP-ST-DEPTH + @
        _DBPL-P @ _DBP-H-NTASKS + @ = IF
            I _DBPL-BEST @ _DBPL-P @ _DBP-STATES-SAME? 0= IF
                I _DBPL-P @ _DBP-H-ALTCANDS + @ _DBPL-NCAND @ CELLS + !
                I _DBPL-P @ _DBP-H-BIN + @ _DBPL-NCAND @ 64 * +
                _DBPL-P @ _DBP-FEATURES
                1 _DBPL-NCAND +!
            THEN
        THEN
    LOOP
    _DBPL-NCAND @ 0= IF EXIT THEN
    _DBPL-P @ _DBP-H-BIN + @
    _DBPL-NCAND @
    _DBPL-P @ _DBP-H-BOUT + @
    _DBPL-P @ _DBP-H-SCR +
    SSEARCH-SCORE-BATCH
    NIP SSEARCH-S-OK <> IF EXIT THEN

    -1 _DBPL-ALT !
    0 _DBPL-ALTSCR !
    _DBPL-NCAND @ 0 ?DO
        _DBPL-P @ _DBP-H-BOUT + @ I SSEARCH-SCORE@
        _DBPL-ALT @ 0< OVER _DBPL-ALTSCR @ > OR IF
            _DBPL-ALTSCR !
            _DBPL-P @ _DBP-H-ALTCANDS + @ I CELLS + @ _DBPL-ALT !
        ELSE
            DROP
        THEN
    LOOP
    _DBPL-ALT @ 0< IF EXIT THEN

    TRUE _DBPL-P @ _DBP-H-ALT-OK + !
    _DBPL-ALTSCR @ _DBPL-P @ _DBP-H-ALT-SCR + !
    _DBPL-ALT @ _DBPL-P @ _DBP-H-ALT-FEAT + @ _DBPL-P @ _DBP-FEATURES
    _DBPL-ALT @
    _DBPL-P @ _DBP-H-ALTSLOTS + @
    _DBPL-P @ _DBP-H-ALTUNPL + @
    _DBPL-P @ _DBP-EXTRACT-STATE
    _DBPL-P @ _DBP-H-NALTUNPL + !
    _DBPL-P @ _DBP-H-NALTSLOTS + ! ;

: DBP-PLAN  ( planner -- status )
    DUP _DBP-VALID? 0= IF DROP DBP-S-INVALID EXIT THEN
    _DBPL-P !
    FALSE _DBPL-P @ _DBP-H-BEST-OK + !
    FALSE _DBPL-P @ _DBP-H-ALT-OK + !
    0 _DBPL-P @ _DBP-H-NSLOTS + !
    0 _DBPL-P @ _DBP-H-NUNPL + !
    0 _DBPL-P @ _DBP-H-NALTSLOTS + !
    0 _DBPL-P @ _DBP-H-NALTUNPL + !
    0 _DBPL-P @ _DBP-H-EXP + !
    0 _DBPL-P @ _DBP-H-GEN + !
    0 _DBPL-P @ _DBP-H-BATCHES + !

    \ 0 tasks: trivial empty schedule
    _DBPL-P @ _DBP-H-NTASKS + @ 0= IF
        TRUE _DBPL-P @ _DBP-H-BEST-OK + !
        0 _DBPL-P @ _DBP-H-BEST-SCR + !
        DBP-S-OK EXIT
    THEN

    \ Initialize root state 0 (depth = 0, all starts = -1)
    1 _DBPL-P @ _DBP-H-NSTATES + !
    0 _DBPL-P @ _DBP-STATE-ADDR
    DUP _DBP-ST-SIZE 0xFF FILL
    0 SWAP _DBP-ST-DEPTH + !

    \ Configure beam search budget
    _DBP-MAX-EXP
    _DBPL-P @ _DBP-H-NTASKS + @
    _DBP-BEAM-WIDTH
    _DBP-MAX-BATCH
    _DBPL-P @ _DBP-H-BUD + SSEARCH-BUDGET-INIT

    \ Run SSEARCH-BEAM
    0
    _DBPL-P @ _DBP-H-PROB +
    _DBPL-P @ _DBP-H-SCR +
    _DBPL-P @ _DBP-H-BUD +
    _DBPL-P @ _DBP-H-WS + @
    _DBPL-P @ _DBP-H-RES +
    SSEARCH-BEAM
    DUP SSEARCH-S-GOAL <> OVER SSEARCH-S-OK <> AND IF
        DROP DBP-S-FAILED EXIT
    THEN
    DROP

    _DBPL-P @ _DBP-H-RES +
    DUP SSEARCH-RES.EXPANSIONS@ _DBPL-P @ _DBP-H-EXP + !
    DUP SSEARCH-RES.GENERATED@  _DBPL-P @ _DBP-H-GEN + !
    DUP SSEARCH-RES.BATCHES@    _DBPL-P @ _DBP-H-BATCHES + !
    DUP SSEARCH-RES.SCORE@      _DBPL-P @ _DBP-H-BEST-SCR + !
    SSEARCH-RES.STATE@ _DBPL-BEST !

    TRUE _DBPL-P @ _DBP-H-BEST-OK + !
    _DBPL-BEST @ _DBPL-P @ _DBP-H-BEST-FEAT + @ _DBPL-P @ _DBP-FEATURES
    _DBPL-BEST @
    _DBPL-P @ _DBP-H-SLOTS + @
    _DBPL-P @ _DBP-H-UNPL + @
    _DBPL-P @ _DBP-EXTRACT-STATE
    _DBPL-P @ _DBP-H-NUNPL + !
    _DBPL-P @ _DBP-H-NSLOTS + !

    _DBPL-BEST @ _DBPL-P @ _DBP-FIND-ALT
    DBP-S-OK ;

\ =====================================================================
\  Plan inspection, swapping, and preference feedback learning
\ =====================================================================

: DBP-SLOT-COUNT  ( planner -- n )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-NSLOTS + @ ;

: DBP-SLOT@  ( idx planner -- entry-idx start-min dur-min ok? )
    DUP _DBP-VALID? 0= IF 2DROP 0 0 0 FALSE EXIT THEN
    OVER DUP 0< SWAP 2 PICK _DBP-H-NSLOTS + @ >= OR IF
        2DROP 0 0 0 FALSE EXIT
    THEN
    _DBP-H-SLOTS + @ _DBP-SLOT-ADDR
    DUP _DBP-SL-EIDX + @
    OVER _DBP-SL-START + @
    ROT _DBP-SL-DUR + @
    TRUE ;

: DBP-UNPLACED-COUNT  ( planner -- n )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-NUNPL + @ ;

: DBP-UNPLACED@  ( idx planner -- entry-idx dur-min ok? )
    DUP _DBP-VALID? 0= IF 2DROP 0 0 FALSE EXIT THEN
    OVER DUP 0< SWAP 2 PICK _DBP-H-NUNPL + @ >= OR IF
        2DROP 0 0 FALSE EXIT
    THEN
    _DBP-H-UNPL + @ _DBP-UNPL-ADDR
    DUP _DBP-UP-EIDX + @ SWAP _DBP-UP-DUR + @ TRUE ;

: DBP-SCORE@  ( planner -- score )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-BEST-SCR + @ ;

: DBP-ALT-AVAILABLE?  ( planner -- flag )
    DUP _DBP-VALID? 0= IF DROP FALSE EXIT THEN
    _DBP-H-ALT-OK + @ ;

: DBP-ALT-SCORE@  ( planner -- score )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-ALT-SCR + @ ;

: DBP-EXPANSIONS@  ( planner -- n )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-EXP + @ ;

: DBP-GENERATED@  ( planner -- n )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-GEN + @ ;

: DBP-SCORER-KID@  ( planner -- kid )
    DUP _DBP-VALID? 0= IF DROP 0 EXIT THEN
    _DBP-H-KID + @ ;

: _DBP-SWAP-CELLS  ( addr1 addr2 -- )
    2DUP @ >R @ SWAP ! R> SWAP ! ;

: DBP-SWAP-ALT  ( planner -- ok? )
    DUP _DBP-VALID? 0= IF DROP FALSE EXIT THEN
    DUP _DBP-H-ALT-OK + @ 0= IF DROP FALSE EXIT THEN
    DUP _DBP-H-BEST-SCR + OVER _DBP-H-ALT-SCR + _DBP-SWAP-CELLS
    DUP _DBP-H-NSLOTS + OVER _DBP-H-NALTSLOTS + _DBP-SWAP-CELLS
    DUP _DBP-H-NUNPL + OVER _DBP-H-NALTUNPL + _DBP-SWAP-CELLS
    DUP _DBP-H-SLOTS + OVER _DBP-H-ALTSLOTS + _DBP-SWAP-CELLS
    DUP _DBP-H-UNPL + OVER _DBP-H-ALTUNPL + _DBP-SWAP-CELLS
    DUP _DBP-H-BEST-FEAT + SWAP _DBP-H-ALT-FEAT + _DBP-SWAP-CELLS
    TRUE ;

: DBP-FEEDBACK  ( prefer-alt? planner -- updated? )
    DUP _DBP-VALID? 0= IF 2DROP FALSE EXIT THEN
    DUP _DBP-H-BEST-OK + @ 0= OVER _DBP-H-ALT-OK + @ 0= OR IF
        2DROP FALSE EXIT
    THEN
    SWAP IF
        DUP _DBP-H-ALT-FEAT + @
        OVER _DBP-H-BEST-FEAT + @
    ELSE
        DUP _DBP-H-BEST-FEAT + @
        OVER _DBP-H-ALT-FEAT + @
    THEN
    1 _DBP-MARGIN 4 PICK _DBP-H-LIN +
    SSEARCH-LEARN-MARGIN-STEP
    NIP ;
