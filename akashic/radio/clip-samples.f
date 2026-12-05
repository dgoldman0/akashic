\ Visit all audio and unavailable intervals of an open recording, in order.
\ The visitor receives (pcm|0 first frames kind clip context -- ior). Only
\ data rows have a PCM address. It is borrowed until the callback returns.
REQUIRE packet-clip.f
PROVIDED akashic-radio-clip-samples

: _CV.CLIP ( v -- a ) ;
: _CV.XT ( v -- a ) CELL+ ;
: _CV.CTX ( v -- a ) 2 CELLS + ;
: _CV.BYTES ( v -- a ) 3 CELLS + ;
: _CV.ROW ( v -- a ) 4 CELLS + ;
5 CELLS CONSTANT _CV-SIZE

: _CV-CALL ( pcm|0 first frames kind v -- )
    >R R@ _CV.CLIP @ R@ _CV.CTX @ R> _CV.XT @ EXECUTE THROW ;
: _CV-ROW ( row v -- )
    >R DUP R@ _CV.ROW ! DUP _PR.KIND @ HISTORY-DATA <> IF
        0 OVER _PR.FIRST @ 2 PICK _PR.FRAMES @ 3 ROLL _PR.KIND @ R> _CV-CALL EXIT THEN
    _PR.FRAMES @ 2* 0 BEGIN 2DUP U> WHILE
        DUP R@ _CV.BYTES @ R@ _CV.ROW @ R@ _CV.CLIP @ _PC-PCM
        DUP 0= IF -24 THROW THEN DUP >R 2 PICK 2/ 2R@ DROP _CV.ROW @ _PR.FIRST @ + SWAP 2/
        HISTORY-DATA 2R@ DROP _CV-CALL R> +
    REPEAT 2DROP R> DROP ;
: _CV-WALK ( block-frames xt context clip v -- )
    >R DUP _PC.RATE @ 0= IF -24 THROW THEN R@ _CV.CLIP ! R@ _CV.CTX !
    DUP 0= IF -24 THROW THEN R@ _CV.XT !
    DUP 0> 0= OVER 0x3FFFFFFFFFFFFFFF U> OR IF -24 THROW THEN 2* R@ _CV.BYTES !
    0 BEGIN DUP R@ _CV.CLIP @ PCLIP-SPANS U< WHILE DUP R@ _CV.CLIP @ _PC-NTH R@ _CV-ROW 1+ REPEAT DROP R> DROP ;
: _CV-RUN ( block-frames xt context clip -- ior )
    DUP _PC.VISITING @ IF 2DROP 2DROP -29 EXIT THEN
    _CV-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP R> EXIT THEN
    DUP >R OVER _PC.VISITING ! DUP >R 2R@ DROP ['] _CV-WALK CATCH DUP IF >R DROP 2DROP 2DROP R> THEN
    0 R> _PC.VISITING ! R> FREE ;
: PCLIP-VISIT-SAMPLES ( block-frames xt context clip -- ior )
    DUP _PC-BUSY? IF 2DROP 2DROP -29 EXIT THEN _CV-RUN ;
