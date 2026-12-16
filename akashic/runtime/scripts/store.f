\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripts/store.f - The script runner's store
\ =====================================================================
\  The script runner (runner.f) keeps the working state of a Practice's
\  scripts here, in its own home, and nothing of it lives in the
\  Practice: what each script was last approved as, where each trigger
\  stands in the feed it follows, and one record per run.  The Practice's
\  policy declares the scripts; this store follows them.
\
\  The state file, /script-runner.bin, is a CRC-checked record
\  (checked-record.f, magic AKPSCRST, format 1) whose tag is its
\  generation, replaced whole and atomically (vfs-replace.f).  It holds a
\  header (the store's identity, the next run's serial, and how many
\  ended runs each script keeps), then the scripts and the triggers, then
\  a blob region (blob-slot.f) with their names and cursors:
\
\  - a script, by its RID (runtime/practice-script.f's PSCRIPT-RID): its
\    name, the revision a request for it names, which moves on whenever
\    the digest of what the person approves of it changes, that digest,
\    the permission granted for it and that permission's revision, and
\    whether the person disabled it;
\  - a trigger, by its script's RID and its key, a digest of the feed's
\    component and operation and the binding it follows: the cursor the
\    feed gave last, the feed's end as it said last, and whether a gap
\    or a backlog waits for the person, and whether the cursor has its
\    first place yet.
\
\  Each run is a file of its own in the folder /script-runs, named r and
\  its serial in decimal: a CRC-checked record (magic AKPSCRUN, format
\  1) whose tag is the serial, holding the store's identity, the run's
\  row and a blob region with its note, the change it serves and the
\  calls it made.  A run is recorded waiting, as soon as the change that
\  starts it is known, before the broker sees it; started once the
\  broker hands it over; and ended.  Its dispatch key is SDSP-KEY of the
\  store's identity, the script's RID and the run's serial, which is the
\  occurrence's id.  A run never records content: its note is the
\  script's own short line, its change the owner's change entry, and its
\  calls each an operation's place among those the script holds, its
\  status and whether it changed something.
\
\  OPEN finishes or undoes an interrupted replacement of any file, reads
\  the state file, lists the folder and reads every run's file; a
\  missing file or folder is empty.  A file that fails its checks, or
\  that cannot be read, blocks the store with the reason: nothing loads
\  and nothing is written, so damage never reads as no scripts.  Every
\  write checks its file as OPEN would.  A state file write that fails
\  reloads the last committed file, undoing the edits since; a run's
\  file that cannot be written leaves the run in memory as it was edited,
\  for the caller to undo or report.
\
\  Memory holds the scripts, the triggers and every run kept.  When a
\  run ends, the runner lets its script's oldest ended runs go past the
\  store's retain count (PSST-PRUNE); a run waiting or started, and an
\  indeterminate one that has not been run again, is never let go.
\
\  The store is caller-serialized.  A record a word returns stays put
\  until the next operation that adds or removes one.
\
\  Public API:
\    PSST-SIZE            ( -- bytes )
\    PSST-INIT            ( place store -- status )
\    PSST-OPEN            ( store -- status )
\    PSST-CLOSE           ( store -- status )
\    PSST-FINI            ( store -- status )
\    PSST-STATE@          ( store -- state )
\    PSST-REASON@         ( store -- reason )
\    PSST-IDENTITY        ( store -- id )
\    PSST-RETAIN@         ( store -- n )
\    PSST-SERIAL@         ( store -- n )
\    PSST-SCRIPT-COUNT@   ( store -- n )
\    PSST-SCRIPT-NTH      ( index store -- script )
\    PSST-SCRIPT-FIND     ( rid store -- script|0 )
\    PSST-SCRIPT+         ( rid name-a name-u store -- script status )
\    PSST-SCRIPT-         ( rid store -- )
\    PSST-TRIGGER-COUNT@  ( store -- n )
\    PSST-TRIGGER-NTH     ( index store -- trigger )
\    PSST-TRIGGER-FIND    ( script-rid key store -- trigger|0 )
\    PSST-TRIGGER+        ( script-rid key store -- trigger status )
\    PSST-TRIGGER-        ( trigger store -- )
\    PSST-SAVE            ( store -- status )
\    PSST-RUN-COUNT@      ( store -- n )
\    PSST-RUN-NTH         ( index store -- run )
\    PSST-RUN-FIND        ( key store -- run|0 )
\    PSST-RUN-SERIAL      ( serial store -- run|0 )
\    PSST-RUN-IDENTITY?   ( script-rid identity store -- run|0 )
\    PSST-RUN-NEW         ( script-rid kind trigger identity change-a
\                           change-u now store -- run status )
\    PSST-RUN-PUT         ( run store -- status )
\    PSST-RUN-DROP        ( run store -- status )
\    PSST-PRUNE           ( script-rid store -- status )
\    PSST-LOG+            ( index status flags run -- status )
\ =====================================================================

PROVIDED akashic-pscript-store

REQUIRE ../identity.f
REQUIRE ../../math/sha3.f
REQUIRE ../../math/entropy.f
REQUIRE ../../utils/checked-record.f
REQUIRE ../../utils/fs/vfs.f
REQUIRE ../../utils/fs/vfs-replace.f
REQUIRE ../../utils/fs/place-replace.f
REQUIRE ../../utils/fs/place-list.f
REQUIRE ../../utils/record-table.f
REQUIRE ../../utils/blob-slot.f
REQUIRE ../../utils/string.f
REQUIRE ../../interop/scheduled-dispatch.f

0 CONSTANT PSST-S-OK
1 CONSTANT PSST-S-INVALID
2 CONSTANT PSST-S-NOMEM
3 CONSTANT PSST-S-IO
4 CONSTANT PSST-S-BLOCKED
5 CONSTANT PSST-S-STATE
6 CONSTANT PSST-S-ENTROPY
7 CONSTANT PSST-S-NOT-FOUND
8 CONSTANT PSST-S-READ-ONLY     \ the store's place takes no changes
9 CONSTANT PSST-S-FULL          \ the volume has no room for a file

\ Store states.
0 CONSTANT PSST-CLOSED
1 CONSTANT PSST-READY
2 CONSTANT PSST-BLOCKED

\ Why a store is blocked.
1 CONSTANT PSST-R-CORRUPT       \ a file failed its checks
2 CONSTANT PSST-R-FUTURE        \ a newer format than this code reads
3 CONSTANT PSST-R-UNCERTAIN     \ a replacement's outcome is unknown
4 CONSTANT PSST-R-IO            \ a file could not be read into memory
5 CONSTANT PSST-R-READ-ONLY     \ a replacement cut off waits for a writable place

\ Ended runs a new store keeps per script.
32 CONSTANT PSST-DEFAULT-RETAIN

\ =====================================================================
\  Records
\ =====================================================================

\ A script:
\    +0 RID   +32 the digest of what was last approved of it, or zero
\   +64 the permission granted for it, or zero   +96 its revision
\  +104 the script's revision   +112 flags   +120 its name's blob slot
\  +136 zero to 144
144 CONSTANT PSST-SCRIPT-SIZE
: PSST-S.RID         ( script -- rid ) ;
: PSST-S.DIGEST      ( script -- digest ) 32 + ;
: PSST-S.PERMISSION  ( script -- rid ) 64 + ;
: PSST-S.PREVISION   ( script -- a ) 96 + ;
: PSST-S.REVISION    ( script -- a ) 104 + ;
: PSST-S.FLAGS       ( script -- a ) 112 + ;
120 CONSTANT _PSST-S-NAME
: PSST-S.NAME        ( script -- slot ) _PSST-S-NAME + ;
: _PSST-S.ZERO       ( script -- a ) 136 + ;
: PSST-NAME$         ( script -- address length ) PSST-S.NAME BSLOT$ ;

\ A script's flags.
1 CONSTANT PSST-SF-DISABLED     \ the person disabled it

\ A trigger:
\    +0 its script's RID   +32 its key   +64 flags
\   +72 the cursor's blob slot   +88 the feed's end's blob slot
\  +104 zero to 112
112 CONSTANT PSST-TRIGGER-SIZE
: PSST-T.SCRIPT      ( trigger -- rid ) ;
: PSST-T.KEY         ( trigger -- key ) 32 + ;
: PSST-T.FLAGS       ( trigger -- a ) 64 + ;
72 CONSTANT _PSST-T-CURSOR
88 CONSTANT _PSST-T-END
: PSST-T.CURSOR      ( trigger -- slot ) _PSST-T-CURSOR + ;
: PSST-T.END         ( trigger -- slot ) _PSST-T-END + ;
: _PSST-T.ZERO       ( trigger -- a ) 104 + ;

\ A trigger's flags.
1 CONSTANT PSST-TF-GAP          \ the owner no longer kept changes it had not given
2 CONSTANT PSST-TF-HELD         \ its changes passed the script's backlog
4 CONSTANT PSST-TF-PLACED       \ its cursor has its first place
7 CONSTANT _PSST-TF-KNOWN

\ The header:
\    +0 the store's identity (32 bytes)   +32 the next run's serial
\   +40 ended runs kept per script   +48 scripts   +56 triggers
64 CONSTANT PSST-HEADER-SIZE
: PSST-H.STORE-ID    ( header -- id ) ;
: PSST-H.SERIAL      ( header -- a ) 32 + ;
: PSST-H.RETAIN      ( header -- a ) 40 + ;
: _PSST-H.SCRIPTS    ( header -- a ) 48 + ;
: _PSST-H.TRIGGERS   ( header -- a ) 56 + ;

\ A run:
\    +0 serial   +8 phase   +16 outcome   +24 reason   +32 its script's RID
\   +64 dispatch key   +96 the identity of the change it serves
\  +128 the key of the trigger that recorded it, or zero
\  +160 the permission it started under, or zero   +192 its revision
\  +200 occurrence kind   +208 recorded   +216 started   +224 ended (wall
\       ms, 0 when unknown)   +232 steps   +240 calls   +248 changes made
\  +256 flags   +264 the note's blob slot   +280 the change's
\  +296 the calls', to 312
312 CONSTANT PSST-RUN-SIZE
: PSST-R.SERIAL      ( run -- a ) ;
: PSST-R.PHASE       ( run -- a ) 8 + ;
: PSST-R.OUTCOME     ( run -- a ) 16 + ;
: PSST-R.REASON      ( run -- a ) 24 + ;
: PSST-R.SCRIPT      ( run -- rid ) 32 + ;
: PSST-R.KEY         ( run -- key ) 64 + ;
: PSST-R.IDENTITY    ( run -- digest ) 96 + ;
: PSST-R.TRIGGER     ( run -- key ) 128 + ;
: PSST-R.PERMISSION  ( run -- rid ) 160 + ;
: PSST-R.PREVISION   ( run -- a ) 192 + ;
: PSST-R.KIND        ( run -- a ) 200 + ;
: PSST-R.RECORDED    ( run -- a ) 208 + ;
: PSST-R.STARTED     ( run -- a ) 216 + ;
: PSST-R.ENDED       ( run -- a ) 224 + ;
: PSST-R.STEPS       ( run -- a ) 232 + ;
: PSST-R.CALLS       ( run -- a ) 240 + ;
: PSST-R.CHANGES     ( run -- a ) 248 + ;
: PSST-R.FLAGS       ( run -- a ) 256 + ;
264 CONSTANT _PSST-R-NOTE
280 CONSTANT _PSST-R-CHANGE
296 CONSTANT _PSST-R-LOG
: PSST-R.NOTE        ( run -- slot ) _PSST-R-NOTE + ;
: PSST-R.CHANGE      ( run -- slot ) _PSST-R-CHANGE + ;
: PSST-R.LOG         ( run -- slot ) _PSST-R-LOG + ;

\ A run's phases.
1 CONSTANT PSST-WAITING         \ recorded; the broker has not handed it over
2 CONSTANT PSST-STARTED         \ handed over; its steps may have run
3 CONSTANT PSST-ENDED

\ A run's flags.
1 CONSTANT PSST-RF-CHANGING     \ a change it asked for was sent, its end not recorded
2 CONSTANT PSST-RF-SETTLED      \ an indeterminate run the person has run again
3 CONSTANT _PSST-RF-KNOWN

\ A call in a run's log: the operation's place among those the script
\ holds, the request's status (a CBUS-S- value), and flags.
24 CONSTANT PSST-LOG-SIZE
1 CONSTANT PSST-LF-CHANGE       \ the operation changes something
2 CONSTANT PSST-LF-SUPPRESSED   \ its result passed its bound and went as null
3 CONSTANT _PSST-LF-KNOWN

: PSST-LOG-N  ( run -- n ) PSST-R.LOG 8 + @ PSST-LOG-SIZE / ;
\ Call INDEX of RUN's log: its operation, status and flags.
: PSST-LOG@  ( index run -- operation status flags )
    PSST-R.LOG @ SWAP PSST-LOG-SIZE * + DUP @ OVER 8 + @ ROT 16 + @ ;

: _PSST-STATE-MAGIC$  ( -- address length ) S" AKPSCRST" ;
: _PSST-RUN-MAGIC$    ( -- address length ) S" AKPSCRUN" ;
1 CONSTANT _PSST-FORMAT

: _PSST-ZERO?  ( address length -- flag )
    BEGIN DUP WHILE
        OVER C@ IF 2DROP 0 EXIT THEN
        1- SWAP 1+ SWAP
    REPEAT
    2DROP -1 ;

\ Wipes and frees U bytes at ADDRESS.
: _PSST-WIPE-FREE  ( address u -- ) OVER SWAP 0 FILL FREE ;

\ =====================================================================
\  The store descriptor
\ =====================================================================

0x5254535453435350 CONSTANT _PSST-MAGIC  \ "PSCSTSTR"

  0 CONSTANT _PSST-MAGIC-OFF
  8 CONSTANT _PSST-SELF
 16 CONSTANT _PSST-PLACE
 24 CONSTANT _PSST-STATE
 32 CONSTANT _PSST-REASON
 40 CONSTANT _PSST-GENERATION   \ the state file's
 48 CONSTANT _PSST-SCRIPTS      \ RTAB-SIZE bytes
 72 CONSTANT _PSST-TRIGGERS     \ RTAB-SIZE bytes
 96 CONSTANT _PSST-RUNS         \ RTAB-SIZE bytes, by serial
120 CONSTANT _PSST-SERIALS      \ RTAB-SIZE bytes: OPEN's listing
144 CONSTANT _PSST-HEADER
_PSST-HEADER PSST-HEADER-SIZE + CONSTANT _PSST-PATH   \ "/script-runs/r" and digits
_PSST-PATH 40 + CONSTANT _PSST-KEPT-ID       \ the identity while the state file reloads
_PSST-KEPT-ID 32 + CONSTANT _PSST-LISTED     \ OPEN saw a replacement's companions
_PSST-LISTED 8 + CONSTANT _PSST-HAS-FOLDER   \ the folder is there
_PSST-HAS-FOLDER 8 + CONSTANT _PSST-WRITING  \ the run whose file is written
\ Scratch: a digest, the payload a check reads, its tag, and its blob's
\ cursor.
_PSST-WRITING 8 + CONSTANT _PSST-SCRATCH
_PSST-SCRATCH 32 + CONSTANT _PSST-PAYLOAD
_PSST-PAYLOAD 8 + CONSTANT _PSST-TAG
_PSST-TAG 8 + CONSTANT _PSST-CURSOR
\ The checked-record callbacks see the store up to here.
_PSST-CURSOR BSLOT-CURSOR-SIZE + CONSTANT _PSST-CONTEXT-U
_PSST-CONTEXT-U CONSTANT _PSST-REPL
_PSST-REPL VREPL-SIZE + 7 + -8 AND CONSTANT _PSST-STATE-SPEC
_PSST-STATE-SPEC CREC-SPEC-SIZE + 7 + -8 AND CONSTANT _PSST-RUN-SPEC
_PSST-RUN-SPEC CREC-SPEC-SIZE + 7 + -8 AND CONSTANT _PSST-WORK
_PSST-WORK CREC-WORK-SIZE + 7 + -8 AND CONSTANT PSST-SIZE

: _PSST.MAGIC       ( store -- a ) _PSST-MAGIC-OFF + ;
: _PSST.SELF        ( store -- a ) _PSST-SELF + ;
: _PSST.PLACE       ( store -- a ) _PSST-PLACE + ;
: _PSST.STATE       ( store -- a ) _PSST-STATE + ;
: _PSST.REASON      ( store -- a ) _PSST-REASON + ;
: _PSST.GENERATION  ( store -- a ) _PSST-GENERATION + ;
: _PSST.SCRIPTS     ( store -- table ) _PSST-SCRIPTS + ;
: _PSST.TRIGGERS    ( store -- table ) _PSST-TRIGGERS + ;
: _PSST.RUNS        ( store -- table ) _PSST-RUNS + ;
: _PSST.SERIALS     ( store -- table ) _PSST-SERIALS + ;
: _PSST.HEADER      ( store -- header ) _PSST-HEADER + ;
: _PSST.PATH        ( store -- a ) _PSST-PATH + ;
: _PSST.KEPT-ID     ( store -- a ) _PSST-KEPT-ID + ;
: _PSST.LISTED      ( store -- a ) _PSST-LISTED + ;
: _PSST.HAS-FOLDER  ( store -- a ) _PSST-HAS-FOLDER + ;
: _PSST.WRITING     ( store -- a ) _PSST-WRITING + ;
: _PSST.SCRATCH     ( store -- a ) _PSST-SCRATCH + ;
: _PSST.PAYLOAD     ( store -- a ) _PSST-PAYLOAD + ;
: _PSST.TAG         ( store -- a ) _PSST-TAG + ;
: _PSST.CURSOR      ( store -- cursor ) _PSST-CURSOR + ;
: _PSST.REPL        ( store -- replacement ) _PSST-REPL + ;
: _PSST.STATE-SPEC  ( store -- spec ) _PSST-STATE-SPEC + ;
: _PSST.RUN-SPEC    ( store -- spec ) _PSST-RUN-SPEC + ;
: _PSST.WORK        ( store -- work ) _PSST-WORK + ;

: PSST-VALID?  ( store -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _PSST.MAGIC @ _PSST-MAGIC <> IF DROP 0 EXIT THEN
    DUP _PSST.SELF @ = ;

: PSST-STATE@  ( store -- state ) _PSST.STATE @ ;
\ Why a blocked store is blocked; 0 otherwise.
: PSST-REASON@  ( store -- reason ) _PSST.REASON @ ;
\ The store's 32-byte identity, zero until its first file.
: PSST-IDENTITY  ( store -- id ) _PSST.HEADER PSST-H.STORE-ID ;
\ How many ended runs each script keeps.
: PSST-RETAIN@  ( store -- n ) _PSST.HEADER PSST-H.RETAIN @ ;
\ The serial the next run takes.
: PSST-SERIAL@  ( store -- n ) _PSST.HEADER PSST-H.SERIAL @ ;

: PSST-SCRIPT-COUNT@  ( store -- n ) _PSST.SCRIPTS RTAB-COUNT@ ;
: PSST-SCRIPT-NTH  ( index store -- script )
    _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-NTH ;
: PSST-TRIGGER-COUNT@  ( store -- n ) _PSST.TRIGGERS RTAB-COUNT@ ;
: PSST-TRIGGER-NTH  ( index store -- trigger )
    _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-NTH ;
: PSST-RUN-COUNT@  ( store -- n ) _PSST.RUNS RTAB-COUNT@ ;
\ Run INDEX, oldest first.
: PSST-RUN-NTH  ( index store -- run ) _PSST.RUNS PSST-RUN-SIZE RTAB-NTH ;

\ Frees a run's blobs.
: _PSST-RUN-FREE  ( run -- )
    DUP PSST-R.NOTE BSLOT-FREE DUP PSST-R.CHANGE BSLOT-FREE PSST-R.LOG BSLOT-FREE ;

\ Frees the tables and their blobs.
: _PSST-FREE-TABLES  ( store -- )
    DUP _PSST.SCRIPTS PSST-SCRIPT-SIZE _PSST-S-NAME BSLOT-TABLE-FREE
    DUP _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-CURSOR BSLOT-TABLE-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END BSLOT-TABLE-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-FREE
    DUP _PSST.RUNS PSST-RUN-SIZE _PSST-R-NOTE BSLOT-TABLE-FREE
    DUP _PSST.RUNS PSST-RUN-SIZE _PSST-R-CHANGE BSLOT-TABLE-FREE
    DUP _PSST.RUNS PSST-RUN-SIZE _PSST-R-LOG BSLOT-TABLE-FREE
    DUP _PSST.RUNS PSST-RUN-SIZE RTAB-FREE
    _PSST.SERIALS 8 RTAB-FREE ;

\ Blocking frees the tables: a blocked store holds nothing to trust.
: _PSST-BLOCK!  ( reason store -- )
    DUP _PSST-FREE-TABLES
    DUP _PSST.HEADER PSST-HEADER-SIZE 0 FILL
    PSST-BLOCKED OVER _PSST.STATE !
    _PSST.REASON ! ;

\ OK when the store can take an operation.
: _PSST-READY  ( store -- status )
    DUP PSST-VALID? 0= IF DROP PSST-S-INVALID EXIT THEN
    PSST-STATE@ DUP PSST-READY = IF DROP PSST-S-OK EXIT THEN
    PSST-BLOCKED = IF PSST-S-BLOCKED ELSE PSST-S-STATE THEN ;

\ The store's identity, drawn from the entropy source when its first
\ file needs it.  Every file then carries it.
: _PSST-IDENTITY!  ( store -- status )
    PSST-IDENTITY
    DUP RID-ZERO? 0= IF DROP PSST-S-OK EXIT THEN
    DUP RID-SIZE ENTROPY-FILL ENTROPY-S-OK <> IF
        RID-CLEAR PSST-S-ENTROPY EXIT
    THEN
    RID-ZERO? IF PSST-S-ENTROPY ELSE PSST-S-OK THEN ;

\ =====================================================================
\  Paths
\ =====================================================================

: _PSST-STATE-PATH$   ( -- address length ) S" /script-runner.bin" ;
: _PSST-FOLDER$       ( -- address length ) S" /script-runs" ;
\ "/r" and up to 19 digits.
21 CONSTANT _PSST-NAME-ROOM

\ The path of the file of the run with SERIAL, in the store's block.
: _PSST-RUN-PATH$  ( serial store -- address length )
    >R NUM>STR                                        ( digits u )
    _PSST-FOLDER$ R@ _PSST.PATH SWAP MOVE
    R@ _PSST.PATH _PSST-FOLDER$ NIP +                 ( digits u at )
    [CHAR] / OVER C! [CHAR] r OVER 1+ C!
    2 + SWAP DUP >R MOVE                              ( ; R: store u )
    R> _PSST-FOLDER$ NIP + 2 + R> _PSST.PATH SWAP ;

\ The serial a run's file name gives, or 0 for any other name: r and a
\ positive serial in decimal, without leading zeros.
: _PSST-NAME-SERIAL  ( name-a name-u -- serial|0 )
    DUP 2 < OVER _PSST-NAME-ROOM > OR IF 2DROP 0 EXIT THEN
    OVER C@ [CHAR] r <> IF 2DROP 0 EXIT THEN
    1 /STRING
    OVER C@ [CHAR] 0 = IF 2DROP 0 EXIT THEN
    0 -ROT                                            ( n a u )
    0 ?DO
        DUP I + C@ [CHAR] 0 - DUP 0< OVER 9 > OR IF
            2DROP DROP 0 UNLOOP EXIT
        THEN                                          ( n a digit )
        ROT DUP 922337203685477580 > IF
            2DROP DROP 0 UNLOOP EXIT
        THEN
        10 * + DUP 0< IF 2DROP 0 UNLOOP EXIT THEN SWAP
    LOOP
    DROP ;

\ Whether NAME is one of a replacement's companions: a stage, a backup or
\ a marker (vfs-replace.f's derived names).
: _PSST-COMPANION?  ( name-a name-u -- flag )
    VREPL-DERIVED-NAME-LEN <> IF DROP 0 EXIT THEN
    DUP C@ [CHAR] . <> IF DROP 0 EXIT THEN
    DUP 2 + C@ [CHAR] - <> IF DROP 0 EXIT THEN
    1+ C@ DUP [CHAR] s = OVER [CHAR] b = OR SWAP [CHAR] m = OR ;

\ Binds the store's replacement to PATH in its place: 0, or why not.
: _PSST-BIND  ( path-a path-u store -- status )
    >R R@ _PSST.PLACE @ DUP PLACE-WRITABLE? R> _PSST.REPL PLACE-VREPL!
    IF PSST-S-IO ELSE PSST-S-OK THEN ;

\ =====================================================================
\  The state file
\ =====================================================================
\  OPEN checks the file it reads, and each save the file it writes.
\  While a check runs, the store holds the payload it reads.

: _PSST-P-SCRIPTS  ( payload -- scripts ) PSST-HEADER-SIZE + ;
: _PSST-P-TRIGGERS  ( payload -- triggers )
    DUP _PSST-H.SCRIPTS @ PSST-SCRIPT-SIZE * SWAP _PSST-P-SCRIPTS + ;
: _PSST-P-BLOB  ( payload -- region )
    DUP _PSST-H.TRIGGERS @ PSST-TRIGGER-SIZE * SWAP _PSST-P-TRIGGERS + ;
: _PSST-P-SCRIPT  ( index payload -- script )
    _PSST-P-SCRIPTS SWAP PSST-SCRIPT-SIZE * + ;
: _PSST-P-TRIGGER  ( index payload -- trigger )
    _PSST-P-TRIGGERS SWAP PSST-TRIGGER-SIZE * + ;

VARIABLE _PSSV-S
VARIABLE _PSSV-U

\ The counts fit the payload with room for its blob region, dividing so no
\ count can wrap; the region's size, or -1.
: _PSST-STATE-GEOMETRY  ( payload payload-u -- blob-u )
    PSST-HEADER-SIZE - DUP 0< IF NIP EXIT THEN        ( payload rest )
    OVER _PSST-H.SCRIPTS @ DUP 0< IF 2DROP DROP -1 EXIT THEN
    OVER PSST-SCRIPT-SIZE / > IF 2DROP -1 EXIT THEN
    OVER _PSST-H.SCRIPTS @ PSST-SCRIPT-SIZE * -       ( payload rest' )
    OVER _PSST-H.TRIGGERS @ DUP 0< IF 2DROP DROP -1 EXIT THEN
    OVER PSST-TRIGGER-SIZE / > IF 2DROP -1 EXIT THEN
    SWAP _PSST-H.TRIGGERS @ PSST-TRIGGER-SIZE * - ;

\ An identity, a serial counter past zero, and a retain count past zero.
: _PSST-HEADER-OK?  ( payload -- flag )
    DUP PSST-H.STORE-ID RID-ZERO? IF DROP 0 EXIT THEN
    DUP PSST-H.SERIAL @ 1 < IF DROP 0 EXIT THEN
    PSST-H.RETAIN @ 0> ;

\ A script: a RID, a revision, known flags, a permission and its revision
\ together, and zero reserved bytes.
: _PSST-SCRIPT-OK?  ( script -- flag )
    DUP PSST-S.RID RID-ZERO? IF DROP 0 EXIT THEN
    DUP PSST-S.REVISION @ 1 < IF DROP 0 EXIT THEN
    DUP PSST-S.FLAGS @ PSST-SF-DISABLED INVERT AND IF DROP 0 EXIT THEN
    DUP _PSST-S.ZERO 8 _PSST-ZERO? 0= IF DROP 0 EXIT THEN
    DUP PSST-S.PERMISSION RID-ZERO? IF
        PSST-S.PREVISION @ 0= EXIT
    THEN
    PSST-S.PREVISION @ 0> ;

\ Whether the payload holds a script whose RID is at RID.
: _PSST-P-HAS-SCRIPT?  ( rid -- flag )
    _PSSV-S @ _PSST.PAYLOAD @ DUP _PSST-P-SCRIPTS
    SWAP _PSST-H.SCRIPTS @ PSST-SCRIPT-SIZE RTAB-SEARCH NIP ;

VARIABLE _PSSV-T

\ A trigger: one of the payload's scripts, a key, known flags, zero
\ reserved bytes, and no other trigger of its script with its key after
\ it.
: _PSST-TRIGGER-OK?  ( index -- flag )
    DUP _PSSV-S @ _PSST.PAYLOAD @ _PSST-P-TRIGGER _PSSV-T !
    _PSSV-T @ PSST-T.SCRIPT _PSST-P-HAS-SCRIPT? 0= IF DROP 0 EXIT THEN
    _PSSV-T @ PSST-T.KEY 32 _PSST-ZERO? IF DROP 0 EXIT THEN
    _PSSV-T @ PSST-T.FLAGS @ _PSST-TF-KNOWN INVERT AND IF DROP 0 EXIT THEN
    _PSSV-T @ _PSST-T.ZERO 8 _PSST-ZERO? 0= IF DROP 0 EXIT THEN
    _PSSV-S @ _PSST.PAYLOAD @ _PSST-H.TRIGGERS @ SWAP 1+ ?DO
        I _PSSV-S @ _PSST.PAYLOAD @ _PSST-P-TRIGGER
        DUP PSST-T.SCRIPT _PSSV-T @ PSST-T.SCRIPT RID=
        SWAP PSST-T.KEY _PSSV-T @ PSST-T.KEY RID= AND IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

\ The blob region holds exactly the scripts' names, every one of them
\ named, then the triggers' cursors and ends.
: _PSST-STATE-BLOBS-OK?  ( blob-u -- flag )
    _PSSV-S @ _PSST.PAYLOAD @ DUP _PSST-P-BLOB _PSSV-U @
        _PSSV-S @ _PSST.CURSOR BSLOT-CURSOR-INIT
    DUP _PSST-H.SCRIPTS @ 0 ?DO
        I OVER _PSST-P-SCRIPT PSST-S.NAME _PSSV-S @ _PSST.CURSOR BSLOT-NEXT NIP
        0= IF 2DROP 0 UNLOOP EXIT THEN
    LOOP
    DUP _PSST-H.TRIGGERS @ 0 ?DO
        I OVER _PSST-P-TRIGGER
        DUP PSST-T.CURSOR _PSSV-S @ _PSST.CURSOR BSLOT-NEXT 2DROP
        PSST-T.END _PSSV-S @ _PSST.CURSOR BSLOT-NEXT 2DROP
    LOOP
    DROP _PSSV-S @ _PSST.CURSOR BSLOT-AT@ = ;

\ The state file's checked-record callbacks.  The context is the store's
\ head.  Scripts ascend by RID, each sound; triggers are sound.
: _PSST-STATE-VALIDATE  ( store store-u payload payload-u tag -- status )
    DROP 2SWAP DROP _PSSV-S !                 ( payload payload-u )
    OVER _PSSV-S @ _PSST.PAYLOAD !
    _PSST-STATE-GEOMETRY DUP 0< IF DROP CREC-S-SEMANTIC EXIT THEN _PSSV-U !
    _PSSV-S @ _PSST.PAYLOAD @
    DUP _PSST-HEADER-OK? 0= IF DROP CREC-S-SEMANTIC EXIT THEN
    DUP _PSST-P-SCRIPTS OVER _PSST-H.SCRIPTS @ PSST-SCRIPT-SIZE
        RTAB-ASCENDING? 0= IF DROP CREC-S-SEMANTIC EXIT THEN
    DUP _PSST-H.SCRIPTS @ 0 ?DO
        I OVER _PSST-P-SCRIPT _PSST-SCRIPT-OK? 0= IF
            DROP CREC-S-SEMANTIC UNLOOP EXIT
        THEN
    LOOP
    _PSST-H.TRIGGERS @ 0 ?DO
        I _PSST-TRIGGER-OK? 0= IF CREC-S-SEMANTIC UNLOOP EXIT THEN
    LOOP
    _PSSV-U @ _PSST-STATE-BLOBS-OK? IF CREC-S-OK ELSE CREC-S-SEMANTIC THEN ;

\ The bytes the state file takes after its envelope.
: _PSST-STATE-U  ( store -- payload-u )
    DUP PSST-SCRIPT-COUNT@ PSST-SCRIPT-SIZE * PSST-HEADER-SIZE +
    OVER PSST-TRIGGER-COUNT@ PSST-TRIGGER-SIZE * +
    OVER _PSST.SCRIPTS PSST-SCRIPT-SIZE _PSST-S-NAME BSLOT-TABLE-U +
    OVER _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-CURSOR BSLOT-TABLE-U +
    SWAP _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END BSLOT-TABLE-U + ;

: _PSST-STATE-ENCODE  ( store store-u payload payload-u tag -- status )
    DROP ROT DROP                             ( store payload payload-u )
    >R
    OVER _PSST.HEADER OVER PSST-HEADER-SIZE MOVE
    OVER PSST-SCRIPT-COUNT@ OVER _PSST-H.SCRIPTS !
    OVER PSST-TRIGGER-COUNT@ OVER _PSST-H.TRIGGERS !
    DUP _PSST-P-SCRIPTS 2 PICK _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-PUT
    2 PICK _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-PUT DROP
    DUP _PSST-P-BLOB OVER - R> SWAP -          ( store payload blob-u )
    OVER _PSST-P-BLOB SWAP 3 PICK _PSST.CURSOR BSLOT-CURSOR-INIT
    DUP _PSST-P-SCRIPTS OVER _PSST-H.SCRIPTS @ PSST-SCRIPT-SIZE _PSST-S-NAME
        5 PICK _PSST.CURSOR BSLOT-PUT-RECORDS
    DUP _PSST-P-TRIGGERS OVER _PSST-H.TRIGGERS @ 0 ?DO
        DUP I PSST-TRIGGER-SIZE * + DUP PSST-T.CURSOR 4 PICK _PSST.CURSOR BSLOT-PUT
        PSST-T.END 3 PICK _PSST.CURSOR BSLOT-PUT
    LOOP
    DROP 2DROP CREC-S-OK ;

\ An empty store: the serial counter at one, the default retain count,
\ no identity yet.
: _PSST-FRESH  ( store -- )
    0 OVER _PSST.GENERATION !
    _PSST.HEADER DUP PSST-HEADER-SIZE 0 FILL
    1 OVER PSST-H.SERIAL ! PSST-DEFAULT-RETAIN SWAP PSST-H.RETAIN ! ;

VARIABLE _PSSK-S
VARIABLE _PSSK-P

\ Takes the checked state file's tables and generation.  A failure leaves
\ the tables empty and answers NOMEM.
: _PSST-STATE-TAKE  ( store -- status )
    _PSSK-S !
    _PSSK-S @ _PSST.WORK CREC-TAG@ _PSSK-S @ _PSST.GENERATION !
    _PSSK-S @ _PSST.WORK CREC-PAYLOAD$ DROP _PSSK-P !
    _PSSK-P @ _PSSK-S @ _PSST.HEADER PSST-HEADER-SIZE MOVE
    0 _PSSK-S @ _PSST.HEADER _PSST-H.SCRIPTS !
    0 _PSSK-S @ _PSST.HEADER _PSST-H.TRIGGERS !
    _PSSK-P @ _PSST-P-SCRIPTS _PSSK-P @ _PSST-H.SCRIPTS @
        _PSSK-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-TAKE IF PSST-S-NOMEM EXIT THEN
    _PSSK-P @ _PSST-P-TRIGGERS _PSSK-P @ _PSST-H.TRIGGERS @
        _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-TAKE IF
        0 _PSSK-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE _PSST-S-NAME BSLOT-TABLE-FORGET
        PSST-S-NOMEM EXIT
    THEN
    _PSSK-P @ _PSST-P-BLOB
    DUP _PSSK-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE _PSST-S-NAME BSLOT-TABLE-OWN
    IF
        DROP 0 _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-CURSOR
            BSLOT-TABLE-FORGET
        0 _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END BSLOT-TABLE-FORGET
        PSST-S-NOMEM EXIT
    THEN
    DUP _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-CURSOR BSLOT-TABLE-OWN
    IF
        DROP 0 _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END
            BSLOT-TABLE-FORGET
        PSST-S-NOMEM EXIT
    THEN
    _PSSK-S @ _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END BSLOT-TABLE-OWN
    IF PSST-S-NOMEM ELSE PSST-S-OK THEN ;

\ The state file open for reading, or 0 when it does not exist.
: _PSST-OPEN-READ  ( store -- fd|0 status )
    >R _PSST-STATE-PATH$ VFS-FF-READ R> _PSST.PLACE @ PLACE-OPEN
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF 0 PSST-S-OK ELSE 0 PSST-S-IO THEN
        EXIT
    THEN
    PSST-S-OK ;

\ Reads FD whole into a block of its own: the block and its length, or
\ 0 0 and why not.  FD is closed either way.
: _PSST-READ-ALL  ( fd -- buffer u status )
    DUP VFS-SIZE                                      ( fd size )
    DUP CREC-HEADER-SIZE < IF DROP VFS-CLOSE? DROP 0 0 PSST-S-INVALID EXIT THEN
    DUP ALLOCATE IF 2DROP VFS-CLOSE? DROP 0 0 PSST-S-NOMEM EXIT THEN
    2DUP SWAP 4 PICK VFS-READ-EXACT                   ( fd size buffer ior )
    3 PICK VFS-CLOSE? DROP
    IF SWAP _PSST-WIPE-FREE DROP 0 0 PSST-S-IO EXIT THEN
    ROT DROP SWAP PSST-S-OK ;

\ Why a file that could not be taken blocks the store.
: _PSST-READ-REASON  ( status -- reason )
    PSST-S-INVALID = IF PSST-R-CORRUPT ELSE PSST-R-IO THEN ;

\ Reads the state file into the empty tables.  A missing file leaves an
\ empty store; one that fails its checks or cannot be read blocks it.
\ Fails only for want of memory.
: _PSST-STATE-LOAD  ( store -- status )
    DUP _PSST-OPEN-READ ?DUP IF
        NIP DROP PSST-R-IO SWAP _PSST-BLOCK! PSST-S-OK EXIT
    THEN                                              ( store fd|0 )
    ?DUP 0= IF _PSST-FRESH PSST-S-OK EXIT THEN
    _PSST-READ-ALL ?DUP IF                            ( store buffer u status )
        NIP NIP DUP PSST-S-NOMEM = IF NIP EXIT THEN
        _PSST-READ-REASON SWAP _PSST-BLOCK! PSST-S-OK EXIT
    THEN
    2DUP 4 PICK >R R@ _PSST-CONTEXT-U 2SWAP R@ _PSST.STATE-SPEC R> _PSST.WORK
        CREC-VALIDATE                                 ( store buffer u crec )
    ?DUP IF
        >R _PSST-WIPE-FREE R>
        CREC-S-UNSUPPORTED = IF PSST-R-FUTURE ELSE PSST-R-CORRUPT THEN
        SWAP _PSST-BLOCK! PSST-S-OK EXIT
    THEN
    ROT _PSST-STATE-TAKE >R _PSST-WIPE-FREE R> ;

\ Finishes or undoes an interrupted replacement of the file at PATH.  One
\ nobody can resolve blocks the store; false then.
: _PSST-RECOVER-PATH  ( path-a path-u store -- flag )
    >R R@ _PSST-BIND IF PSST-R-IO R> _PSST-BLOCK! 0 EXIT THEN
    R@ _PSST.REPL ['] VREPL-RECOVER CATCH IF DROP VREPL-S-RECOVERY THEN
    DUP VREPL-S-READ-ONLY = IF DROP PSST-R-READ-ONLY R> _PSST-BLOCK! 0 EXIT THEN
    DUP VREPL-S-OK = OVER VREPL-S-ROLLED-BACK = OR
    SWAP VREPL-S-COMMITTED-CLEANUP = OR IF R> DROP -1 EXIT THEN
    PSST-R-UNCERTAIN R> _PSST-BLOCK! 0 ;

\ The store after a replacement: one more write, the place refusing it, a
\ failure that changed nothing, or blocked when nobody can tell which.
: _PSST-REPLACED  ( vrepl-status store -- status )
    OVER VREPL-S-OK = 2 PICK VREPL-S-COMMITTED-CLEANUP = OR IF 2DROP PSST-S-OK EXIT THEN
    OVER VREPL-S-READ-ONLY = IF 2DROP PSST-S-READ-ONLY EXIT THEN
    OVER VREPL-S-NOMEM = IF 2DROP PSST-S-NOMEM EXIT THEN
    OVER VREPL-S-IO = 2 PICK VREPL-S-CONFLICT = OR
    2 PICK VREPL-S-BUSY = OR 2 PICK VREPL-S-INVALID = OR IF
        2DROP PSST-S-IO EXIT
    THEN
    NIP PSST-R-UNCERTAIN SWAP _PSST-BLOCK! PSST-S-BLOCKED ;

VARIABLE _PSSE-U
VARIABLE _PSSE-TAG
VARIABLE _PSSE-SPEC
VARIABLE _PSSE-S
VARIABLE _PSSE-CAP
VARIABLE _PSSE-REC

\ The bytes of a file of payload U, tagged TAG, under SPEC, encoded and
\ then checked as OPEN would check them.  The caller wipes and frees the
\ record.
: _PSST-ENCODE-FILE  ( u tag spec store -- record record-u status )
    _PSSE-S ! _PSSE-SPEC ! _PSSE-TAG ! _PSSE-U !
    _PSSE-U @ _PSSE-SPEC @ CREC-MEASURE IF DROP 0 0 PSST-S-INVALID EXIT THEN
    _PSSE-CAP !
    _PSSE-CAP @ ALLOCATE IF DROP 0 0 PSST-S-NOMEM EXIT THEN _PSSE-REC !
    _PSSE-S @ _PSST-CONTEXT-U _PSSE-U @ _PSSE-TAG @ _PSSE-REC @ _PSSE-CAP @
        _PSSE-SPEC @ _PSSE-S @ _PSST.WORK CREC-ENCODE
    IF DROP _PSSE-REC @ _PSSE-CAP @ _PSST-WIPE-FREE 0 0 PSST-S-INVALID EXIT THEN
    _PSSE-S @ _PSST-CONTEXT-U _PSSE-REC @ 3 PICK _PSSE-SPEC @ _PSSE-S @ _PSST.WORK
        CREC-VALIDATE
    IF DROP _PSSE-REC @ _PSSE-CAP @ _PSST-WIPE-FREE 0 0 PSST-S-INVALID EXIT THEN
    _PSSE-REC @ SWAP PSST-S-OK ;

\ Replaces the file at PATH with RECORD, which it then wipes and frees:
\ the status, and whether a refusal was for want of room.
VARIABLE _PSSW-NOSPC
: _PSST-REPLACE  ( record record-u path-a path-u store -- status no-room? )
    >R R@ _PSST-BIND IF _PSST-WIPE-FREE R> DROP PSST-S-IO 0 EXIT THEN
    R@ _PSST.REPL VREPL.VFS @ VFS-NOSPC-COUNT@ _PSSW-NOSPC !
    2DUP R@ _PSST.REPL ['] VREPL-REPLACE CATCH IF 2DROP DROP VREPL-S-UNCERTAIN THEN
    >R _PSST-WIPE-FREE R>
    DUP VREPL-S-IO = IF
        _PSSW-NOSPC @ R@ _PSST.REPL VREPL.VFS @ VFS-RECLAIM-NOSPC?
    ELSE
        0
    THEN
    SWAP R> _PSST-REPLACED SWAP ;

\ Drops what memory holds of the scripts and triggers and reads the state
\ file again, returning STATUS.  A file that can no longer be read blocks
\ the store.
: _PSST-RELOAD  ( status store -- status )
    DUP _PSST.SCRIPTS PSST-SCRIPT-SIZE _PSST-S-NAME BSLOT-TABLE-FREE
    DUP _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-CURSOR BSLOT-TABLE-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE _PSST-T-END BSLOT-TABLE-FREE
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-FREE
    \ The serial counter and identity stay what the runs' files need.
    DUP PSST-IDENTITY OVER _PSST.KEPT-ID RID-COPY
    DUP _PSST.HEADER PSST-H.SERIAL @ >R
    DUP ['] _PSST-STATE-LOAD CATCH IF DROP PSST-S-NOMEM THEN
    IF R> DROP PSST-R-IO SWAP _PSST-BLOCK! DROP PSST-S-BLOCKED EXIT THEN
    DUP PSST-STATE@ PSST-BLOCKED = IF R> DROP DROP DROP PSST-S-BLOCKED EXIT THEN
    R> OVER _PSST.HEADER PSST-H.SERIAL DUP @ ROT MAX SWAP !
    DUP PSST-IDENTITY RID-ZERO? IF DUP _PSST.KEPT-ID OVER PSST-IDENTITY RID-COPY THEN
    DROP ;

\ Writes the scripts and triggers as the next generation of the state
\ file.  Any failure reloads the last committed file, undoing the edits;
\ one whose outcome is unknown blocks the store instead.
: PSST-SAVE  ( store -- status )
    DUP _PSST-READY ?DUP IF NIP EXIT THEN
    DUP _PSST-IDENTITY! ?DUP IF SWAP _PSST-RELOAD EXIT THEN
    DUP _PSST-STATE-U OVER _PSST.GENERATION @ 1+ 2 PICK _PSST.STATE-SPEC 3 PICK
        _PSST-ENCODE-FILE ?DUP IF NIP NIP SWAP _PSST-RELOAD EXIT THEN
    _PSST-STATE-PATH$ 4 PICK _PSST-REPLACE DROP     ( store status )
    ?DUP IF
        OVER PSST-STATE@ PSST-BLOCKED = IF NIP EXIT THEN
        SWAP _PSST-RELOAD EXIT
    THEN
    1 SWAP _PSST.GENERATION +! PSST-S-OK ;

\ =====================================================================
\  A run's file
\ =====================================================================
\  OPEN checks every run's file it reads, and a write the file it writes.
\  While a check runs, the store holds the payload it reads and the
\  serial the file's name gives, which is the record's tag.

32 CONSTANT _PSST-F-ROW
_PSST-F-ROW PSST-RUN-SIZE + CONSTANT _PSST-F-BLOB
: _PSST-P-ROW  ( payload -- run ) _PSST-F-ROW + ;

VARIABLE _PSRV-S
VARIABLE _PSRV-RUN

\ Whether a run's counts, times and flags are sound.
: _PSST-COUNTS-OK?  ( run -- flag )
    DUP PSST-R.RECORDED @ 0< OVER PSST-R.STARTED @ 0< OR
    OVER PSST-R.ENDED @ 0< OR OVER PSST-R.STEPS @ 0< OR
    OVER PSST-R.CALLS @ 0< OR OVER PSST-R.CHANGES @ 0< OR IF DROP 0 EXIT THEN
    DUP PSST-R.CHANGES @ OVER PSST-R.CALLS @ > IF DROP 0 EXIT THEN
    PSST-R.FLAGS @ _PSST-RF-KNOWN INVERT AND 0= ;

\ A run's row: the serial its file's name gives; the dispatch key its
\ store, script and serial give; a change it serves; a known kind; and
\ what its phase allows: waiting, nothing of a run yet; started, a
\ permission and no end; ended, an end the catalog allows.
: _PSST-ROW-OK?  ( run store -- flag )
    _PSRV-S ! _PSRV-RUN !
    _PSRV-RUN @ PSST-R.SERIAL @ _PSRV-S @ _PSST.TAG @ <> IF 0 EXIT THEN
    _PSRV-S @ _PSST.PAYLOAD @ _PSRV-RUN @ PSST-R.SCRIPT _PSRV-RUN @ PSST-R.SERIAL @
        _PSRV-S @ _PSST.SCRATCH SDSP-KEY
    _PSRV-S @ _PSST.SCRATCH _PSRV-RUN @ PSST-R.KEY RID= 0= IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.SCRIPT RID-ZERO? IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.IDENTITY 32 _PSST-ZERO? IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.KIND @ DUP SDSP-K-ON-TIME <> SWAP SDSP-K-MANUAL <> AND IF
        0 EXIT
    THEN
    _PSRV-RUN @ _PSST-COUNTS-OK? 0= IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.PREVISION @ 0< IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.PERMISSION RID-ZERO?
    _PSRV-RUN @ PSST-R.PREVISION @ 0= <> IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.PHASE @ CASE
        PSST-WAITING OF
            _PSRV-RUN @ PSST-R.OUTCOME 16 _PSST-ZERO?
            _PSRV-RUN @ PSST-R.PERMISSION RID-ZERO? AND
            _PSRV-RUN @ PSST-R.STARTED 48 _PSST-ZERO? AND
            _PSRV-RUN @ PSST-R.FLAGS @ 0= AND
        ENDOF
        PSST-STARTED OF
            _PSRV-RUN @ PSST-R.OUTCOME 16 _PSST-ZERO?
            _PSRV-RUN @ PSST-R.PERMISSION RID-ZERO? 0= AND
            _PSRV-RUN @ PSST-R.ENDED @ 0= AND
        ENDOF
        PSST-ENDED OF
            _PSRV-RUN @ PSST-R.OUTCOME @ _PSRV-RUN @ PSST-R.REASON @ SACT-OUTCOME-OK?
            _PSRV-RUN @ PSST-R.FLAGS @ PSST-RF-CHANGING AND 0= AND
        ENDOF
        0 SWAP
    ENDCASE ;

VARIABLE _PSRV-BLOB-U

\ The blob region holds exactly the run's note, a line of text; its
\ change; and its log, a call for each it counts, each of a known flag.
: _PSST-RUN-BLOBS-OK?  ( blob-u store -- flag )
    _PSRV-S ! _PSRV-BLOB-U !
    _PSRV-S @ _PSST.PAYLOAD @ DUP _PSST-F-BLOB + _PSRV-BLOB-U @
        _PSRV-S @ _PSST.CURSOR BSLOT-CURSOR-INIT
    _PSST-P-ROW _PSRV-RUN !
    _PSRV-RUN @ PSST-R.NOTE _PSRV-S @ _PSST.CURSOR BSLOT-NEXT
    SACT-LINE-OK? 0= IF 0 EXIT THEN
    _PSRV-RUN @ PSST-R.CHANGE _PSRV-S @ _PSST.CURSOR BSLOT-NEXT 2DROP
    _PSRV-RUN @ PSST-R.LOG _PSRV-S @ _PSST.CURSOR BSLOT-NEXT    ( log u )
    _PSRV-S @ _PSST.CURSOR BSLOT-AT@ _PSRV-BLOB-U @ <> IF 2DROP 0 EXIT THEN
    DUP _PSRV-RUN @ PSST-R.CALLS @ PSST-LOG-SIZE * <> IF 2DROP 0 EXIT THEN
    PSST-LOG-SIZE / 0 ?DO
        DUP I PSST-LOG-SIZE * +
        DUP @ 0< OVER 8 + @ -1 < OR SWAP 16 + @ _PSST-LF-KNOWN INVERT AND OR IF
            DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

\ A run's file's checked-record callbacks.  The context is the store's
\ head.  Every file carries the store's identity.
: _PSST-RUN-VALIDATE  ( store store-u payload payload-u tag -- status )
    4 PICK _PSST.TAG @ <> IF 2DROP 2DROP CREC-S-SEMANTIC EXIT THEN
    2SWAP DROP >R                            ( payload payload-u ; R: store )
    DUP _PSST-F-BLOB < IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    OVER R@ _PSST.PAYLOAD !
    OVER RID-ZERO? IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    R@ PSST-IDENTITY RID-ZERO? 0= IF
        OVER R@ PSST-IDENTITY RID= 0= IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    THEN
    OVER _PSST-P-ROW R@ _PSST-ROW-OK? 0= IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    NIP _PSST-F-BLOB - R> _PSST-RUN-BLOBS-OK? IF CREC-S-OK ELSE CREC-S-SEMANTIC THEN ;

\ The bytes the file of RUN takes after its envelope.
: _PSST-RUN-U  ( run -- payload-u )
    DUP PSST-R.NOTE 8 + @ BSLOT-PADDED
    OVER PSST-R.CHANGE 8 + @ BSLOT-PADDED +
    SWAP PSST-R.LOG 8 + @ BSLOT-PADDED + _PSST-F-BLOB + ;

\ Writes the run _PSST.WRITING names into PAYLOAD: the identity, its row,
\ and the region with its parts, whose slots then hold their offsets.
: _PSST-RUN-ENCODE  ( store store-u payload payload-u tag -- status )
    DROP ROT DROP                            ( store payload payload-u )
    >R OVER PSST-IDENTITY OVER RID-SIZE MOVE
    OVER _PSST.WRITING @ OVER _PSST-P-ROW PSST-RUN-SIZE MOVE
    DUP _PSST-F-BLOB + R> _PSST-F-BLOB - 3 PICK _PSST.CURSOR BSLOT-CURSOR-INIT
    _PSST-P-ROW                              ( store row )
    DUP PSST-R.NOTE 2 PICK _PSST.CURSOR BSLOT-PUT
    DUP PSST-R.CHANGE 2 PICK _PSST.CURSOR BSLOT-PUT
    PSST-R.LOG SWAP _PSST.CURSOR BSLOT-PUT
    CREC-S-OK ;

\ Makes the folder when it is not there yet.
: _PSST-FOLDER!  ( store -- status )
    DUP _PSST.HAS-FOLDER @ IF DROP PSST-S-OK EXIT THEN
    _PSST-FOLDER$ 2 PICK _PSST.PLACE @ PLACE-MKDIR ?DUP IF
        VFS-IOR-REASON DUP VFS-R-EXISTS <> IF
            NIP DUP VFS-R-READONLY = IF DROP PSST-S-READ-ONLY EXIT THEN
            VFS-R-NOSPC = IF PSST-S-FULL ELSE PSST-S-IO THEN EXIT
        THEN
        DROP
    THEN
    -1 SWAP _PSST.HAS-FOLDER ! PSST-S-OK ;

\ Writes RUN's file.  A refusal leaves memory as the caller edited it;
\ one whose outcome is unknown blocked the store.
: PSST-RUN-PUT  ( run store -- status )
    DUP _PSST-READY ?DUP IF NIP NIP EXIT THEN
    DUP _PSST-IDENTITY! ?DUP IF NIP NIP EXIT THEN
    DUP _PSST-FOLDER! ?DUP IF NIP NIP EXIT THEN
    2DUP _PSST.WRITING ! OVER PSST-R.SERIAL @ OVER _PSST.TAG !
    OVER _PSST-RUN-U OVER _PSST.TAG @ 2 PICK _PSST.RUN-SPEC 3 PICK
        _PSST-ENCODE-FILE ?DUP IF NIP NIP NIP NIP EXIT THEN
    3 PICK PSST-R.SERIAL @ 3 PICK _PSST-RUN-PATH$ 4 PICK _PSST-REPLACE
    IF DUP PSST-S-IO = IF DROP PSST-S-FULL THEN THEN
    NIP NIP ;

\ =====================================================================
\  Reading the runs
\ =====================================================================

VARIABLE _PSSL-S
VARIABLE _PSSL-STATUS

\ OPEN's listing: each run's file adds its serial, in order, to the
\ serials; a replacement's companion says recovery has work.  Memory
\ refusing the list stops it with NOMEM.
: _PSST-LIST-ONE  ( name-a name-u type store -- more? )
    _PSSL-S !
    VFS-T-FILE <> IF 2DROP -1 EXIT THEN
    2DUP _PSST-COMPANION? IF 2DROP -1 _PSSL-S @ _PSST.LISTED ! -1 EXIT THEN
    _PSST-NAME-SERIAL ?DUP 0= IF -1 EXIT THEN          ( serial )
    _PSSL-S @ _PSST.SERIALS 8 RTAB-RESERVE IF
        DROP PSST-S-NOMEM _PSSL-STATUS ! 0 EXIT
    THEN
    DUP _PSSL-S @ _PSST.SERIALS @ _PSSL-S @ _PSST.SERIALS RTAB-COUNT@ 8
        RTAB-SEARCH-ID IF 2DROP -1 EXIT THEN            ( serial index )
    _PSSL-S @ _PSST.SERIALS 8 RTAB-INSERT ! -1 ;

\ Lists the folder's run files into the serials, ascending: 0, or why the
\ folder could not be listed.  A folder that is not there lists nothing.
: _PSST-LIST  ( store -- status )
    DUP _PSST.SERIALS 8 RTAB-FREE
    0 OVER _PSST.LISTED !
    0 OVER _PSST.HAS-FOLDER !
    PSST-S-OK _PSSL-STATUS !
    _PSST-FOLDER$ 2 PICK _PSST.PLACE @ PLACE-RESOLVE NIP ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF PSST-S-OK ELSE PSST-S-IO THEN EXIT
    THEN
    -1 OVER _PSST.HAS-FOLDER !
    _PSST-FOLDER$ ROT DUP _PSST.PLACE @ SWAP ['] _PSST-LIST-ONE SWAP
    PLACE-LIST IF PSST-S-IO EXIT THEN
    _PSSL-STATUS @ ;

\ The last listed serial, or 0.
: _PSST-LAST-LISTED  ( store -- serial )
    _PSST.SERIALS DUP RTAB-COUNT@ ?DUP 0= IF DROP 0 EXIT THEN
    1- SWAP 8 RTAB-NTH @ ;

\ When the listing met a replacement's companions, finishes or undoes
\ each cut-off replacement of a run's file, of every listed serial and up
\ to the one after the last, so a file a replacement had moved aside
\ comes back; the folder is then listed again.
: _PSST-RECOVER-RUNS  ( store -- )
    DUP _PSST.LISTED @ 0= IF DROP EXIT THEN
    DUP _PSST-LAST-LISTED 2 + 1 ?DO
        I OVER _PSST-RUN-PATH$ 2 PICK _PSST-RECOVER-PATH 0= IF DROP UNLOOP EXIT THEN
    LOOP
    DUP _PSST-LIST IF PSST-R-IO SWAP _PSST-BLOCK! EXIT THEN
    DROP ;

VARIABLE _PSTK-S
VARIABLE _PSTK-P
VARIABLE _PSTK-RUN
VARIABLE _PSTK-RG

\ Gives the slot at OFFSET of the run being taken its own copy of its
\ bytes.  After a refusal, a slot keeps only being emptied, for it still
\ holds an offset.
: _PSTK-OWN  ( status offset -- status )
    OVER IF _PSTK-RUN @ + BSLOT-SIZE 0 FILL EXIT THEN
    _PSTK-RUN @ + _PSTK-RG @ OVER BSLOT-OWN IF
        BSLOT-SIZE 0 FILL DROP PSST-S-NOMEM EXIT
    THEN
    DROP ;

\ Takes the checked file's run into the index.  OPEN reads the files in
\ serial order, so the run goes at the end.  The first file gives a store
\ whose state file has none its identity.
: _PSST-RUN-TAKE  ( store -- status )
    _PSTK-S !
    _PSTK-S @ _PSST.WORK CREC-PAYLOAD$ DROP _PSTK-P !
    _PSTK-S @ PSST-IDENTITY RID-ZERO? IF
        _PSTK-P @ _PSTK-S @ PSST-IDENTITY RID-COPY
    THEN
    _PSTK-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-RESERVE IF PSST-S-NOMEM EXIT THEN
    _PSTK-S @ PSST-RUN-COUNT@ _PSTK-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-INSERT
        _PSTK-RUN !
    _PSTK-P @ _PSST-P-ROW _PSTK-RUN @ PSST-RUN-SIZE MOVE
    _PSTK-P @ _PSST-F-BLOB + _PSTK-RG !
    PSST-S-OK _PSST-R-NOTE _PSTK-OWN _PSST-R-CHANGE _PSTK-OWN _PSST-R-LOG _PSTK-OWN
    ?DUP IF
        _PSTK-RUN @ _PSST-RUN-FREE
        _PSTK-S @ PSST-RUN-COUNT@ 1- _PSTK-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-DELETE
        EXIT
    THEN
    PSST-S-OK ;

\ Reads the file of the run with SERIAL into a block of its own: the
\ record and its length.  NOT-FOUND when the folder holds no such file.
: _PSST-READ-RUN  ( serial store -- record record-u status )
    DUP >R _PSST-RUN-PATH$ VFS-FF-READ R> _PSST.PLACE @ PLACE-OPEN
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF PSST-S-NOT-FOUND ELSE PSST-S-IO THEN
        0 0 ROT EXIT
    THEN
    _PSST-READ-ALL ;

VARIABLE _PSSO-S

\ Reads each listed run's file into the index, then counts on from the
\ last serial when the state file's counter is behind it.  A file that
\ fails its checks blocks the store, and so do the disk or memory
\ failing: nothing loads.
: _PSST-RUNS-LOAD  ( store -- )
    _PSSO-S !
    _PSSO-S @ _PSST.SERIALS RTAB-COUNT@ 0 ?DO
        I _PSSO-S @ _PSST.SERIALS 8 RTAB-NTH @           ( serial )
        DUP _PSSO-S @ _PSST-READ-RUN ?DUP IF             ( serial record u status )
            NIP NIP NIP _PSST-READ-REASON _PSSO-S @ _PSST-BLOCK! UNLOOP EXIT
        THEN
        ROT _PSSO-S @ _PSST.TAG !                         ( record u )
        2DUP _PSSO-S @ _PSST-CONTEXT-U 2SWAP _PSSO-S @ _PSST.RUN-SPEC
            _PSSO-S @ _PSST.WORK CREC-VALIDATE ?DUP IF  ( record u crec )
            >R _PSST-WIPE-FREE
            R> CREC-S-UNSUPPORTED = IF PSST-R-FUTURE ELSE PSST-R-CORRUPT THEN
            _PSSO-S @ _PSST-BLOCK! UNLOOP EXIT
        THEN
        _PSSO-S @ _PSST-RUN-TAKE >R _PSST-WIPE-FREE R>
        ?DUP IF _PSST-READ-REASON _PSSO-S @ _PSST-BLOCK! UNLOOP EXIT THEN
    LOOP
    _PSSO-S @ PSST-RUN-COUNT@ ?DUP IF
        1- _PSSO-S @ PSST-RUN-NTH PSST-R.SERIAL @ 1+
        _PSSO-S @ _PSST.HEADER PSST-H.SERIAL DUP @ ROT MAX SWAP !
    THEN
    _PSSO-S @ _PSST.SERIALS 8 RTAB-FREE ;

\ =====================================================================
\  Lifecycle
\ =====================================================================

\ Configures STORE, PSST-SIZE cell-aligned bytes, to keep its files in
\ PLACE.  The store starts closed.
: PSST-INIT  ( place store -- status )
    DUP 0= OVER 7 AND OR IF 2DROP PSST-S-INVALID EXIT THEN
    DUP PSST-VALID? IF 2DROP PSST-S-STATE EXIT THEN
    OVER 0= IF 2DROP PSST-S-INVALID EXIT THEN
    DUP PSST-SIZE 0 FILL
    TUCK _PSST.PLACE !
    >R
    _PSST-STATE-MAGIC$ _PSST-FORMAT CREC-TAG-POSITIVE ['] _PSST-STATE-ENCODE
        ['] _PSST-STATE-VALIDATE R@ _PSST.STATE-SPEC CREC-SPEC-INIT
    \ Both files grow with what they hold; memory, not the format, bounds
    \ them.
    PSST-HEADER-SIZE 1 62 LSHIFT 8 R@ _PSST.STATE-SPEC CREC-SPEC-FRAMED! OR
    R@ _PSST.STATE-SPEC CREC-SPEC-SEAL OR
    _PSST-RUN-MAGIC$ _PSST-FORMAT CREC-TAG-POSITIVE ['] _PSST-RUN-ENCODE
        ['] _PSST-RUN-VALIDATE R@ _PSST.RUN-SPEC CREC-SPEC-INIT OR
    _PSST-F-BLOB 1 62 LSHIFT 8 R@ _PSST.RUN-SPEC CREC-SPEC-FRAMED! OR
    R@ _PSST.RUN-SPEC CREC-SPEC-SEAL OR
    R@ _PSST.WORK CREC-WORK-INIT OR IF
        R> PSST-SIZE 0 FILL PSST-S-INVALID EXIT
    THEN
    R@ DUP _PSST.SELF !
    _PSST-MAGIC R@ _PSST.MAGIC !
    PSST-CLOSED R> _PSST.STATE !
    PSST-S-OK ;

\ Frees what OPEN read.  The store stays configured.
: PSST-CLOSE  ( store -- status )
    DUP PSST-VALID? 0= IF DROP PSST-S-INVALID EXIT THEN
    DUP _PSST-FREE-TABLES
    DUP _PSST.HEADER PSST-HEADER-SIZE 0 FILL
    0 OVER _PSST.GENERATION !
    0 OVER _PSST.REASON !
    0 OVER _PSST.HAS-FOLDER !
    PSST-CLOSED SWAP _PSST.STATE !
    PSST-S-OK ;

\ Closes the store and gives back its files' binding.  PSST-INIT
\ configures it again.
: PSST-FINI  ( store -- status )
    DUP PSST-VALID? 0= IF DROP PSST-S-INVALID EXIT THEN
    DUP PSST-CLOSE DROP
    DUP _PSST.REPL VREPL-VALID? IF DUP _PSST.REPL VREPL-FINI DROP THEN
    PSST-SIZE 0 FILL
    PSST-S-OK ;

\ Finishes or undoes interrupted replacements, reads the state file,
\ lists the folder and reads every run's file.  Returns OK when the store
\ is READY, or BLOCKED with PSST-REASON@ saying why it cannot be used.
: PSST-OPEN  ( store -- status )
    DUP PSST-VALID? 0= IF DROP PSST-S-INVALID EXIT THEN
    DUP PSST-STATE@ PSST-CLOSED <> IF DROP PSST-S-STATE EXIT THEN
    PSST-READY OVER _PSST.STATE !
    0 OVER _PSST.REASON !
    _PSST-STATE-PATH$ 2 PICK _PSST-RECOVER-PATH 0= IF DROP PSST-S-BLOCKED EXIT THEN
    DUP ['] _PSST-STATE-LOAD CATCH IF DROP PSST-S-NOMEM THEN
    ?DUP IF PSST-R-IO ROT _PSST-BLOCK! EXIT THEN
    DUP PSST-STATE@ PSST-READY <> IF DROP PSST-S-BLOCKED EXIT THEN
    DUP _PSST-LIST IF PSST-R-IO OVER _PSST-BLOCK! DROP PSST-S-BLOCKED EXIT THEN
    DUP _PSST-RECOVER-RUNS
    DUP PSST-STATE@ PSST-READY <> IF DROP PSST-S-BLOCKED EXIT THEN
    DUP _PSST-RUNS-LOAD
    PSST-STATE@ PSST-READY = IF PSST-S-OK ELSE PSST-S-BLOCKED THEN ;

\ =====================================================================
\  Scripts and triggers
\ =====================================================================
\  Edits change memory alone; PSST-SAVE writes them.

\ The script RID names, or 0.
: PSST-SCRIPT-FIND  ( rid store -- script|0 )
    DUP _PSST-READY IF 2DROP 0 EXIT THEN
    DUP _PSST.SCRIPTS @ SWAP PSST-SCRIPT-COUNT@ PSST-SCRIPT-SIZE RTAB-RECORD ;

\ A new script for RID, named NAME, at revision 1 with nothing approved,
\ in its place by RID.  A RID the store holds already is that script,
\ unchanged.
VARIABLE _PSSA-S
VARIABLE _PSSA-RID
VARIABLE _PSSA-NEW
: PSST-SCRIPT+  ( rid name-a name-u store -- script status )
    DUP _PSST-READY ?DUP IF >R 2DROP 2DROP 0 R> EXIT THEN
    _PSSA-S ! ROT _PSSA-RID !                          ( name-a name-u )
    _PSSA-RID @ _PSSA-S @ PSST-SCRIPT-FIND ?DUP IF NIP NIP PSST-S-OK EXIT THEN
    DUP 0= IF 2DROP 0 PSST-S-INVALID EXIT THEN
    _PSSA-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-RESERVE IF 2DROP 0 PSST-S-NOMEM EXIT THEN
    _PSSA-RID @ _PSSA-S @ _PSST.SCRIPTS @ _PSSA-S @ PSST-SCRIPT-COUNT@ PSST-SCRIPT-SIZE
        RTAB-SEARCH DROP                               ( name-a name-u index )
    _PSSA-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-INSERT DUP _PSSA-NEW !
    PSST-SCRIPT-SIZE 0 FILL
    _PSSA-NEW @ PSST-S.NAME BSLOT! IF
        _PSSA-NEW @ _PSSA-S @ _PSST.SCRIPTS @ - PSST-SCRIPT-SIZE /
        _PSSA-S @ _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-DELETE 0 PSST-S-NOMEM EXIT
    THEN
    _PSSA-RID @ _PSSA-NEW @ PSST-S.RID RID-COPY
    1 _PSSA-NEW @ PSST-S.REVISION !
    _PSSA-NEW @ PSST-S-OK ;

\ The index of TRIGGER, one of the store's, or -1.
: _PSST-TRIGGER-INDEX  ( trigger store -- index|-1 )
    DUP PSST-TRIGGER-COUNT@ 0 ?DO
        I OVER PSST-TRIGGER-NTH 2 PICK = IF 2DROP I UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ Removes TRIGGER, one of the store's, with its cursor and end.
: PSST-TRIGGER-  ( trigger store -- )
    2DUP _PSST-TRIGGER-INDEX DUP 0< IF DROP 2DROP EXIT THEN
    ROT DUP PSST-T.CURSOR BSLOT-FREE PSST-T.END BSLOT-FREE
    SWAP _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-DELETE ;

\ The script RID names goes, with its triggers.  Its runs stay until the
\ caller drops them.
: PSST-SCRIPT-  ( rid store -- )
    DUP _PSST-READY IF 2DROP EXIT THEN
    BEGIN
        0 OVER PSST-TRIGGER-COUNT@ 0 ?DO
            I 2 PICK PSST-TRIGGER-NTH PSST-T.SCRIPT 3 PICK RID= IF
                DROP I OVER PSST-TRIGGER-NTH LEAVE
            THEN
        LOOP
        ?DUP
    WHILE
        OVER PSST-TRIGGER-
    REPEAT
    TUCK DUP _PSST.SCRIPTS @ SWAP PSST-SCRIPT-COUNT@ PSST-SCRIPT-SIZE RTAB-SEARCH
    0= IF 2DROP EXIT THEN                             ( store index )
    2DUP SWAP PSST-SCRIPT-NTH PSST-S.NAME BSLOT-FREE
    SWAP _PSST.SCRIPTS PSST-SCRIPT-SIZE RTAB-DELETE ;

\ The trigger of the script SCRIPT-RID names whose key is KEY, or 0.
: PSST-TRIGGER-FIND  ( script-rid key store -- trigger|0 )
    DUP _PSST-READY IF DROP 2DROP 0 EXIT THEN
    DUP PSST-TRIGGER-COUNT@ 0 ?DO
        I OVER PSST-TRIGGER-NTH
        DUP PSST-T.SCRIPT 4 PICK RID= OVER PSST-T.KEY 4 PICK RID= AND IF
            NIP NIP NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 2DROP 0 ;

\ A new trigger of the script SCRIPT-RID names, with key KEY, at the end
\ of the triggers, with no cursor yet.  One the store holds already is
\ that trigger, unchanged.
: PSST-TRIGGER+  ( script-rid key store -- trigger status )
    DUP _PSST-READY ?DUP IF >R DROP 2DROP 0 R> EXIT THEN
    2 PICK 2 PICK 2 PICK PSST-TRIGGER-FIND ?DUP IF NIP NIP NIP PSST-S-OK EXIT THEN
    2 PICK OVER PSST-SCRIPT-FIND 0= IF DROP 2DROP 0 PSST-S-INVALID EXIT THEN
    DUP _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-RESERVE IF DROP 2DROP 0 PSST-S-NOMEM EXIT THEN
    DUP PSST-TRIGGER-COUNT@ SWAP _PSST.TRIGGERS PSST-TRIGGER-SIZE RTAB-INSERT
    DUP PSST-TRIGGER-SIZE 0 FILL                      ( script-rid key trigger )
    TUCK PSST-T.KEY RID-COPY TUCK PSST-T.SCRIPT RID-COPY PSST-S-OK ;

\ =====================================================================
\  Runs
\ =====================================================================

\ The run with dispatch KEY, or 0.
: PSST-RUN-FIND  ( key store -- run|0 )
    DUP _PSST-READY IF 2DROP 0 EXIT THEN
    DUP PSST-RUN-COUNT@ 0 ?DO
        I OVER PSST-RUN-NTH DUP PSST-R.KEY 3 PICK RID= IF NIP NIP UNLOOP EXIT THEN
        DROP
    LOOP
    2DROP 0 ;

\ The run with SERIAL, or 0.
: PSST-RUN-SERIAL  ( serial store -- run|0 )
    DUP _PSST-READY IF 2DROP 0 EXIT THEN
    >R R@ _PSST.RUNS @ R@ PSST-RUN-COUNT@ PSST-RUN-SIZE RTAB-SEARCH-ID
    IF R> PSST-RUN-NTH ELSE DROP R> DROP 0 THEN ;

\ The newest run of the script SCRIPT-RID names that serves the change
\ IDENTITY names, or 0.
: PSST-RUN-IDENTITY?  ( script-rid identity store -- run|0 )
    DUP _PSST-READY IF DROP 2DROP 0 EXIT THEN
    DUP PSST-RUN-COUNT@ BEGIN DUP 0> WHILE
        1- 2DUP SWAP PSST-RUN-NTH                     ( script id store i run )
        DUP PSST-R.SCRIPT 5 PICK RID= OVER PSST-R.IDENTITY 5 PICK RID= AND IF
            NIP NIP NIP NIP EXIT
        THEN
        DROP
    REPEAT
    2DROP 2DROP 0 ;

VARIABLE _PSSN-S
VARIABLE _PSSN-RUN

\ Records a waiting run of the script SCRIPT-RID names, of occurrence KIND,
\ recorded at NOW (the wall clock in milliseconds, -1 when it is not set):
\ the change it serves, IDENTITY, which TRIGGER's key recorded (zero for
\ none), and its change entry, CHANGE, kept as the change's typed form.
\ It takes the next serial and the dispatch key that gives, and its file
\ is written before the word returns; the store's serial counter moves on
\ with the next save.  A run whose file could not be written is not
\ recorded.
: PSST-RUN-NEW  ( script-rid kind trigger identity change-a change-u now store -- run status )
    DUP _PSST-READY ?DUP IF >R 2DROP 2DROP 2DROP 2DROP 0 R> EXIT THEN
    _PSSN-S !
    _PSSN-S @ _PSST-IDENTITY! ?DUP IF >R 2DROP 2DROP 2DROP DROP 0 R> EXIT THEN
    _PSSN-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-RESERVE IF
        2DROP 2DROP 2DROP DROP 0 PSST-S-NOMEM EXIT
    THEN
    _PSSN-S @ PSST-RUN-COUNT@ _PSSN-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-INSERT
    DUP PSST-RUN-SIZE 0 FILL _PSSN-RUN !
    0 MAX _PSSN-RUN @ PSST-R.RECORDED !
    _PSSN-RUN @ PSST-R.CHANGE BSLOT! IF
        2DROP 2DROP _PSSN-RUN @ _PSST-RUN-FREE
        _PSSN-S @ PSST-RUN-COUNT@ 1- _PSSN-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-DELETE
        0 PSST-S-NOMEM EXIT
    THEN
    _PSSN-RUN @ PSST-R.IDENTITY 32 MOVE
    ?DUP IF _PSSN-RUN @ PSST-R.TRIGGER 32 MOVE THEN
    _PSSN-RUN @ PSST-R.KIND !
    _PSSN-RUN @ PSST-R.SCRIPT RID-COPY
    PSST-WAITING _PSSN-RUN @ PSST-R.PHASE !
    _PSSN-S @ _PSST.HEADER PSST-H.SERIAL @ _PSSN-RUN @ PSST-R.SERIAL !
    _PSSN-S @ PSST-IDENTITY _PSSN-RUN @ PSST-R.SCRIPT _PSSN-RUN @ PSST-R.SERIAL @
        _PSSN-RUN @ PSST-R.KEY SDSP-KEY
    _PSSN-RUN @ _PSSN-S @ PSST-RUN-PUT ?DUP IF
        _PSSN-S @ PSST-STATE@ PSST-READY = IF
            _PSSN-RUN @ _PSST-RUN-FREE
            _PSSN-S @ PSST-RUN-COUNT@ 1- _PSSN-S @ _PSST.RUNS PSST-RUN-SIZE RTAB-DELETE
        THEN
        0 SWAP EXIT
    THEN
    1 _PSSN-S @ _PSST.HEADER PSST-H.SERIAL +!
    _PSSN-RUN @ PSST-S-OK ;

\ The index of RUN, one of the store's, or -1.
: _PSST-RUN-INDEX  ( run store -- index|-1 )
    DUP _PSST.RUNS @ ROT SWAP -                       ( store offset )
    DUP 0< IF 2DROP -1 EXIT THEN
    PSST-RUN-SIZE /MOD SWAP IF 2DROP -1 EXIT THEN      ( store index )
    TUCK SWAP PSST-RUN-COUNT@ < 0= IF DROP -1 THEN ;

\ Removes RUN from the folder and the index.  A file the folder no longer
\ holds is gone already.
: PSST-RUN-DROP  ( run store -- status )
    DUP _PSST-READY ?DUP IF NIP NIP EXIT THEN
    2DUP _PSST-RUN-INDEX DUP 0< IF DROP 2DROP PSST-S-INVALID EXIT THEN
    >R OVER PSST-R.SERIAL @ OVER _PSST-RUN-PATH$ 2 PICK _PSST.PLACE @ PLACE-RM
    ?DUP IF
        VFS-IOR-REASON VFS-R-NOENT <> IF R> DROP 2DROP PSST-S-IO EXIT THEN
    THEN
    SWAP _PSST-RUN-FREE R> SWAP _PSST.RUNS PSST-RUN-SIZE RTAB-DELETE PSST-S-OK ;

\ Whether RUN, ended, may be let go: an indeterminate run only once the
\ person has run it again.
: _PSST-PRUNABLE?  ( run -- flag )
    DUP PSST-R.PHASE @ PSST-ENDED <> IF DROP 0 EXIT THEN
    DUP PSST-R.OUTCOME @ SACT-O-INDETERMINATE <> IF DROP -1 EXIT THEN
    PSST-R.FLAGS @ PSST-RF-SETTLED AND 0<> ;

\ How many ended runs of the script SCRIPT-RID names the store holds.
: _PSST-ENDED-N  ( script-rid store -- n )
    0 OVER PSST-RUN-COUNT@ 0 ?DO
        I 2 PICK PSST-RUN-NTH DUP PSST-R.PHASE @ PSST-ENDED =
        SWAP PSST-R.SCRIPT 4 PICK RID= AND IF 1+ THEN
    LOOP
    NIP NIP ;

\ Lets the oldest ended runs of the script SCRIPT-RID names go, past the
\ store's retain count, each that may go: never one waiting or started,
\ nor an indeterminate one the person has not run again.
: PSST-PRUNE  ( script-rid store -- status )
    DUP _PSST-READY ?DUP IF NIP NIP EXIT THEN
    BEGIN
        2DUP _PSST-ENDED-N OVER PSST-RETAIN@ >
    WHILE
        0 OVER PSST-RUN-COUNT@ 0 ?DO
            I 2 PICK PSST-RUN-NTH DUP PSST-R.SCRIPT 4 PICK RID=
            OVER _PSST-PRUNABLE? AND IF NIP LEAVE THEN
            DROP
        LOOP
        ?DUP 0= IF 2DROP PSST-S-OK EXIT THEN
        OVER PSST-RUN-DROP ?DUP IF NIP NIP EXIT THEN
    REPEAT
    2DROP PSST-S-OK ;

\ Adds a call to RUN's log: the operation's place among those its script
\ holds, its status (a CBUS-S- value, or -1 while a change waits for its
\ end) and its flags; the run counts it.  It is written with the run.
VARIABLE _PSLG-RUN
VARIABLE _PSLG-NEW
: PSST-LOG+  ( index status flags run -- status )
    _PSLG-RUN !
    _PSLG-RUN @ PSST-R.LOG 8 + @ PSST-LOG-SIZE + ALLOCATE IF
        DROP 2DROP DROP PSST-S-NOMEM EXIT
    THEN _PSLG-NEW !
    _PSLG-RUN @ PSST-R.LOG BSLOT$ _PSLG-NEW @ SWAP MOVE
    _PSLG-NEW @ _PSLG-RUN @ PSST-R.LOG 8 + @ +       ( index status flags at )
    TUCK 16 + ! TUCK 8 + ! !
    _PSLG-RUN @ PSST-R.LOG 8 + @ PSST-LOG-SIZE +
    _PSLG-RUN @ PSST-R.LOG BSLOT-FREE
    _PSLG-RUN @ PSST-R.LOG 8 + ! _PSLG-NEW @ _PSLG-RUN @ PSST-R.LOG !
    1 _PSLG-RUN @ PSST-R.CALLS +! PSST-S-OK ;

\ Sets the status of the last call in RUN's log.
: PSST-LOG-STATUS!  ( status run -- )
    DUP PSST-LOG-N ?DUP 0= IF 2DROP EXIT THEN
    1- PSST-LOG-SIZE * SWAP PSST-R.LOG @ + 8 + ! ;
