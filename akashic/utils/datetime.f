\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  datetime.f - Checked, state-free UTC calendar and timestamp support
\ =====================================================================
\  All public scalar units are explicit.  Calendar conversion owns no
\  mutable module state, and bounded formatters qualify the caller's full
\  destination span before publishing an exact, non-truncated result.
\
\  Checked epoch-second and text interfaces cover 1970-01-01 through
\  9999-12-31 UTC. Epoch-day arithmetic accepts a signed cell.
\
\  DT-NOW-MS and DT-NOW-S read the wall clock, which names a calendar
\  instant only once DT-CLOCK-VALID? is true and can jump whenever it is
\  set.  Intervals and timeouts use MS@ instead.
\ =====================================================================

REQUIRE caller-span.f

PROVIDED akashic-datetime

0 CONSTANT DT-S-OK
1 CONSTANT DT-S-INVALID
2 CONSTANT DT-S-CAPACITY
3 CONSTANT DT-S-SYNTAX
4 CONSTANT DT-S-RANGE
5 CONSTANT DT-S-PROTECTED
6 CONSTANT DT-S-PLATFORM
7 CONSTANT DT-S-INTERNAL

10 CONSTANT DT-DATE-S-LENGTH
20 CONSTANT DT-RFC3339-UTC-S-LENGTH

253402300799 CONSTANT DT-EPOCH-S-MAX

86400 CONSTANT _DT-SECONDS-PER-DAY
3600 CONSTANT _DT-SECONDS-PER-HOUR
60 CONSTANT _DT-SECONDS-PER-MINUTE

: DT-STATUS-VALID?  ( status -- flag )
    DUP DT-S-OK >= SWAP DT-S-INTERNAL <= AND ;

: _DT-3DUP  ( x1 x2 x3 -- x1 x2 x3 x1 x2 x3 )
    2 PICK 2 PICK 2 PICK ;

: _DT-3DROP  ( x1 x2 x3 -- )
    DROP 2DROP ;

: _DT-YEAR-VALID?  ( year -- flag )
    DUP 1970 >= SWAP 9999 <= AND ;

: _DT-MONTH-VALID?  ( month -- flag )
    DUP 1 >= SWAP 12 <= AND ;

: _DT-EPOCH-S-VALID?  ( epoch-s -- flag )
    DUP 0< IF DROP 0 EXIT THEN
    DT-EPOCH-S-MAX <= ;

: _DT-LEAP?  ( year -- flag )
    DUP 400 MOD 0= IF DROP -1 EXIT THEN
    DUP 100 MOD 0= IF DROP 0 EXIT THEN
    4 MOD 0= ;

: _DT-MONTH-DAYS  ( year month -- days )
    DUP 2 = IF
        DROP _DT-LEAP? IF 29 ELSE 28 THEN EXIT
    THEN
    DUP 4 = OVER 6 = OR OVER 9 = OR OVER 11 = OR IF
        2DROP 30
    ELSE
        2DROP 31
    THEN ;

: DT-MONTH-DAYS  ( year month -- days status )
    OVER _DT-YEAR-VALID? 0= IF 2DROP 0 DT-S-RANGE EXIT THEN
    DUP _DT-MONTH-VALID? 0= IF 2DROP 0 DT-S-SYNTAX EXIT THEN
    _DT-MONTH-DAYS DT-S-OK ;

: _DT-YMD-VALID?  ( year month day -- flag )
    2 PICK _DT-YEAR-VALID? 0= IF _DT-3DROP 0 EXIT THEN
    OVER _DT-MONTH-VALID? 0= IF _DT-3DROP 0 EXIT THEN
    DUP 1 < IF _DT-3DROP 0 EXIT THEN
    2 PICK 2 PICK _DT-MONTH-DAYS >
    >R 2DROP R> 0= ;

\ Day zero is 1970-01-01. In Howard Hinnant's Gregorian transform an
\ era has 146097 days, and March 1 of year zero is 719468 days earlier.
\ Reduce before adding the origin offset so both signed-cell limits fit.
: _DT-MARCH-ERA  ( epoch-days -- day-of-era era )
    146097 /MOD >R 719468 + 146097 /MOD R> + ;

: _DT-YEAR-OF-ERA  ( day-of-era -- year-of-era )
    DUP >R DUP 1460 / - R@ 36524 / + R> 146096 / - 365 / ;

: _DT-DAYS-BEFORE-YEAR  ( year-of-era -- days )
    DUP 365 * OVER 4 / + SWAP 100 / - ;

: DT-DAYS>YMD  ( epoch-days -- year month day )
    _DT-MARCH-ERA 400 * >R
    DUP _DT-YEAR-OF-ERA DUP R> + >R _DT-DAYS-BEFORE-YEAR -
    DUP 5 * 2 + 153 /                ( day-of-year March-based-month )
    TUCK 153 * 2 + 5 / - 1+          ( March-based-month day-of-month )
    R> -ROT >R
    DUP 10 < IF 3 + ELSE 9 - SWAP 1+ SWAP THEN R> ;

\ ISO weekday, Monday 1 to Sunday 7. The remainder is in -6..6.
: DT-DAYS>WEEKDAY  ( epoch-days -- weekday )  7 MOD 10 + 7 MOD 1+ ;

: DT-EPOCH-MS>DAY  ( epoch-ms -- ms-of-day epoch-days )
    86400000 /MOD OVER 0< IF 1- SWAP 86400000 + SWAP THEN ;

: _DT-YMD>DAYS  ( year month day -- days )
    1- >R
    DUP 2 <= IF SWAP 1- SWAP THEN
    OVER 400 /
    2 PICK OVER 400 * -
    2 PICK DUP 2 > IF 3 - ELSE 9 + THEN
    153 * 2 + 5 / R> +
    SWAP _DT-DAYS-BEFORE-YEAR +
    SWAP 146097 * + 719468 -
    >R 2DROP R> ;

: DT-EPOCH-S>YMD  ( epoch-s -- year month day status )
    DUP _DT-EPOCH-S-VALID? 0= IF
        DROP 0 0 0 DT-S-RANGE EXIT
    THEN
    _DT-SECONDS-PER-DAY / DT-DAYS>YMD DT-S-OK ;

\ ISO 8601 weekday of the day containing epoch-s: Monday 1 ... Sunday 7.
\ 1970-01-01 was a Thursday.  Local seconds give the local weekday.
: DT-WEEKDAY  ( epoch-s -- weekday status )
    DUP _DT-EPOCH-S-VALID? 0= IF
        DROP 0 DT-S-RANGE EXIT
    THEN
    _DT-SECONDS-PER-DAY / DT-DAYS>WEEKDAY DT-S-OK ;

: DT-YMD>EPOCH-S  ( year month day -- epoch-s status )
    2 PICK _DT-YEAR-VALID? 0= IF
        _DT-3DROP 0 DT-S-RANGE EXIT
    THEN
    _DT-3DUP _DT-YMD-VALID? 0= IF
        _DT-3DROP 0 DT-S-SYNTAX EXIT
    THEN
    _DT-YMD>DAYS _DT-SECONDS-PER-DAY * DT-S-OK ;

: _DT-PUT-2  ( value destination -- )
    >R
    DUP 10 / [CHAR] 0 + R@ C!
    10 MOD [CHAR] 0 + R> 1+ C! ;

: _DT-PUT-4  ( value destination -- )
    >R
    DUP 1000 / [CHAR] 0 + R@ C!
    DUP 1000 MOD 100 / [CHAR] 0 + R@ 1+ C!
    DUP 100 MOD 10 / [CHAR] 0 + R@ 2 + C!
    10 MOD [CHAR] 0 + R> 3 + C! ;

: _DT-WRITE-DATE  ( epoch-s destination -- )
    >R
    _DT-SECONDS-PER-DAY / DT-DAYS>YMD
    ROT R@ _DT-PUT-4
    SWAP R@ 5 + _DT-PUT-2
    R@ 8 + _DT-PUT-2
    [CHAR] - R@ 4 + C!
    [CHAR] - R@ 7 + C!
    R> DROP ;

: _DT-EPOCH-S>HMS  ( epoch-s -- hour minute second )
    _DT-SECONDS-PER-DAY MOD
    DUP _DT-SECONDS-PER-HOUR / SWAP _DT-SECONDS-PER-HOUR MOD
    DUP _DT-SECONDS-PER-MINUTE / SWAP _DT-SECONDS-PER-MINUTE MOD ;

: _DT-WRITE-TIME  ( epoch-s destination -- )
    >R
    _DT-EPOCH-S>HMS
    ROT R@ _DT-PUT-2
    SWAP R@ 3 + _DT-PUT-2
    R@ 6 + _DT-PUT-2
    [CHAR] : R@ 2 + C!
    [CHAR] : R@ 5 + C!
    R> DROP ;

: _DT-WRITE-RFC3339  ( epoch-s destination -- )
    >R
    DUP R@ _DT-WRITE-DATE
    R@ 11 + _DT-WRITE-TIME
    [CHAR] T R@ 10 + C!
    [CHAR] Z R@ 19 + C!
    R> DROP ;

: _DT-CALLER>STATUS  ( caller-status -- status )
    DUP CALLER-SPAN-S-OK = IF DROP DT-S-OK EXIT THEN
    DUP CALLER-SPAN-S-RANGE = IF DROP DT-S-RANGE EXIT THEN
    DUP CALLER-SPAN-S-PROTECTED = IF DROP DT-S-PROTECTED EXIT THEN
    DROP DT-S-PLATFORM ;

: _DT-FORMAT-STATUS  ( epoch-s destination capacity required -- status )
    >R
    2 PICK _DT-EPOCH-S-VALID? 0= IF
        _DT-3DROP R> DROP DT-S-RANGE EXIT
    THEN
    DUP 0< IF
        _DT-3DROP R> DROP DT-S-INVALID EXIT
    THEN
    DUP R@ < IF
        _DT-3DROP R> DROP DT-S-CAPACITY EXIT
    THEN
    2DUP CALLER-SPAN-STATUS _DT-CALLER>STATUS >R
    _DT-3DROP R> R> DROP ;

: DT-DATE-S  ( epoch-s destination capacity -- written status )
    _DT-3DUP DT-DATE-S-LENGTH _DT-FORMAT-STATUS
    DUP IF >R _DT-3DROP 0 R> EXIT THEN DROP
    DROP _DT-WRITE-DATE DT-DATE-S-LENGTH DT-S-OK ;

: DT-RFC3339-UTC-S  ( epoch-s destination capacity -- written status )
    _DT-3DUP DT-RFC3339-UTC-S-LENGTH _DT-FORMAT-STATUS
    DUP IF >R _DT-3DROP 0 R> EXIT THEN DROP
    DROP _DT-WRITE-RFC3339 DT-RFC3339-UTC-S-LENGTH DT-S-OK ;

\ ---------------------------------------------------------------------
\ RFC 3339 date-time text: full-date "T" partial-time time-offset, as
\ 1985-04-12T23:20:50.52Z or 1996-12-19T16:39:57-08:00.  A year may be
\ 0000 to 9999, a day must exist in its month, and a second may be 60,
\ which the RFC keeps for a leap second; the check reads the text and
\ names no instant, so it holds for dates outside the epoch range too.
\ ---------------------------------------------------------------------

\ The value of the U decimal digits at A, or -1 when a byte is no digit.
: _DT-DIGITS  ( a u -- n | -1 )
    0 -ROT OVER + SWAP ?DO
        I C@ [CHAR] 0 - DUP 0 10 WITHIN 0= IF 2DROP -1 UNLOOP EXIT THEN
        SWAP 10 * +
    LOOP ;

\ Whether the byte at A INDEX is the upper-case LETTER, or its lower-case
\ form when LOWER? allows that.
: _DT-LETTER?  ( a index letter lower? -- flag )
    >R >R + C@ DUP R@ = IF R> R> 2DROP DROP -1 EXIT THEN
    R> 32 OR = R> AND ;

\ Whether the ten bytes at A, YYYY-MM-DD, name a day of the calendar.
: _DT-FULL-DATE?  ( a -- flag )
    DUP 4 + C@ [CHAR] - <> IF DROP 0 EXIT THEN
    DUP 7 + C@ [CHAR] - <> IF DROP 0 EXIT THEN
    DUP 4 _DT-DIGITS OVER 5 + 2 _DT-DIGITS ROT 8 + 2 _DT-DIGITS
    2 PICK 0< IF _DT-3DROP 0 EXIT THEN
    OVER _DT-MONTH-VALID? 0= IF _DT-3DROP 0 EXIT THEN
    DUP 1 < IF _DT-3DROP 0 EXIT THEN
    -ROT _DT-MONTH-DAYS <= ;

\ Whether the eight bytes at A, HH:MM:SS, hold an hour, a minute and a
\ second in range.
: _DT-HMS?  ( a -- flag )
    DUP 2 + C@ [CHAR] : <> IF DROP 0 EXIT THEN
    DUP 5 + C@ [CHAR] : <> IF DROP 0 EXIT THEN
    DUP 2 _DT-DIGITS OVER 3 + 2 _DT-DIGITS ROT 6 + 2 _DT-DIGITS
    0 61 WITHIN SWAP 0 60 WITHIN AND SWAP 0 24 WITHIN AND ;

\ Whether the six bytes at A, +HH:MM or -HH:MM, are an offset in range.
: _DT-NUMOFFSET?  ( a -- flag )
    DUP C@ DUP [CHAR] + = SWAP [CHAR] - = OR 0= IF DROP 0 EXIT THEN
    DUP 3 + C@ [CHAR] : <> IF DROP 0 EXIT THEN
    DUP 1+ 2 _DT-DIGITS SWAP 4 + 2 _DT-DIGITS
    0 60 WITHIN SWAP 0 24 WITHIN AND ;

\ Whether A U, what follows the seconds, is an optional fraction of a
\ second and then the offset: Z, or a numeric offset.
: _DT-AFTER-SECONDS?  ( a u lower? -- flag )
    >R
    DUP IF OVER C@ [CHAR] . = ELSE 0 THEN IF
        1- SWAP 1+ SWAP
        DUP IF OVER C@ [CHAR] 0 - 0 10 WITHIN ELSE 0 THEN
        0= IF 2DROP R> DROP 0 EXIT THEN
        BEGIN DUP IF OVER C@ [CHAR] 0 - 0 10 WITHIN ELSE 0 THEN WHILE
            1- SWAP 1+ SWAP
        REPEAT
    THEN
    DUP 1 = IF DROP 0 [CHAR] Z R> _DT-LETTER? EXIT THEN
    R> DROP
    6 = IF _DT-NUMOFFSET? ELSE DROP 0 THEN ;

: _DT-RFC3339?  ( a u lower? -- flag )
    >R
    DUP 20 < IF 2DROP R> DROP 0 EXIT THEN
    OVER _DT-FULL-DATE? 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER 10 [CHAR] T R@ _DT-LETTER? 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER 11 + _DT-HMS? 0= IF 2DROP R> DROP 0 EXIT THEN
    19 - SWAP 19 + SWAP R> _DT-AFTER-SECONDS? ;

\ Whether A U is an RFC 3339 date-time whose T and Z are upper case, as
\ XML formats such as Atom require; the RFC lets a format so limit it.
: DT-RFC3339?  ( a u -- flag )  0 _DT-RFC3339? ;

\ Whether A U is an RFC 3339 date-time, its T and Z of either case as the
\ RFC's grammar allows.
: DT-RFC3339-ANY-CASE?  ( a u -- flag )  -1 _DT-RFC3339? ;

: DT-CLOCK-VALID?  ( -- flag )
    EPOCH-VALID? ;

: DT-NOW-MS  ( -- epoch-ms )
    EPOCH@ ;

: DT-NOW-S  ( -- epoch-s )
    DT-NOW-MS 1000 / ;
