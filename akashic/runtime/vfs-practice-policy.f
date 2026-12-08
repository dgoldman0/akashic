\ =====================================================================
\  vfs-practice-policy.f - The two slots of a Practice's policy
\ =====================================================================
\  A Practice keeps its policy record (runtime/practice-policy.f) in two
\  files in the place that holds its head: /practice-policy-a.bin and
\  /practice-policy-b.bin.  Each file is an envelope of four cells
\  (magic, format, generation, the record's size) and the record.
\
\  The head names the accepted record by the SHA3-256 digest of its
\  bytes (PHEAD.GRANT-ROOT).  A load accepts only a slot whose record has
\  that digest and passes PPOL-VALID?; a slot holding any other record is
\  not the Practice's policy, whatever its generation, so a file changed
\  beside the head is refused rather than obeyed.  utils/generation-pair.f
\  orders the slots: a save writes the slot the accepted record is not
\  in, under the next generation, and syncs the place; the caller then
\  publishes a head that names the new record's digest.  A crash between
\  the two leaves the old head naming the old record in the other slot.
\
\  Load before saving, except into a place that holds no policy yet: a
\  store that has loaded nothing writes slot A, the first generation.
\ =====================================================================

PROVIDED akashic-runtime-ppolvfs

REQUIRE practice-policy.f
REQUIRE ../utils/fs/vfs.f
REQUIRE ../utils/fs/places.f
REQUIRE ../utils/generation-pair.f
REQUIRE identity.f

0 CONSTANT PPOLVFS-S-OK
1 CONSTANT PPOLVFS-S-INVALID     \ a bad argument, or a record that fails
2 CONSTANT PPOLVFS-S-NONE        \ the head names no policy
3 CONSTANT PPOLVFS-S-MISSING     \ no slot holds the record the head names
4 CONSTANT PPOLVFS-S-IO
5 CONSTANT PPOLVFS-S-NOMEM

0x31305350504B41 CONSTANT _PPSV-MAGIC       \ "AKPPS01"
1 CONSTANT _PPSV-FORMAT
 0 CONSTANT _PPSV-H-MAGIC
 8 CONSTANT _PPSV-H-FORMAT
16 CONSTANT _PPSV-H-GENERATION
24 CONSTANT _PPSV-H-SIZE
32 CONSTANT _PPSV-ENVELOPE

\ The store: its place, the accepted record (which it owns) or 0, the
\ pin it was loaded under, and the pair with its two candidates.
 0 CONSTANT _PPST-PLACE
 8 CONSTANT _PPST-RECORD
16 CONSTANT _PPST-PIN
_PPST-PIN 32 + CONSTANT _PPST-PAIR
_PPST-PAIR GPAIR-SIZE + CONSTANT _PPST-CANDIDATE-A
_PPST-CANDIDATE-A GPAIR-CANDIDATE-SIZE + CONSTANT _PPST-CANDIDATE-B
_PPST-CANDIDATE-B GPAIR-CANDIDATE-SIZE + CONSTANT PPOLVFS-SIZE

: PPOLVFS.PLACE   ( store -- a ) _PPST-PLACE + ;
: _PPOLVFS.PIN    ( store -- a ) _PPST-PIN + ;
: _PPOLVFS.PAIR   ( store -- pair ) _PPST-PAIR + ;

\ The accepted record, or 0 when the last load accepted none.
: PPOLVFS-RECORD  ( store -- record | 0 ) _PPST-RECORD + @ ;

: _PPOLVFS-PATH  ( slot -- a u )
    IF S" /practice-policy-b.bin" ELSE S" /practice-policy-a.bin" THEN ;

\ =====================================================================
\  Reading a slot
\ =====================================================================

VARIABLE _PPR-STORE
VARIABLE _PPR-FD
VARIABLE _PPR-RECORD
VARIABLE _PPR-SIZE
VARIABLE _PPR-GENERATION
CREATE _PPR-ENVELOPE-RAW _PPSV-ENVELOPE 7 + ALLOT
: _PPR-ENVELOPE  ( -- a ) _PPR-ENVELOPE-RAW 7 + -8 AND ;
CREATE _PPR-DIGEST 32 ALLOT

: _PPR-CLOSE  ( -- ) _PPR-FD @ ?DUP IF VFS-CLOSE THEN 0 _PPR-FD ! ;

\ Reads SLOT's record when it is the one _PPR-STORE's pin names.  CLASS
\ is GPAIR-C-VALID with the record and its generation, GPAIR-C-ABSENT
\ when the file is not there, or GPAIR-C-CORRUPT when it holds anything
\ else; STATUS is PPOLVFS-S-NOMEM when memory refused the record, which
\ ends the load.
: _PPOLVFS-READ-SLOT  ( slot -- record generation class status )
    0 _PPR-FD ! 0 _PPR-RECORD !
    _PPOLVFS-PATH VFS-FF-READ _PPR-STORE @ PPOLVFS.PLACE @ PLACE-OPEN
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF
            0 0 GPAIR-C-ABSENT
        ELSE
            0 0 GPAIR-C-CORRUPT
        THEN PPOLVFS-S-OK EXIT
    THEN
    _PPR-FD !
    _PPR-FD @ VFS-SIZE _PPSV-ENVELOPE - DUP _PPR-SIZE !
    PPOL-HEADER-SIZE < IF
        _PPR-CLOSE 0 0 GPAIR-C-CORRUPT PPOLVFS-S-OK EXIT
    THEN
    _PPR-ENVELOPE _PPSV-ENVELOPE _PPR-FD @ VFS-READ-EXACT
    _PPR-ENVELOPE _PPSV-H-MAGIC + @ _PPSV-MAGIC <> OR
    _PPR-ENVELOPE _PPSV-H-FORMAT + @ _PPSV-FORMAT <> OR
    _PPR-ENVELOPE _PPSV-H-SIZE + @ _PPR-SIZE @ <> OR
    _PPR-ENVELOPE _PPSV-H-GENERATION + @ DUP _PPR-GENERATION !
        0> 0= OR IF
        _PPR-CLOSE 0 0 GPAIR-C-CORRUPT PPOLVFS-S-OK EXIT
    THEN
    _PPR-SIZE @ ALLOCATE IF
        DROP _PPR-CLOSE 0 0 GPAIR-C-CORRUPT PPOLVFS-S-NOMEM EXIT
    THEN
    _PPR-RECORD !
    _PPR-RECORD @ _PPR-SIZE @ _PPR-FD @ VFS-READ-EXACT
    _PPR-CLOSE
    _PPR-RECORD @ _PPR-SIZE @ PPOL-VALID? 0= OR IF
        _PPR-RECORD @ FREE 0 0 GPAIR-C-CORRUPT PPOLVFS-S-OK EXIT
    THEN
    _PPR-RECORD @ _PPR-DIGEST PPOL-DIGEST
    _PPR-DIGEST _PPR-STORE @ _PPOLVFS.PIN RID= 0= IF
        _PPR-RECORD @ FREE 0 0 GPAIR-C-CORRUPT PPOLVFS-S-OK EXIT
    THEN
    _PPR-RECORD @ _PPR-GENERATION @ GPAIR-C-VALID PPOLVFS-S-OK ;

\ Records the slot's outcome in CANDIDATE.
: _PPOLVFS-CANDIDATE!  ( record generation class candidate -- )
    >R
    DUP GPAIR-C-VALID = IF DROP 0 R> GPAIR-CANDIDATE-VALUE! DROP EXIT THEN
    NIP NIP 0 R>
    ROT GPAIR-C-ABSENT = IF GPAIR-CANDIDATE-ABSENT! ELSE GPAIR-CANDIDATE-CORRUPT! THEN
    DROP ;

\ Both slots hold the pinned record, so their bytes are the same.
: _PPOLVFS-EQUAL  ( value-a value-b store -- equal? detail )
    DROP 2DROP -1 0 ;

: _PPOLVFS-FREE-CANDIDATE  ( candidate -- )
    DUP GPAIR-CANDIDATE-VALID? IF
        DUP GPAIR-CANDIDATE-CLASS@ GPAIR-C-VALID = IF
            DUP GPAIR-CANDIDATE-VALUE@ ?DUP IF FREE THEN
        THEN
    THEN
    GPAIR-CANDIDATE-INIT DROP ;

\ =====================================================================
\  Writing a slot
\ =====================================================================

VARIABLE _PPW-STORE
VARIABLE _PPW-PAIR
VARIABLE _PPW-FILE
VARIABLE _PPW-PATH-A
VARIABLE _PPW-PATH-U
CREATE _PPW-ENVELOPE-RAW _PPSV-ENVELOPE 7 + ALLOT
: _PPW-ENVELOPE  ( -- a ) _PPW-ENVELOPE-RAW 7 + -8 AND ;

: _PPOLVFS-OPEN-SLOT  ( -- fd ior )
    _PPW-PATH-A @ _PPW-PATH-U @ VFS-FF-READ VFS-FF-WRITE OR
        _PPW-STORE @ PPOLVFS.PLACE @ PLACE-OPEN ;

\ The slot open for writing, made when it is not there; 0 when it cannot
\ be opened, as in a read-only place.
: _PPOLVFS-OPEN-WRITE  ( -- fd | 0 )
    _PPOLVFS-OPEN-SLOT ?DUP 0= IF EXIT THEN
    VFS-IOR-REASON VFS-R-NOENT <> IF DROP 0 EXIT THEN DROP
    _PPW-PATH-A @ _PPW-PATH-U @ _PPW-STORE @ PPOLVFS.PLACE @ PLACE-CREATE
    NIP IF 0 EXIT THEN
    _PPOLVFS-OPEN-SLOT IF DROP 0 THEN ;

: _PPOLVFS-WRITE-FAIL  ( -- detail )
    _PPW-FILE @ VFS-CLOSE PPOLVFS-S-IO ;

: _PPOLVFS-SAVE-CALLBACK  ( record slot generation pair store -- detail )
    _PPW-STORE ! _PPW-PAIR !
    _PPW-ENVELOPE _PPSV-ENVELOPE 0 FILL
    _PPW-ENVELOPE _PPSV-H-GENERATION + !
    _PPOLVFS-PATH _PPW-PATH-U ! _PPW-PATH-A !
    _PPSV-MAGIC _PPW-ENVELOPE _PPSV-H-MAGIC + !
    _PPSV-FORMAT _PPW-ENVELOPE _PPSV-H-FORMAT + !
    DUP PPOL-SIZE@ _PPW-ENVELOPE _PPSV-H-SIZE + !
    _PPW-PAIR @ GPAIR-SAVE-MAYBE! GPAIR-S-OK <> IF
        DROP PPOLVFS-S-INVALID EXIT
    THEN
    _PPOLVFS-OPEN-WRITE DUP _PPW-FILE ! 0= IF DROP PPOLVFS-S-IO EXIT THEN
    _PPW-FILE @ VFS-REWIND
    0 _PPW-FILE @ VFS-TRUNCATE IF DROP _PPOLVFS-WRITE-FAIL EXIT THEN
    _PPW-ENVELOPE _PPSV-ENVELOPE _PPW-FILE @ VFS-WRITE _PPSV-ENVELOPE <> IF
        DROP _PPOLVFS-WRITE-FAIL EXIT
    THEN
    DUP PPOL-SIZE@ TUCK _PPW-FILE @ VFS-WRITE <> IF
        _PPOLVFS-WRITE-FAIL EXIT
    THEN
    _PPW-FILE @ VFS-CLOSE
    _PPW-STORE @ PPOLVFS.PLACE @ PLACE-SYNC IF PPOLVFS-S-IO EXIT THEN
    _PPW-PAIR @ GPAIR-SAVE-DURABLE! GPAIR-S-OK <> IF
        PPOLVFS-S-INVALID EXIT
    THEN
    PPOLVFS-S-OK ;

\ =====================================================================
\  The store
\ =====================================================================

\ Keeps the policy's slots in PLACE, the place that holds the head.
: PPOLVFS-INIT  ( place store -- status )
    OVER 0= OVER 0= OR IF 2DROP PPOLVFS-S-INVALID EXIT THEN
    DUP PPOLVFS-SIZE 0 FILL
    TUCK PPOLVFS.PLACE !
    >R ['] _PPOLVFS-EQUAL ['] _PPOLVFS-SAVE-CALLBACK R@ R@ _PPOLVFS.PAIR
        GPAIR-INIT
    R> DROP
    GPAIR-S-OK = IF PPOLVFS-S-OK ELSE PPOLVFS-S-INVALID THEN ;

\ Frees the accepted record.
: PPOLVFS-CLOSE  ( store -- )
    DUP _PPST-RECORD + @ ?DUP IF FREE THEN
    0 SWAP _PPST-RECORD + ! ;

VARIABLE _PPL-RESULT

\ Loads the record whose digest PIN, 32 bytes, names: PPOLVFS-S-OK with
\ it accepted (PPOLVFS-RECORD), PPOLVFS-S-NONE when PIN is zero, which
\ names no policy, PPOLVFS-S-MISSING when no slot holds it, or
\ PPOLVFS-S-NOMEM.
: PPOLVFS-LOAD  ( pin store -- status )
    OVER 0= OVER 0= OR IF 2DROP PPOLVFS-S-INVALID EXIT THEN
    DUP _PPR-STORE ! PPOLVFS-CLOSE
    _PPR-STORE @ _PPOLVFS.PIN RID-COPY
    _PPR-STORE @ _PPOLVFS.PAIR GPAIR-RESET
        GPAIR-S-OK <> IF PPOLVFS-S-INVALID EXIT THEN
    _PPR-STORE @ _PPOLVFS.PIN RID-PRESENT? 0= IF PPOLVFS-S-NONE EXIT THEN
    GPAIR-SLOT-A _PPOLVFS-READ-SLOT ?DUP IF NIP NIP NIP EXIT THEN
    _PPR-STORE @ _PPST-CANDIDATE-A + _PPOLVFS-CANDIDATE!
    GPAIR-SLOT-B _PPOLVFS-READ-SLOT ?DUP IF
        >R 2DROP DROP
        _PPR-STORE @ _PPST-CANDIDATE-A + _PPOLVFS-FREE-CANDIDATE
        R> EXIT
    THEN
    _PPR-STORE @ _PPST-CANDIDATE-B + _PPOLVFS-CANDIDATE!
    _PPR-STORE @ _PPST-CANDIDATE-A + _PPR-STORE @ _PPST-CANDIDATE-B +
        _PPR-STORE @ _PPOLVFS.PAIR GPAIR-SELECT
    GPAIR-S-OK <> IF
        DROP
        _PPR-STORE @ _PPST-CANDIDATE-A + _PPOLVFS-FREE-CANDIDATE
        _PPR-STORE @ _PPST-CANDIDATE-B + _PPOLVFS-FREE-CANDIDATE
        PPOLVFS-S-MISSING EXIT
    THEN
    _PPL-RESULT !
    _PPR-STORE @ _PPOLVFS.PAIR GPAIR-SELECTED@ ?DUP IF
        DUP GPAIR-CANDIDATE-VALUE@ _PPR-STORE @ _PPST-RECORD + !
        GPAIR-CANDIDATE-INIT DROP
    THEN
    _PPR-STORE @ _PPST-CANDIDATE-A + _PPOLVFS-FREE-CANDIDATE
    _PPR-STORE @ _PPST-CANDIDATE-B + _PPOLVFS-FREE-CANDIDATE
    _PPR-STORE @ PPOLVFS-RECORD IF PPOLVFS-S-OK ELSE PPOLVFS-S-MISSING THEN ;

VARIABLE _PPS-STORE

\ Writes RECORD, a valid policy record, into the slot the accepted
\ record is not in, under the next generation, and syncs.  The store
\ keeps the record it accepted; publish a head that names RECORD's
\ digest (PPOL-DIGEST), then load again to accept it.
: PPOLVFS-SAVE  ( record store -- status )
    OVER 0= OVER 0= OR IF 2DROP PPOLVFS-S-INVALID EXIT THEN
    _PPS-STORE !
    DUP DUP PPOL-SIZE@ PPOL-VALID? 0= IF DROP PPOLVFS-S-INVALID EXIT THEN
    _PPS-STORE @ _PPOLVFS.PAIR GPAIR-SAVE
    GPAIR-S-OK <> IF
        DROP
        _PPS-STORE @ _PPOLVFS.PAIR GPAIR-CALLBACK-THROW@ ?DUP IF THROW THEN
        PPOLVFS-S-INVALID EXIT
    THEN
    _PPS-STORE @ _PPOLVFS.PAIR GPAIR-DETAIL@ ?DUP IF NIP EXIT THEN
    GPAIR-W-DURABLE = IF PPOLVFS-S-OK ELSE PPOLVFS-S-IO THEN ;
