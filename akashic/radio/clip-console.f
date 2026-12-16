\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Inspect a verified archive at the KDOS console, or publish any of its
\ measured spans as a WAV. The clip continues to own the open input file.
REQUIRE clip-file.f
REQUIRE ../numeric/decimal.f
PROVIDED akashic-radio-clip-console

\ Build one line at a time in clip-owned scratch. FD zero is the KDOS
\ console. Files and the console receive the same text and measured values.
: _PCC-ADD ( text n c -- ) _PC.TEXT BBUF-APPEND ;
: _PCC-U ( u c -- ) _PC.TEXT >R R@ BBUF-UDEC 32 R> BBUF-BYTE ;
: _PCC-LINE ( fd c -- )
    _PC.TEXT >R 10 R@ BBUF-BYTE R@ BBUF$ ROT ?DUP IF VFS-WRITE-EXACT THROW ELSE TYPE THEN 0 R> RTAB.COUNT ! ;
: _PCC-NAME ( field c -- )
    >R @ ?DUP IF DUP CELL+ SWAP @ ELSE S" ?" THEN R> _PCC-ADD ;
: _PCC-DECIMAL ( fp32 work c -- )
    >R >R NUM-FP32 3 2R@ DROP _PC.TMP 96 R> NDEC-FIXED THROW R@ _PC.TMP SWAP R> _PCC-ADD ;
: _PCC-AVERAGES ( c work -- )
    >R R@ NWS-SIZE + 63 + -64 AND NDEC-WS-BYTES R@ NWS-INIT THROW
    S" Mean " 2 PICK _PCC-ADD DUP _PC.METER S16-METER-MEAN R@ 2 PICK _PCC-DECIMAL
    S"   RMS " 2 PICK _PCC-ADD DUP _PC.METER S16-METER-RMS R> ROT _PCC-DECIMAL ;
: _PCC-PACKET ( fd c -- )
    >R R@ _PC.DIR @ IF S" TX " ELSE S" RX " THEN R@ _PCC-ADD
    R@ _PC.OBS @ ?DUP 0= IF R> _PCC-LINE EXIT THEN
    R@ _PC.SENDER R@ _PCC-NAME S"   > " R@ _PCC-ADD R@ _PC.DEST R@ _PCC-NAME OVER R@ _PCC-LINE
    S" Frame " R@ _PCC-ADD DUP FRAME.DATA @ OVER FRAME.LENGTH @ DUP 2* R@ _PC.TEXT BBUF-SPACE FMT->HEX DROP
    OVER R@ _PCC-LINE S" Observation time (ns) " R@ _PCC-ADD DUP FRAME.ARRIVAL-NS @ R@ _PCC-U OVER R@ _PCC-LINE
    DUP FRAME.SAMPLED? @ IF R@ _PC.DIR @ IF S" Last generated sample " ELSE S" Frame completed at sample " THEN
        R@ _PCC-ADD FRAME.SAMPLE-INDEX @ R@ _PCC-U ELSE DROP S" External modem supplied frame timing only" R@ _PCC-ADD THEN
    R> _PCC-LINE ;
: _PCC-REPORT ( fd c -- )
    >R 0 R@ _PC.TEXT RTAB.COUNT ! DUP R@ _PCC-PACKET
    S" Port " R@ _PCC-ADD R@ _PC.PORT @ R@ _PCC-U S" source " R@ _PCC-ADD R@ _PC.SOURCE @ R@ _PCC-U DUP R@ _PCC-LINE
    R@ _PC.RATE @ IF S" Clock " R@ _PCC-ADD R@ _PC.CLOCK @ R@ _PCC-U R@ _PC.RATE @ R@ _PCC-U
        S" Hz, samples " R@ _PCC-ADD R@ PCLIP-RANGE SWAP R@ _PCC-U S" to " R@ _PCC-ADD R@ _PCC-U DUP R@ _PCC-LINE THEN
    0 BEGIN DUP R@ PCLIP-SPANS U< WHILE
        DUP R@ PCLIP-SPAN _PC-KIND$ R@ _PCC-ADD 32 R@ _PC.TEXT BBUF-BYTE
        OVER R@ _PCC-U S" to " R@ _PCC-ADD + R@ _PCC-U OVER R@ _PCC-LINE 1+ REPEAT DROP
    S" Observed samples " R@ _PCC-ADD R@ _PC.METER S16.COUNT @ R@ _PCC-U S" peak " R@ _PCC-ADD
    R@ _PC.METER S16.PEAK @ R@ _PCC-U S" full-scale samples " R@ _PCC-ADD R@ _PC.METER S16.RAILS @ R@ _PCC-U DUP R@ _PCC-LINE
    NWS-SIZE 63 + NDEC-WS-BYTES + ALLOCATE THROW DUP R@ SWAP ['] _PCC-AVERAGES CATCH DUP IF >R 2DROP R> THEN
    SWAP FREE THROW R> _PCC-LINE ;
: PCLIP-INSPECT ( c -- ) DUP _PC-BUSY? IF -29 THROW THEN 0 SWAP _PCC-REPORT ;
: _PCC-FILE ( fd c -- ior ) ['] _PCC-REPORT CATCH DUP IF >R 2DROP R> THEN ;
: PCLIP-SAVE-REPORT ( path n vfs c -- ior )
    DUP _PC-BUSY? IF 2DROP 2DROP -29 EXIT THEN ['] _PCC-FILE SWAP VFS-PUBLISH-NEW ;
: _PCC-WAVE ( fd c -- )
    >R R@ _PC.ROW @ _PR.FRAMES @ R@ _PC.RATE @ 1 R@ _PC.TMP WAV16-HEADER-SIZE WAV16-HEADER!
    R@ _PC.TMP WAV16-HEADER-SIZE 2 PICK VFS-WRITE-EXACT THROW 0
    BEGIN DUP R@ _PC.ROW @ _PR.FRAMES @ 2* U< WHILE DUP _PC-CHUNK R@ _PC.ROW @ R@ _PC-PCM
        DUP >R 3 PICK VFS-WRITE-EXACT THROW R> + REPEAT 2DROP R> DROP ;
: _PCC-OUT ( fd c -- ior ) ['] _PCC-WAVE CATCH DUP IF >R 2DROP R> THEN ;
: PCLIP-EXPORT-WAV ( path n vfs row-index c -- ior )
    DUP _PC-BUSY? IF DROP 2DROP 2DROP -29 EXIT THEN
    2DUP PCLIP-SPANS U< 0= IF DROP 2DROP 2DROP -24 EXIT THEN
    >R R@ _PC-NTH DUP _PR.KIND @ HISTORY-DATA <> IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _PC.ROW ! ['] _PCC-OUT R> VFS-PUBLISH-NEW ;

\ A cursor is a row index. Each step publishes one WAV, or the final
\ text report. Retrying a failed step keeps all earlier publications.
: _PE.DIR ( e -- a ) ;
: _PE.LEN ( e -- a ) CELL+ ;
: _PE.VFS ( e -- a ) 2 CELLS + ;
: _PE.INDEX ( e -- a ) 3 CELLS + ;
: _PE.CLIP ( e -- a ) 4 CELLS + ;
: _PE.PATH ( e -- b ) 5 CELLS + ;
0 _PE.PATH BBUF-SIZE + CONSTANT _PE-SIZE

: _PE-PATH ( name n e -- a n )
    >R R@ _PE.DIR @ R@ _PE.LEN @ R@ _PE.PATH BBUF-APPEND
    R@ _PE.PATH BBUF$ + 1- C@ 47 <> IF 47 R@ _PE.PATH BBUF-BYTE THEN
    R@ _PE.PATH BBUF-APPEND R> _PE.PATH BBUF$ ;
: _PE-STEP ( dir n vfs index c e -- next done? )
    >R DUP _PC-BUSY? IF -29 THROW THEN DUP R@ _PE.CLIP ! PCLIP-SPANS OVER U< IF -24 THROW THEN
    R@ _PE.INDEX ! R@ _PE.VFS ! DUP 0> 0= IF -24 THROW THEN R@ _PE.LEN ! R@ _PE.DIR !
    R@ _PE.INDEX @ BEGIN DUP R@ _PE.CLIP @ PCLIP-SPANS U< WHILE
        DUP R@ _PE.CLIP @ _PC-NTH _PR.KIND @ HISTORY-DATA = IF
            DUP R@ _PE.CLIP @ _CM-NAME R@ _PE-PATH R@ _PE.VFS @ 3 PICK R@ _PE.CLIP @ PCLIP-EXPORT-WAV THROW
            1+ 0 R> DROP EXIT THEN 1+ REPEAT
    S" recording.txt" R@ _PE-PATH R@ _PE.VFS @ R> _PE.CLIP @ PCLIP-SAVE-REPORT THROW -1 ;
: PCLIP-EXPORT-STEP ( dir n vfs cursor clip -- next done? ior )
    OVER >R _PE-SIZE ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP R> R> SWAP 0 SWAP EXIT THEN
    DUP >R _PE-SIZE 0 FILL R@ ['] _PE-STEP CATCH DUP IF >R 2DROP 2DROP 2DROP R> THEN
    R@ _PE.PATH BBUF-FREE R> FREE DUP IF R> SWAP 0 SWAP ELSE R> DROP THEN ;
: PCLIP-EXPORT-DIR ( dir n vfs clip -- resume-cursor ior )
    >R 0 BEGIN 3 PICK 3 PICK 3 PICK 3 PICK R@ PCLIP-EXPORT-STEP
        ?DUP IF >R DROP >R 2DROP 2DROP R> R> R> DROP EXIT THEN
        >R NIP R> IF >R DROP 2DROP R> 0 R> DROP EXIT THEN YIELD? AGAIN ;
