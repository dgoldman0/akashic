\ =====================================================================
\  object-store.f - Texts named by their digest, in files and packs
\ =====================================================================
\  A text is kept as one checked record: a 64-byte header naming its
\  length and SHA3-256 digest, the text, and a CRC-32C for each 32 KiB
\  chunk.  A long text's record is a file of its own in the objects
\  folder, named by the digest in hex.  A short one is a record in a
\  pack, a file in the packs folder that holds many records back to back.
\
\  The caller keeps the index: which texts the store holds, where each
\  record lies, how far each pack is written, and the sequence numbers
\  that name packs and temporary files.  The store writes, reads, copies
\  and removes records where the caller says, reads a pack's records in
\  order for a caller that copies the ones it still names, and lists the
\  two folders for the caller's sweep.  OBJS-VOLUME-POLICY reads the volume's facts
\  for the caller: a text at least the volume's bytes per inode long gets
\  a file of its own, no text does on a volume whose names are shorter
\  than 64 bytes, and a pack is cut at the volume's size / 64.
\
\  A file of its own is written under a temporary name, synced, renamed
\  to the digest and the volume synced, so a digest name always holds a
\  whole record.  A pack record is written at the offset the caller gives
\  and synced; bytes past the length the caller's index records are free.
\  A pack is created at the size the caller gives with its space claimed:
\  by truncate growth on a volume without sparse files, which allocates,
\  and by writing zeros on one with them.  On a volume without sparse
\  files a record is written only inside its pack's size, since growing
\  a file there can move all of it; on a sparse one a pack grows.
\
\  Every read checks the record's header, that it names the digest and
\  length the caller expects, and the CRC of each chunk it delivers, as
\  the segment file checks its records.  A write, a copy and OBJS-VERIFY
\  also check the SHA3-256 of the whole text.  A volume with no room
\  answers PERSIST-S-CAPACITY, and a failed write removes what it began,
\  except after a fault the caller injects, which stands for a crash.
\
\  The store descriptor holds the paths and the policy.  Each operation
\  borrows one OBJS-WORK-SIZE workspace; there is no module state.  A
\  write or verification holds the SHA3 engine between chunks, so a
\  source callback must not use SHA3.  Sources and sinks follow PBLOB's
\  contracts:
\      source ( logical-offset destination-a exact-u context
\               -- actual-u status )
\      sink   ( logical-offset payload-a payload-u context -- status )
\ =====================================================================

PROVIDED akashic-persist-object-store

REQUIRE core.f
REQUIRE ../utils/fs/vfs-access.f
REQUIRE ../math/crc.f
REQUIRE ../math/sha3.f

32768 CONSTANT OBJS-CHUNK-SIZE
64    CONSTANT OBJS-HEADER-SIZE
32    CONSTANT OBJS-DIGEST-SIZE
\ A loose text's name is its digest in hex, so the volume's names must
\ take 64 bytes.  A pack is cut at the volume's size divided by 64.
64    CONSTANT OBJS-LOOSE-NAME-U
64    CONSTANT OBJS-PACK-DIVISOR

0x31545854424F5050 CONSTANT _OBJS-MAGIC        \ a text record
0x524F5453424F5050 CONSTANT _OBJS-STORE-MAGIC
0x4B524F57424F5050 CONSTANT _OBJS-WORK-MAGIC

: _OBJS-DROP3  ( x1 x2 x3 -- ) 2DROP DROP ;
: _OBJS-DROP4  ( x1 .. x4 -- ) 2DROP 2DROP ;
: _OBJS-DROP5  ( x1 .. x5 -- ) 2DROP 2DROP DROP ;
: _OBJS-DROP6  ( x1 .. x6 -- ) 2DROP 2DROP 2DROP ;
: _OBJS-DROP7  ( x1 .. x7 -- ) 2DROP 2DROP 2DROP DROP ;
: _OBJS-DROP8  ( x1 .. x8 -- ) 2DROP 2DROP 2DROP 2DROP ;
: _OBJS-DROP9  ( x1 .. x9 -- ) 2DROP 2DROP 2DROP 2DROP DROP ;

: _OBJS-BYTES=  ( a b u -- flag )
    0 ?DO
        OVER I + C@ OVER I + C@ <> IF 2DROP 0 UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ ---------------------------------------------------------------------
\ Locations
\ ---------------------------------------------------------------------
\ Where one text's record lies: a file of its own, or pack SEQ at OFFSET.
\ BYTES is the record's length.  The caller's index keeps these.

1 CONSTANT OBJS-LOOSE
2 CONSTANT OBJS-PACKED

 0 CONSTANT _OBL-KIND
 8 CONSTANT _OBL-SEQ
16 CONSTANT _OBL-OFFSET
24 CONSTANT _OBL-BYTES
32 CONSTANT OBJS-LOC-SIZE

: OBJS-LOC.KIND    ( loc -- a ) _OBL-KIND + ;
: OBJS-LOC.SEQ     ( loc -- a ) _OBL-SEQ + ;
: OBJS-LOC.OFFSET  ( loc -- a ) _OBL-OFFSET + ;
: OBJS-LOC.BYTES   ( loc -- a ) _OBL-BYTES + ;

\ The chunks and record length of a TEXT-U-byte text.
: _OBJS-CHUNKS  ( text-u -- n )
    OBJS-CHUNK-SIZE /MOD SWAP IF 1+ THEN ;

: OBJS-RECORD-BYTES  ( text-u -- record-u )
    DUP _OBJS-CHUNKS 4 * + OBJS-HEADER-SIZE + ;

: OBJS-LOC-VALID?  ( loc -- flag )
    DUP 0= IF EXIT THEN
    DUP OBJS-LOC-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP OBJS-LOC.BYTES @ OBJS-HEADER-SIZE < IF DROP 0 EXIT THEN
    DUP OBJS-LOC.KIND @ OBJS-LOOSE = IF
        DUP OBJS-LOC.SEQ @ 0= SWAP OBJS-LOC.OFFSET @ 0= AND EXIT
    THEN
    DUP OBJS-LOC.KIND @ OBJS-PACKED = IF
        OBJS-LOC.OFFSET @ 0>= EXIT
    THEN
    DROP 0 ;

\ ---------------------------------------------------------------------
\ Store descriptor
\ ---------------------------------------------------------------------

0 CONSTANT OBJS-FOLDER-OBJECTS
1 CONSTANT OBJS-FOLDER-PACKS

\ A folder path leaves room for a 64-byte name and its separator.
PERSIST-PATH-MAX OBJS-LOOSE-NAME-U - 1- CONSTANT OBJS-FOLDER-MAX
PERSIST-PATH-MAX 1+ 7 + -8 AND CONSTANT _OBJS-PATH-CAP

  0 CONSTANT _OBS-MAGIC
  8 CONSTANT _OBS-VFS
 16 CONSTANT _OBS-LOOSE-MIN
 24 CONSTANT _OBS-PACK-SIZE
 32 CONSTANT _OBS-SPARSE
 40 CONSTANT _OBS-FAULT-XT
 48 CONSTANT _OBS-FAULT-CONTEXT
 56 CONSTANT _OBS-FAULT-ORDINAL
 64 CONSTANT _OBS-OBJECTS-U
 72 CONSTANT _OBS-OBJECTS
_OBS-OBJECTS _OBJS-PATH-CAP + CONSTANT _OBS-PACKS-U
_OBS-PACKS-U 8 + CONSTANT _OBS-PACKS
_OBS-PACKS _OBJS-PATH-CAP + CONSTANT _OBS-STATFS
_OBS-STATFS VFS-STATFS-SIZE + CONSTANT OBJS-SIZE

: _OBS.MAGIC          ( store -- a ) _OBS-MAGIC + ;
: _OBS.VFS            ( store -- a ) _OBS-VFS + ;
: _OBS.LOOSE-MIN      ( store -- a ) _OBS-LOOSE-MIN + ;
: _OBS.PACK-SIZE      ( store -- a ) _OBS-PACK-SIZE + ;
: _OBS.SPARSE         ( store -- a ) _OBS-SPARSE + ;
: _OBS.FAULT-XT       ( store -- a ) _OBS-FAULT-XT + ;
: _OBS.FAULT-CONTEXT  ( store -- a ) _OBS-FAULT-CONTEXT + ;
: _OBS.FAULT-ORDINAL  ( store -- a ) _OBS-FAULT-ORDINAL + ;
: _OBS.OBJECTS-U      ( store -- a ) _OBS-OBJECTS-U + ;
: _OBS.OBJECTS        ( store -- a ) _OBS-OBJECTS + ;
: _OBS.PACKS-U        ( store -- a ) _OBS-PACKS-U + ;
: _OBS.PACKS          ( store -- a ) _OBS-PACKS + ;
: _OBS.STATFS         ( store -- a ) _OBS-STATFS + ;

: OBJS-VALID?  ( store -- flag )
    DUP 0= IF EXIT THEN
    DUP OBJS-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    _OBS.MAGIC @ _OBJS-STORE-MAGIC = ;

: OBJS-VFS@        ( store -- vfs ) _OBS.VFS @ ;
: OBJS-LOOSE-MIN@  ( store -- bytes|-1 ) _OBS.LOOSE-MIN @ ;
: OBJS-PACK-SIZE@  ( store -- bytes ) _OBS.PACK-SIZE @ ;
: OBJS-SPARSE?     ( store -- flag ) _OBS.SPARSE @ 0<> ;
: OBJS-OBJECTS$    ( store -- a u ) DUP _OBS.OBJECTS SWAP _OBS.OBJECTS-U @ ;
: OBJS-PACKS$      ( store -- a u ) DUP _OBS.PACKS SWAP _OBS.PACKS-U @ ;

: _OBJS-FOLDER$  ( folder store -- a u )
    SWAP OBJS-FOLDER-PACKS = IF OBJS-PACKS$ ELSE OBJS-OBJECTS$ THEN ;

\ Whether a text of TEXT-U bytes gets a file of its own.
: OBJS-LOOSE?  ( text-u store -- flag )
    OBJS-LOOSE-MIN@ DUP 0< IF 2DROP 0 EXIT THEN >= ;

\ Whether the store keeps files of their own, and packs, at all.
: OBJS-LOOSE-USED?  ( store -- flag ) OBJS-LOOSE-MIN@ 0>= ;
: OBJS-PACKS-USED?  ( store -- flag ) OBJS-LOOSE-MIN@ 0<> ;

: _OBJS-FOLDER-PATH?  ( a u -- flag )
    DUP 1 < OVER OBJS-FOLDER-MAX > OR IF 2DROP 0 EXIT THEN
    OVER C@ [CHAR] / <> IF 2DROP 0 EXIT THEN
    DUP 1 = IF 2DROP -1 EXIT THEN
    + 1- C@ [CHAR] / <> ;

\ Bind a store to VFS with its two folders, absolute paths without a
\ trailing separator.  LOOSE-MIN is the length from which a text gets a
\ file of its own, or -1 when none does; PACK-SIZE is the size a pack is
\ cut at, at least one byte when any text goes to a pack.
: OBJS-INIT
  ( objects-a objects-u packs-a packs-u loose-min pack-size vfs store -- status )
    >R
    R@ 0= IF _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT THEN
    R@ OBJS-SIZE MSPAN-NONWRAPPING? 0= IF
        _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    DUP 0= IF _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT THEN
    2 PICK -1 < IF _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT THEN
    2 PICK 0<> 2 PICK 1 < AND IF
        _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    4 PICK 4 PICK _OBJS-FOLDER-PATH? 0=
    7 PICK 7 PICK _OBJS-FOLDER-PATH? 0= OR IF
        _OBJS-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ OBJS-SIZE 0 FILL
    DUP VFS-CAPS@ VFS-CAP-SPARSE AND 0<> R@ _OBS.SPARSE !
    R@ _OBS.VFS !
    R@ _OBS.PACK-SIZE !
    R@ _OBS.LOOSE-MIN !
    DUP R@ _OBS.PACKS-U ! R@ _OBS.PACKS SWAP MOVE
    DUP R@ _OBS.OBJECTS-U ! R@ _OBS.OBJECTS SWAP MOVE
    _OBJS-STORE-MAGIC R@ _OBS.MAGIC !
    R> DROP PERSIST-S-OK ;

\ A fault hook ( point ordinal context -- status ) runs at each step of
\ a write and a removal, ORDINAL counting the steps since the hook was
\ set.  A status other than OK, or a THROW, stops the operation there and
\ leaves the volume as a crash at that step would.
1 CONSTANT OBJS-FAULT-TEXT-WRITTEN   \ a record's bytes are written
2 CONSTANT OBJS-FAULT-TEXT-SYNCED    \ and synced
3 CONSTANT OBJS-FAULT-RENAMED        \ a file of its own has its name
4 CONSTANT OBJS-FAULT-PACK-CREATED   \ a pack has its size, synced
5 CONSTANT OBJS-FAULT-REMOVED        \ a file is unlinked

: OBJS-FAULT-HOOK!  ( xt context store -- status )
    DUP OBJS-VALID? 0= IF _OBJS-DROP3 PERSIST-S-INVALID EXIT THEN
    >R
    R@ _OBS.FAULT-CONTEXT ! R@ _OBS.FAULT-XT !
    0 R@ _OBS.FAULT-ORDINAL !
    R> DROP PERSIST-S-OK ;

\ ---------------------------------------------------------------------
\ Listed entries
\ ---------------------------------------------------------------------

1 CONSTANT OBJS-E-LOOSE      \ objects/<64 hex digits>
2 CONSTANT OBJS-E-PACK       \ packs/pack-<16 hex digits>
3 CONSTANT OBJS-E-TMP        \ tmp-<16 hex digits> in either folder
4 CONSTANT OBJS-E-FOREIGN    \ any other name, or not a plain file

 0 CONSTANT _OBE-KIND
 8 CONSTANT _OBE-SEQ
16 CONSTANT _OBE-DIGEST
48 CONSTANT OBJS-ENTRY-SIZE

: OBJS-ENTRY.KIND    ( entry -- a ) _OBE-KIND + ;
: OBJS-ENTRY.SEQ     ( entry -- a ) _OBE-SEQ + ;
: OBJS-ENTRY.DIGEST  ( entry -- a ) _OBE-DIGEST + ;

\ ---------------------------------------------------------------------
\ Workspace
\ ---------------------------------------------------------------------

1  CONSTANT _OBJS-F-SHA3      \ the SHA3 engine is held
2  CONSTANT _OBJS-F-TMP       \ a temporary file exists
4  CONSTANT _OBJS-F-CWD       \ the volume's current folder is borrowed
8  CONSTANT _OBJS-F-FAULTED   \ an injected fault stopped the operation
16 CONSTANT _OBJS-F-GROWN     \ a pack append may have grown the pack
32 CONSTANT _OBJS-F-PACK      \ a pack being created exists

  0 CONSTANT _OBW-MAGIC
  8 CONSTANT _OBW-BUSY
 16 CONSTANT _OBW-FLAGS
 24 CONSTANT _OBW-STORE
 32 CONSTANT _OBW-FD
 40 CONSTANT _OBW-TABLE-A
 48 CONSTANT _OBW-TABLE-U
 56 CONSTANT _OBW-CHUNKS
 64 CONSTANT _OBW-TEXT-U
 72 CONSTANT _OBW-BASE
 80 CONSTANT _OBW-XT
 88 CONSTANT _OBW-CONTEXT
 96 CONSTANT _OBW-LOC
104 CONSTANT _OBW-SEQ
112 CONSTANT _OBW-OFFSET
120 CONSTANT _OBW-REQUEST-U
128 CONSTANT _OBW-INDEX
136 CONSTANT _OBW-LOGICAL
144 CONSTANT _OBW-PART-U
152 CONSTANT _OBW-CB-STATUS
160 CONSTANT _OBW-CB-ACTUAL
168 CONSTANT _OBW-CB-LOGICAL
176 CONSTANT _OBW-CB-A
184 CONSTANT _OBW-CB-U
192 CONSTANT _OBW-SIZE-BEFORE
200 CONSTANT _OBW-OLD-CWD
208 CONSTANT _OBW-FOLDER
216 CONSTANT _OBW-ENTRIES
224 CONSTANT _OBW-CAPACITY
232 CONSTANT _OBW-COUNT
240 CONSTANT _OBW-COPY-WORK
248 CONSTANT _OBW-DIGEST
280 CONSTANT _OBW-CHECK
312 CONSTANT _OBW-CRC
320 CONSTANT _OBW-NAME-U
328 CONSTANT _OBW-NAME
_OBW-NAME 72 + CONSTANT _OBW-PATH-U
_OBW-PATH-U 8 + CONSTANT _OBW-PATH
_OBW-PATH _OBJS-PATH-CAP + CONSTANT _OBW-HEADER
_OBW-HEADER OBJS-HEADER-SIZE + CONSTANT _OBW-STATFS
_OBW-STATFS VFS-STATFS-SIZE + CONSTANT _OBW-BUFFER
_OBW-BUFFER OBJS-CHUNK-SIZE + CONSTANT OBJS-WORK-SIZE

: _OBW.MAGIC        ( work -- a ) _OBW-MAGIC + ;
: _OBW.BUSY         ( work -- a ) _OBW-BUSY + ;
: _OBW.FLAGS        ( work -- a ) _OBW-FLAGS + ;
: _OBW.STORE        ( work -- a ) _OBW-STORE + ;
: _OBW.FD           ( work -- a ) _OBW-FD + ;
: _OBW.TABLE-A      ( work -- a ) _OBW-TABLE-A + ;
: _OBW.TABLE-U      ( work -- a ) _OBW-TABLE-U + ;
: _OBW.CHUNKS       ( work -- a ) _OBW-CHUNKS + ;
: _OBW.TEXT-U       ( work -- a ) _OBW-TEXT-U + ;
: _OBW.BASE         ( work -- a ) _OBW-BASE + ;
: _OBW.XT           ( work -- a ) _OBW-XT + ;
: _OBW.CONTEXT      ( work -- a ) _OBW-CONTEXT + ;
: _OBW.LOC          ( work -- a ) _OBW-LOC + ;
: _OBW.SEQ          ( work -- a ) _OBW-SEQ + ;
: _OBW.OFFSET       ( work -- a ) _OBW-OFFSET + ;
: _OBW.REQUEST-U    ( work -- a ) _OBW-REQUEST-U + ;
: _OBW.INDEX        ( work -- a ) _OBW-INDEX + ;
: _OBW.LOGICAL      ( work -- a ) _OBW-LOGICAL + ;
: _OBW.PART-U       ( work -- a ) _OBW-PART-U + ;
: _OBW.CB-STATUS    ( work -- a ) _OBW-CB-STATUS + ;
: _OBW.CB-ACTUAL    ( work -- a ) _OBW-CB-ACTUAL + ;
: _OBW.CB-LOGICAL   ( work -- a ) _OBW-CB-LOGICAL + ;
: _OBW.CB-A         ( work -- a ) _OBW-CB-A + ;
: _OBW.CB-U         ( work -- a ) _OBW-CB-U + ;
: _OBW.SIZE-BEFORE  ( work -- a ) _OBW-SIZE-BEFORE + ;
: _OBW.OLD-CWD      ( work -- a ) _OBW-OLD-CWD + ;
: _OBW.FOLDER       ( work -- a ) _OBW-FOLDER + ;
: _OBW.ENTRIES      ( work -- a ) _OBW-ENTRIES + ;
: _OBW.CAPACITY     ( work -- a ) _OBW-CAPACITY + ;
: _OBW.COUNT        ( work -- a ) _OBW-COUNT + ;
: _OBW.COPY-WORK    ( work -- a ) _OBW-COPY-WORK + ;
: _OBW.DIGEST       ( work -- a ) _OBW-DIGEST + ;
: _OBW.CHECK        ( work -- a ) _OBW-CHECK + ;
: _OBW.CRC          ( work -- a ) _OBW-CRC + ;
: _OBW.NAME-U       ( work -- a ) _OBW-NAME-U + ;
: _OBW.NAME         ( work -- a ) _OBW-NAME + ;
: _OBW.PATH-U       ( work -- a ) _OBW-PATH-U + ;
: _OBW.PATH         ( work -- a ) _OBW-PATH + ;
: _OBW.HEADER       ( work -- a ) _OBW-HEADER + ;
: _OBW.STATFS       ( work -- a ) _OBW-STATFS + ;
: _OBW.BUFFER       ( work -- a ) _OBW-BUFFER + ;

: _OBJS-FLAG+  ( flag work -- ) _OBW.FLAGS DUP @ ROT OR SWAP ! ;
: _OBJS-FLAG-  ( flag work -- ) _OBW.FLAGS DUP @ ROT INVERT AND SWAP ! ;
: _OBJS-FLAG?  ( flag work -- set? ) _OBW.FLAGS @ AND 0<> ;

: OBJS-WORK-VALID?  ( work -- flag )
    DUP 0= IF EXIT THEN
    DUP OBJS-WORK-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    _OBW.MAGIC @ _OBJS-WORK-MAGIC = ;

: OBJS-WORK-INIT  ( work -- status )
    DUP 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP OBJS-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP OBJS-WORK-SIZE 0 FILL
    _OBJS-WORK-MAGIC SWAP _OBW.MAGIC ! PERSIST-S-OK ;

: _OBJS-READY?  ( store work -- flag )
    DUP OBJS-WORK-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _OBW.BUSY @ IF 2DROP 0 EXIT THEN
    OVER OBJS-VALID? 0= IF 2DROP 0 EXIT THEN
    OBJS-WORK-SIZE ROT OBJS-SIZE MSPAN-OVERLAP? 0= ;

\ ---------------------------------------------------------------------
\ Status and the volume's facts
\ ---------------------------------------------------------------------

: _OBJS-IOR>STATUS  ( ior -- status )
    DUP 0= IF EXIT THEN
    VFS-IOR-REASON
    DUP VFS-R-NOENT = IF DROP PERSIST-S-ABSENT EXIT THEN
    DUP VFS-R-NOSPC = IF DROP PERSIST-S-NO-SPACE EXIT THEN
    DUP VFS-R-NOMEM = IF DROP PERSIST-S-CAPACITY EXIT THEN
    DUP VFS-R-READONLY = IF DROP PERSIST-S-READ-ONLY EXIT THEN
    DROP PERSIST-S-IO ;

\ A record the caller's index names that is missing, or that its file is
\ too short to hold, is corrupt.
: _OBJS-MISSING>CORRUPT  ( status -- status )
    DUP PERSIST-S-ABSENT = IF DROP PERSIST-S-CORRUPT THEN ;

: _OBJS-READ-IOR>STATUS  ( ior -- status )
    DUP 0= IF EXIT THEN
    DUP VFS-IOR-REASON VFS-R-OVERFLOW = IF DROP PERSIST-S-CORRUPT EXIT THEN
    _OBJS-IOR>STATUS _OBJS-MISSING>CORRUPT ;

\ The policy the volume's facts give: the length from which a text gets
\ a file of its own (-1 for none) and the size a pack is cut at.  A
\ volume without STATFS reports no inode table, so every text there gets
\ a file of its own and no pack is cut.  STATFS is a caller's buffer of
\ VFS-STATFS-SIZE bytes.
: OBJS-VOLUME-POLICY  ( vfs statfs -- loose-min pack-size status )
    DUP 0= OVER VFS-STATFS-SIZE MSPAN-NONWRAPPING? 0= OR 2 PICK 0= OR IF
        2DROP 0 0 PERSIST-S-INVALID EXIT
    THEN
    >R
    DUP VFS-CAPS@ VFS-CAP-STATFS AND 0= IF
        DROP R> DROP 0 0 PERSIST-S-OK EXIT
    THEN
    R@ VFS-STATFS-SIZE ROT VFS-STATFS
    ?DUP IF _OBJS-IOR>STATUS 0 0 ROT R> DROP EXIT THEN
    R@ VSF.BLOCKS @ R@ VSF.FRSIZE @ *
    DUP OBJS-PACK-DIVISOR / 1 MAX                      ( bytes S )
    R@ VSF.NAMEMAX @
    DUP 1 < OVER VFS-NAME-MAX > OR IF DROP VFS-NAME-MAX THEN
    OBJS-LOOSE-NAME-U < IF
        NIP -1 SWAP R> DROP PERSIST-S-OK EXIT
    THEN
    R@ VSF.FILES @ ?DUP IF
        ROT SWAP / SWAP
    ELSE
        NIP 0 SWAP
    THEN
    R> DROP PERSIST-S-OK ;

\ Bind a store as OBJS-INIT does, with the policy the volume's facts give.
: OBJS-INIT-VOLUME
  ( objects-a objects-u packs-a packs-u vfs store -- status )
    DUP 0= OVER OBJS-SIZE MSPAN-NONWRAPPING? 0= OR IF
        _OBJS-DROP6 PERSIST-S-INVALID EXIT
    THEN
    >R
    DUP R@ _OBS.STATFS OBJS-VOLUME-POLICY
    ?DUP IF >R _OBJS-DROP7 R> R> DROP EXIT THEN
    ROT R> OBJS-INIT ;

\ ---------------------------------------------------------------------
\ Names and paths
\ ---------------------------------------------------------------------

: _OBJS-HEXC  ( n -- c ) DUP 10 < IF 48 + ELSE 87 + THEN ;

: _OBJS-BYTES>HEX  ( src u dst -- )
    SWAP 0 ?DO
        OVER I + C@
        DUP 4 RSHIFT _OBJS-HEXC 2 PICK I 2* + C!
        15 AND _OBJS-HEXC OVER I 2* 1+ + C!
    LOOP
    2DROP ;

: _OBJS-SEQ>HEX  ( seq dst -- )
    16 0 DO
        OVER 60 I 4 * - RSHIFT 15 AND _OBJS-HEXC
        OVER I + C!
    LOOP
    2DROP ;

: _OBJS-HEX>N  ( c -- n|-1 )
    DUP 48 58 WITHIN IF 48 - EXIT THEN
    DUP 97 103 WITHIN IF 87 - EXIT THEN
    DROP -1 ;

\ The digest a name of 64 lowercase hex digits names.
: OBJS-NAME>DIGEST  ( a u digest -- flag )
    SWAP OBJS-LOOSE-NAME-U <> IF 2DROP 0 EXIT THEN
    OBJS-DIGEST-SIZE 0 DO
        OVER I 2* + C@ _OBJS-HEX>N
        DUP 0< IF DROP 2DROP 0 UNLOOP EXIT THEN
        4 LSHIFT
        2 PICK I 2* 1+ + C@ _OBJS-HEX>N
        DUP 0< IF 2DROP 2DROP 0 UNLOOP EXIT THEN
        OR OVER I + C!
    LOOP
    2DROP -1 ;

: _OBJS-HEX>SEQ  ( a u -- seq flag )
    DUP 16 <> IF 2DROP 0 0 EXIT THEN
    0 SWAP 0 DO
        OVER I + C@ _OBJS-HEX>N
        DUP 0< IF 2DROP DROP 0 0 UNLOOP EXIT THEN
        SWAP 4 LSHIFT OR
    LOOP
    NIP -1 ;

\ The rest of A U after PREFIX, when it starts with it.
: _OBJS-PREFIX?  ( a u prefix-a prefix-u -- rest-a rest-u flag )
    2 PICK OVER < IF 2DROP 0 EXIT THEN
    DUP >R
    3 PICK OVER COMPARE IF R> DROP 0 EXIT THEN
    SWAP R@ + SWAP R> - -1 ;

\ The work's NAME: a digest's hex, or a prefix and a sequence number.
: _OBJS-DIGEST-NAME!  ( digest work -- )
    >R
    OBJS-DIGEST-SIZE R@ _OBW.NAME _OBJS-BYTES>HEX
    OBJS-LOOSE-NAME-U R> _OBW.NAME-U ! ;

: _OBJS-SEQ-NAME!  ( seq prefix-a prefix-u work -- )
    >R
    DUP R@ _OBW.NAME-U !
    R@ _OBW.NAME SWAP MOVE
    R@ _OBW.NAME R@ _OBW.NAME-U @ + _OBJS-SEQ>HEX
    16 R@ _OBW.NAME-U +!
    R> DROP ;

: _OBJS-TMP-NAME!   ( seq work -- ) >R S" tmp-" R> _OBJS-SEQ-NAME! ;
: _OBJS-PACK-NAME!  ( seq work -- ) >R S" pack-" R> _OBJS-SEQ-NAME! ;

: _OBJS-NAME$  ( work -- a u ) DUP _OBW.NAME SWAP _OBW.NAME-U @ ;
: _OBJS-PATH$  ( work -- a u ) DUP _OBW.PATH SWAP _OBW.PATH-U @ ;

\ The work's PATH: FOLDER of the work's store, a separator and NAME.
: _OBJS-PATH!  ( folder work -- )
    >R
    R@ _OBW.STORE @ _OBJS-FOLDER$
    DUP R@ _OBW.PATH-U !
    R@ _OBW.PATH SWAP MOVE
    R@ _OBW.PATH-U @ 1 > IF
        [CHAR] / R@ _OBW.PATH R@ _OBW.PATH-U @ + C!
        1 R@ _OBW.PATH-U +!
    THEN
    R@ _OBJS-NAME$ R@ _OBW.PATH R@ _OBW.PATH-U @ + SWAP MOVE
    R@ _OBW.NAME-U @ R@ _OBW.PATH-U +!
    R> DROP ;

\ The folder that holds A U, and the last name in it.
: _OBJS-SPLIT  ( a u -- parent-a parent-u name-a name-u )
    0 OVER 0 ?DO
        2 PICK I + C@ [CHAR] / = IF DROP I THEN
    LOOP
    >R
    OVER R@ + 1+ OVER R@ - 1-
    2SWAP DROP R> 1 MAX
    2SWAP ;

\ ---------------------------------------------------------------------
\ Operation frame
\ ---------------------------------------------------------------------

: _OBJS-FAULT  ( point work -- status )
    >R
    R@ _OBW.STORE @ _OBS.FAULT-XT @ 0= IF DROP R> DROP PERSIST-S-OK EXIT THEN
    1 R@ _OBW.STORE @ _OBS.FAULT-ORDINAL +!
    R@ _OBW.STORE @ _OBS.FAULT-ORDINAL @
    R@ _OBW.STORE @ _OBS.FAULT-CONTEXT @
    R@ _OBW.STORE @ _OBS.FAULT-XT @ CATCH
    IF _OBJS-DROP3 PERSIST-S-FAULT THEN
    DUP PERSIST-STATUS? 0= IF DROP PERSIST-S-FAULT THEN
    DUP IF _OBJS-F-FAULTED R@ _OBJS-FLAG+ THEN
    R> DROP ;

: _OBJS-SHA3-END  ( work -- )
    _OBJS-F-SHA3 OVER _OBJS-FLAG? IF
        DUP _OBW.CHECK SHA3-256-END
        _OBJS-F-SHA3 OVER _OBJS-FLAG-
    THEN
    DROP ;

: _OBJS-TABLE-FREE  ( work -- )
    DUP _OBW.TABLE-A @ ?DUP IF FREE THEN
    0 OVER _OBW.TABLE-A ! 0 SWAP _OBW.TABLE-U ! ;

: _OBJS-CLOSE  ( work -- status )
    DUP _OBW.FD @ ?DUP 0= IF DROP PERSIST-S-OK EXIT THEN
    0 ROT _OBW.FD !
    VFS-CLOSE? _OBJS-IOR>STATUS ;

: _OBJS-CWD-RESTORE  ( work -- )
    _OBJS-F-CWD OVER _OBJS-FLAG? IF
        DUP _OBW.OLD-CWD @ OVER _OBW.STORE @ OBJS-VFS@ V.CWD !
        _OBJS-F-CWD OVER _OBJS-FLAG-
    THEN
    DROP ;

\ Make DIR-INODE the volume's current folder until _OBJS-CWD-RESTORE.
: _OBJS-CWD-SET  ( dir-inode work -- )
    >R
    R@ _OBW.STORE @ OBJS-VFS@ V.CWD @ R@ _OBW.OLD-CWD !
    _OBJS-F-CWD R@ _OBJS-FLAG+
    R> _OBW.STORE @ OBJS-VFS@ V.CWD ! ;

: _OBJS-BEGIN  ( store work -- status )
    2DUP _OBJS-READY? 0= IF 2DROP PERSIST-S-INVALID EXIT THEN
    -1 OVER _OBW.BUSY !
    0 OVER _OBW.FLAGS !
    0 OVER _OBW.FD !
    0 OVER _OBW.TABLE-A !
    _OBW.STORE ! PERSIST-S-OK ;

: _OBJS-RUN  ( work body-xt -- status )
    CATCH IF DROP PERSIST-S-FAULT THEN
    DUP PERSIST-STATUS? 0= IF DROP PERSIST-S-FAULT THEN ;

\ A failed append gives back the bytes it added to a pack.
: _OBJS-UNGROW  ( work -- )
    >R
    _OBJS-F-GROWN R@ _OBJS-FLAG? 0= _OBJS-F-FAULTED R@ _OBJS-FLAG? OR
    R@ _OBW.FD @ 0= OR IF R> DROP EXIT THEN
    R@ _OBW.FD @ VFA-FILE-SIZE? IF DROP R> DROP EXIT THEN
    R@ _OBW.SIZE-BEFORE @ > IF
        R@ _OBW.SIZE-BEFORE @ R@ _OBW.FD @ VFS-TRUNCATE DROP
    THEN
    R> DROP ;

\ A failed write removes the temporary file or new pack it began.
: _OBJS-DISCARD  ( work -- )
    >R
    _OBJS-F-FAULTED R@ _OBJS-FLAG? IF R> DROP EXIT THEN
    _OBJS-F-TMP R@ _OBJS-FLAG? _OBJS-F-PACK R@ _OBJS-FLAG? OR IF
        R@ _OBJS-PATH$ R@ _OBW.STORE @ OBJS-VFS@ VFS-RM DROP
    THEN
    R> DROP ;

\ The source of a copy holds only its open file.
: _OBJS-RELEASE  ( work -- )
    DUP _OBJS-CLOSE DROP
    0 OVER _OBW.FLAGS ! 0 SWAP _OBW.BUSY ! ;

: _OBJS-END  ( status work -- status )
    >R
    R@ _OBJS-SHA3-END
    R@ _OBJS-TABLE-FREE
    DUP IF R@ _OBJS-UNGROW THEN
    R@ _OBJS-CLOSE OVER IF DROP ELSE NIP THEN
    R@ _OBJS-CWD-RESTORE
    DUP IF R@ _OBJS-DISCARD THEN
    R@ _OBW.COPY-WORK @ ?DUP IF _OBJS-RELEASE 0 R@ _OBW.COPY-WORK ! THEN
    0 R@ _OBW.FLAGS !
    0 R> _OBW.BUSY ! ;

: _OBJS-OPERATE  ( store work body-xt -- status )
    >R
    2DUP _OBJS-BEGIN ?DUP IF NIP NIP R> DROP EXIT THEN
    NIP DUP R> _OBJS-RUN SWAP _OBJS-END ;

\ ---------------------------------------------------------------------
\ File access
\ ---------------------------------------------------------------------

: _OBJS-READ-AT  ( a u offset work -- status )
    _OBW.FD @ VFA-READ-RANGE? _OBJS-READ-IOR>STATUS ;

: _OBJS-WRITE-AT  ( a u offset work -- status )
    _OBW.FD @ DUP >R VFS-SEEK? ?DUP IF
        R> DROP NIP NIP _OBJS-IOR>STATUS EXIT
    THEN
    R> VFS-WRITE-EXACT _OBJS-IOR>STATUS ;

: _OBJS-OPEN  ( flags work -- status )
    >R
    R@ _OBJS-PATH$ ROT R@ _OBW.STORE @ OBJS-VFS@ VFS-OPEN?
    ?DUP IF NIP _OBJS-IOR>STATUS R> DROP EXIT THEN
    R> _OBW.FD ! PERSIST-S-OK ;

: _OBJS-FILE-SIZE  ( work -- size status )
    _OBW.FD @ VFA-FILE-SIZE? _OBJS-IOR>STATUS ;

: _OBJS-SYNC  ( work -- status )
    _OBW.FD @ VFS-FSYNC _OBJS-IOR>STATUS ;

: _OBJS-BARRIER  ( work -- status )
    _OBW.STORE @ OBJS-VFS@ VFS-BARRIER _OBJS-IOR>STATUS ;

\ The inode of a folder path, which must be a folder.
: _OBJS-FOLDER-INODE  ( a u work -- inode status )
    _OBW.STORE @ OBJS-VFS@ VFS-RESOLVE?
    ?DUP IF _OBJS-IOR>STATUS EXIT THEN
    DUP IN.TYPE @ VFS-T-DIR <> IF DROP 0 PERSIST-S-CORRUPT EXIT THEN
    PERSIST-S-OK ;

\ Create the work's NAME, an empty file, in FOLDER.  A file the name
\ already holds is one this store began and left, so it goes first.
: _OBJS-CREATE-BODY  ( folder work -- status )
    >R
    R@ _OBW.STORE @ _OBJS-FOLDER$ R@ _OBJS-FOLDER-INODE
    ?DUP IF NIP R> DROP EXIT THEN
    R@ _OBJS-CWD-SET
    R@ _OBJS-NAME$ R@ _OBW.STORE @ OBJS-VFS@ VFS-MKFILE?
    DUP VFS-IOR-REASON VFS-R-EXISTS = IF
        2DROP
        R@ _OBJS-PATH$ R@ _OBW.STORE @ OBJS-VFS@ VFS-RM
        ?DUP IF R@ _OBJS-CWD-RESTORE _OBJS-IOR>STATUS R> DROP EXIT THEN
        R@ _OBJS-NAME$ R@ _OBW.STORE @ OBJS-VFS@ VFS-MKFILE?
    THEN
    R@ _OBJS-CWD-RESTORE
    NIP _OBJS-IOR>STATUS R> DROP ;

: _OBJS-CREATE  ( folder work -- status )
    ['] _OBJS-CREATE-BODY VFS-TRANSACTION ;

\ Make FOLDER unless it exists.  The folder holding it must exist.
: _OBJS-MKDIR-BODY  ( folder work -- status )
    >R
    R@ _OBW.STORE @ _OBJS-FOLDER$
    2DUP R@ _OBW.STORE @ OBJS-VFS@ VFS-RESOLVE?
    ?DUP IF
        NIP DUP VFS-IOR-REASON VFS-R-NOENT <> IF
            NIP NIP _OBJS-IOR>STATUS R> DROP EXIT
        THEN
        DROP
    ELSE
        NIP NIP IN.TYPE @ VFS-T-DIR = IF PERSIST-S-OK ELSE PERSIST-S-CORRUPT THEN
        R> DROP EXIT
    THEN
    _OBJS-SPLIT 2SWAP R@ _OBJS-FOLDER-INODE
    ?DUP IF NIP NIP NIP R> DROP EXIT THEN
    R@ _OBJS-CWD-SET
    R@ _OBW.STORE @ OBJS-VFS@ VFS-MKDIR
    R@ _OBJS-CWD-RESTORE
    _OBJS-IOR>STATUS R> DROP ;

: _OBJS-MKDIR  ( folder work -- status )
    ['] _OBJS-MKDIR-BODY VFS-TRANSACTION ;

\ ---------------------------------------------------------------------
\ Records
\ ---------------------------------------------------------------------
\ Header: magic, text length, digest, chunk count, CRC-32C of the first
\ 56 bytes.  The chunk CRCs follow the text, four bytes each.

: _OBJS-HEADER!  ( work -- )
    >R
    R@ _OBW.HEADER OBJS-HEADER-SIZE 0 FILL
    _OBJS-MAGIC R@ _OBW.HEADER !
    R@ _OBW.TEXT-U @ R@ _OBW.HEADER 8 + !
    R@ _OBW.DIGEST R@ _OBW.HEADER 16 + OBJS-DIGEST-SIZE MOVE
    R@ _OBW.CHUNKS @ R@ _OBW.HEADER 48 + !
    R@ _OBW.HEADER 56 CRC32C R@ _OBW.HEADER 56 + !
    R> DROP ;

: _OBJS-HEADER-READ  ( work -- status )
    >R
    R@ _OBW.HEADER OBJS-HEADER-SIZE R@ _OBW.BASE @ R@ _OBJS-READ-AT
    ?DUP IF R> DROP EXIT THEN
    R@ _OBW.HEADER @ _OBJS-MAGIC <> IF R> DROP PERSIST-S-CORRUPT EXIT THEN
    R@ _OBW.HEADER 56 CRC32C R@ _OBW.HEADER 56 + @ <> IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _OBW.HEADER 16 + R@ _OBW.DIGEST OBJS-DIGEST-SIZE _OBJS-BYTES= 0= IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _OBW.HEADER 8 + @ R@ _OBW.TEXT-U @ <> IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _OBW.TEXT-U @ _OBJS-CHUNKS
    DUP R@ _OBW.HEADER 48 + @ <> IF DROP R> DROP PERSIST-S-CORRUPT EXIT THEN
    R@ _OBW.CHUNKS !
    R> DROP PERSIST-S-OK ;

\ The work's INDEX names a chunk: its logical offset and length.
: _OBJS-CHUNK-SPAN!  ( work -- )
    >R
    R@ _OBW.INDEX @ OBJS-CHUNK-SIZE * DUP R@ _OBW.LOGICAL !
    R@ _OBW.TEXT-U @ SWAP - OBJS-CHUNK-SIZE MIN R@ _OBW.PART-U !
    R> DROP ;

\ Read chunk INDEX of the open record into A and check its CRC.
: _OBJS-READ-CHUNK-INTO  ( a work -- status )
    >R
    R@ _OBJS-CHUNK-SPAN!
    DUP R@ _OBW.PART-U @
    R@ _OBW.BASE @ OBJS-HEADER-SIZE + R@ _OBW.LOGICAL @ +
    R@ _OBJS-READ-AT ?DUP IF NIP R> DROP EXIT THEN
    R@ _OBW.CRC 8 0 FILL
    R@ _OBW.CRC 4
    R@ _OBW.BASE @ OBJS-HEADER-SIZE + R@ _OBW.TEXT-U @ +
        R@ _OBW.INDEX @ 4 * +
    R@ _OBJS-READ-AT ?DUP IF NIP R> DROP EXIT THEN
    R@ _OBW.PART-U @ CRC32C 0xFFFFFFFF AND
    R@ _OBW.CRC L@ <> IF R> DROP PERSIST-S-CORRUPT EXIT THEN
    R> DROP PERSIST-S-OK ;

: _OBJS-SOURCE-BODY  ( work -- )
    >R
    R@ _OBW.LOGICAL @ R@ _OBW.BUFFER R@ _OBW.PART-U @
    R@ _OBW.CONTEXT @ R@ _OBW.XT @ EXECUTE
    R@ _OBW.CB-STATUS ! R@ _OBW.CB-ACTUAL !
    R> DROP ;

: _OBJS-CALL-SOURCE  ( work -- status )
    >R
    PERSIST-S-FAULT R@ _OBW.CB-STATUS !
    -1 R@ _OBW.CB-ACTUAL !
    R@ ['] _OBJS-SOURCE-BODY CATCH IF DROP R> DROP PERSIST-S-FAULT EXIT THEN
    R@ _OBW.CB-STATUS @ DUP PERSIST-STATUS? 0= IF
        DROP R> DROP PERSIST-S-FAULT EXIT
    THEN
    ?DUP IF R> DROP EXIT THEN
    R@ _OBW.CB-ACTUAL @ R@ _OBW.PART-U @ = IF
        R> DROP PERSIST-S-OK EXIT
    THEN
    R> DROP PERSIST-S-CORRUPT ;

: _OBJS-SINK-BODY  ( work -- )
    >R
    R@ _OBW.CB-LOGICAL @ R@ _OBW.CB-A @ R@ _OBW.CB-U @
    R@ _OBW.CONTEXT @ R@ _OBW.XT @ EXECUTE
    R@ _OBW.CB-STATUS !
    R> DROP ;

: _OBJS-CALL-SINK  ( logical a u work -- status )
    >R
    R@ _OBW.CB-U ! R@ _OBW.CB-A ! R@ _OBW.CB-LOGICAL !
    PERSIST-S-FAULT R@ _OBW.CB-STATUS !
    R@ ['] _OBJS-SINK-BODY CATCH IF DROP R> DROP PERSIST-S-FAULT EXIT THEN
    R@ _OBW.CB-STATUS @ DUP PERSIST-STATUS? 0= IF DROP PERSIST-S-FAULT THEN
    R> DROP ;

: _OBJS-WRITE-CHUNK  ( work -- status )
    >R
    R@ _OBJS-CHUNK-SPAN!
    R@ _OBJS-CALL-SOURCE ?DUP IF R> DROP EXIT THEN
    R@ _OBW.BUFFER R@ _OBW.PART-U @ CRC32C 0xFFFFFFFF AND
        R@ _OBW.INDEX @ 4 * R@ _OBW.TABLE-A @ + L!
    R@ _OBW.BUFFER R@ _OBW.PART-U @ SHA3-256-ADD
    R@ _OBW.BUFFER R@ _OBW.PART-U @
    R@ _OBW.BASE @ OBJS-HEADER-SIZE + R@ _OBW.LOGICAL @ +
    R@ _OBJS-WRITE-AT
    R> DROP ;

\ Write the work's text as a record at BASE of the open file and sync
\ it.  The text's SHA3-256 must be the digest the record names.
: _OBJS-WRITE-RECORD  ( work -- status )
    >R
    R@ _OBW.TEXT-U @ _OBJS-CHUNKS DUP R@ _OBW.CHUNKS !
    ?DUP IF
        4 * DUP R@ _OBW.TABLE-U !
        ALLOCATE IF DROP R> DROP PERSIST-S-CAPACITY EXIT THEN
        R@ _OBW.TABLE-A !
    THEN
    R@ _OBJS-HEADER!
    R@ _OBW.HEADER OBJS-HEADER-SIZE R@ _OBW.BASE @ R@ _OBJS-WRITE-AT
    ?DUP IF R> DROP EXIT THEN
    SHA3-256-BEGIN _OBJS-F-SHA3 R@ _OBJS-FLAG+
    0 R@ _OBW.INDEX !
    BEGIN R@ _OBW.INDEX @ R@ _OBW.CHUNKS @ < WHILE
        R@ _OBJS-WRITE-CHUNK ?DUP IF R> DROP EXIT THEN
        1 R@ _OBW.INDEX +!
    REPEAT
    R@ _OBJS-SHA3-END
    R@ _OBW.CHECK R@ _OBW.DIGEST OBJS-DIGEST-SIZE _OBJS-BYTES= 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _OBW.CHUNKS @ IF
        R@ _OBW.TABLE-A @ R@ _OBW.TABLE-U @
        R@ _OBW.BASE @ OBJS-HEADER-SIZE + R@ _OBW.TEXT-U @ +
        R@ _OBJS-WRITE-AT ?DUP IF R> DROP EXIT THEN
    THEN
    R@ _OBJS-TABLE-FREE
    OBJS-FAULT-TEXT-WRITTEN R@ _OBJS-FAULT ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-SYNC ?DUP IF R> DROP EXIT THEN
    OBJS-FAULT-TEXT-SYNCED R@ _OBJS-FAULT
    R> DROP ;

: _OBJS-LOC!  ( kind work -- )
    >R
    R@ _OBW.LOC @ OBJS-LOC-SIZE 0 FILL
    DUP R@ _OBW.LOC @ OBJS-LOC.KIND !
    OBJS-PACKED = IF
        R@ _OBW.SEQ @ R@ _OBW.LOC @ OBJS-LOC.SEQ !
        R@ _OBW.BASE @ R@ _OBW.LOC @ OBJS-LOC.OFFSET !
    THEN
    R@ _OBW.TEXT-U @ OBJS-RECORD-BYTES R@ _OBW.LOC @ OBJS-LOC.BYTES !
    R> DROP ;

\ Take a write's text length, digest, source and location buffer.
: _OBJS-TAKE-TEXT  ( text-u digest source-xt context loc work -- status )
    >R
    DUP OBJS-LOC-SIZE MSPAN-NONWRAPPING? 0= OVER 0= OR
    4 PICK DUP 0= SWAP OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= OR OR
    5 PICK 0< OR
    3 PICK 0= OR IF _OBJS-DROP5 R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _OBW.LOC ! R@ _OBW.CONTEXT ! R@ _OBW.XT !
    R@ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R> _OBW.TEXT-U ! PERSIST-S-OK ;

\ Open the record the work's LOC names and check its header against the
\ work's DIGEST and TEXT-U.
: _OBJS-LOC-OPEN  ( work -- status )
    >R
    R@ _OBW.LOC @ OBJS-LOC.BYTES @
    R@ _OBW.TEXT-U @ OBJS-RECORD-BYTES <> IF R> DROP PERSIST-S-CORRUPT EXIT THEN
    R@ _OBW.LOC @ OBJS-LOC.KIND @ OBJS-LOOSE = IF
        R@ _OBW.DIGEST R@ _OBJS-DIGEST-NAME!
        OBJS-FOLDER-OBJECTS R@ _OBJS-PATH!
        0 R@ _OBW.BASE !
    ELSE
        R@ _OBW.LOC @ OBJS-LOC.SEQ @ R@ _OBJS-PACK-NAME!
        OBJS-FOLDER-PACKS R@ _OBJS-PATH!
        R@ _OBW.LOC @ OBJS-LOC.OFFSET @ R@ _OBW.BASE !
    THEN
    VFS-FF-READ R@ _OBJS-OPEN ?DUP IF _OBJS-MISSING>CORRUPT R> DROP EXIT THEN
    R> _OBJS-HEADER-READ ;

\ ---------------------------------------------------------------------
\ Folders
\ ---------------------------------------------------------------------

: _OBJS-PREPARE-BODY  ( work -- status )
    >R
    R@ _OBW.STORE @ OBJS-LOOSE-USED? IF
        OBJS-FOLDER-OBJECTS R@ _OBJS-MKDIR ?DUP IF R> DROP EXIT THEN
    THEN
    R@ _OBW.STORE @ OBJS-PACKS-USED? IF
        OBJS-FOLDER-PACKS R@ _OBJS-MKDIR ?DUP IF R> DROP EXIT THEN
    THEN
    R> _OBJS-BARRIER ;

\ Make the folders the store's policy uses.
: OBJS-PREPARE  ( store work -- status )
    ['] _OBJS-PREPARE-BODY _OBJS-OPERATE ;

\ Classify A U, a child of FOLDER of TYPE, into ENTRY.
: _OBJS-SEQ-ENTRY  ( a u prefix-a prefix-u kind entry -- matched? )
    >R >R
    _OBJS-PREFIX? 0= IF 2DROP R> R> 2DROP 0 EXIT THEN
    _OBJS-HEX>SEQ 0= IF DROP R> R> 2DROP 0 EXIT THEN
    R> R@ OBJS-ENTRY.KIND !
    R> OBJS-ENTRY.SEQ ! -1 ;

: _OBJS-CLASSIFY  ( a u type folder entry -- )
    >R
    R@ OBJS-ENTRY-SIZE 0 FILL
    OBJS-E-FOREIGN R@ OBJS-ENTRY.KIND !
    SWAP VFS-T-FILE <> IF DROP 2DROP R> DROP EXIT THEN
    >R
    2DUP S" tmp-" OBJS-E-TMP 2R@ DROP _OBJS-SEQ-ENTRY IF
        2DROP R> DROP R> DROP EXIT
    THEN
    R@ OBJS-FOLDER-PACKS = IF
        2DUP S" pack-" OBJS-E-PACK 2R@ DROP _OBJS-SEQ-ENTRY IF
            2DROP R> DROP R> DROP EXIT
        THEN
    ELSE
        2DUP 2R@ DROP OBJS-ENTRY.DIGEST OBJS-NAME>DIGEST IF
            OBJS-E-LOOSE 2R@ DROP OBJS-ENTRY.KIND !
            2DROP R> DROP R> DROP EXIT
        THEN
        2R@ DROP OBJS-ENTRY.DIGEST OBJS-DIGEST-SIZE 0 FILL
    THEN
    2DROP R> DROP R> DROP ;

: _OBJS-LIST-BODY  ( work -- status )
    >R
    0 R@ _OBW.COUNT !
    R@ _OBW.FOLDER @ R@ _OBW.STORE @ _OBJS-FOLDER$
    R@ _OBW.STORE @ OBJS-VFS@ VFS-RESOLVE?
    ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF PERSIST-S-OK ELSE PERSIST-S-IO THEN
        R> DROP EXIT
    THEN
    DUP IN.TYPE @ VFS-T-DIR <> IF DROP R> DROP PERSIST-S-CORRUPT EXIT THEN
    DUP R@ _OBW.STORE @ OBJS-VFS@ _VFS-ENSURE-CHILDREN?
    ?DUP IF NIP _OBJS-IOR>STATUS R> DROP EXIT THEN
    IN.CHILD @
    R@ _OBW.OFFSET @
    BEGIN DUP 0> 2 PICK 0<> AND WHILE
        1- SWAP IN.SIBLING @ SWAP
    REPEAT
    DROP
    BEGIN DUP 0<> R@ _OBW.COUNT @ R@ _OBW.CAPACITY @ < AND WHILE
        DUP IN.NAME @ _VFS-STR-GET
        2 PICK IN.TYPE @ R@ _OBW.FOLDER @
        R@ _OBW.ENTRIES @ R@ _OBW.COUNT @ OBJS-ENTRY-SIZE * +
        _OBJS-CLASSIFY
        1 R@ _OBW.COUNT +!
        IN.SIBLING @
    REPEAT
    DROP
    R> DROP PERSIST-S-OK ;

: _OBJS-LIST-TX  ( work -- status )
    ['] _OBJS-LIST-BODY VFS-TRANSACTION ;

\ Fill ENTRIES with at most CAPACITY entries of FOLDER, from the
\ POSITION-th on.  COUNT below CAPACITY means the listing has ended; a
\ folder that does not exist lists nothing.  A sweep that removes some
\ of a batch's entries takes its next batch from POSITION + COUNT less
\ the entries it removed.
: OBJS-LIST  ( folder position entries capacity store work -- count status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP6 0 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP 1 < 2 PICK 0= OR
    3 PICK 0< OR
    4 PICK OBJS-FOLDER-OBJECTS OBJS-FOLDER-PACKS 1+ WITHIN 0= OR IF
        _OBJS-DROP4 2R> 2DROP 0 PERSIST-S-INVALID EXIT
    THEN
    2DUP OBJS-ENTRY-SIZE * MSPAN-NONWRAPPING? 0= IF
        _OBJS-DROP4 2R> 2DROP 0 PERSIST-S-INVALID EXIT
    THEN
    R@ _OBW.CAPACITY ! R@ _OBW.ENTRIES !
    R@ _OBW.OFFSET ! R@ _OBW.FOLDER !
    2R@ ['] _OBJS-LIST-TX _OBJS-OPERATE
    R> _OBW.COUNT @ SWAP R> DROP ;

\ ---------------------------------------------------------------------
\ Writes
\ ---------------------------------------------------------------------

\ Give the temporary file its digest name, replacing a file the name
\ may already hold, which holds the same text.
: _OBJS-RENAME  ( work -- status )
    >R
    R@ _OBJS-PATH$ R@ _OBW.STORE @ OBJS-VFS@ VFS-RESOLVE?
    ?DUP IF NIP _OBJS-IOR>STATUS R> DROP EXIT THEN
    R@ _OBW.DIGEST R@ _OBJS-DIGEST-NAME!
    R@ _OBJS-NAME$ ROT DUP IN.PARENT @ 0
    R@ _OBW.STORE @ OBJS-VFS@ VFS-RENAME-AT
    _OBJS-IOR>STATUS R> DROP ;

: _OBJS-PUT-LOOSE-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-TMP-NAME!
    OBJS-FOLDER-OBJECTS R@ _OBJS-PATH!
    OBJS-FOLDER-OBJECTS R@ _OBJS-CREATE ?DUP IF R> DROP EXIT THEN
    _OBJS-F-TMP R@ _OBJS-FLAG+
    VFS-FF-READ VFS-FF-WRITE OR R@ _OBJS-OPEN ?DUP IF R> DROP EXIT THEN
    0 R@ _OBW.BASE !
    R@ _OBJS-WRITE-RECORD ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-CLOSE ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-RENAME ?DUP IF R> DROP EXIT THEN
    _OBJS-F-TMP R@ _OBJS-FLAG-
    OBJS-FAULT-RENAMED R@ _OBJS-FAULT ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-BARRIER ?DUP IF R> DROP EXIT THEN
    OBJS-LOOSE R@ _OBJS-LOC!
    R> DROP PERSIST-S-OK ;

\ Write a text to a file of its own, named by DIGEST, through the
\ temporary name tmp-<TMP-SEQ>, and describe it in LOC.  The text's
\ SHA3-256 must be DIGEST.
: OBJS-PUT-LOOSE
  ( text-u digest source-xt context tmp-seq loc store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP8 PERSIST-S-INVALID EXIT THEN
    2>R
    SWAP R@ _OBW.SEQ !
    R@ _OBJS-TAKE-TEXT ?DUP IF 2R> 2DROP EXIT THEN
    2R> ['] _OBJS-PUT-LOOSE-BODY _OBJS-OPERATE ;

: _OBJS-PUT-PACKED-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R@ _OBJS-PATH!
    VFS-FF-READ VFS-FF-WRITE OR R@ _OBJS-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-FILE-SIZE ?DUP IF NIP R> DROP EXIT THEN
    DUP R@ _OBW.SIZE-BEFORE !
    R@ _OBW.OFFSET @ < IF R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _OBW.STORE @ OBJS-SPARSE? 0= IF
        R@ _OBW.OFFSET @ R@ _OBW.TEXT-U @ OBJS-RECORD-BYTES +
        R@ _OBW.SIZE-BEFORE @ > IF R> DROP PERSIST-S-CAPACITY EXIT THEN
    THEN
    R@ _OBW.OFFSET @ R@ _OBW.BASE !
    _OBJS-F-GROWN R@ _OBJS-FLAG+
    R@ _OBJS-WRITE-RECORD ?DUP IF R> DROP EXIT THEN
    _OBJS-F-GROWN R@ _OBJS-FLAG-
    OBJS-PACKED R@ _OBJS-LOC!
    R> DROP PERSIST-S-OK ;

\ Write a text as a record at OFFSET of pack SEQ and describe it in LOC.
\ OFFSET is at most the pack's size; on a volume without sparse files
\ the record must end inside it.
: OBJS-PUT-PACKED
  ( text-u digest source-xt context seq offset loc store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP9 PERSIST-S-INVALID EXIT THEN
    2>R
    OVER 0< IF _OBJS-DROP7 2R> 2DROP PERSIST-S-INVALID EXIT THEN
    ROT R@ _OBW.SEQ !
    SWAP R@ _OBW.OFFSET !
    R@ _OBJS-TAKE-TEXT ?DUP IF 2R> 2DROP EXIT THEN
    2R> ['] _OBJS-PUT-PACKED-BODY _OBJS-OPERATE ;

\ Claim the new pack's REQUEST-U bytes.
: _OBJS-PACK-CLAIM  ( work -- status )
    >R
    R@ _OBW.REQUEST-U @ 0= IF R> DROP PERSIST-S-OK EXIT THEN
    R@ _OBW.STORE @ OBJS-SPARSE? 0= IF
        R@ _OBW.REQUEST-U @ R@ _OBW.FD @ VFS-TRUNCATE _OBJS-IOR>STATUS
        R> DROP EXIT
    THEN
    R@ _OBW.BUFFER OBJS-CHUNK-SIZE 0 FILL
    0 R@ _OBW.LOGICAL !
    BEGIN R@ _OBW.LOGICAL @ R@ _OBW.REQUEST-U @ < WHILE
        R@ _OBW.REQUEST-U @ R@ _OBW.LOGICAL @ - OBJS-CHUNK-SIZE MIN
            R@ _OBW.PART-U !
        R@ _OBW.BUFFER R@ _OBW.PART-U @ R@ _OBW.LOGICAL @ R@ _OBJS-WRITE-AT
        ?DUP IF R> DROP EXIT THEN
        R@ _OBW.PART-U @ R@ _OBW.LOGICAL +!
    REPEAT
    R> DROP PERSIST-S-OK ;

: _OBJS-PACK-CREATE-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R@ _OBJS-PATH!
    OBJS-FOLDER-PACKS R@ _OBJS-CREATE ?DUP IF R> DROP EXIT THEN
    _OBJS-F-PACK R@ _OBJS-FLAG+
    VFS-FF-READ VFS-FF-WRITE OR R@ _OBJS-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-PACK-CLAIM ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-SYNC ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-CLOSE ?DUP IF R> DROP EXIT THEN
    OBJS-FAULT-PACK-CREATED R@ _OBJS-FAULT ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-BARRIER ?DUP IF R> DROP EXIT THEN
    _OBJS-F-PACK R@ _OBJS-FLAG-
    R> DROP PERSIST-S-OK ;

\ Create pack SEQ with SIZE bytes claimed, replacing a file the name may
\ already hold: a sequence number the caller has not committed names no
\ pack its index holds.
: OBJS-PACK-CREATE  ( seq size store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP4 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP 0< IF 2DROP 2R> 2DROP PERSIST-S-INVALID EXIT THEN
    R@ _OBW.REQUEST-U ! R@ _OBW.SEQ !
    2R> ['] _OBJS-PACK-CREATE-BODY _OBJS-OPERATE ;

\ ---------------------------------------------------------------------
\ Copies
\ ---------------------------------------------------------------------

\ The source a copy writes from: chunks of the record SOURCE-WORK holds
\ open, each checked against its CRC as it is read.
: _OBJS-COPY-SOURCE  ( logical destination-a exact-u source-work -- actual-u status )
    >R
    ROT OBJS-CHUNK-SIZE /MOD SWAP IF
        2DROP DROP 0 PERSIST-S-INVALID R> DROP EXIT
    THEN
    R@ _OBW.INDEX !
    OVER R@ _OBJS-READ-CHUNK-INTO ?DUP IF NIP NIP 0 SWAP R> DROP EXIT THEN
    R@ _OBW.PART-U @ <> IF DROP 0 PERSIST-S-CORRUPT R> DROP EXIT THEN
    DROP R@ _OBW.PART-U @ PERSIST-S-OK R> DROP ;

: _OBJS-COPY-BODY  ( work -- status )
    >R
    R@ _OBW.COPY-WORK @ _OBJS-LOC-OPEN ?DUP IF R> DROP EXIT THEN
    R> _OBJS-PUT-PACKED-BODY ;

\ Copy the text FROM-LOC holds into pack SEQ at OFFSET, describing the
\ copy in LOC.  SOURCE-WORK is a second workspace, which holds the source
\ record open while WORK writes the copy.
: OBJS-COPY
  ( from-loc digest text-u seq offset loc store work source-work -- status )
    DUP OBJS-WORK-VALID? 0= IF _OBJS-DROP9 PERSIST-S-INVALID EXIT THEN
    DUP _OBW.BUSY @ IF _OBJS-DROP9 PERSIST-S-INVALID EXIT THEN
    2DUP OBJS-WORK-SIZE ROT OBJS-WORK-SIZE MSPAN-OVERLAP? IF
        _OBJS-DROP9 PERSIST-S-INVALID EXIT
    THEN
    >R
    2DUP _OBJS-READY? 0= IF _OBJS-DROP8 R> DROP PERSIST-S-INVALID EXIT THEN
    R> OVER _OBW.COPY-WORK !
    2>R
    ( from-loc digest text-u seq offset loc )
    DUP OBJS-LOC-SIZE MSPAN-NONWRAPPING? 0= OVER 0= OR
    2 PICK 0< OR 3 PICK 0< OR
    5 PICK DUP 0= SWAP OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= OR OR
    6 PICK OBJS-LOC-VALID? 0= OR IF
        _OBJS-DROP6 0 R@ _OBW.COPY-WORK ! 2R> 2DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _OBW.LOC ! R@ _OBW.OFFSET ! R@ _OBW.SEQ !
    DUP R@ _OBW.TEXT-U ! R@ _OBW.COPY-WORK @ _OBW.TEXT-U !
    DUP R@ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R@ _OBW.COPY-WORK @ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R@ _OBW.COPY-WORK @ _OBW.LOC !
    ['] _OBJS-COPY-SOURCE R@ _OBW.XT !
    R@ _OBW.COPY-WORK @ R@ _OBW.CONTEXT !
    2R@ DROP R@ _OBW.COPY-WORK @ _OBJS-BEGIN ?DUP IF
        0 R@ _OBW.COPY-WORK ! 2R> 2DROP EXIT
    THEN
    2R> ['] _OBJS-COPY-BODY _OBJS-OPERATE ;

\ ---------------------------------------------------------------------
\ Reads
\ ---------------------------------------------------------------------

: _OBJS-RANGE-BODY  ( work -- status )
    >R
    R@ _OBJS-LOC-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBW.OFFSET @ OBJS-CHUNK-SIZE / R@ _OBW.INDEX !
    BEGIN
        R@ _OBW.REQUEST-U @ 0>
        R@ _OBW.INDEX @ OBJS-CHUNK-SIZE *
            R@ _OBW.OFFSET @ R@ _OBW.REQUEST-U @ + < AND
    WHILE
        R@ _OBW.BUFFER R@ _OBJS-READ-CHUNK-INTO ?DUP IF R> DROP EXIT THEN
        R@ _OBW.OFFSET @ R@ _OBW.LOGICAL @ MAX
        R@ _OBW.OFFSET @ R@ _OBW.REQUEST-U @ +
            R@ _OBW.LOGICAL @ R@ _OBW.PART-U @ + MIN
        OVER -
        OVER R@ _OBW.LOGICAL @ - R@ _OBW.BUFFER + SWAP
        R@ _OBJS-CALL-SINK ?DUP IF R> DROP EXIT THEN
        1 R@ _OBW.INDEX +!
    REPEAT
    R> DROP PERSIST-S-OK ;

: _OBJS-RANGE-ARGS?  ( loc digest text-u offset u xt context -- same.. flag )
    1 PICK 0<>
    3 PICK 0>= AND
    4 PICK 0>= AND
    5 PICK 0>= AND
    4 PICK 4 PICK + 6 PICK <= AND
    6 PICK DUP 0<> SWAP OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? AND AND
    7 PICK OBJS-LOC-VALID? AND ;

\ Deliver bytes OFFSET to OFFSET+U of the text LOC holds, whose length
\ and digest the caller's index records, to SINK in checked chunks.
: OBJS-READ-RANGE
  ( loc digest text-u offset u sink-xt context store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP9 PERSIST-S-INVALID EXIT THEN
    2>R
    _OBJS-RANGE-ARGS? 0= IF _OBJS-DROP7 2R> 2DROP PERSIST-S-INVALID EXIT THEN
    R@ _OBW.CONTEXT ! R@ _OBW.XT !
    R@ _OBW.REQUEST-U ! R@ _OBW.OFFSET !
    R@ _OBW.TEXT-U !
    R@ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R@ _OBW.LOC !
    2R> ['] _OBJS-RANGE-BODY _OBJS-OPERATE ;

: _OBJS-VERIFY-BODY  ( work -- status )
    >R
    R@ _OBJS-LOC-OPEN ?DUP IF R> DROP EXIT THEN
    SHA3-256-BEGIN _OBJS-F-SHA3 R@ _OBJS-FLAG+
    0 R@ _OBW.INDEX !
    BEGIN R@ _OBW.INDEX @ R@ _OBW.CHUNKS @ < WHILE
        R@ _OBW.BUFFER R@ _OBJS-READ-CHUNK-INTO ?DUP IF R> DROP EXIT THEN
        R@ _OBW.BUFFER R@ _OBW.PART-U @ SHA3-256-ADD
        1 R@ _OBW.INDEX +!
    REPEAT
    R@ _OBJS-SHA3-END
    R@ _OBW.CHECK R@ _OBW.DIGEST OBJS-DIGEST-SIZE _OBJS-BYTES=
    IF PERSIST-S-OK ELSE PERSIST-S-CORRUPT THEN
    R> DROP ;

\ Read the whole text LOC holds and check its SHA3-256 against DIGEST.
: OBJS-VERIFY  ( loc digest text-u store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP5 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP 0< 2 PICK DUP 0= SWAP OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= OR OR
    3 PICK OBJS-LOC-VALID? 0= OR IF _OBJS-DROP3 2R> 2DROP PERSIST-S-INVALID EXIT THEN
    R@ _OBW.TEXT-U !
    R@ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R@ _OBW.LOC !
    2R> ['] _OBJS-VERIFY-BODY _OBJS-OPERATE ;

: _OBJS-PACK-BYTES-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R@ _OBJS-PATH!
    VFS-FF-READ R@ _OBJS-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-FILE-SIZE ?DUP IF NIP R> DROP EXIT THEN
    R@ _OBW.COUNT !
    R> DROP PERSIST-S-OK ;

\ The size of pack SEQ's file.
: OBJS-PACK-BYTES  ( seq store work -- bytes status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP3 0 PERSIST-S-INVALID EXIT THEN
    ROT OVER _OBW.SEQ !
    DUP >R ['] _OBJS-PACK-BYTES-BODY _OBJS-OPERATE
    R> _OBW.COUNT @ SWAP ;

\ The header of the record at OFFSET in pack SEQ, checked by its own CRC;
\ the text is not read.
: _OBJS-PACK-RECORD-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R@ _OBJS-PATH!
    VFS-FF-READ R@ _OBJS-OPEN ?DUP IF _OBJS-MISSING>CORRUPT R> DROP EXIT THEN
    R@ _OBW.HEADER OBJS-HEADER-SIZE R@ _OBW.OFFSET @ R@ _OBJS-READ-AT
    ?DUP IF R> DROP EXIT THEN
    R@ _OBW.HEADER @ _OBJS-MAGIC <> IF R> DROP PERSIST-S-CORRUPT EXIT THEN
    R@ _OBW.HEADER 56 CRC32C R@ _OBW.HEADER 56 + @ <> IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _OBW.HEADER 8 + @ DUP 0< IF DROP R> DROP PERSIST-S-CORRUPT EXIT THEN
    DUP _OBJS-CHUNKS R@ _OBW.HEADER 48 + @ <> IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _OBW.TEXT-U !
    R@ _OBW.HEADER 16 + R@ _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    R> DROP PERSIST-S-OK ;

\ The record at OFFSET in pack SEQ: its digest into DIGEST, its text's
\ length and the record's length.  A caller that walks a pack from offset
\ zero by record lengths up to the pack's committed length visits each of
\ its records.
: OBJS-PACK-RECORD@  ( seq offset digest store work -- text-u record-u status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP5 0 0 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP 0= OVER OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= OR
    2 PICK 0< OR 3 PICK 0< OR IF
        _OBJS-DROP3 2R> 2DROP 0 0 PERSIST-S-INVALID EXIT
    THEN
    ROT R@ _OBW.SEQ ! SWAP R@ _OBW.OFFSET !
    2R> DUP >R ['] _OBJS-PACK-RECORD-BODY _OBJS-OPERATE
    ?DUP IF NIP 0 0 ROT R> DROP EXIT THEN
    R@ _OBW.DIGEST SWAP OBJS-DIGEST-SIZE MOVE
    R@ _OBW.TEXT-U @ DUP OBJS-RECORD-BYTES PERSIST-S-OK R> DROP ;

\ ---------------------------------------------------------------------
\ Files whole, for inspection and export
\ ---------------------------------------------------------------------

\ The names of a loose text's file and of a pack's, built in WORK.
: OBJS-LOOSE-NAME$  ( digest work -- a u )
    DUP >R _OBJS-DIGEST-NAME! R> _OBJS-NAME$ ;

: OBJS-PACK-NAME$  ( seq work -- a u )
    DUP >R _OBJS-PACK-NAME! R> _OBJS-NAME$ ;

\ Name in WORK the file of a loose text, KIND OBJS-LOOSE and ID its
\ digest, or of a pack, KIND OBJS-PACKED and ID its sequence number;
\ false for any other KIND or ID.
: _OBJS-FILE-NAME!  ( kind id work -- flag )
    >R
    OVER OBJS-LOOSE = IF
        NIP
        DUP 0= IF DROP R> DROP 0 EXIT THEN
        DUP OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= IF
            DROP R> DROP 0 EXIT
        THEN
        R@ _OBJS-DIGEST-NAME!
        OBJS-FOLDER-OBJECTS R> _OBW.FOLDER ! -1 EXIT
    THEN
    SWAP OBJS-PACKED <> OVER 0< OR IF DROP R> DROP 0 EXIT THEN
    R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R> _OBW.FOLDER ! -1 ;

: _OBJS-FILE-OPEN  ( work -- status )
    DUP _OBW.FOLDER @ OVER _OBJS-PATH!
    VFS-FF-READ SWAP _OBJS-OPEN ;

: _OBJS-FILE-BYTES-BODY  ( work -- status )
    >R
    R@ _OBJS-FILE-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBJS-FILE-SIZE ?DUP IF NIP R> DROP EXIT THEN
    R@ _OBW.COUNT !
    R> DROP PERSIST-S-OK ;

\ The size of the file _OBJS-FILE-NAME! names.
: OBJS-FILE-BYTES  ( kind id store work -- bytes status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP4 0 PERSIST-S-INVALID EXIT THEN
    2>R R@ _OBJS-FILE-NAME! 0= IF
        2R> 2DROP 0 PERSIST-S-INVALID EXIT
    THEN
    2R> DUP >R ['] _OBJS-FILE-BYTES-BODY _OBJS-OPERATE
    R> _OBW.COUNT @ OVER IF DROP 0 THEN SWAP ;

: _OBJS-FILE-READ-BODY  ( work -- status )
    >R
    R@ _OBJS-FILE-OPEN ?DUP IF R> DROP EXIT THEN
    R@ _OBW.LOC @ R@ _OBW.REQUEST-U @ R@ _OBW.OFFSET @ R@ _OBJS-READ-AT
    R> DROP ;

\ Read U bytes at OFFSET of the file _OBJS-FILE-NAME! names into A, as
\ they lie in the file.
: OBJS-FILE-READ  ( kind id offset a u store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP7 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP 0< 3 PICK 0< OR IF
        _OBJS-DROP5 2R> 2DROP PERSIST-S-INVALID EXIT
    THEN
    2DUP MSPAN-NONWRAPPING? 0= IF
        _OBJS-DROP5 2R> 2DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _OBW.REQUEST-U ! R@ _OBW.LOC ! R@ _OBW.OFFSET !
    R@ _OBJS-FILE-NAME! 0= IF 2R> 2DROP PERSIST-S-INVALID EXIT THEN
    2R> ['] _OBJS-FILE-READ-BODY _OBJS-OPERATE ;

\ ---------------------------------------------------------------------
\ Removal
\ ---------------------------------------------------------------------
\ A file that is already gone counts as removed.

: _OBJS-REMOVE  ( work -- status )
    >R
    R@ _OBJS-PATH$ R@ _OBW.STORE @ OBJS-VFS@ VFS-RM
    DUP IF DUP VFS-IOR-REASON VFS-R-NOENT = IF DROP 0 THEN THEN
    _OBJS-IOR>STATUS ?DUP IF R> DROP EXIT THEN
    OBJS-FAULT-REMOVED R> _OBJS-FAULT ;

: _OBJS-UNLINK-LOOSE-BODY  ( work -- status )
    >R
    R@ _OBW.DIGEST R@ _OBJS-DIGEST-NAME!
    OBJS-FOLDER-OBJECTS R@ _OBJS-PATH!
    R> _OBJS-REMOVE ;

: _OBJS-UNLINK-PACK-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-PACK-NAME!
    OBJS-FOLDER-PACKS R@ _OBJS-PATH!
    R> _OBJS-REMOVE ;

: _OBJS-UNLINK-TMP-BODY  ( work -- status )
    >R
    R@ _OBW.SEQ @ R@ _OBJS-TMP-NAME!
    R@ _OBW.FOLDER @ R@ _OBJS-PATH!
    R> _OBJS-REMOVE ;

: OBJS-UNLINK-LOOSE  ( digest store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP3 PERSIST-S-INVALID EXIT THEN
    ROT DUP 0= OVER OBJS-DIGEST-SIZE MSPAN-NONWRAPPING? 0= OR IF
        _OBJS-DROP3 PERSIST-S-INVALID EXIT
    THEN
    OVER _OBW.DIGEST OBJS-DIGEST-SIZE MOVE
    ['] _OBJS-UNLINK-LOOSE-BODY _OBJS-OPERATE ;

: OBJS-UNLINK-PACK  ( seq store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP3 PERSIST-S-INVALID EXIT THEN
    ROT OVER _OBW.SEQ !
    ['] _OBJS-UNLINK-PACK-BODY _OBJS-OPERATE ;

: OBJS-UNLINK-TMP  ( seq folder store work -- status )
    2DUP _OBJS-READY? 0= IF _OBJS-DROP4 PERSIST-S-INVALID EXIT THEN
    2>R
    DUP OBJS-FOLDER-OBJECTS OBJS-FOLDER-PACKS 1+ WITHIN 0= IF
        2DROP 2R> 2DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _OBW.FOLDER ! R@ _OBW.SEQ !
    2R> ['] _OBJS-UNLINK-TMP-BODY _OBJS-OPERATE ;

\ Make the volume's completed changes durable.
: OBJS-BARRIER  ( store -- status )
    DUP OBJS-VALID? 0= IF DROP PERSIST-S-INVALID EXIT THEN
    OBJS-VFS@ VFS-BARRIER _OBJS-IOR>STATUS ;
