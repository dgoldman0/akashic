\ Inspect a verified archive at the KDOS console, or publish any of its
\ measured spans as a WAV. The clip continues to own the open input file.
REQUIRE clip-file.f
REQUIRE ../numeric/decimal.f
PROVIDED akashic-radio-clip-console

: _PCC-PRINT-NAME ( field -- ) @ ?DUP IF DUP CELL+ SWAP @ TYPE ELSE ." ?" THEN ;
: _PCC-DECIMAL ( fp32 buf work -- )
    >R >R NUM-FP32 3 R@ 96 2R@ DROP NDEC-FIXED THROW R> SWAP TYPE R> DROP ;
: _PCC-AVERAGES ( c work -- )
    >R R@ NWS-SIZE + 63 + -64 AND NDEC-WS-BYTES R@ NWS-INIT THROW
    DUP _PC.METER S16-METER-MEAN ." Mean " OVER _PC.TMP R@ _PCC-DECIMAL
    DUP _PC.METER S16-METER-RMS ."  RMS " SWAP _PC.TMP R> _PCC-DECIMAL CR ;
: PCLIP-INSPECT ( c -- )
    >R R@ _PC.DIR @ IF ." TX " ELSE ." RX " THEN
    R@ _PC.OBS @ ?DUP IF R@ _PC.SENDER _PCC-PRINT-NAME ."  > " R@ _PC.DEST _PCC-PRINT-NAME CR
        ." Frame " DUP FRAME.DATA @ OVER FRAME.LENGTH @ FMT-.HEX CR
        ." Observation time (ns) " DUP FRAME.ARRIVAL-NS @ U. CR
        DUP FRAME.SAMPLED? @ IF
            R@ _PC.DIR @ IF ." Last generated sample " ELSE ." Frame completed at sample " THEN
            FRAME.SAMPLE-INDEX @ U. CR ELSE DROP ." External modem supplied frame timing only" CR THEN THEN
    ." Port " R@ _PC.PORT @ U. ." source " R@ _PC.SOURCE @ U. CR
    R@ _PC.RATE @ IF ." Clock " R@ _PC.CLOCK @ U. R@ _PC.RATE @ U. ." Hz, samples "
        R@ PCLIP-RANGE SWAP U. ." to " U. CR THEN
    0 BEGIN DUP R@ PCLIP-SPANS U< WHILE
        DUP R@ PCLIP-SPAN _PC-KIND$ TYPE SPACE OVER U. ." to " + U. CR 1+ REPEAT DROP
    R@ _PC.METER ." Observed samples " DUP S16.COUNT @ U. ." peak " DUP S16.PEAK @ U.
    ." full-scale samples " S16.RAILS @ U. CR
    NWS-SIZE 63 + NDEC-WS-BYTES + ALLOCATE THROW DUP R@ SWAP ['] _PCC-AVERAGES CATCH
    DUP IF >R 2DROP R> THEN SWAP FREE THROW R> DROP ;
: _PCC-WAVE ( fd c -- )
    >R R@ _PC.ROW @ _PR.FRAMES @ R@ _PC.RATE @ 1 R@ _PC.TMP WAV16-HEADER-SIZE WAV16-HEADER!
    R@ _PC.TMP WAV16-HEADER-SIZE 2 PICK VFS-WRITE-EXACT THROW 0
    BEGIN DUP R@ _PC.ROW @ _PR.FRAMES @ 2* U< WHILE DUP _PC-CHUNK R@ _PC.ROW @ R@ _PC-PCM
        DUP >R 3 PICK VFS-WRITE-EXACT THROW R> + REPEAT 2DROP R> DROP ;
: _PCC-OUT ( fd c -- ior ) ['] _PCC-WAVE CATCH DUP IF >R 2DROP R> THEN ;
: PCLIP-EXPORT-WAV ( path n vfs row-index c -- ior )
    DUP _PC.MON @ OVER _PC.ZIP @ OR IF DROP 2DROP 2DROP -29 EXIT THEN
    2DUP PCLIP-SPANS U< 0= IF DROP 2DROP 2DROP -24 EXIT THEN
    >R R@ _PC-NTH DUP _PR.KIND @ HISTORY-DATA <> IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _PC.ROW ! ['] _PCC-OUT R> VFS-PUBLISH-NEW ;
