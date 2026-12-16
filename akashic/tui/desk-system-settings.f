\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  desk-system-settings.f — Desk's system settings, on the settings disk
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: DSET-
\
\  Desk's system settings live in system.toml on the settings disk, which
\  only the host changes.  Desk with a rich terminal reads them as it
\  starts: they say whether safe mode is on (check-mode.f), set the times
\  of the occasional full refresh (rich-terminal/frame-refresh.f), say
\  whether the machine may reach this computer and its local network,
\  which Desk then warns of, and may set the size the Library cuts its
\  packs at, how long input must be quiet before Desk settles the
\  volumes, the machine's local time zone (utils/system-tz.f), and the
\  port and authority of the machine's web listener, which Desk's
\  composition (desk-apt1.f) gives the Library and Desk.
\  While they open the listener, Desk warns at every start that it is
\  reachable from outside the machine, at the authority they name.
\ =====================================================================

PROVIDED akashic-tui-desk-system-settings

REQUIRE platform/settings-disk.f
REQUIRE ../utils/toml.f
REQUIRE ../utils/system-tz.f
REQUIRE check-mode.f
REQUIRE rich-terminal/frame-refresh.f

\ DSET-SAFE-MODE? ( a u -- flag )
\   Whether the system settings text at A U asks for safe mode:
\   [desk.rich-terminal] safe-mode = true.
: DSET-SAFE-MODE?  ( a u -- flag )
    S" desk.rich-terminal.safe-mode" SETDISK-BOOL? ;

\ DSET-LOCAL-ACCESS? ( a u -- flag )
\   Whether the system settings text at A U lets the machine reach this
\   computer and its local network: [desk.network] local-access = true.
: DSET-LOCAL-ACCESS?  ( a u -- flag )
    S" desk.network.local-access" SETDISK-BOOL? ;

\ DSET-LOCAL-ACCESS ( -- addr )
\   Whether the last DSET-APPLY found local access on.
VARIABLE DSET-LOCAL-ACCESS
0 DSET-LOCAL-ACCESS !

\ DSET-LOCAL-ACCESS-WARNING ( -- a u )
\   What Desk says at every start while local access is on.
: DSET-LOCAL-ACCESS-WARNING  ( -- a u )
    S" Local access is on: programs here can reach services on this computer and its local network." ;

\ DSET-MS ( a u path-a path-u -- ms )
\   The setting at PATH in the system settings text at A U, when it is a
\   whole number of milliseconds above zero, or 0.  The TOML layer's error
\   state and abort switch are left as they were.
: DSET-MS  ( a u path-a path-u -- ms )
    TOML-ERR @ >R  TOML-ABORT-ON-ERROR @ >R  0 TOML-ABORT-ON-ERROR !
    TOML-PATH? IF
        2DUP TOML-INTEGER? IF
            TOML-GET-INT TOML-OK? 0= IF DROP 0 THEN
        ELSE 2DROP 0 THEN
    ELSE
        2DROP 0
    THEN
    DUP 0> 0= IF DROP 0 THEN
    R> TOML-ABORT-ON-ERROR !  R> TOML-ERR ! ;

\ DSET-REFRESH ( a u -- )
\   Set the full refresh's times from the system settings text at A U:
\   [desk.rich-terminal] full-refresh-quiet-ms, how long input must be
\   quiet, and full-refresh-interval-ms, the longest time between checks.
\   A time that is missing, or is not a whole number of milliseconds above
\   zero, keeps its default.
: DSET-REFRESH  ( a u -- )
    2DUP S" desk.rich-terminal.full-refresh-quiet-ms" DSET-MS
        ?DUP IF RFSH-QUIET-MS ! THEN
    S" desk.rich-terminal.full-refresh-interval-ms" DSET-MS
        ?DUP IF RFSH-INTERVAL-MS ! THEN ;

\ DSET-PACK-SIZE ( a u -- bytes valid? )
\   The size the Library cuts its packs at, as the system settings text at
\   A U sets it: [desk.library] pack-size-bytes, a whole number of bytes,
\   0 leaving the size to the Library.  A setting that is missing is 0;
\   one that is not a whole number of at least 0 is not VALID?, which Desk
\   says at its start, since the Library would otherwise size its packs
\   without a word.  The TOML layer's error state and abort switch are
\   left as they were.
: DSET-PACK-SIZE  ( a u -- bytes valid? )
    TOML-ERR @ >R  TOML-ABORT-ON-ERROR @ >R  0 TOML-ABORT-ON-ERROR !
    S" desk.library.pack-size-bytes" TOML-PATH? IF
        2DUP TOML-INTEGER? IF
            TOML-GET-INT TOML-OK? IF
                DUP 0< IF DROP 0 0 ELSE -1 THEN
            ELSE
                DROP 0 0
            THEN
        ELSE
            2DROP 0 0
        THEN
    ELSE
        2DROP 0 -1
    THEN
    R> TOML-ABORT-ON-ERROR !  R> TOML-ERR ! ;

\ DSET-PACK-SIZE-BYTES ( -- addr )
\   The pack size the last DSET-APPLY read, in bytes, or 0.
VARIABLE DSET-PACK-SIZE-BYTES
0 DSET-PACK-SIZE-BYTES !

\ DSET-PACK-SIZE-VALID ( -- addr )
\   Whether the last DSET-APPLY found the pack size setting well formed.
VARIABLE DSET-PACK-SIZE-VALID
-1 DSET-PACK-SIZE-VALID !

\ DSET-PACK-SIZE-WARNING ( -- a u )
\   What Desk says at its start when the pack size setting is malformed.
: DSET-PACK-SIZE-WARNING  ( -- a u )
    S" The Library's pack size setting is not a whole number of bytes; the Library sizes its packs itself." ;

\ DSET-SETTLE-QUIET-MS ( -- addr )
\   How long input must be quiet before Desk settles the volumes, as the
\   last DSET-APPLY read it: [desk.volumes] settle-quiet-ms, or 0 when it
\   is missing or is not a whole number of milliseconds above zero, which
\   keeps Desk's own default.
VARIABLE DSET-SETTLE-QUIET-MS
0 DSET-SETTLE-QUIET-MS !

\ DSET-TIME-ZONE-VALID ( -- addr )
\   Whether the last DSET-APPLY found [desk.clock] time-zone absent,
\   empty, or a valid POSIX TZ string.
VARIABLE DSET-TIME-ZONE-VALID
-1 DSET-TIME-ZONE-VALID !

\ DSET-TIME-ZONE ( -- a u )
\   The machine's local time zone as the last DSET-APPLY set it
\   (canonical POSIX TZ text, UTC0 by default).
: DSET-TIME-ZONE  ( -- a u )  SYSTZ-TEXT$ ;

\ DSET-TIME-ZONE-WARNING ( -- a u )
\   What Desk says at its start when the time zone setting is malformed.
: DSET-TIME-ZONE-WARNING  ( -- a u )
    S" The time zone setting is not a POSIX TZ string; Desk uses UTC0." ;

\ Apply [desk.clock] time-zone from the system settings text at A U.
\ Absent or empty leaves UTC0 and is valid; a valid POSIX TZ string sets
\ the machine's system time zone; any other value leaves UTC0 and marks
\ DSET-TIME-ZONE-VALID false.  The TOML layer's error state and abort
\ switch are left as they were.
: _DSET-TIME-ZONE  ( a u -- )
    TOML-ERR @ >R  TOML-ABORT-ON-ERROR @ >R  0 TOML-ABORT-ON-ERROR !
    S" desk.clock.time-zone" TOML-PATH? IF
        2DUP TOML-STRING? IF
            TOML-GET-STRING TOML-OK? IF
                DUP IF
                    SYSTZ-SET 0= DSET-TIME-ZONE-VALID !
                ELSE
                    2DROP -1 DSET-TIME-ZONE-VALID !
                THEN
            ELSE
                2DROP 0 DSET-TIME-ZONE-VALID !
            THEN
        ELSE
            2DROP 0 DSET-TIME-ZONE-VALID !
        THEN
    ELSE
        2DROP -1 DSET-TIME-ZONE-VALID !
    THEN
    R> TOML-ABORT-ON-ERROR !  R> TOML-ERR ! ;

\ DSET-WEB-PORT ( -- addr )
\   The TCP port of the machine's web listener as the last DSET-APPLY read
\   it: [desk.web] listen-port, a whole number from 1 to 65535, or 0 for no
\   listener, as when the setting is missing or is not such a number.
VARIABLE DSET-WEB-PORT
0 DSET-WEB-PORT !

VARIABLE _DSET-WEB-AUTH-A
VARIABLE _DSET-WEB-AUTH-U
0 _DSET-WEB-AUTH-A !  0 _DSET-WEB-AUTH-U !

\ DSET-WEB-AUTHORITY ( -- a u )
\   The authority of the machine's web listener as the last DSET-APPLY
\   read it: [desk.web] authority, the host and port a request's Host
\   header must name, held until the next DSET-APPLY; empty when it is
\   missing or is not a string.
: DSET-WEB-AUTHORITY  ( -- a u ) _DSET-WEB-AUTH-A @ _DSET-WEB-AUTH-U @ ;

: _DSET-WEB-CLEAR  ( -- )
    0 DSET-WEB-PORT !
    _DSET-WEB-AUTH-A @ ?DUP IF FREE THEN
    0 _DSET-WEB-AUTH-A !  0 _DSET-WEB-AUTH-U ! ;

\ Note the web listener's port and a copy of its authority from the
\ system settings text at A U.  The TOML layer's error state and abort
\ switch are left as they were.
: _DSET-WEB  ( a u -- )
    2DUP S" desk.web.listen-port" DSET-MS
        DUP 65535 > IF DROP 0 THEN DSET-WEB-PORT !
    TOML-ERR @ >R  TOML-ABORT-ON-ERROR @ >R  0 TOML-ABORT-ON-ERROR !
    S" desk.web.authority" TOML-PATH? IF
        2DUP TOML-STRING? IF
            TOML-GET-STRING TOML-OK? 0= IF 2DROP 0 0 THEN
        ELSE 2DROP 0 0 THEN
    ELSE 2DROP 0 0 THEN
    DUP IF
        DUP ALLOCATE IF
            DROP 2DROP
        ELSE
            DUP _DSET-WEB-AUTH-A ! SWAP DUP _DSET-WEB-AUTH-U ! MOVE
        THEN
    ELSE
        2DROP
    THEN
    R> TOML-ABORT-ON-ERROR !  R> TOML-ERR ! ;

\ DSET-WEB-OPEN? ( -- flag )
\   Whether the settings the last DSET-APPLY read open the web listener: a
\   port, and an authority for requests to name.
: DSET-WEB-OPEN?  ( -- flag )
    DSET-WEB-PORT @ 0<> _DSET-WEB-AUTH-U @ 0<> AND ;

\ The authority names the listener as a browser outside the machine reaches
\ it: through a port the host forwards, or on a bridged network.  While the
\ settings open the listener, Desk's start warning says it is reachable
\ there.
: _DSET-REACH-LEAD$  ( -- a u )
    S" The web listener is reachable from outside the machine at " ;
: _DSET-REACH-SHORT$  ( -- a u )
    S" The web listener is reachable from outside the machine." ;

\ The start warning the last DSET-APPLY built, held until the next one.
VARIABLE _DSET-WARN-A
VARIABLE _DSET-WARN-U
0 _DSET-WARN-A !  0 _DSET-WARN-U !

: _DSET-WARN-CLEAR  ( -- )
    _DSET-WARN-A @ ?DUP IF FREE THEN
    0 _DSET-WARN-A !  0 _DSET-WARN-U ! ;

: _DSET-WARN+  ( a u -- )
    _DSET-WARN-A @ _DSET-WARN-U @ + SWAP DUP _DSET-WARN-U +! MOVE ;

\ Build the start warning from what DSET-APPLY noted: the listener's reach
\ at its authority, then local access, each a sentence, in a heap block
\ sized to its parts.  Without memory for the block, none is held, and
\ DSET-START-WARNING gives a fixed text instead.
: _DSET-START-WARNING-BUILD  ( -- )
    _DSET-WARN-CLEAR
    DSET-WEB-OPEN? DSET-LOCAL-ACCESS @ OR 0= IF EXIT THEN
    0
    DSET-WEB-OPEN? IF _DSET-REACH-LEAD$ NIP + _DSET-WEB-AUTH-U @ + 1+ THEN
    DSET-LOCAL-ACCESS @ IF
        DSET-WEB-OPEN? IF 1+ THEN DSET-LOCAL-ACCESS-WARNING NIP +
    THEN
    DUP ALLOCATE IF 2DROP EXIT THEN
    _DSET-WARN-A ! DROP
    DSET-WEB-OPEN? IF
        _DSET-REACH-LEAD$ _DSET-WARN+  DSET-WEB-AUTHORITY _DSET-WARN+
        S" ." _DSET-WARN+
        DSET-LOCAL-ACCESS @ IF S"  " _DSET-WARN+ THEN
    THEN
    DSET-LOCAL-ACCESS @ IF DSET-LOCAL-ACCESS-WARNING _DSET-WARN+ THEN ;

\ DSET-START-WARNING ( -- a u )
\   What Desk says at every start, as the last DSET-APPLY read the
\   settings: that the web listener is reachable from outside the machine,
\   at its authority, while they open it, and that local access is on,
\   while it is.  Empty when neither holds.  Desk shows one notice at a
\   time, so one text carries both.  When memory could not hold that
\   text, it is the local access warning, or the listener's without its
\   address.
: DSET-START-WARNING  ( -- a u )
    _DSET-WARN-U @ IF _DSET-WARN-A @ _DSET-WARN-U @ EXIT THEN
    DSET-LOCAL-ACCESS @ IF DSET-LOCAL-ACCESS-WARNING EXIT THEN
    DSET-WEB-OPEN? IF _DSET-REACH-SHORT$ EXIT THEN
    0 0 ;

\ DSET-APPLY ( -- )
\   Read the system settings and act on them: set the full refresh's
\   times, note in DSET-LOCAL-ACCESS whether local access is on, note the
\   Library's pack size in DSET-PACK-SIZE-BYTES and in DSET-PACK-SIZE-VALID
\   whether it was well formed, note the settle delay in
\   DSET-SETTLE-QUIET-MS, set the machine's local time zone (noting in
\   DSET-TIME-ZONE-VALID whether it was well formed), note the web
\   listener's port and authority in DSET-WEB-PORT and DSET-WEB-AUTHORITY,
\   build the warning Desk gives at its start, DSET-START-WARNING, and
\   turn safe mode on, with the system settings as its reason, when they
\   ask for it.  Settings that are absent or unreadable ask for nothing:
\   they are outside data, not an anomaly.
: DSET-APPLY  ( -- )
    0 DSET-LOCAL-ACCESS !  0 DSET-SETTLE-QUIET-MS !
    0 DSET-PACK-SIZE-BYTES !  -1 DSET-PACK-SIZE-VALID !
    -1 DSET-TIME-ZONE-VALID !  SYSTZ-RESET
    _DSET-WEB-CLEAR  _DSET-WARN-CLEAR
    S" system.toml" SETDISK-READ IF 2DROP EXIT THEN
    OVER >R 2DUP DSET-REFRESH 2DUP DSET-LOCAL-ACCESS? DSET-LOCAL-ACCESS !
    2DUP DSET-PACK-SIZE DSET-PACK-SIZE-VALID ! DSET-PACK-SIZE-BYTES !
    2DUP S" desk.volumes.settle-quiet-ms" DSET-MS DSET-SETTLE-QUIET-MS !
    2DUP _DSET-TIME-ZONE
    2DUP _DSET-WEB  _DSET-START-WARNING-BUILD
    DSET-SAFE-MODE? R> FREE
    IF CHK-WHY-CONFIG CHK-SAFE-ON THEN ;
