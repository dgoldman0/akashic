\ Encode the v1 manifest as UTF-8 JSON. Sample moments use both limbs of
\ the exact meter. File offsets and station clock readings use unsigned cells.
REQUIRE packet-clip.f
REQUIRE ../utils/json-writer.f
REQUIRE ../utils/fmt.f
PROVIDED akashic-radio-clip-manifest

: _CM-MARK ( char c -- ) _PC.TEXT BBUF-BYTE ;
: _CM-LIT ( a n c -- ) _PC.TEXT BBUF-APPEND ;
: _CM-Q ( a n c -- )
    >R 2DUP JSONW-STRING-MEASURE THROW DUP R@ _PC.TEXT BBUF-SPACE
    SWAP R@ _PC.TMP CBW-INIT THROW R> _PC.TMP JSONW-STRING THROW ;
: _CM-KEY ( key n c -- )
    >R 34 R@ _CM-MARK R@ _CM-LIT 34 R@ _CM-MARK 58 R> _CM-MARK ;
: _CM-NEXT ( key n c -- ) >R 44 R@ _CM-MARK R> _CM-KEY ;
: _CM-NULL ( c -- ) S" null" ROT _CM-LIT ;

: _CM-MAG ( low32 high b -- )
    >R 10 /MOD >R 32 LSHIFT OR 10 /MOD R>
    2DUP OR IF R@ RECURSE ELSE 2DROP THEN 48 + R> BBUF-BYTE ;
: _CM-UNUM ( u b -- ) >R DUP 0xFFFFFFFF AND SWAP 32 RSHIFT R> _CM-MAG ;
: _CM-NUM ( u c -- ) _PC.TEXT _CM-UNUM ;
: _CM-MOMENT ( limb c -- )
    >R DUP @ SWAP CELL+ @ DUP 0< IF 45 R@ _CM-MARK
        NEGATE OVER IF 1- SWAP 0x100000000 SWAP - SWAP THEN THEN
    R> _PC.TEXT _CM-MAG ;
: _CM-DIR$ ( direction -- a n ) IF S" tx" ELSE S" rx" THEN ;
: _CM-NAME ( index c -- a n )
    _PC.NAME >R 0 R@ RTAB.COUNT ! S" span-" R@ BBUF-APPEND
    DUP 1000 U< IF 48 R@ BBUF-BYTE THEN DUP 100 U< IF 48 R@ BBUF-BYTE THEN
    DUP 10 U< IF 48 R@ BBUF-BYTE THEN R@ _CM-UNUM S" .wav" R@ BBUF-APPEND R> BBUF$ ;
: _CM-HEX ( a n c -- )
    >R 34 R@ _CM-MARK DUP 2* R@ _PC.TEXT BBUF-SPACE FMT->HEX DROP 34 R> _CM-MARK ;
: _CM-OPT ( x present c -- ) >R IF R> _CM-NUM ELSE DROP R> _CM-NULL THEN ;
: _CM-STR? ( counted|0 c -- ) >R ?DUP IF DUP CELL+ SWAP @ R> _CM-Q ELSE R> _CM-NULL THEN ;

: _CM-PACKET ( c -- )
    >R R@ PCLIP-OBSERVATION ?DUP 0= IF R> _CM-NULL EXIT THEN
    123 R@ _CM-MARK S" direction" R@ _CM-KEY DUP OBS.DIRECTION @ _CM-DIR$ R@ _CM-Q
    S" raw" R@ _CM-NEXT DUP FRAME.DATA @ OVER FRAME.LENGTH @ R@ _CM-HEX
    S" port" R@ _CM-NEXT DUP FRAME.PORT @ R@ _CM-NUM
    S" source" R@ _CM-NEXT DUP FRAME.SOURCE @ R@ _CM-NUM
    S" arrival_ns" R@ _CM-NEXT DUP FRAME.ARRIVAL-NS @ R@ _CM-NUM
    S" clock" R@ _CM-NEXT DUP FRAME.SAMPLE-CLOCK @ OVER FRAME.SAMPLED? @ R@ _CM-OPT
    S" sample" R@ _CM-NEXT DUP FRAME.SAMPLE-INDEX @ SWAP FRAME.SAMPLED? @ R@ _CM-OPT
    S" sender" R@ _CM-NEXT R@ _PC.SENDER @ R@ _CM-STR?
    S" destination" R@ _CM-NEXT R@ _PC.DEST @ R@ _CM-STR? 125 R> _CM-MARK ;
: _CM-LEVELS ( c -- )
    >R R@ PCLIP-LEVELS 123 R@ _CM-MARK
    S" count" R@ _CM-KEY DUP S16.COUNT @ R@ _CM-NUM
    S" peak" R@ _CM-NEXT DUP S16.PEAK @ R@ _CM-NUM
    S" rails" R@ _CM-NEXT DUP S16.RAILS @ R@ _CM-NUM
    S" total" R@ _CM-NEXT DUP S16.SUM R@ _CM-MOMENT
    S" squares" R@ _CM-NEXT S16.SUMSQ R@ _CM-MOMENT 125 R> _CM-MARK ;
: _CM-SPAN ( i c -- )
    >R DUP R@ _PC-NTH SWAP >R
    123 2R@ DROP _CM-MARK S" first" 2R@ DROP _CM-KEY DUP _PR.FIRST @ 2R@ DROP _CM-NUM
    S" frames" 2R@ DROP _CM-NEXT DUP _PR.FRAMES @ 2R@ DROP _CM-NUM
    S" kind" 2R@ DROP _CM-NEXT DUP _PR.KIND @ _PC-KIND$ 2R@ DROP _CM-Q
    DUP _PR.KIND @ HISTORY-DATA = IF
        S" wav" 2R@ DROP _CM-NEXT R@ 2R@ DROP _CM-NAME 2R@ DROP _CM-Q
        S" pcm_sha256" 2R@ DROP _CM-NEXT DUP _PR.SHA SHA256-LEN 2R@ DROP _CM-HEX THEN
    DROP R> DROP 125 R> _CM-MARK ;
: _CM-MANIFEST ( c -- a n )
    >R 0 R@ _PC.TEXT RTAB.COUNT ! 123 R@ _CM-MARK
    S" format" R@ _CM-KEY S" akashic-packet-recording/1" R@ _CM-Q
    S" direction" R@ _CM-NEXT R@ _PC.DIR @ _CM-DIR$ R@ _CM-Q
    S" clock" R@ _CM-NEXT R@ _PC.CLOCK @ R@ _PC.RATE @ R@ _CM-OPT
    S" rate" R@ _CM-NEXT R@ _PC.RATE @ DUP R@ _CM-OPT
    S" first" R@ _CM-NEXT R@ _PC.FIRST @ R@ _CM-NUM
    S" end" R@ _CM-NEXT R@ _PC.END @ R@ _CM-NUM
    S" port" R@ _CM-NEXT R@ _PC.PORT @ R@ _CM-NUM
    S" source" R@ _CM-NEXT R@ _PC.SOURCE @ R@ _CM-NUM
    S" levels" R@ _CM-NEXT R@ _CM-LEVELS S" packet" R@ _CM-NEXT R@ _CM-PACKET
    S" spans" R@ _CM-NEXT 91 R@ _CM-MARK 0
    BEGIN DUP R@ PCLIP-SPANS U< WHILE DUP IF 44 R@ _CM-MARK THEN
        DUP R@ _CM-SPAN 1+ REPEAT DROP 93 R@ _CM-MARK 125 R@ _CM-MARK R> _PC.TEXT BBUF$ ;
