\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  vfs-practice-record.f - Two slots for a record a Practice head pins
\ =====================================================================
\  A Practice keeps each record its head pins by digest, its policy
\  (PHEAD.GRANT-ROOT) and its manifest (PHEAD.MANIFEST-ROOT), in two
\  files in the place that holds its head.  Each file is an envelope of
\  four cells (magic, format, generation, the record's size) and the
\  record.  A kind (PRK) names what differs from one such record to the
\  next: a word that names each slot's file ( slot -- a u ), the
\  envelope's magic, the smallest record, the record's validator
\  ( record size -- flag ) and the word that reads its size
\  ( record -- u ).
\
\  The head names the accepted record by the SHA3-256 digest of its
\  bytes.  A load accepts only a slot whose record has that digest and
\  passes the validator; a slot holding any other record is not the
\  Practice's, whatever its generation, so a file changed beside the head
\  is refused rather than obeyed.  utils/generation-pair.f orders the
\  slots: a save writes the slot the accepted record is not in, under the
\  next generation, and syncs the place; the caller then publishes a head
\  that names the new record's digest.  A crash between the two leaves
\  the old head naming the old record in the other slot.
\
\  Load before saving, except into a place that holds no record yet: a
\  store that has loaded nothing writes slot A, the first generation.
\ =====================================================================

PROVIDED akashic-runtime-precvfs

REQUIRE ../utils/fs/vfs.f
REQUIRE ../utils/fs/places.f
REQUIRE ../utils/generation-pair.f
REQUIRE ../math/sha3.f
REQUIRE identity.f

0 CONSTANT PRECVFS-S-OK
1 CONSTANT PRECVFS-S-INVALID     \ a bad argument, or a record that fails
2 CONSTANT PRECVFS-S-NONE        \ the head names no record
3 CONSTANT PRECVFS-S-MISSING     \ no slot holds the record the head names
4 CONSTANT PRECVFS-S-IO
5 CONSTANT PRECVFS-S-NOMEM

1 CONSTANT _PRSV-FORMAT
 0 CONSTANT _PRSV-H-MAGIC
 8 CONSTANT _PRSV-H-FORMAT
16 CONSTANT _PRSV-H-GENERATION
24 CONSTANT _PRSV-H-SIZE
32 CONSTANT _PRSV-ENVELOPE

\ A kind: the slots' file names, the envelope's magic, the smallest
\ record, and the record's validator and size words.
 0 CONSTANT _PRK-PATH-XT  ( holds: xt( slot -- a u ) )
 8 CONSTANT _PRK-MAGIC
16 CONSTANT _PRK-MIN-SIZE
24 CONSTANT _PRK-VALID-XT  ( holds: xt( record size -- flag ) )
32 CONSTANT _PRK-SIZE-XT  ( holds: xt( record -- u ) )
40 CONSTANT PRK-SIZE

\ Fills KIND.
: PRK-INIT  ( path-xt magic min-size valid-xt size-xt kind -- )
    >R
    R@ _PRK-SIZE-XT + !
    R@ _PRK-VALID-XT + !
    R@ _PRK-MIN-SIZE + !
    R@ _PRK-MAGIC + !
    R> _PRK-PATH-XT + ! ;

\ The store: its kind, its place, the accepted record (which it owns) or
\ 0, the pin it was loaded under, and the pair with its two candidates.
 0 CONSTANT _PRST-KIND
 8 CONSTANT _PRST-PLACE
16 CONSTANT _PRST-RECORD
24 CONSTANT _PRST-PIN
_PRST-PIN 32 + CONSTANT _PRST-PAIR
_PRST-PAIR GPAIR-SIZE + CONSTANT _PRST-CANDIDATE-A
_PRST-CANDIDATE-A GPAIR-CANDIDATE-SIZE + CONSTANT _PRST-CANDIDATE-B
_PRST-CANDIDATE-B GPAIR-CANDIDATE-SIZE + CONSTANT PRECVFS-SIZE

: PRECVFS.PLACE   ( store -- a ) _PRST-PLACE + ;
: _PRECVFS.KIND   ( store -- a ) _PRST-KIND + ;
: _PRECVFS.PIN    ( store -- a ) _PRST-PIN + ;
: _PRECVFS.PAIR   ( store -- pair ) _PRST-PAIR + ;

\ The accepted record, or 0 when the last load accepted none.
: PRECVFS-RECORD  ( store -- record | 0 ) _PRST-RECORD + @ ;

\ The store's kind's words.
: _PRECVFS-PATH  ( slot store -- a u )
    _PRECVFS.KIND @ _PRK-PATH-XT + @ EXECUTE ;
: _PRECVFS-RECORD-SIZE  ( record store -- u )
    _PRECVFS.KIND @ _PRK-SIZE-XT + @ EXECUTE ;
: _PRECVFS-RECORD-VALID?  ( record size store -- flag )
    _PRECVFS.KIND @ _PRK-VALID-XT + @ EXECUTE ;
: _PRECVFS-MAGIC  ( store -- magic ) _PRECVFS.KIND @ _PRK-MAGIC + @ ;

\ The SHA3-256 digest of RECORD's SIZE bytes at DST.
: PRECVFS-DIGEST  ( record size dst -- )
    >R SHA3-256-BEGIN SHA3-256-ADD R> SHA3-256-END ;

\ =====================================================================
\  Reading a slot
\ =====================================================================

VARIABLE _PRR-STORE
VARIABLE _PRR-FD
VARIABLE _PRR-RECORD
VARIABLE _PRR-SIZE
VARIABLE _PRR-GENERATION
CREATE _PRR-ENVELOPE-RAW _PRSV-ENVELOPE 7 + ALLOT
: _PRR-ENVELOPE  ( -- a ) _PRR-ENVELOPE-RAW 7 + -8 AND ;
CREATE _PRR-DIGEST 32 ALLOT

: _PRR-CLOSE  ( -- ) _PRR-FD @ ?DUP IF VFS-CLOSE THEN 0 _PRR-FD ! ;

\ Reads SLOT's record when it is the one _PRR-STORE's pin names.  CLASS
\ is GPAIR-C-VALID with the record and its generation, GPAIR-C-ABSENT
\ when the file is not there, or GPAIR-C-CORRUPT when it holds anything
\ else; STATUS is PRECVFS-S-NOMEM when memory refused the record, which
\ ends the load.
: _PRECVFS-READ-SLOT  ( slot -- record generation class status )
    0 _PRR-FD ! 0 _PRR-RECORD !
    _PRR-STORE @ _PRECVFS-PATH VFS-FF-READ
        _PRR-STORE @ PRECVFS.PLACE @ PLACE-OPEN
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF
            0 0 GPAIR-C-ABSENT
        ELSE
            0 0 GPAIR-C-CORRUPT
        THEN PRECVFS-S-OK EXIT
    THEN
    _PRR-FD !
    _PRR-FD @ VFS-SIZE _PRSV-ENVELOPE - DUP _PRR-SIZE !
    _PRR-STORE @ _PRECVFS.KIND @ _PRK-MIN-SIZE + @ < IF
        _PRR-CLOSE 0 0 GPAIR-C-CORRUPT PRECVFS-S-OK EXIT
    THEN
    _PRR-ENVELOPE _PRSV-ENVELOPE _PRR-FD @ VFS-READ-EXACT
    _PRR-ENVELOPE _PRSV-H-MAGIC + @ _PRR-STORE @ _PRECVFS-MAGIC <> OR
    _PRR-ENVELOPE _PRSV-H-FORMAT + @ _PRSV-FORMAT <> OR
    _PRR-ENVELOPE _PRSV-H-SIZE + @ _PRR-SIZE @ <> OR
    _PRR-ENVELOPE _PRSV-H-GENERATION + @ DUP _PRR-GENERATION !
        0> 0= OR IF
        _PRR-CLOSE 0 0 GPAIR-C-CORRUPT PRECVFS-S-OK EXIT
    THEN
    _PRR-SIZE @ ALLOCATE IF
        DROP _PRR-CLOSE 0 0 GPAIR-C-CORRUPT PRECVFS-S-NOMEM EXIT
    THEN
    _PRR-RECORD !
    _PRR-RECORD @ _PRR-SIZE @ _PRR-FD @ VFS-READ-EXACT
    _PRR-CLOSE
    _PRR-RECORD @ _PRR-SIZE @ _PRR-STORE @ _PRECVFS-RECORD-VALID? 0= OR IF
        _PRR-RECORD @ FREE 0 0 GPAIR-C-CORRUPT PRECVFS-S-OK EXIT
    THEN
    _PRR-RECORD @ _PRR-SIZE @ _PRR-DIGEST PRECVFS-DIGEST
    _PRR-DIGEST _PRR-STORE @ _PRECVFS.PIN RID= 0= IF
        _PRR-RECORD @ FREE 0 0 GPAIR-C-CORRUPT PRECVFS-S-OK EXIT
    THEN
    _PRR-RECORD @ _PRR-GENERATION @ GPAIR-C-VALID PRECVFS-S-OK ;

\ Records the slot's outcome in CANDIDATE.
: _PRECVFS-CANDIDATE!  ( record generation class candidate -- )
    >R
    DUP GPAIR-C-VALID = IF DROP 0 R> GPAIR-CANDIDATE-VALUE! DROP EXIT THEN
    NIP NIP 0 R>
    ROT GPAIR-C-ABSENT = IF GPAIR-CANDIDATE-ABSENT! ELSE GPAIR-CANDIDATE-CORRUPT! THEN
    DROP ;

\ Both slots hold the pinned record, so their bytes are the same.
: _PRECVFS-EQUAL  ( value-a value-b store -- equal? detail )
    DROP 2DROP -1 0 ;

: _PRECVFS-FREE-CANDIDATE  ( candidate -- )
    DUP GPAIR-CANDIDATE-VALID? IF
        DUP GPAIR-CANDIDATE-CLASS@ GPAIR-C-VALID = IF
            DUP GPAIR-CANDIDATE-VALUE@ ?DUP IF FREE THEN
        THEN
    THEN
    GPAIR-CANDIDATE-INIT DROP ;

\ =====================================================================
\  Writing a slot
\ =====================================================================

VARIABLE _PRW-STORE
VARIABLE _PRW-PAIR
VARIABLE _PRW-FILE
VARIABLE _PRW-PATH-A
VARIABLE _PRW-PATH-U
CREATE _PRW-ENVELOPE-RAW _PRSV-ENVELOPE 7 + ALLOT
: _PRW-ENVELOPE  ( -- a ) _PRW-ENVELOPE-RAW 7 + -8 AND ;

: _PRECVFS-OPEN-SLOT  ( -- fd ior )
    _PRW-PATH-A @ _PRW-PATH-U @ VFS-FF-READ VFS-FF-WRITE OR
        _PRW-STORE @ PRECVFS.PLACE @ PLACE-OPEN ;

\ The slot open for writing, made when it is not there; 0 when it cannot
\ be opened, as in a read-only place.
: _PRECVFS-OPEN-WRITE  ( -- fd | 0 )
    _PRECVFS-OPEN-SLOT ?DUP 0= IF EXIT THEN
    VFS-IOR-REASON VFS-R-NOENT <> IF DROP 0 EXIT THEN DROP
    _PRW-PATH-A @ _PRW-PATH-U @ _PRW-STORE @ PRECVFS.PLACE @ PLACE-CREATE
    NIP IF 0 EXIT THEN
    _PRECVFS-OPEN-SLOT IF DROP 0 THEN ;

: _PRECVFS-WRITE-FAIL  ( -- detail )
    _PRW-FILE @ VFS-CLOSE PRECVFS-S-IO ;

: _PRECVFS-SAVE-CALLBACK  ( record slot generation pair store -- detail )
    _PRW-STORE ! _PRW-PAIR !
    _PRW-ENVELOPE _PRSV-ENVELOPE 0 FILL
    _PRW-ENVELOPE _PRSV-H-GENERATION + !
    _PRW-STORE @ _PRECVFS-PATH _PRW-PATH-U ! _PRW-PATH-A !
    _PRW-STORE @ _PRECVFS-MAGIC _PRW-ENVELOPE _PRSV-H-MAGIC + !
    _PRSV-FORMAT _PRW-ENVELOPE _PRSV-H-FORMAT + !
    DUP _PRW-STORE @ _PRECVFS-RECORD-SIZE _PRW-ENVELOPE _PRSV-H-SIZE + !
    _PRW-PAIR @ GPAIR-SAVE-MAYBE! GPAIR-S-OK <> IF
        DROP PRECVFS-S-INVALID EXIT
    THEN
    _PRECVFS-OPEN-WRITE DUP _PRW-FILE ! 0= IF DROP PRECVFS-S-IO EXIT THEN
    _PRW-FILE @ VFS-REWIND
    0 _PRW-FILE @ VFS-TRUNCATE IF DROP _PRECVFS-WRITE-FAIL EXIT THEN
    _PRW-ENVELOPE _PRSV-ENVELOPE _PRW-FILE @ VFS-WRITE _PRSV-ENVELOPE <> IF
        DROP _PRECVFS-WRITE-FAIL EXIT
    THEN
    DUP _PRW-STORE @ _PRECVFS-RECORD-SIZE TUCK _PRW-FILE @ VFS-WRITE <> IF
        _PRECVFS-WRITE-FAIL EXIT
    THEN
    _PRW-FILE @ VFS-CLOSE
    _PRW-STORE @ PRECVFS.PLACE @ PLACE-SYNC IF PRECVFS-S-IO EXIT THEN
    _PRW-PAIR @ GPAIR-SAVE-DURABLE! GPAIR-S-OK <> IF
        PRECVFS-S-INVALID EXIT
    THEN
    PRECVFS-S-OK ;

\ =====================================================================
\  The store
\ =====================================================================

\ Keeps the slots of records of KIND in PLACE, the place that holds the
\ head.
: PRECVFS-INIT  ( kind place store -- status )
    OVER 0= OVER 0= OR 3 PICK 0= OR IF DROP 2DROP PRECVFS-S-INVALID EXIT THEN
    DUP PRECVFS-SIZE 0 FILL
    TUCK PRECVFS.PLACE !
    TUCK _PRECVFS.KIND !
    >R ['] _PRECVFS-EQUAL ['] _PRECVFS-SAVE-CALLBACK R@ R@ _PRECVFS.PAIR
        GPAIR-INIT
    R> DROP
    GPAIR-S-OK = IF PRECVFS-S-OK ELSE PRECVFS-S-INVALID THEN ;

\ Frees the accepted record.
: PRECVFS-CLOSE  ( store -- )
    DUP _PRST-RECORD + @ ?DUP IF FREE THEN
    0 SWAP _PRST-RECORD + ! ;

\ Loads the record whose digest PIN, 32 bytes, names: PRECVFS-S-OK with
\ it accepted (PRECVFS-RECORD), PRECVFS-S-NONE when PIN is zero, which
\ names no record, PRECVFS-S-MISSING when no slot holds it, or
\ PRECVFS-S-NOMEM.
: PRECVFS-LOAD  ( pin store -- status )
    OVER 0= OVER 0= OR IF 2DROP PRECVFS-S-INVALID EXIT THEN
    DUP _PRR-STORE ! PRECVFS-CLOSE
    _PRR-STORE @ _PRECVFS.PIN RID-COPY
    _PRR-STORE @ _PRECVFS.PAIR GPAIR-RESET
        GPAIR-S-OK <> IF PRECVFS-S-INVALID EXIT THEN
    _PRR-STORE @ _PRECVFS.PIN RID-PRESENT? 0= IF PRECVFS-S-NONE EXIT THEN
    GPAIR-SLOT-A _PRECVFS-READ-SLOT ?DUP IF NIP NIP NIP EXIT THEN
    _PRR-STORE @ _PRST-CANDIDATE-A + _PRECVFS-CANDIDATE!
    GPAIR-SLOT-B _PRECVFS-READ-SLOT ?DUP IF
        >R 2DROP DROP
        _PRR-STORE @ _PRST-CANDIDATE-A + _PRECVFS-FREE-CANDIDATE
        R> EXIT
    THEN
    _PRR-STORE @ _PRST-CANDIDATE-B + _PRECVFS-CANDIDATE!
    _PRR-STORE @ _PRST-CANDIDATE-A + _PRR-STORE @ _PRST-CANDIDATE-B +
        _PRR-STORE @ _PRECVFS.PAIR GPAIR-SELECT
    GPAIR-S-OK <> IF
        DROP
        _PRR-STORE @ _PRST-CANDIDATE-A + _PRECVFS-FREE-CANDIDATE
        _PRR-STORE @ _PRST-CANDIDATE-B + _PRECVFS-FREE-CANDIDATE
        PRECVFS-S-MISSING EXIT
    THEN
    DROP
    _PRR-STORE @ _PRECVFS.PAIR GPAIR-SELECTED@ ?DUP IF
        DUP GPAIR-CANDIDATE-VALUE@ _PRR-STORE @ _PRST-RECORD + !
        GPAIR-CANDIDATE-INIT DROP
    THEN
    _PRR-STORE @ _PRST-CANDIDATE-A + _PRECVFS-FREE-CANDIDATE
    _PRR-STORE @ _PRST-CANDIDATE-B + _PRECVFS-FREE-CANDIDATE
    _PRR-STORE @ PRECVFS-RECORD IF PRECVFS-S-OK ELSE PRECVFS-S-MISSING THEN ;

VARIABLE _PRS-STORE

\ Writes RECORD, a valid record of the store's kind, into the slot the
\ accepted record is not in, under the next generation, and syncs.  The
\ store keeps the record it accepted; publish a head that names RECORD's
\ digest, then load again to accept it.
: PRECVFS-SAVE  ( record store -- status )
    OVER 0= OVER 0= OR IF 2DROP PRECVFS-S-INVALID EXIT THEN
    _PRS-STORE !
    DUP DUP _PRS-STORE @ _PRECVFS-RECORD-SIZE _PRS-STORE @
        _PRECVFS-RECORD-VALID? 0= IF DROP PRECVFS-S-INVALID EXIT THEN
    _PRS-STORE @ _PRECVFS.PAIR GPAIR-SAVE
    GPAIR-S-OK <> IF
        DROP
        _PRS-STORE @ _PRECVFS.PAIR GPAIR-CALLBACK-THROW@ ?DUP IF THROW THEN
        PRECVFS-S-INVALID EXIT
    THEN
    _PRS-STORE @ _PRECVFS.PAIR GPAIR-DETAIL@ ?DUP IF NIP EXIT THEN
    GPAIR-W-DURABLE = IF PRECVFS-S-OK ELSE PRECVFS-S-IO THEN ;
