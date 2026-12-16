\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  dispatch-store.f - The Agent's record of scheduled runs
\ =====================================================================
\  The Agent records each scheduled run that Desk's broker hands it.  A
\  run is recorded, accepted, before its provider starts, and its dispatch
\  key then names it for good: handing the same occurrence over again
\  finds the same run, and a run that may have started is never
\  forgotten.  When the run ends, the record says how, with the transcript
\  of what was said.
\
\  A run's RID is SHA3-256 of a domain, the store's identity, the Practice
\  and the dispatch key, so one occurrence always has one run.  A request
\  digest tells whether a later hand-over with the same key asks for
\  exactly the same run, or for another: a conflict.
\
\  Each run is a file of its own in the store's folder, named r and its
\  serial in decimal.  The file is a CRC-checked record (checked-record.f,
\  magic AKAGDRUN, format 1) whose tag is the serial: the store's
\  identity, the run's row, then a blob region (blob-slot.f) holding the
\  schedule's title, the model, and, while the run keeps them, the request
\  it ran and its transcript.  A run writes only its own file, replaced
\  atomically through vfs-replace.f.
\
\  Memory holds an index of the runs: each one's row and key, and its
\  title and model, which a list of the runs shows.  A run in flight also
\  holds its request and its transcript so far.  An ended run's transcript
\  is read from its file when it is asked for (ADST-TRANSCRIPT@), into a
\  copy its caller owns.  OPEN
\  lists the folder, finishes or undoes an interrupted replacement, and
\  reads every run's file; a folder that is not there is an empty store.
\  A file that fails its checks, or that cannot be read, blocks the store
\  with the reason: nothing loads and nothing is written.  A write checks
\  its file as OPEN would.
\
\  Ended runs keep their request and transcript while the volume has
\  room.  A write the volume has no room for, once its reclaim hooks freed
\  what they could, lets the oldest ended runs go, one at a time: each
\  one's file is rewritten with its row, title and model alone.  When no
\  ended run is left to let go, the write is refused with ADST-S-FULL.  A
\  run in flight is never trimmed.
\
\  The store is caller-serialized.  A run a word returns stays put until
\  the next operation.
\
\  Public API:
\    ADST-INIT         ( place path path-u store -- status )
\    ADST-OPEN         ( store -- status )
\    ADST-CLOSE        ( store -- status )
\    ADST-FINI         ( store -- status )
\    ADST-STATE@       ( store -- state )
\    ADST-REASON@      ( store -- reason )
\    ADST-GENERATION@  ( store -- n )
\    ADST-IDENTITY     ( store -- id )
\    ADST-COUNT@       ( store -- n )
\    ADST-NTH          ( index store -- run )
\    ADST-FIND         ( key store -- run|0 )
\    ADST-KEPT?        ( run -- flag )
\    ADST-TITLE$       ( run -- address length )
\    ADST-MODEL$       ( run -- address length )
\    ADST-TRANSCRIPT@  ( run store -- address length status )
\    ADST-DIGEST       ( request dest -- )
\    ADST-ACCEPT       ( request now store -- run status )
\    ADST-TRANSCRIPT!  ( address length run store -- status )
\    ADST-FINISH       ( outcome reason reply-u now run store -- status )
\    ADST-RECONCILE    ( now store -- n status )
\ =====================================================================

PROVIDED akashic-agent-dispatch-store

REQUIRE ../../../../runtime/identity.f
REQUIRE ../../../../math/sha3.f
REQUIRE ../../../../math/entropy.f
REQUIRE ../../../../utils/checked-record.f
REQUIRE ../../../../utils/fs/vfs.f
REQUIRE ../../../../utils/fs/vfs-replace.f
REQUIRE ../../../../utils/fs/place-replace.f
REQUIRE ../../../../utils/fs/place-list.f
REQUIRE ../../../../utils/record-table.f
REQUIRE ../../../../utils/blob-slot.f
REQUIRE ../../../../utils/string.f
REQUIRE ../../../../interop/scheduled-dispatch.f

0 CONSTANT ADST-S-OK
1 CONSTANT ADST-S-INVALID
2 CONSTANT ADST-S-NOMEM
3 CONSTANT ADST-S-IO
4 CONSTANT ADST-S-BLOCKED
5 CONSTANT ADST-S-STATE
6 CONSTANT ADST-S-ENTROPY
7 CONSTANT ADST-S-EXISTING     \ a run with the key asks for the same
8 CONSTANT ADST-S-CONFLICT     \ a run with the key asks for something else
9 CONSTANT ADST-S-NOT-FOUND
10 CONSTANT ADST-S-READ-ONLY     \ the store's place takes no changes
11 CONSTANT ADST-S-FULL          \ no room on the volume, none left to let go

\ Store states.
0 CONSTANT ADST-CLOSED
1 CONSTANT ADST-READY
2 CONSTANT ADST-BLOCKED

\ Why a store is blocked.
1 CONSTANT ADST-R-CORRUPT      \ a run's file failed its checks
2 CONSTANT ADST-R-FUTURE       \ a newer format than this code reads
3 CONSTANT ADST-R-UNCERTAIN    \ a replacement's outcome is unknown
4 CONSTANT ADST-R-IO           \ a file could not be read into memory
5 CONSTANT ADST-R-READ-ONLY    \ a save cut off waits for a writable place

\ A run's phase.
1 CONSTANT ADST-ACCEPTED       \ recorded; its provider may have started
2 CONSTANT ADST-ENDED

\ A run's flags.
1 CONSTANT ADST-F-KEPT         \ its file holds its request and transcript

\ =====================================================================
\  Records
\ =====================================================================

\ A run:
\    +0 serial   +8 phase   +16 outcome   +24 reason   +32 run RID
\   +64 dispatch key   +96 request digest   +128 Practice
\  +160 permission   +192 its revision   +200 accepted (wall ms, 0 when
\       unknown)   +208 ended (likewise)   +216 reply bytes kept
\  +224 flags   +232 the title's blob slot   +248 the model's
\  +264 the request's   +280 the transcript's, to 296
296 CONSTANT ADST-RUN-SIZE
: ADST-R.SERIAL      ( run -- a ) ;
: ADST-R.PHASE       ( run -- a ) 8 + ;
: ADST-R.OUTCOME     ( run -- a ) 16 + ;
: ADST-R.REASON      ( run -- a ) 24 + ;
: ADST-R.RID         ( run -- rid ) 32 + ;
: ADST-R.KEY         ( run -- key ) 64 + ;
: ADST-R.DIGEST      ( run -- digest ) 96 + ;
: ADST-R.PRACTICE    ( run -- rid ) 128 + ;
: ADST-R.PERMISSION  ( run -- rid ) 160 + ;
: ADST-R.REVISION    ( run -- a ) 192 + ;
: ADST-R.ACCEPTED    ( run -- a ) 200 + ;
: ADST-R.ENDED       ( run -- a ) 208 + ;
: ADST-R.REPLY-U     ( run -- a ) 216 + ;
: ADST-R.FLAGS       ( run -- a ) 224 + ;
232 CONSTANT _ADST-R-TITLE
248 CONSTANT _ADST-R-MODEL
264 CONSTANT _ADST-R-REQUEST
280 CONSTANT _ADST-R-TRANSCRIPT
: ADST-R.TITLE       ( run -- slot ) _ADST-R-TITLE + ;
: ADST-R.MODEL       ( run -- slot ) _ADST-R-MODEL + ;
: ADST-R.REQUEST     ( run -- slot ) _ADST-R-REQUEST + ;
: ADST-R.TRANSCRIPT  ( run -- slot ) _ADST-R-TRANSCRIPT + ;

\ Whether RUN's file keeps its request and transcript.
: ADST-KEPT?  ( run -- flag ) ADST-R.FLAGS @ ADST-F-KEPT AND 0<> ;
\ The title of RUN's schedule and the model it ran on, as its request
\ named them; the index keeps both for every run.
: ADST-TITLE$  ( run -- address length ) ADST-R.TITLE BSLOT$ ;
: ADST-MODEL$  ( run -- address length ) ADST-R.MODEL BSLOT$ ;

\ A key: +0 the dispatch key   +32 its run's serial
40 CONSTANT _ADST-KEY-SIZE

\ A run's file: its payload is the store's identity, the row, and the
\ blob region.
32 CONSTANT _ADST-F-ROW
_ADST-F-ROW ADST-RUN-SIZE + CONSTANT _ADST-F-BLOB

: _ADST-MAGIC$  ( -- address length ) S" AKAGDRUN" ;
1 CONSTANT _ADST-FORMAT

: _ADST-ZERO?  ( address length -- flag )
    BEGIN DUP WHILE
        OVER C@ IF 2DROP 0 EXIT THEN
        1- SWAP 1+ SWAP
    REPEAT
    2DROP -1 ;

: _ADST-RID-DOMAIN$  ( -- address length ) S" akashic.agent.dispatch-run.v1" ;
: _ADST-DIGEST-DOMAIN$  ( -- address length )
    S" akashic.agent.dispatch-request.v1" ;

\ The RID of the run with dispatch KEY, in PRACTICE, in the store with
\ identity ID, into DEST.
: _ADST-RID!  ( id practice key dest -- )
    >R SHA3-256-BEGIN
    _ADST-RID-DOMAIN$ SHA3-256-ADD
    ROT 32 SHA3-256-ADD SWAP 32 SHA3-256-ADD 32 SHA3-256-ADD
    R> SHA3-256-END ;

\ The digest of REQUEST's bytes, into DEST: the same digest is the same
\ request.
: ADST-DIGEST  ( request dest -- )
    >R SHA3-256-BEGIN
    _ADST-DIGEST-DOMAIN$ SHA3-256-ADD
    DUP SDSP-REQUEST-U SHA3-256-ADD
    R> SHA3-256-END ;

\ The model REQUEST's operands name, or 0 0.
: _ADST-REQUEST-MODEL$  ( request -- address length )
    SDSP-OPERANDS$ DROP SACT-MODEL$ ;

\ =====================================================================
\  The store descriptor
\ =====================================================================

0x5254534450534441 CONSTANT _ADST-MAGIC  \ "ADSPDSTR"

  0 CONSTANT _ADST-MAGIC-OFF
  8 CONSTANT _ADST-SELF
 16 CONSTANT _ADST-PLACE
 24 CONSTANT _ADST-STATE
 32 CONSTANT _ADST-REASON
 40 CONSTANT _ADST-GENERATION   \ writes since OPEN
 48 CONSTANT _ADST-SERIAL       \ the next run's serial
 56 CONSTANT _ADST-RUNS         \ RTAB-SIZE bytes
 80 CONSTANT _ADST-KEYS         \ RTAB-SIZE bytes
104 CONSTANT _ADST-SERIALS      \ RTAB-SIZE bytes: OPEN's listing
128 CONSTANT _ADST-ID           \ the store's identity, 32 bytes
160 CONSTANT _ADST-PATH         \ the folder's path, then "/r" and digits
168 CONSTANT _ADST-FOLDER-U
176 CONSTANT _ADST-LISTED       \ OPEN saw a replacement's companions
184 CONSTANT _ADST-HAS-FOLDER   \ the folder is there
192 CONSTANT _ADST-WRITING      \ the run whose file is being written
\ Scratch: a digest, the payload a check reads, its tag, and its blob's
\ cursor.
200 CONSTANT _ADST-SCRATCH
_ADST-SCRATCH 32 + CONSTANT _ADST-PAYLOAD
_ADST-PAYLOAD 8 + CONSTANT _ADST-TAG
_ADST-TAG 8 + CONSTANT _ADST-CURSOR
\ The checked-record callbacks see the store up to here.
_ADST-CURSOR BSLOT-CURSOR-SIZE + CONSTANT _ADST-CONTEXT-U
_ADST-CONTEXT-U CONSTANT _ADST-REPL
_ADST-REPL VREPL-SIZE + 7 + -8 AND CONSTANT _ADST-SPEC
_ADST-SPEC CREC-SPEC-SIZE + 7 + -8 AND CONSTANT _ADST-WORK
_ADST-WORK CREC-WORK-SIZE + 7 + -8 AND CONSTANT ADST-SIZE

: _ADST.MAGIC       ( store -- a ) _ADST-MAGIC-OFF + ;
: _ADST.SELF        ( store -- a ) _ADST-SELF + ;
: _ADST.PLACE       ( store -- a ) _ADST-PLACE + ;
: _ADST.STATE       ( store -- a ) _ADST-STATE + ;
: _ADST.REASON      ( store -- a ) _ADST-REASON + ;
: _ADST.GENERATION  ( store -- a ) _ADST-GENERATION + ;
: _ADST.SERIAL      ( store -- a ) _ADST-SERIAL + ;
: _ADST.RUNS        ( store -- table ) _ADST-RUNS + ;
: _ADST.KEYS        ( store -- table ) _ADST-KEYS + ;
: _ADST.SERIALS     ( store -- table ) _ADST-SERIALS + ;
: ADST-IDENTITY     ( store -- id ) _ADST-ID + ;
: _ADST.PATH        ( store -- a ) _ADST-PATH + ;
: _ADST.FOLDER-U    ( store -- a ) _ADST-FOLDER-U + ;
: _ADST.LISTED      ( store -- a ) _ADST-LISTED + ;
: _ADST.HAS-FOLDER  ( store -- a ) _ADST-HAS-FOLDER + ;
: _ADST.WRITING     ( store -- a ) _ADST-WRITING + ;
: _ADST.SCRATCH     ( store -- a ) _ADST-SCRATCH + ;
: _ADST.PAYLOAD     ( store -- a ) _ADST-PAYLOAD + ;
: _ADST.TAG         ( store -- a ) _ADST-TAG + ;
: _ADST.CURSOR      ( store -- cursor ) _ADST-CURSOR + ;
: _ADST.REPL        ( store -- replacement ) _ADST-REPL + ;
: _ADST.SPEC        ( store -- spec ) _ADST-SPEC + ;
: _ADST.WORK        ( store -- work ) _ADST-WORK + ;

: ADST-VALID?  ( store -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _ADST.MAGIC @ _ADST-MAGIC <> IF DROP 0 EXIT THEN
    DUP _ADST.SELF @ = ;

: ADST-STATE@  ( store -- state ) _ADST.STATE @ ;
\ Why a blocked store is blocked; 0 otherwise.
: ADST-REASON@  ( store -- reason ) _ADST.REASON @ ;
\ How many writes the store made since OPEN: a list of the runs that
\ counted at one number is stale at another.
: ADST-GENERATION@  ( store -- n ) _ADST.GENERATION @ ;

: ADST-COUNT@  ( store -- n ) _ADST.RUNS RTAB-COUNT@ ;
\ Run INDEX, oldest first.
: ADST-NTH  ( index store -- run ) _ADST.RUNS ADST-RUN-SIZE RTAB-NTH ;

\ Frees a run's blobs.
: _ADST-RUN-FREE  ( run -- )
    DUP ADST-R.TITLE BSLOT-FREE DUP ADST-R.MODEL BSLOT-FREE
    DUP ADST-R.REQUEST BSLOT-FREE ADST-R.TRANSCRIPT BSLOT-FREE ;

\ Frees the runs, their blobs and their keys.
: _ADST-FREE-TABLES  ( store -- )
    DUP _ADST.RUNS ADST-RUN-SIZE _ADST-R-TITLE BSLOT-TABLE-FREE
    DUP _ADST.RUNS ADST-RUN-SIZE _ADST-R-MODEL BSLOT-TABLE-FREE
    DUP _ADST.RUNS ADST-RUN-SIZE _ADST-R-REQUEST BSLOT-TABLE-FREE
    DUP _ADST.RUNS ADST-RUN-SIZE _ADST-R-TRANSCRIPT BSLOT-TABLE-FREE
    DUP _ADST.RUNS ADST-RUN-SIZE RTAB-FREE
    DUP _ADST.KEYS _ADST-KEY-SIZE RTAB-FREE
    _ADST.SERIALS 8 RTAB-FREE ;

\ Blocking frees the tables: a blocked store holds nothing to trust.
: _ADST-BLOCK!  ( reason store -- )
    DUP _ADST-FREE-TABLES
    DUP ADST-IDENTITY RID-CLEAR
    0 OVER _ADST.SERIAL !
    ADST-BLOCKED OVER _ADST.STATE !
    _ADST.REASON ! ;

\ OK when the store can take an operation.
: _ADST-READY  ( store -- status )
    DUP ADST-VALID? 0= IF DROP ADST-S-INVALID EXIT THEN
    ADST-STATE@ DUP ADST-READY = IF DROP ADST-S-OK EXIT THEN
    ADST-BLOCKED = IF ADST-S-BLOCKED ELSE ADST-S-STATE THEN ;

\ The store's 32-byte identity, drawn from the entropy source when its
\ first run needs it for a RID.  Every run's file then carries it.
: _ADST-IDENTITY!  ( store -- status )
    ADST-IDENTITY
    DUP RID-ZERO? 0= IF DROP ADST-S-OK EXIT THEN
    DUP RID-SIZE ENTROPY-FILL ENTROPY-S-OK <> IF
        RID-CLEAR ADST-S-ENTROPY EXIT
    THEN
    RID-ZERO? IF ADST-S-ENTROPY ELSE ADST-S-OK THEN ;

\ =====================================================================
\  Paths
\ =====================================================================
\  The store keeps its folder's path in a block of its own with room for
\  the name of any run's file after it: "/r" and up to 19 digits.

21 CONSTANT _ADST-NAME-ROOM

\ The folder's path.
: _ADST-FOLDER$  ( store -- address length )
    DUP _ADST.PATH @ SWAP _ADST.FOLDER-U @ ;

\ The path of the file of the run with SERIAL, in the store's block.
: _ADST-RUN-PATH$  ( serial store -- address length )
    >R NUM>STR                                        ( digits u )
    R@ _ADST.PATH @ R@ _ADST.FOLDER-U @ +             ( digits u at )
    [CHAR] / OVER C! [CHAR] r OVER 1+ C!
    2 + SWAP DUP >R MOVE                              ( ; R: store u )
    R> R@ _ADST.FOLDER-U @ + 2 + R> _ADST.PATH @ SWAP ;

\ The serial a run's file name gives, or 0 for any other name: r and a
\ positive serial in decimal, without leading zeros.
: _ADST-NAME-SERIAL  ( name-a name-u -- serial|0 )
    DUP 2 < OVER _ADST-NAME-ROOM > OR IF 2DROP 0 EXIT THEN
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
: _ADST-COMPANION?  ( name-a name-u -- flag )
    VREPL-DERIVED-NAME-LEN <> IF DROP 0 EXIT THEN
    DUP C@ [CHAR] . <> IF DROP 0 EXIT THEN
    DUP 2 + C@ [CHAR] - <> IF DROP 0 EXIT THEN
    1+ C@ DUP [CHAR] s = OVER [CHAR] b = OR SWAP [CHAR] m = OR ;

\ Wipes and frees U bytes at ADDRESS: a run's file holds its transcript.
: _ADST-WIPE-FREE  ( address u -- ) OVER SWAP 0 FILL FREE ;

\ =====================================================================
\  A run's file
\ =====================================================================
\  OPEN checks every file it reads, and a write the file it writes.  While
\  a check runs, the store holds the payload it reads and the serial the
\  file's name gives, which is the record's tag.

: _ADST-P-ROW  ( payload -- run ) _ADST-F-ROW + ;

\ How a recorded run may end: any end the catalog pairs, except not
\ started, which only Daybook records for runs it never handed over.  A
\ run its provider refused to start ends blocked.
: _ADST-END-OK?  ( outcome reason -- flag )
    OVER SACT-O-NOT-STARTED = IF 2DROP 0 EXIT THEN
    SACT-OUTCOME-OK? ;

VARIABLE _ADSV-S
VARIABLE _ADSV-RUN

\ A run's row: the serial its file's name gives, the RID its store,
\ Practice and key give, a request digest, a permission and its revision,
\ times and a reply size not below zero, and no flag but KEPT.  In flight
\ it has no end and keeps its request; ended, its end is one a recorded
\ run can have.
: _ADST-ROW-OK?  ( run store -- flag )
    _ADSV-S ! _ADSV-RUN !
    _ADSV-RUN @ ADST-R.SERIAL @ _ADSV-S @ _ADST.TAG @ <> IF 0 EXIT THEN
    _ADSV-S @ _ADST.PAYLOAD @ _ADSV-RUN @ ADST-R.PRACTICE
        _ADSV-RUN @ ADST-R.KEY _ADSV-S @ _ADST.SCRATCH _ADST-RID!
    _ADSV-S @ _ADST.SCRATCH _ADSV-RUN @ ADST-R.RID RID= 0= IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.KEY 32 _ADST-ZERO? IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.DIGEST 32 _ADST-ZERO? IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.PRACTICE RID-ZERO? IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.PERMISSION RID-ZERO? IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.REVISION @ 1 < IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.ACCEPTED @ 0< IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.ENDED @ 0< IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.REPLY-U @ 0< IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.FLAGS @ ADST-F-KEPT INVERT AND IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.PHASE @ ADST-ACCEPTED = IF
        _ADSV-RUN @ ADST-R.OUTCOME 16 _ADST-ZERO?
        _ADSV-RUN @ ADST-R.ENDED @ 0= AND
        _ADSV-RUN @ ADST-R.REPLY-U @ 0= AND
        _ADSV-RUN @ ADST-KEPT? AND EXIT
    THEN
    _ADSV-RUN @ ADST-R.PHASE @ ADST-ENDED <> IF 0 EXIT THEN
    _ADSV-RUN @ ADST-R.OUTCOME @ _ADSV-RUN @ ADST-R.REASON @ _ADST-END-OK? ;

\ Whether the U bytes at REQUEST are the request RUN was accepted for: a
\ hand-over SDSP-REQUEST-OK? accepts, exactly that long, with the run's
\ digest, key, Practice and permission.  Its header is read only once the
\ bytes hold one.
: _ADST-REQUEST-OK?  ( run request u store -- flag )
    >R
    DUP SDSP-REQUEST-HEAD < IF 2DROP DROP R> DROP 0 EXIT THEN
    OVER SDSP-R.SIZE @ <> IF 2DROP R> DROP 0 EXIT THEN
    DUP -1 SDSP-REQUEST-OK? IF 2DROP R> DROP 0 EXIT THEN
    DUP R@ _ADST.SCRATCH ADST-DIGEST
    OVER ADST-R.DIGEST R> _ADST.SCRATCH 32 SWAP 32 COMPARE IF 2DROP 0 EXIT THEN
    OVER ADST-R.KEY OVER SDSP-R.KEY 32 TUCK COMPARE IF 2DROP 0 EXIT THEN
    OVER ADST-R.PRACTICE OVER SDSP-R.PRACTICE RID= 0= IF 2DROP 0 EXIT THEN
    OVER ADST-R.PERMISSION OVER SDSP-R.PERMISSION RID= 0= IF 2DROP 0 EXIT THEN
    SDSP-R.PERMISSION-REVISION @ SWAP ADST-R.REVISION @ = ;

VARIABLE _ADSV-BLOB-U
VARIABLE _ADSV-TA  VARIABLE _ADSV-TU
VARIABLE _ADSV-MA  VARIABLE _ADSV-MU
VARIABLE _ADSV-QA  VARIABLE _ADSV-QU

\ The blob region holds exactly the run's parts, in order: its title and
\ model, then, when it keeps them, its request, its own, and its
\ transcript.  Its title and model are those its request names.
: _ADST-BLOBS-OK?  ( blob-u store -- flag )
    _ADSV-S ! _ADSV-BLOB-U !
    _ADSV-S @ _ADST.PAYLOAD @ DUP _ADST-F-BLOB + _ADSV-BLOB-U @
        _ADSV-S @ _ADST.CURSOR BSLOT-CURSOR-INIT
    _ADST-P-ROW _ADSV-RUN !
    _ADSV-RUN @ ADST-R.TITLE _ADSV-S @ _ADST.CURSOR BSLOT-NEXT
        _ADSV-TU ! _ADSV-TA !
    _ADSV-RUN @ ADST-R.MODEL _ADSV-S @ _ADST.CURSOR BSLOT-NEXT
        _ADSV-MU ! _ADSV-MA !
    _ADSV-RUN @ ADST-R.REQUEST _ADSV-S @ _ADST.CURSOR BSLOT-NEXT
        _ADSV-QU ! _ADSV-QA !
    _ADSV-RUN @ ADST-R.TRANSCRIPT _ADSV-S @ _ADST.CURSOR BSLOT-NEXT NIP
    _ADSV-S @ _ADST.CURSOR BSLOT-AT@ _ADSV-BLOB-U @ <> IF DROP 0 EXIT THEN
    _ADSV-RUN @ ADST-KEPT? 0= IF
        \ A run that let its request go keeps no transcript either.
        _ADSV-QU @ OR 0= EXIT
    THEN
    DROP
    _ADSV-RUN @ _ADSV-QA @ _ADSV-QU @ _ADSV-S @ _ADST-REQUEST-OK? 0= IF
        0 EXIT
    THEN
    _ADSV-QA @ SDSP-TITLE$ _ADSV-TA @ _ADSV-TU @ STR-STR= 0= IF 0 EXIT THEN
    _ADSV-QA @ _ADST-REQUEST-MODEL$ _ADSV-MA @ _ADSV-MU @ STR-STR= ;

\ The checked-record callbacks.  The context is the store's head.  A
\ run's file carries the store's identity, the same in every file.
: _ADST-VALIDATE  ( store store-u payload payload-u tag -- status )
    4 PICK _ADST.TAG @ <> IF 2DROP 2DROP CREC-S-SEMANTIC EXIT THEN
    2SWAP DROP >R                            ( payload payload-u ; R: store )
    DUP _ADST-F-BLOB < IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    OVER R@ _ADST.PAYLOAD !
    OVER RID-ZERO? IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    R@ ADST-IDENTITY RID-ZERO? 0= IF
        OVER R@ ADST-IDENTITY RID= 0= IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    THEN
    OVER _ADST-P-ROW R@ _ADST-ROW-OK? 0= IF 2DROP R> DROP CREC-S-SEMANTIC EXIT THEN
    NIP _ADST-F-BLOB - R> _ADST-BLOBS-OK? IF CREC-S-OK ELSE CREC-S-SEMANTIC THEN ;

\ The bytes the file of RUN takes after its envelope: the identity, the
\ row, its title and model, and, when it keeps them, its request and
\ transcript, each padded to a cell.
: _ADST-PAYLOAD-U  ( run -- payload-u )
    DUP ADST-R.TITLE 8 + @ BSLOT-PADDED
    OVER ADST-R.MODEL 8 + @ BSLOT-PADDED +
    OVER ADST-KEPT? IF
        OVER ADST-R.REQUEST 8 + @ BSLOT-PADDED +
        OVER ADST-R.TRANSCRIPT 8 + @ BSLOT-PADDED +
    THEN
    NIP _ADST-F-BLOB + ;

\ Writes the run _ADST.WRITING names into PAYLOAD: the identity, its row,
\ and the region with its parts, whose slots then hold their offsets.
: _ADST-ENCODE  ( store store-u payload payload-u tag -- status )
    DROP ROT DROP                            ( store payload payload-u )
    >R OVER ADST-IDENTITY OVER RID-SIZE MOVE
    OVER _ADST.WRITING @ OVER _ADST-P-ROW ADST-RUN-SIZE MOVE
    DUP _ADST-P-ROW ADST-KEPT? 0= IF
        DUP _ADST-P-ROW ADST-R.REQUEST BSLOT-SIZE 0 FILL
        DUP _ADST-P-ROW ADST-R.TRANSCRIPT BSLOT-SIZE 0 FILL
    THEN
    DUP _ADST-F-BLOB + R> _ADST-F-BLOB - 3 PICK _ADST.CURSOR BSLOT-CURSOR-INIT
    _ADST-P-ROW                              ( store row )
    DUP ADST-R.TITLE 2 PICK _ADST.CURSOR BSLOT-PUT
    DUP ADST-R.MODEL 2 PICK _ADST.CURSOR BSLOT-PUT
    DUP ADST-R.REQUEST 2 PICK _ADST.CURSOR BSLOT-PUT
    ADST-R.TRANSCRIPT SWAP _ADST.CURSOR BSLOT-PUT
    CREC-S-OK ;

VARIABLE _ADSE-S
VARIABLE _ADSE-U
VARIABLE _ADSE-CAP
VARIABLE _ADSE-REC

\ The bytes of RUN's file, checked as OPEN would check them.  The caller
\ wipes and frees the record.
: _ADST-ENCODE-FILE  ( run store -- record record-u status )
    _ADSE-S ! DUP _ADSE-S @ _ADST.WRITING !
    DUP ADST-R.SERIAL @ _ADSE-S @ _ADST.TAG !
    _ADST-PAYLOAD-U _ADSE-U !
    _ADSE-U @ _ADSE-S @ _ADST.SPEC CREC-MEASURE IF
        DROP 0 0 ADST-S-INVALID EXIT
    THEN
    _ADSE-CAP !
    _ADSE-CAP @ ALLOCATE IF DROP 0 0 ADST-S-NOMEM EXIT THEN _ADSE-REC !
    _ADSE-S @ _ADST-CONTEXT-U _ADSE-U @ _ADSE-S @ _ADST.TAG @
    _ADSE-REC @ _ADSE-CAP @ _ADSE-S @ _ADST.SPEC _ADSE-S @ _ADST.WORK
        CREC-ENCODE
    IF DROP _ADSE-REC @ _ADSE-CAP @ _ADST-WIPE-FREE 0 0 ADST-S-INVALID EXIT THEN
    _ADSE-S @ _ADST-CONTEXT-U _ADSE-REC @ 3 PICK
        _ADSE-S @ _ADST.SPEC _ADSE-S @ _ADST.WORK CREC-VALIDATE
    IF DROP _ADSE-REC @ _ADSE-CAP @ _ADST-WIPE-FREE 0 0 ADST-S-INVALID EXIT THEN
    _ADSE-REC @ SWAP ADST-S-OK ;

VARIABLE _ADSR-S
VARIABLE _ADSR-FD
VARIABLE _ADSR-SIZE
VARIABLE _ADSR-BUF

\ Reads the file of the run with SERIAL into a block of its own: the
\ record and its length.  NOT-FOUND when the folder holds no such file.
: _ADST-READ-FILE  ( serial store -- record record-u status )
    DUP _ADSR-S ! _ADST-RUN-PATH$ VFS-FF-READ _ADSR-S @ _ADST.PLACE @
        PLACE-OPEN
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF ADST-S-NOT-FOUND ELSE ADST-S-IO THEN
        0 0 ROT EXIT
    THEN
    DUP _ADSR-FD ! VFS-SIZE _ADSR-SIZE !
    _ADSR-SIZE @ CREC-HEADER-SIZE < IF
        _ADSR-FD @ VFS-CLOSE? DROP 0 0 ADST-S-INVALID EXIT
    THEN
    _ADSR-SIZE @ ALLOCATE IF
        DROP _ADSR-FD @ VFS-CLOSE? DROP 0 0 ADST-S-NOMEM EXIT
    THEN
    _ADSR-BUF !
    _ADSR-BUF @ _ADSR-SIZE @ _ADSR-FD @ VFS-READ-EXACT
    _ADSR-FD @ VFS-CLOSE? DROP
    IF _ADSR-BUF @ _ADSR-SIZE @ _ADST-WIPE-FREE 0 0 ADST-S-IO EXIT THEN
    _ADSR-BUF @ _ADSR-SIZE @ ADST-S-OK ;

\ Checks RECORD as the file of the run with SERIAL: a checked-record
\ status.  The payload is then CREC-PAYLOAD$ of the store's work.
: _ADST-CHECK  ( record record-u serial store -- status )
    TUCK _ADST.TAG !
    >R R@ _ADST-CONTEXT-U 2SWAP R@ _ADST.SPEC R> _ADST.WORK CREC-VALIDATE ;

\ =====================================================================
\  Reading the store
\ =====================================================================

VARIABLE _ADSL-S
VARIABLE _ADSL-STATUS

\ OPEN's listing: each run's file adds its serial, in order, to the
\ serials; a replacement's companion says recovery has work.  Memory
\ refusing the list stops it with NOMEM.
: _ADST-LIST-ONE  ( name-a name-u type store -- more? )
    _ADSL-S !
    VFS-T-FILE <> IF 2DROP -1 EXIT THEN
    2DUP _ADST-COMPANION? IF 2DROP -1 _ADSL-S @ _ADST.LISTED ! -1 EXIT THEN
    _ADST-NAME-SERIAL ?DUP 0= IF -1 EXIT THEN          ( serial )
    _ADSL-S @ _ADST.SERIALS 8 RTAB-RESERVE IF
        DROP ADST-S-NOMEM _ADSL-STATUS ! 0 EXIT
    THEN
    DUP _ADSL-S @ _ADST.SERIALS @ _ADSL-S @ _ADST.SERIALS RTAB-COUNT@ 8
        RTAB-SEARCH-ID IF 2DROP -1 EXIT THEN            ( serial index )
    _ADSL-S @ _ADST.SERIALS 8 RTAB-INSERT ! -1 ;

\ Lists the folder's run files into the serials, ascending.  0, or why
\ the folder could not be listed.
: _ADST-LIST  ( store -- status )
    DUP _ADST.SERIALS 8 RTAB-FREE
    0 OVER _ADST.LISTED !
    ADST-S-OK _ADSL-STATUS !
    DUP _ADST-FOLDER$ ROT DUP _ADST.PLACE @ SWAP ['] _ADST-LIST-ONE SWAP
    PLACE-LIST IF ADST-S-IO EXIT THEN
    _ADSL-STATUS @ ;

\ The last listed serial, or 0.
: _ADST-LAST-LISTED  ( store -- serial )
    _ADST.SERIALS DUP RTAB-COUNT@ ?DUP 0= IF DROP 0 EXIT THEN
    1- SWAP 8 RTAB-NTH @ ;

\ Finishes or undoes a cut-off replacement of the file of the run with
\ SERIAL.  False once that blocked the store.
: _ADST-RECOVER-ONE  ( serial store -- flag )
    >R R@ _ADST-RUN-PATH$ R@ _ADST.PLACE @ DUP PLACE-WRITABLE?
        R@ _ADST.REPL PLACE-VREPL! IF ADST-R-IO R> _ADST-BLOCK! 0 EXIT THEN
    R@ _ADST.REPL ['] VREPL-RECOVER CATCH IF DROP VREPL-S-RECOVERY THEN
    DUP VREPL-S-READ-ONLY = IF DROP ADST-R-READ-ONLY R> _ADST-BLOCK! 0 EXIT THEN
    DUP VREPL-S-OK = OVER VREPL-S-ROLLED-BACK = OR
    SWAP VREPL-S-COMMITTED-CLEANUP = OR IF R> DROP -1 EXIT THEN
    ADST-R-UNCERTAIN R> _ADST-BLOCK! 0 ;

\ When the listing met a replacement's companions, finishes or undoes
\ each cut-off replacement: of every listed run's file and of every
\ serial up to the one after the last, so a file a replacement had moved
\ aside comes back.  The folder is then listed again.
: _ADST-RECOVER  ( store -- )
    DUP _ADST.LISTED @ 0= IF DROP EXIT THEN
    DUP _ADST-LAST-LISTED 2 + 1 ?DO
        I OVER _ADST-RECOVER-ONE 0= IF DROP UNLOOP EXIT THEN
    LOOP
    DUP _ADST-LIST IF ADST-R-IO SWAP _ADST-BLOCK! EXIT THEN
    DROP ;

VARIABLE _ADSTK-S
VARIABLE _ADSTK-P
VARIABLE _ADSTK-RUN
VARIABLE _ADSTK-RG
VARIABLE _ADSTK-I

\ Gives the slot at OFFSET of the run being taken its own copy of its
\ bytes.  After a refusal, a slot keeps only being emptied, for it still
\ holds an offset.
: _ADSTK-OWN  ( status offset -- status )
    OVER IF _ADSTK-RUN @ + BSLOT-SIZE 0 FILL EXIT THEN
    _ADSTK-RUN @ + _ADSTK-RG @ OVER BSLOT-OWN IF
        BSLOT-SIZE 0 FILL DROP ADST-S-NOMEM EXIT
    THEN
    DROP ;

\ Takes the checked file's run into the index.  OPEN reads the files in
\ serial order, so the run goes at the end, and its key among the keys:
\ two files with one key are not one store's.  The first file gives the
\ store its identity.  The run keeps its title and model, and in flight
\ its request and transcript; an ended run's stay on disk.
: _ADST-TAKE  ( store -- status )
    _ADSTK-S !
    _ADSTK-S @ _ADST.WORK CREC-PAYLOAD$ DROP _ADSTK-P !
    _ADSTK-S @ ADST-IDENTITY RID-ZERO? IF
        _ADSTK-P @ _ADSTK-S @ ADST-IDENTITY RID-SIZE MOVE
    THEN
    _ADSTK-P @ _ADST-P-ROW ADST-R.KEY _ADSTK-S @ _ADST.KEYS @
        _ADSTK-S @ _ADST.KEYS RTAB-COUNT@ _ADST-KEY-SIZE RTAB-SEARCH
    IF DROP ADST-S-INVALID EXIT THEN _ADSTK-I !
    _ADSTK-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-RESERVE
    _ADSTK-S @ _ADST.KEYS _ADST-KEY-SIZE RTAB-RESERVE OR IF
        ADST-S-NOMEM EXIT
    THEN
    _ADSTK-S @ ADST-COUNT@ _ADSTK-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-INSERT
        _ADSTK-RUN !
    _ADSTK-P @ _ADST-P-ROW _ADSTK-RUN @ ADST-RUN-SIZE MOVE
    _ADSTK-RUN @ ADST-R.PHASE @ ADST-ENDED = IF
        _ADSTK-RUN @ ADST-R.REQUEST BSLOT-SIZE 0 FILL
        _ADSTK-RUN @ ADST-R.TRANSCRIPT BSLOT-SIZE 0 FILL
    THEN
    _ADSTK-P @ _ADST-F-BLOB + _ADSTK-RG !
    ADST-S-OK
    _ADST-R-TITLE _ADSTK-OWN _ADST-R-MODEL _ADSTK-OWN
    _ADST-R-REQUEST _ADSTK-OWN _ADST-R-TRANSCRIPT _ADSTK-OWN
    ?DUP IF
        _ADSTK-RUN @ _ADST-RUN-FREE
        _ADSTK-S @ ADST-COUNT@ 1- _ADSTK-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-DELETE
        EXIT
    THEN
    _ADSTK-I @ _ADSTK-S @ _ADST.KEYS _ADST-KEY-SIZE RTAB-INSERT   ( key )
    _ADSTK-RUN @ ADST-R.KEY OVER 32 MOVE
    _ADSTK-RUN @ ADST-R.SERIAL @ SWAP 32 + !
    ADST-S-OK ;

VARIABLE _ADSO-S

\ Why a run's file could not be taken, as the store is blocked.
: _ADST-READ-REASON  ( status -- reason )
    ADST-S-INVALID = IF ADST-R-CORRUPT ELSE ADST-R-IO THEN ;

\ Reads each listed run's file into the index, then counts on from the
\ last serial.  A file that fails its checks blocks the store, and so do
\ the disk or memory failing: nothing loads.
: _ADST-LOAD  ( store -- )
    _ADSO-S !
    _ADSO-S @ _ADST.SERIALS RTAB-COUNT@ 0 ?DO
        I _ADSO-S @ _ADST.SERIALS 8 RTAB-NTH @           ( serial )
        DUP _ADSO-S @ _ADST-READ-FILE ?DUP IF            ( serial record u status )
            NIP NIP NIP _ADST-READ-REASON _ADSO-S @ _ADST-BLOCK! UNLOOP EXIT
        THEN
        2DUP 4 PICK _ADSO-S @ _ADST-CHECK ?DUP IF        ( serial record u crec )
            >R _ADST-WIPE-FREE DROP
            R> CREC-S-UNSUPPORTED = IF ADST-R-FUTURE ELSE ADST-R-CORRUPT THEN
            _ADSO-S @ _ADST-BLOCK! UNLOOP EXIT
        THEN
        _ADSO-S @ _ADST-TAKE >R _ADST-WIPE-FREE DROP R>
        ?DUP IF _ADST-READ-REASON _ADSO-S @ _ADST-BLOCK! UNLOOP EXIT THEN
    LOOP
    _ADSO-S @ ADST-COUNT@ ?DUP IF
        1- _ADSO-S @ ADST-NTH ADST-R.SERIAL @ 1+
    ELSE
        1
    THEN _ADSO-S @ _ADST.SERIAL !
    _ADSO-S @ _ADST.SERIALS 8 RTAB-FREE ;

\ =====================================================================
\  Writing a run's file
\ =====================================================================

\ Makes the folder when it is not there yet.
: _ADST-FOLDER!  ( store -- status )
    DUP _ADST.HAS-FOLDER @ IF DROP ADST-S-OK EXIT THEN
    DUP _ADST-FOLDER$ 2 PICK _ADST.PLACE @ PLACE-MKDIR ?DUP IF
        VFS-IOR-REASON DUP VFS-R-EXISTS <> IF
            NIP DUP VFS-R-READONLY = IF DROP ADST-S-READ-ONLY EXIT THEN
            VFS-R-NOSPC = IF ADST-S-FULL ELSE ADST-S-IO THEN EXIT
        THEN
        DROP
    THEN
    -1 SWAP _ADST.HAS-FOLDER ! ADST-S-OK ;

\ The store after a replacement: a write more, the place refusing it, a
\ failure that changed nothing, or blocked when nobody can tell which.
: _ADST-REPLACED  ( vrepl-status store -- status )
    OVER VREPL-S-OK = 2 PICK VREPL-S-COMMITTED-CLEANUP = OR IF
        NIP 1 SWAP _ADST.GENERATION +! ADST-S-OK EXIT
    THEN
    OVER VREPL-S-READ-ONLY = IF 2DROP ADST-S-READ-ONLY EXIT THEN
    OVER VREPL-S-NOMEM = IF 2DROP ADST-S-NOMEM EXIT THEN
    OVER VREPL-S-IO = 2 PICK VREPL-S-CONFLICT = OR
    2 PICK VREPL-S-BUSY = OR 2 PICK VREPL-S-INVALID = OR IF
        2DROP ADST-S-IO EXIT
    THEN
    NIP ADST-R-UNCERTAIN SWAP _ADST-BLOCK! ADST-S-BLOCKED ;

VARIABLE _ADSP-S
VARIABLE _ADSP-NOSPC

\ Writes RUN's file once: the status, and whether a refusal was for want
\ of room on the volume once its reclaim hooks freed what they could.
: _ADST-PUT  ( run store -- status no-room? )
    _ADSP-S !
    _ADSP-S @ _ADST-FOLDER! ?DUP IF NIP 0 EXIT THEN
    DUP _ADSP-S @ _ADST-ENCODE-FILE ?DUP IF NIP NIP NIP 0 EXIT THEN
    ROT ADST-R.SERIAL @ _ADSP-S @ _ADST-RUN-PATH$ _ADSP-S @ _ADST.PLACE @
        DUP PLACE-WRITABLE? _ADSP-S @ _ADST.REPL PLACE-VREPL!
    IF _ADST-WIPE-FREE ADST-S-IO 0 EXIT THEN          ( record record-u )
    _ADSP-S @ _ADST.REPL VREPL.VFS @ VFS-NOSPC-COUNT@ _ADSP-NOSPC !
    2DUP _ADSP-S @ _ADST.REPL ['] VREPL-REPLACE CATCH IF
        2DROP DROP VREPL-S-UNCERTAIN
    THEN                                              ( record record-u vstatus )
    >R _ADST-WIPE-FREE R>
    DUP VREPL-S-IO = IF
        _ADSP-NOSPC @ _ADSP-S @ _ADST.REPL VREPL.VFS @ VFS-RECLAIM-NOSPC?
    ELSE
        0
    THEN                                              ( vstatus no-room? )
    SWAP _ADSP-S @ _ADST-REPLACED SWAP ;

\ The oldest ended run other than EXCEPT whose file keeps its request and
\ transcript, or 0.
: _ADST-OLDEST-KEPT  ( except store -- run|0 )
    DUP ADST-COUNT@ 0 ?DO
        I OVER ADST-NTH
        DUP ADST-R.PHASE @ ADST-ENDED = OVER ADST-KEPT? AND
        OVER 4 PICK <> AND IF NIP NIP UNLOOP EXIT THEN
        DROP
    LOOP
    2DROP 0 ;

\ Lets the oldest ended run other than EXCEPT that keeps its request and
\ transcript go: its file is rewritten with its row, title and model
\ alone.  False when there is none, or its file could not be rewritten.
: _ADST-LET-GO  ( except store -- flag )
    TUCK _ADST-OLDEST-KEPT ?DUP 0= IF DROP 0 EXIT THEN    ( store run )
    DUP ADST-R.FLAGS DUP @ ADST-F-KEPT INVERT AND SWAP !
    DUP ROT _ADST-PUT DROP IF                           ( run )
        ADST-R.FLAGS DUP @ ADST-F-KEPT OR SWAP ! 0 EXIT
    THEN
    DROP -1 ;

\ Writes RUN's file.  When the volume has no room for it, the oldest
\ ended runs let their request and transcript go, one at a time, and the
\ write is tried again after each; with none left, FULL.  Any other
\ refusal is the caller's to undo; one whose outcome is unknown blocked
\ the store.
: _ADST-WRITE  ( run store -- status )
    BEGIN
        2DUP _ADST-PUT IF DUP ADST-S-IO = ELSE 0 THEN
    WHILE
        DROP 2DUP _ADST-LET-GO 0= IF 2DROP ADST-S-FULL EXIT THEN
    REPEAT
    NIP NIP ;

\ =====================================================================
\  Lifecycle
\ =====================================================================

\ Configures STORE, ADST-SIZE cell-aligned bytes, to keep its runs in the
\ folder PATH names in PLACE.  The store starts closed.
: ADST-INIT  ( place path path-u store -- status )
    DUP 0= OVER 7 AND OR IF 2DROP 2DROP ADST-S-INVALID EXIT THEN
    DUP ADST-VALID? IF 2DROP 2DROP ADST-S-STATE EXIT THEN
    3 PICK 0= 2 PICK 1 < OR IF 2DROP 2DROP ADST-S-INVALID EXIT THEN
    DUP ADST-SIZE 0 FILL
    >R
    DUP _ADST-NAME-ROOM + ALLOCATE IF
        DROP 2DROP DROP R> DROP ADST-S-NOMEM EXIT
    THEN                                              ( place path u block )
    DUP R@ _ADST.PATH ! SWAP DUP R@ _ADST.FOLDER-U ! MOVE
    R@ _ADST.PLACE !
    _ADST-MAGIC$ _ADST-FORMAT CREC-TAG-POSITIVE ['] _ADST-ENCODE
        ['] _ADST-VALIDATE R@ _ADST.SPEC CREC-SPEC-INIT
    \ A run's file grows with its transcript; memory, not the format,
    \ bounds it.
    _ADST-F-BLOB 1 62 LSHIFT 8 R@ _ADST.SPEC CREC-SPEC-FRAMED! OR
    R@ _ADST.SPEC CREC-SPEC-SEAL OR
    R@ _ADST.WORK CREC-WORK-INIT OR IF
        R@ _ADST.PATH @ FREE R> ADST-SIZE 0 FILL ADST-S-INVALID EXIT
    THEN
    R@ DUP _ADST.SELF !
    _ADST-MAGIC R@ _ADST.MAGIC !
    ADST-CLOSED R> _ADST.STATE !
    ADST-S-OK ;

\ Frees what OPEN read.  The store stays configured.
: ADST-CLOSE  ( store -- status )
    DUP ADST-VALID? 0= IF DROP ADST-S-INVALID EXIT THEN
    DUP _ADST-FREE-TABLES
    DUP ADST-IDENTITY RID-CLEAR
    0 OVER _ADST.SERIAL !
    0 OVER _ADST.GENERATION !
    0 OVER _ADST.REASON !
    0 OVER _ADST.HAS-FOLDER !
    ADST-CLOSED SWAP _ADST.STATE !
    ADST-S-OK ;

\ Closes the store and gives back its folder's path and its files'
\ binding.  ADST-INIT configures it again.
: ADST-FINI  ( store -- status )
    DUP ADST-VALID? 0= IF DROP ADST-S-INVALID EXIT THEN
    DUP ADST-CLOSE DROP
    DUP _ADST.REPL VREPL-VALID? IF DUP _ADST.REPL VREPL-FINI DROP THEN
    DUP _ADST.PATH @ ?DUP IF FREE THEN
    ADST-SIZE 0 FILL
    ADST-S-OK ;

\ Lists the folder, finishes or undoes a replacement cut off, and reads
\ every run's file.  Returns OK when the store is READY, or BLOCKED with
\ ADST-REASON@ saying why it cannot be used.
: ADST-OPEN  ( store -- status )
    DUP ADST-VALID? 0= IF DROP ADST-S-INVALID EXIT THEN
    DUP ADST-STATE@ ADST-CLOSED <> IF DROP ADST-S-STATE EXIT THEN
    ADST-READY OVER _ADST.STATE !
    0 OVER _ADST.REASON !
    DUP _ADST-LIST IF ADST-R-IO OVER _ADST-BLOCK! DROP ADST-S-BLOCKED EXIT THEN
    DUP _ADST-RECOVER
    DUP ADST-STATE@ ADST-READY <> IF DROP ADST-S-BLOCKED EXIT THEN
    DUP _ADST-LOAD
    ADST-STATE@ ADST-READY = IF ADST-S-OK ELSE ADST-S-BLOCKED THEN ;

\ =====================================================================
\  Operations
\ =====================================================================

\ Whether RUN is one of the store's runs.
: _ADST-RUN?  ( run store -- flag )
    DUP _ADST.RUNS @ ROT SWAP -                       ( store offset )
    DUP 0< IF 2DROP 0 EXIT THEN
    ADST-RUN-SIZE /MOD SWAP IF 2DROP 0 EXIT THEN      ( store index )
    SWAP ADST-COUNT@ < ;

\ The run with dispatch KEY, or 0.
: ADST-FIND  ( key store -- run|0 )
    DUP _ADST-READY IF 2DROP 0 EXIT THEN
    >R R@ _ADST.KEYS @ R@ _ADST.KEYS RTAB-COUNT@ _ADST-KEY-SIZE RTAB-RECORD
    ?DUP 0= IF R> DROP 0 EXIT THEN
    32 + @ R@ _ADST.RUNS @ R@ ADST-COUNT@ ADST-RUN-SIZE RTAB-SEARCH-ID
    IF R> ADST-NTH ELSE DROP R> DROP 0 THEN ;

VARIABLE _ADSX-S
VARIABLE _ADSX-RUN
CREATE _ADSX-SLOT BSLOT-SIZE ALLOT

\ A copy of the transcript of RUN, which the caller owns, wipes and frees:
\ in flight, of the one ADST-TRANSCRIPT! set; ended, of the one its file
\ keeps, read now; 0 0 when it has none.  A file that no longer holds the
\ run the index has is INVALID.
: ADST-TRANSCRIPT@  ( run store -- address length status )
    DUP _ADST-READY ?DUP IF NIP NIP 0 0 ROT EXIT THEN
    2DUP _ADST-RUN? 0= IF 2DROP 0 0 ADST-S-INVALID EXIT THEN
    _ADSX-S ! _ADSX-RUN !
    _ADSX-SLOT BSLOT-SIZE 0 FILL
    _ADSX-RUN @ ADST-R.PHASE @ ADST-ACCEPTED = IF
        _ADSX-RUN @ ADST-R.TRANSCRIPT BSLOT$ _ADSX-SLOT BSLOT! IF
            0 0 ADST-S-NOMEM EXIT
        THEN
        _ADSX-SLOT BSLOT$ ADST-S-OK EXIT
    THEN
    _ADSX-RUN @ ADST-KEPT? 0= IF 0 0 ADST-S-OK EXIT THEN
    _ADSX-RUN @ ADST-R.SERIAL @ _ADSX-S @ _ADST-READ-FILE ?DUP IF
        NIP NIP DUP ADST-S-NOT-FOUND = IF DROP ADST-S-IO THEN 0 0 ROT EXIT
    THEN                                              ( record u )
    2DUP _ADSX-RUN @ ADST-R.SERIAL @ _ADSX-S @ _ADST-CHECK IF
        _ADST-WIPE-FREE 0 0 ADST-S-INVALID EXIT
    THEN
    _ADSX-S @ _ADST.WORK CREC-PAYLOAD$ DROP            ( record u payload )
    DUP _ADST-P-ROW _ADSX-RUN @ _ADST-R-TITLE TUCK COMPARE IF
        DROP _ADST-WIPE-FREE 0 0 ADST-S-INVALID EXIT
    THEN
    DUP _ADST-P-ROW ADST-R.TRANSCRIPT _ADSX-SLOT BSLOT-SIZE MOVE
    _ADST-F-BLOB + _ADSX-SLOT BSLOT-OWN
    >R _ADST-WIPE-FREE R> IF 0 0 ADST-S-NOMEM EXIT THEN
    _ADSX-SLOT BSLOT$ ADST-S-OK ;

\ Whether REQUEST can be accepted: an occurrence's hand-over
\ (SDSP-REQUEST-OK?) naming a permission at a revision.
: _ADST-ACCEPTABLE?  ( request -- flag )
    DUP -1 SDSP-REQUEST-OK? IF DROP 0 EXIT THEN
    DUP SDSP-R.PERMISSION RID-ZERO? IF DROP 0 EXIT THEN
    SDSP-R.PERMISSION-REVISION @ 0> ;

\ RUN, recorded under REQUEST's key: EXISTING when it was accepted for
\ exactly REQUEST, byte for byte, and CONFLICT when not.
: _ADST-AGAIN  ( request run store -- run status )
    ROT OVER _ADST.SCRATCH ADST-DIGEST                ( run store )
    _ADST.SCRATCH 32 2 PICK ADST-R.DIGEST 32 COMPARE
    IF ADST-S-CONFLICT ELSE ADST-S-EXISTING THEN ;

\ Takes the last run out of the index again, with its key: a new run
\ whose file could not be written.
: _ADST-UNNEW  ( store -- )
    DUP ADST-COUNT@ 1- OVER ADST-NTH                  ( store run )
    DUP ADST-R.KEY 2 PICK _ADST.KEYS @ 3 PICK _ADST.KEYS RTAB-COUNT@
        _ADST-KEY-SIZE RTAB-SEARCH IF
        2 PICK _ADST.KEYS _ADST-KEY-SIZE RTAB-DELETE
    ELSE
        DROP
    THEN
    _ADST-RUN-FREE
    DUP ADST-COUNT@ 1- SWAP _ADST.RUNS ADST-RUN-SIZE RTAB-DELETE ;

VARIABLE _ADSN-S
VARIABLE _ADSN-Q
VARIABLE _ADSN-RUN

\ A new run for REQUEST, accepted at NOW, at the end of the index: the
\ next serial, a copy of the request, its title, model and digest, the
\ RID its Practice and key give, and its key among the keys.
: _ADST-NEW  ( request now store -- run status )
    _ADSN-S ! SWAP _ADSN-Q !                          ( now )
    _ADSN-S @ _ADST-IDENTITY! ?DUP IF NIP 0 SWAP EXIT THEN
    _ADSN-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-RESERVE
    _ADSN-S @ _ADST.KEYS _ADST-KEY-SIZE RTAB-RESERVE OR IF
        DROP 0 ADST-S-NOMEM EXIT
    THEN
    _ADSN-S @ ADST-COUNT@ _ADSN-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-INSERT
        _ADSN-RUN !
    0 MAX _ADSN-RUN @ ADST-R.ACCEPTED !
    _ADSN-Q @ DUP SDSP-REQUEST-U _ADSN-RUN @ ADST-R.REQUEST BSLOT!
    _ADSN-Q @ SDSP-TITLE$ _ADSN-RUN @ ADST-R.TITLE BSLOT! OR
    _ADSN-Q @ _ADST-REQUEST-MODEL$ _ADSN-RUN @ ADST-R.MODEL BSLOT! OR IF
        _ADSN-RUN @ _ADST-RUN-FREE
        _ADSN-S @ ADST-COUNT@ 1- _ADSN-S @ _ADST.RUNS ADST-RUN-SIZE RTAB-DELETE
        0 ADST-S-NOMEM EXIT
    THEN
    ADST-ACCEPTED _ADSN-RUN @ ADST-R.PHASE !
    ADST-F-KEPT _ADSN-RUN @ ADST-R.FLAGS !
    _ADSN-S @ _ADST.SERIAL @ _ADSN-RUN @ ADST-R.SERIAL !
    _ADSN-Q @ SDSP-R.KEY _ADSN-RUN @ ADST-R.KEY 32 MOVE
    _ADSN-Q @ SDSP-R.PRACTICE _ADSN-RUN @ ADST-R.PRACTICE RID-SIZE MOVE
    _ADSN-Q @ SDSP-R.PERMISSION _ADSN-RUN @ ADST-R.PERMISSION RID-SIZE MOVE
    _ADSN-Q @ SDSP-R.PERMISSION-REVISION @ _ADSN-RUN @ ADST-R.REVISION !
    _ADSN-Q @ _ADSN-RUN @ ADST-R.DIGEST ADST-DIGEST
    _ADSN-S @ ADST-IDENTITY _ADSN-RUN @ ADST-R.PRACTICE _ADSN-RUN @ ADST-R.KEY
        _ADSN-RUN @ ADST-R.RID _ADST-RID!
    _ADSN-RUN @ ADST-R.KEY _ADSN-S @ _ADST.KEYS @ _ADSN-S @ _ADST.KEYS RTAB-COUNT@
        _ADST-KEY-SIZE RTAB-SEARCH DROP
    _ADSN-S @ _ADST.KEYS _ADST-KEY-SIZE RTAB-INSERT   ( key )
    _ADSN-RUN @ ADST-R.KEY OVER 32 MOVE
    _ADSN-RUN @ ADST-R.SERIAL @ SWAP 32 + !
    _ADSN-RUN @ ADST-S-OK ;

\ Records the run REQUEST asks for, accepted at NOW, the wall clock in
\ milliseconds or -1 when it is not set, before its provider starts: its
\ file is written before the word returns.  REQUEST is an occurrence's
\ hand-over naming its permission.  A run with its dispatch key already
\ recorded is returned instead, unchanged: EXISTING when it was accepted
\ for exactly this request, CONFLICT when not.  When the volume has no
\ room for the run's file even after the oldest ended runs let theirs go,
\ nothing is recorded and the status is FULL.  Returns the run, which
\ stays put until the next operation.
: ADST-ACCEPT  ( request now store -- run status )
    DUP _ADST-READY ?DUP IF NIP NIP NIP 0 SWAP EXIT THEN
    2 PICK _ADST-ACCEPTABLE? 0= IF DROP 2DROP 0 ADST-S-INVALID EXIT THEN
    2 PICK SDSP-R.KEY OVER ADST-FIND ?DUP IF          ( request now store run )
        ROT DROP SWAP _ADST-AGAIN EXIT
    THEN
    DUP >R _ADST-NEW ?DUP IF R> DROP EXIT THEN        ( run ; R: store )
    DUP R@ _ADST-WRITE ?DUP IF
        NIP R@ ADST-STATE@ ADST-READY = IF R@ _ADST-UNNEW THEN
        R> DROP 0 SWAP EXIT
    THEN
    1 R> _ADST.SERIAL +!
    ADST-S-OK ;

\ Sets the transcript of RUN, a run in flight, to its own copy of LENGTH
\ bytes at ADDRESS: the run's conversation so far.  It is written with
\ the run's end.
: ADST-TRANSCRIPT!  ( address length run store -- status )
    DUP _ADST-READY ?DUP IF >R 2DROP 2DROP R> EXIT THEN
    2DUP _ADST-RUN? 0= IF 2DROP 2DROP ADST-S-INVALID EXIT THEN
    OVER ADST-R.PHASE @ ADST-ACCEPTED <> IF 2DROP 2DROP ADST-S-STATE EXIT THEN
    2 PICK 0< IF 2DROP 2DROP ADST-S-INVALID EXIT THEN
    DROP ADST-R.TRANSCRIPT BSLOT! IF ADST-S-NOMEM ELSE ADST-S-OK THEN ;

VARIABLE _ADSF-RUN
CREATE _ADSF-WAS 40 ALLOT    \ the phase, outcome, reason, ended and reply

\ Ends RUN in memory: ENDED with OUTCOME for REASON at NOW, having kept
\ REPLY-U bytes of reply.  Its fields as they were stay in _ADSF-WAS.
: _ADST-END  ( outcome reason reply-u now run -- )
    DUP _ADSF-RUN !
    DUP ADST-R.PHASE _ADSF-WAS 24 MOVE
    DUP ADST-R.ENDED _ADSF-WAS 24 + 16 MOVE
    SWAP 0 MAX OVER ADST-R.ENDED !
    TUCK ADST-R.REPLY-U !
    TUCK ADST-R.REASON !
    TUCK ADST-R.OUTCOME !
    ADST-ENDED SWAP ADST-R.PHASE ! ;

\ Puts the run _ADST-END ended back as it was.
: _ADST-UNEND  ( -- )
    _ADSF-WAS _ADSF-RUN @ ADST-R.PHASE 24 MOVE
    _ADSF-WAS 24 + _ADSF-RUN @ ADST-R.ENDED 16 MOVE ;

\ Writes the end of RUN, which _ADST-END set: its file then keeps its
\ request and transcript, which memory lets go.  A write that fails puts
\ the run back in flight.
: _ADST-ENDED  ( run store -- status )
    OVER SWAP _ADST-WRITE ?DUP IF
        NIP DUP ADST-S-BLOCKED <> IF _ADST-UNEND THEN EXIT
    THEN
    DUP ADST-R.REQUEST BSLOT-FREE ADST-R.TRANSCRIPT BSLOT-FREE
    ADST-S-OK ;

\ Ends RUN, a run in flight, at NOW with OUTCOME for REASON, a pair the
\ catalog allows (scheduled-action.f), having kept REPLY-U bytes of
\ reply.  A run its provider refused to start ends blocked; none ends as
\ not started.  A write that fails leaves the run in flight.
: ADST-FINISH  ( outcome reason reply-u now run store -- status )
    DUP _ADST-READY ?DUP IF >R 2DROP 2DROP 2DROP R> EXIT THEN
    2DUP _ADST-RUN? 0= IF 2DROP 2DROP 2DROP ADST-S-INVALID EXIT THEN
    OVER ADST-R.PHASE @ ADST-ACCEPTED <> IF 2DROP 2DROP 2DROP ADST-S-STATE EXIT THEN
    5 PICK 5 PICK _ADST-END-OK? 0= 4 PICK 0< OR IF
        2DROP 2DROP 2DROP ADST-S-INVALID EXIT
    THEN
    >R DUP >R _ADST-END R> R> _ADST-ENDED ;

\ Ends every run in flight as indeterminate, interrupted, at NOW: runs the
\ Agent was running when it last stopped, which may or may not have
\ reached their provider.  Returns how many.  The Agent calls it once
\ when it opens the store, before it runs anything.  A write that fails
\ stops it there, that run still in flight.
: ADST-RECONCILE  ( now store -- n status )
    DUP _ADST-READY ?DUP IF NIP NIP 0 SWAP EXIT THEN
    0 OVER ADST-COUNT@ 0 ?DO                          ( now store n )
        I 2 PICK ADST-NTH DUP ADST-R.PHASE @ ADST-ACCEPTED = IF
            SACT-O-INDETERMINATE SACT-R-INTERRUPTED 0 6 PICK 4 PICK _ADST-END
            2 PICK _ADST-ENDED ?DUP IF >R NIP NIP R> UNLOOP EXIT THEN
            1+
        ELSE
            DROP
        THEN
    LOOP
    NIP NIP ADST-S-OK ;
