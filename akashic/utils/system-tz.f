\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  system-tz.f - The machine's local time zone
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: SYSTZ- / _SYSTZ-
\
\  Holds one compiled POSIX TZ zone (posix-tz.f) and its canonical text
\  for the machine's local wall-clock time.  Desk's system settings
\  (tui/desk-system-settings.f) set it as Desk starts from [desk.clock]
\  time-zone in system.toml; Daybook and any other component that needs
\  the machine's local date or initial zone read it here without
\  depending on Desk or its settings disk.
\
\  Starts as UTC0, which is also what SYSTZ-RESET restores.  SYSTZ-SET
\  checks and formats a candidate into scratch before publishing, so a
\  malformed string leaves the active zone untouched.
\
\  Public API:
\    SYSTZ-RESET      ( -- )
\    SYSTZ-SET        ( addr u -- status )
\    SYSTZ-ZONE       ( -- zone )
\    SYSTZ-TEXT$      ( -- addr u )
\    SYSTZ-UTC>LOCAL  ( utc-s -- local-s status )
\    SYSTZ-NOW-LOCAL  ( -- local-s status )
\ =====================================================================

PROVIDED akashic-system-tz

REQUIRE posix-tz.f

\ Aligned zone records: live and scratch for atomic updates.
CREATE _SYSTZ-ZONE-RAW TZ-SIZE 7 + ALLOT
_SYSTZ-ZONE-RAW 7 + -8 AND CONSTANT _SYSTZ-ZONE

CREATE _SYSTZ-TMP-RAW TZ-SIZE 7 + ALLOT
_SYSTZ-TMP-RAW 7 + -8 AND CONSTANT _SYSTZ-TMP

\ Canonical POSIX TZ text: live and scratch.
VARIABLE _SYSTZ-LEN
CREATE _SYSTZ-BUF TZ-STRING-MAX ALLOT
CREATE _SYSTZ-TBUF TZ-STRING-MAX ALLOT

: SYSTZ-ZONE  ( -- zone )  _SYSTZ-ZONE ;

: SYSTZ-TEXT$  ( -- addr u )  _SYSTZ-BUF _SYSTZ-LEN @ ;

: SYSTZ-UTC>LOCAL  ( utc-s -- local-s status )
    _SYSTZ-ZONE TZ-UTC>LOCAL ;

: SYSTZ-NOW-LOCAL  ( -- local-s status )
    DT-NOW-S SYSTZ-UTC>LOCAL ;

: SYSTZ-SET  ( addr u -- status )
    _SYSTZ-TMP TZ-PARSE DUP IF EXIT THEN DROP
    _SYSTZ-TMP _SYSTZ-TBUF TZ-STRING-MAX TZ-FORMAT
    DUP IF NIP EXIT THEN DROP
    DUP _SYSTZ-LEN !
    _SYSTZ-TBUF _SYSTZ-BUF ROT MOVE
    _SYSTZ-TMP _SYSTZ-ZONE TZ-SIZE MOVE
    DT-S-OK ;

: SYSTZ-RESET  ( -- )
    S" UTC0" SYSTZ-SET DROP ;

SYSTZ-RESET
