\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ A recording owns its packet and row index. An open file lends its audio
\ through a media source. A synchronous history export borrows the two
\ physical pieces of a wrapped ring until the file has been published.
REQUIRE packet-monitor.f
REQUIRE ../net/ax25-ui.f
REQUIRE ../signal/levels.f
REQUIRE ../media/vfs-source.f
REQUIRE ../utils/byte-buffer.f
REQUIRE ../math/sha256.f
PROVIDED akashic-radio-packet-clip

: _PC.DIR ( record -- a ) ;
: _PC.CLOCK ( record -- a ) CELL+ ;
: _PC.RATE ( record -- a ) 2 CELLS + ;
: _PC.FIRST ( record -- a ) 3 CELLS + ;
: _PC.END ( record -- a ) 4 CELLS + ;
: _PC.PORT ( record -- a ) 5 CELLS + ;
: _PC.SOURCE ( record -- a ) 6 CELLS + ;
: _PC.OBS ( record -- a ) 7 CELLS + ;
: _PC.SENDER ( record -- a ) 8 CELLS + ;
: _PC.DEST ( record -- a ) 9 CELLS + ;
: _PC.MANIFEST ( record -- a ) 10 CELLS + ;
: _PC.ROW ( record -- a ) 11 CELLS + ;
: _PC.OFFSET ( record -- a ) 12 CELLS + ;
: _PC.ZIP ( record -- a ) 13 CELLS + ;
: _PC.MON ( record -- a ) 14 CELLS + ;
: _PC.STAMP ( record -- a ) 15 CELLS + ;
: _PC.XT ( record -- a ) 16 CELLS + ;
: _PC.CONTEXT ( record -- a ) 17 CELLS + ;
: _PC.PARSE ( c -- a ) 18 CELLS + ;
: _PC.CRC ( c -- a ) 19 CELLS + ;
: _PC.VISITING ( c -- a ) 20 CELLS + ;
: _PC.ROWS ( c -- table ) 21 CELLS + ;
: _PC.METER ( c -- m ) _PC.ROWS RTAB-SIZE + ;
: _PC.FILE ( c -- source ) _PC.METER S16-METER-SIZE + ;
: _PC.TEXT ( c -- b ) _PC.FILE MEDSRC-VFS-SIZE + ;
: _PC.NAME ( c -- b ) _PC.TEXT BBUF-SIZE + ;
: _PC.UI ( c -- ui ) _PC.NAME BBUF-SIZE + ;
: _PC.DIGEST ( c -- a ) _PC.UI AX25-UI-SIZE + ;
: _PC.TMP ( c -- a ) _PC.DIGEST SHA256-LEN + ;
4096 CONSTANT _PC-CHUNK
: _PC.BUF ( c -- a ) _PC.TMP 96 + ;
: _PC.WAVE ( c -- reader ) _PC.BUF _PC-CHUNK + ;
: _PC.VIEW ( c -- source ) _PC.WAVE WAV-READER-SIZE + ;
0 _PC.VIEW MEDSRC-SPAN-SIZE + CONSTANT _PC-SIZE

: _PR.FIRST ( record -- a ) ;
: _PR.FRAMES ( record -- a ) CELL+ ;
: _PR.KIND ( record -- a ) 2 CELLS + ;
: _PR.A ( record -- a ) 3 CELLS + ;
: _PR.BYTES-A ( record -- a ) 4 CELLS + ;
: _PR.B ( record -- a ) 5 CELLS + ;
: _PR.MEMBER ( record -- a ) 6 CELLS + ;
: _PR.LENGTH ( record -- a ) 7 CELLS + ;
: _PR.CRC ( record -- a ) 8 CELLS + ;
: _PR.PCM ( record -- a ) 9 CELLS + ;
: _PR.BOUND ( record -- a ) 10 CELLS + ;
: _PR.SHA ( r -- a ) 11 CELLS + ;
0 _PR.SHA SHA256-LEN + CONSTANT _PR-SIZE

: _PC-BUSY? ( c -- flag ) DUP _PC.VISITING @ OVER _PC.MON @ OR SWAP _PC.ZIP @ OR ;
: PCLIP-RANGE ( c -- first end ) DUP _PC.FIRST @ SWAP _PC.END @ ;
: PCLIP-STREAM ( c -- direction clock rate port source )
    >R R@ _PC.DIR @ R@ _PC.CLOCK @ R@ _PC.RATE @ R@ _PC.PORT @ R> _PC.SOURCE @ ;
: PCLIP-OBSERVATION ( c -- obs|0 ) _PC.OBS @ ;
: _PC-COUNTED$ ( counted|0 -- a n ) ?DUP IF DUP CELL+ SWAP @ ELSE 0 0 THEN ;
: PCLIP-STATIONS ( c -- sender-a n destination-a n )
    DUP _PC.SENDER @ _PC-COUNTED$ ROT _PC.DEST @ _PC-COUNTED$ ;
: PCLIP-LEVELS ( c -- meter ) _PC.METER ;
: PCLIP-SPANS ( c -- n ) _PC.ROWS RTAB-COUNT@ ;
: _PC-NTH ( i c -- row ) _PC.ROWS _PR-SIZE RTAB-NTH ;
: PCLIP-SPAN ( i c -- first frames kind )
    2DUP PCLIP-SPANS U< 0= IF -24 THROW THEN
    _PC-NTH >R R@ _PR.FIRST @ R@ _PR.FRAMES @ R> _PR.KIND @ ;
: _PC-ROW+ ( c -- row )
    _PC.ROWS DUP _PR-SIZE RTAB-RESERVE IF -59 THROW THEN DUP RTAB-COUNT@ SWAP _PR-SIZE RTAB-INSERT ;
: _PC-NEW ( -- c ) _PC-SIZE ALLOCATE THROW DUP _PC-SIZE 0 FILL ;
: PCLIP-CLOSE ( c -- )
    ?DUP 0= IF EXIT THEN >R R@ _PC.FILE MEDSRC-RELEASE
    R@ _PC.ROWS _PR-SIZE RTAB-FREE R@ _PC.TEXT BBUF-FREE R@ _PC.NAME BBUF-FREE
    R@ _PC.PARSE @ ?DUP IF FREE THEN R@ _PC.OBS @ ?DUP IF FREE THEN R@ _PC.MANIFEST @ ?DUP IF FREE THEN
    R@ _PC.SENDER @ ?DUP IF FREE THEN R@ _PC.DEST @ ?DUP IF FREE THEN R> FREE ;

\ Store each optional station name as an owned counted UTF-8 string.
: _PC-STRING! ( a n field -- )
    >R DUP 0< OVER 0x7FFFFFFFFFFFFFF7 U> OR IF -24 THROW THEN
    DUP CELL+ ALLOCATE THROW DUP R@ ! OVER OVER ! CELL+ SWAP MOVE R> DROP ;
: _PC-ADDRESS! ( wire field c -- )
    >R >R 2R@ DROP _PC.TMP 6 AX25-ADDRESS@ THROW DROP
    ?DUP IF 45 2R@ DROP _PC.TMP 3 PICK + C! SWAP 1+ SWAP
        DUP 10 >= IF 49 2R@ DROP _PC.TMP 3 PICK + C! 10 - SWAP 1+ SWAP THEN
        48 + 2R@ DROP _PC.TMP 2 PICK + C! 1+ THEN
    R> R> _PC.TMP -ROT _PC-STRING! ;
: _PC-TAKE-OBS ( obs c -- )
    >R DUP 0 OBSERVATION-BYTES FRAME-RECORD? 0= IF -24 THROW THEN
    DUP FRAME.LENGTH @ OBSERVATION-BYTES DUP 0= IF -24 THROW THEN
    DUP ALLOCATE THROW DUP R@ _PC.OBS ! SWAP 2 PICK OBS.DIRECTION @ -ROT PACKET-OBSERVE THROW DROP
    R@ _PC.OBS @ DUP FRAME.DATA @ SWAP FRAME.LENGTH @ R@ _PC.UI AX25-UI-DECODE 0= IF
        R@ _PC.UI AX25.PATH @ DUP AX25-ADDRESS-SIZE + R@ _PC.SENDER R@ _PC-ADDRESS!
        R@ _PC.DEST R@ _PC-ADDRESS! THEN R> DROP ;
: _PC-CHECK-OBS ( c -- )
    >R R@ _PC.OBS @ ?DUP IF
        DUP OBS.DIRECTION @ R@ _PC.DIR @ <> OVER FRAME.PORT @ R@ _PC.PORT @ <> OR
        OVER FRAME.SOURCE @ R@ _PC.SOURCE @ <> OR IF -24 THROW THEN
        DUP FRAME.SAMPLED? @ 0<> R@ _PC.RATE @ 0<> <> IF -24 THROW THEN
        DUP FRAME.SAMPLED? @ IF FRAME.SAMPLE-CLOCK @ R@ _PC.CLOCK @ <> IF -24 THROW THEN
        ELSE DROP THEN THEN R> DROP ;

: _PC-ADD-SPAN ( addr frames kind first c -- )
    >R R@ PCLIP-SPANS ?DUP IF 1- R@ _PC-NTH DUP _PR.KIND @ 3 PICK = IF
        >R DROP SWAP DUP R@ _PR.FRAMES +! SWAP HISTORY-DATA = IF
            R@ _PR.B @ IF -24 THROW THEN OVER R@ _PR.B ! THEN 2DROP R> DROP R> DROP EXIT
        THEN DROP THEN
    R@ _PC-ROW+ >R R@ _PR.FIRST ! R@ _PR.KIND ! DUP R@ _PR.FRAMES !
    R@ _PR.KIND @ HISTORY-DATA = IF 2* R@ _PR.BYTES-A ! R@ _PR.A ! ELSE 2DROP THEN
    R> DROP R> DROP ;
: _PC-INDEX-HISTORY ( history c -- )
    >R R@ _PC.FIRST @ BEGIN DUP R@ _PC.END @ U< WHILE
        DUP R@ _PC.END @ OVER - DUP 0< IF DROP 0x7FFFFFFFFFFFFFFF THEN
        R@ _PC.CLOCK @ 4 PICK HISTORY-SPAN DUP 0< IF THROW THEN
        OVER 0= IF -24 THROW THEN OVER >R 3 PICK 2R@ DROP _PC-ADD-SPAN R> +
    REPEAT 2DROP R> DROP ;
: _PC-SELECT ( first end clock direction obs|0 monitor c -- )
    >R DUP PMON-RATE@ R@ _PC.RATE ! DUP PMON-ORIGIN@ R@ _PC.SOURCE ! R@ _PC.PORT !
    2 PICK 2 U< 0= IF -24 THROW THEN 2 PICK IF PMON-TX-HISTORY ELSE PMON-RX-HISTORY THEN
    SWAP ?DUP IF R@ _PC-TAKE-OBS THEN SWAP R@ _PC.DIR ! SWAP R@ _PC.CLOCK !
    SWAP R@ _PC.END ! SWAP R@ _PC.FIRST !
    R@ PCLIP-RANGE U> IF -24 THROW THEN R@ _PC-CHECK-OBS R> _PC-INDEX-HISTORY ;
: _PC-PACKET-ONLY ( obs c -- )
    >R DUP 0 OBSERVATION-BYTES FRAME-RECORD? 0= IF -24 THROW THEN
    DUP FRAME.SAMPLED? @ IF -24 THROW THEN DUP OBS.DIRECTION @ R@ _PC.DIR !
    DUP FRAME.PORT @ R@ _PC.PORT ! DUP FRAME.SOURCE @ R@ _PC.SOURCE ! R> _PC-TAKE-OBS ;

\ Return a borrowed chunk of PCM at a byte offset within a validated data
\ row. The disk reader uses the clip's I/O window; the live ring lends bytes.
: _PC-PCM ( offset limit row c -- a n )
    >R >R OVER R@ _PR.FRAMES @ 2* SWAP - MIN
    2R@ DROP _PC.FILE MEDSRC-VALID? IF
        _PC-CHUNK MIN DUP 2R@ DROP _PC.BUF SWAP 3 PICK R@ _PR.PCM @ +
        2R@ DROP _PC.FILE MEDSRC-READ? THROW NIP 2R@ DROP _PC.BUF SWAP
    ELSE OVER R@ _PR.BYTES-A @ U< IF
        OVER R@ _PR.BYTES-A @ SWAP - MIN SWAP R@ _PR.A @ + SWAP
    ELSE SWAP R@ _PR.BYTES-A @ - R@ _PR.B @ + SWAP THEN THEN R> DROP R> DROP ;

: _PC-KIND$ ( kind -- a n )
    CASE HISTORY-DATA OF S" data" ENDOF HISTORY-GAP OF S" gap" ENDOF
        HISTORY-EXPIRED OF S" expired" ENDOF HISTORY-PENDING OF S" pending" ENDOF
        HISTORY-OTHER-CLOCK OF S" other-clock" ENDOF -24 THROW ENDCASE ;
