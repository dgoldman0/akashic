\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  daybook/reminder-create.f - a reminder an operation creates
\ =====================================================================
\  daybook.reminder.create, an operation a Practice's policy may grant
\  the Agent, creates one reminder in the automations of the calendar it
\  names, from exact operands rather than Daybook's selection:
\
\    calendar    a resource reference to the Daybook document whose
\                automations take the reminder
\    when        the local date and time it first comes due,
\                "YYYY-MM-DD HH:MM", or with a T between the two
\    zone        the POSIX zone that local time is in, or empty for the
\                zone the automations start schedules in
\    repeat      once, daily, weekdays, weekly, monthly or yearly
\    title       what the reminder says
\    create_key  a key the caller chooses for this create
\
\  The create goes through the automation owner (automation-owner.f): the
\  same key with the same request again answers the reminder it made, the
\  same key with another request is a conflict, and the owner refuses a
\  reminder that would never come due.  The owner's create key is the
\  SHA3-256 of a tag and the caller's key, so a caller never names the
\  store's own keys.  The answer is the reminder, { schedule, revision }:
\  its identity in hexadecimal and its revision.
\
\  A refusal answers a request bus status, with why in DBRC-REASON$.
\
\  Public API:
\    DBRC-SETUP       ( -- )            its schemas, once
\    DBRC-IN-SCHEMA   ( -- schema )
\    DBRC-OUT-SCHEMA  ( -- schema )
\    DBRC-CREATE      ( args calendar now owner result -- status )
\    DBRC-REASON$     ( -- a u )
\ =====================================================================

PROVIDED akashic-daybook-reminder-create

REQUIRE automation-owner.f
REQUIRE ../../../utils/system-tz.f
REQUIRE ../../../interop/request-bus.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/schema-common.f
REQUIRE ../../../utils/fmt.f

\ The operands' bounds: a date and time, a repeat's longest name, and a
\ caller's key.
16 CONSTANT _DBRC-WHEN-U
8 CONSTANT _DBRC-REPEAT-MAX
64 CONSTANT _DBRC-KEY-MAX

CREATE _DBRC-IN CS-SIZE ALLOT
CREATE _DBRC-OUT CS-SIZE ALLOT
CREATE _DBRC-IN-FIELDS 6 CS-FIELD-SIZE * ALLOT
CREATE _DBRC-OUT-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE _DBRC-REF-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-WHEN-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-ZONE-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-REPEAT-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-TITLE-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-KEY-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-RID-SCHEMA CS-SIZE ALLOT
CREATE _DBRC-REVISION-SCHEMA CS-SIZE ALLOT

: DBRC-IN-SCHEMA   ( -- schema ) _DBRC-IN ;
: DBRC-OUT-SCHEMA  ( -- schema ) _DBRC-OUT ;

\ Field INDEX of FIELDS: KEY, required, of SCHEMA.
: _DBRC-FIELD!  ( key-a key-u schema fields index -- )
    CS-FIELD-SIZE * + >R
    R@ CS-FIELD-SIZE 0 FILL  R@ CSF.SCHEMA !  R@ CSF.KEY-U !  R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;

\ A map of COUNT required FIELDS.
: _DBRC-MAP!  ( fields count schema -- )
    >R R@ CS-INIT CV-T-MAP R@ CS-ALLOW! DUP R@ CS-MAX-LEN!
    R@ CS.FIELD-N ! R> CS.FIELDS ! ;

: DBRC-SETUP  ( -- )
    _DBRC-REF-SCHEMA CSC-SEMANTIC-RREF!
    _DBRC-WHEN-U _DBRC-WHEN-SCHEMA CSC-UTF8!
    TZ-STRING-MAX _DBRC-ZONE-SCHEMA CSC-UTF8!
    _DBRC-REPEAT-MAX _DBRC-REPEAT-SCHEMA CSC-UTF8!
    DBAS-TITLE-MAX _DBRC-TITLE-SCHEMA CSC-UTF8!
    _DBRC-KEY-MAX _DBRC-KEY-SCHEMA CSC-UTF8!
    RID-SIZE 2* _DBRC-RID-SCHEMA CSC-UTF8!
    _DBRC-REVISION-SCHEMA CSC-NONNEG-INT!
    S" calendar" _DBRC-REF-SCHEMA _DBRC-IN-FIELDS 0 _DBRC-FIELD!
    S" when" _DBRC-WHEN-SCHEMA _DBRC-IN-FIELDS 1 _DBRC-FIELD!
    S" zone" _DBRC-ZONE-SCHEMA _DBRC-IN-FIELDS 2 _DBRC-FIELD!
    S" repeat" _DBRC-REPEAT-SCHEMA _DBRC-IN-FIELDS 3 _DBRC-FIELD!
    S" title" _DBRC-TITLE-SCHEMA _DBRC-IN-FIELDS 4 _DBRC-FIELD!
    S" create_key" _DBRC-KEY-SCHEMA _DBRC-IN-FIELDS 5 _DBRC-FIELD!
    _DBRC-IN-FIELDS 6 _DBRC-IN _DBRC-MAP!
    S" schedule" _DBRC-RID-SCHEMA _DBRC-OUT-FIELDS 0 _DBRC-FIELD!
    S" revision" _DBRC-REVISION-SCHEMA _DBRC-OUT-FIELDS 1 _DBRC-FIELD!
    _DBRC-OUT-FIELDS 2 _DBRC-OUT _DBRC-MAP! ;

\ ---------------------------------------------------------------------
\  The create
\ ---------------------------------------------------------------------

VARIABLE _DBRC-ARGS
VARIABLE _DBRC-CALENDAR    \ the identity of the calendar the lens shows
VARIABLE _DBRC-NOW
VARIABLE _DBRC-OWNER
VARIABLE _DBRC-RESULT
VARIABLE _DBRC-REASON-A
VARIABLE _DBRC-REASON-U
VARIABLE _DBRC-START
CREATE _DBRC-DRAFT-RAW DBAO-DRAFT-SIZE 7 + ALLOT
_DBRC-DRAFT-RAW 7 + -8 AND CONSTANT _DBRC-DRAFT
CREATE _DBRC-REF-RAW RREF-SIZE 7 + ALLOT
_DBRC-REF-RAW 7 + -8 AND CONSTANT _DBRC-REF
CREATE _DBRC-KEY 32 ALLOT
CREATE _DBRC-RID RID-SIZE ALLOT
CREATE _DBRC-HEX RID-SIZE 2* ALLOT

: DBRC-REASON$  ( -- a u )  _DBRC-REASON-A @ _DBRC-REASON-U @ ;

\ Answers STATUS, saying REASON.
: _DBRC-REFUSE  ( reason-a reason-u status -- status )
    >R _DBRC-REASON-U ! _DBRC-REASON-A ! R> ;

\ The text of operand KEY; the schema made every operand a string.
: _DBRC-TEXT  ( key-a key-u -- a u )
    _DBRC-ARGS @ CV-MAP-FIND ?DUP IF DUP CV-DATA@ SWAP CV-LEN@ ELSE 0 0 THEN ;

\ "YYYY-MM-DD HH:MM", or with a T between them, as local seconds.
: _DBRC-WHEN  ( a u -- local ok? )
    _DBRC-WHEN-U <> IF DROP 0 0 EXIT THEN
    DUP 10 + C@ DUP BL = SWAP [CHAR] T = OR 0= IF DROP 0 0 EXIT THEN
    DUP DBAO-DATE 0= IF 2DROP 0 0 EXIT THEN    ( a day )
    SWAP 11 + DBAO-HHMM 0= IF 2DROP 0 0 EXIT THEN
    60 * + -1 ;

\ The zone new schedules start in, when the request leaves it empty.
: _DBRC-DEFAULT-ZONE$  ( -- a u )
    _DBRC-OWNER @ DBAO-STORE DUP DBAS-STATE@ DBAS-READY <> IF DROP SYSTZ-TEXT$ EXIT THEN
    DBAS-HEADER DBAS-H.ZONE DBAS-FIELD$ ;

\ The owner's create key: the SHA3-256 of a tag and the caller's key.
: _DBRC-KEY!  ( a u -- )
    SHA3-256-BEGIN S" org.akashic.daybook.reminder-create" SHA3-256-ADD
    SHA3-256-ADD _DBRC-KEY SHA3-256-END ;

\ The calendar operand names the document whose automations these are.
: _DBRC-CALENDAR?  ( -- flag )
    S" calendar" _DBRC-ARGS @ CV-MAP-FIND ?DUP 0= IF 0 EXIT THEN
    _DBRC-REF IRES-RREF@ IRES-S-OK <> IF 0 EXIT THEN
    _DBRC-REF RREF.ID _DBRC-CALENDAR @ RID= ;

\ The draft the operands describe.
: _DBRC-DRAFT!  ( -- status )
    _DBRC-DRAFT DBAO-DRAFT-SIZE 0 FILL
    DBAS-ACTION-REMINDER _DBRC-DRAFT DBAO-D.ACTION !
    S" title" _DBRC-TEXT 2DUP DBAS-TITLE-OK? 0= IF
        2DROP S" The title is empty or too long" CBUS-S-INVALID _DBRC-REFUSE EXIT
    THEN
    _DBRC-DRAFT DBAO-D.TITLE DBAS-TITLE-MAX DBAS-FIELD!
    S" repeat" _DBRC-TEXT _DBRC-DRAFT DBAO-REPEAT! IF
        S" Repeat is once, daily, weekdays, weekly, monthly or yearly"
        CBUS-S-INVALID _DBRC-REFUSE EXIT
    THEN
    S" zone" _DBRC-TEXT DUP 0= IF 2DROP _DBRC-DEFAULT-ZONE$ THEN
    _DBRC-DRAFT DBAO-D.ZONE TZ-STRING-MAX DBAS-FIELD!
    S" when" _DBRC-TEXT _DBRC-WHEN 0= IF
        DROP S" When is YYYY-MM-DD HH:MM" CBUS-S-INVALID _DBRC-REFUSE EXIT
    THEN
    _DBRC-DRAFT DBAO-D.RULE DBREC.START !
    S" create_key" _DBRC-TEXT DUP 0= IF
        2DROP S" The create key is empty" CBUS-S-INVALID _DBRC-REFUSE EXIT
    THEN
    _DBRC-KEY!  CBUS-S-OK ;

\ The owner's refusal as a bus status, saying why.
: _DBRC-OWNER-REFUSED  ( owner-status -- status )
    CASE
        DBAO-S-CLOCK OF S" The clock is not set" CBUS-S-FAILED ENDOF
        DBAO-S-CONFLICT OF S" The create key made another reminder" CBUS-S-FAILED ENDOF
        DBAO-S-ZONE OF S" The zone is not a POSIX zone" CBUS-S-INVALID ENDOF
        DBAO-S-NEVER OF S" The reminder would never come due" CBUS-S-INVALID ENDOF
        DBAO-S-TITLE OF S" The title is empty or too long" CBUS-S-INVALID ENDOF
        DBAO-S-RULE OF S" The repeat cannot start then" CBUS-S-INVALID ENDOF
        DBAO-S-NOMEM OF S" Memory refused the reminder" CBUS-S-NOMEM ENDOF
        DBAO-S-READ-ONLY OF S" The automations take no changes" CBUS-S-DENIED ENDOF
        >R S" The automations could not create the reminder" CBUS-S-FAILED R>
    ENDCASE
    _DBRC-REFUSE ;

\ The answer: the reminder's identity in hexadecimal, and its revision.
: _DBRC-ANSWER  ( -- status )
    _DBRC-RID _DBRC-OWNER @ DBAO-FIND DUP 0= IF
        DROP S" The created reminder is not in the automations" CBUS-S-FAILED
        _DBRC-REFUSE EXIT
    THEN
    DBAS-S.REVISION @ >R
    _DBRC-RID RID-SIZE _DBRC-HEX FMT->HEX DROP
    2 _DBRC-RESULT @ CV-MAP! IF R> DROP CBUS-S-NOMEM EXIT THEN
    S" schedule" 0 _DBRC-RESULT @ CV-MAP-SLOT! IF R> 2DROP CBUS-S-NOMEM EXIT THEN
    _DBRC-HEX RID-SIZE 2* ROT CV-STRING! IF R> DROP CBUS-S-NOMEM EXIT THEN
    S" revision" 1 _DBRC-RESULT @ CV-MAP-SLOT! IF R> 2DROP CBUS-S-NOMEM EXIT THEN
    R> SWAP CV-INT!  CBUS-S-OK ;

\ Creates the reminder ARGS describe in OWNER's automations, at NOW, the
\ wall clock in milliseconds, when its calendar is the document whose
\ identity is at CALENDAR, and writes the answer to RESULT.
: DBRC-CREATE  ( args calendar now owner result -- status )
    _DBRC-RESULT ! _DBRC-OWNER ! _DBRC-NOW ! _DBRC-CALENDAR ! _DBRC-ARGS !
    0 0 _DBRC-REASON-U ! _DBRC-REASON-A !
    _DBRC-CALENDAR? 0= IF
        S" The calendar is not the one these automations serve" CBUS-S-NOT-FOUND
        _DBRC-REFUSE EXIT
    THEN
    _DBRC-DRAFT! ?DUP IF EXIT THEN
    _DBRC-KEY _DBRC-DRAFT _DBRC-NOW @ _DBRC-RID _DBRC-OWNER @ DBAO-CREATE
    ?DUP IF _DBRC-OWNER-REFUSED EXIT THEN
    _DBRC-ANSWER ;
