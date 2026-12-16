\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Visit all audio and unavailable intervals of an open recording, in order.
\ The visitor receives (pcm|0 first frames kind clip context -- ior). Only
\ data rows have a PCM address. It is borrowed until the callback returns.
REQUIRE packet-clip.f
PROVIDED akashic-radio-clip-samples

: _PCV.CLIP ( v -- a ) ;
: _PCV.XT ( v -- a ) CELL+ ;
: _PCV.CTX ( v -- a ) 2 CELLS + ;
: _PCV.BYTES ( v -- a ) 3 CELLS + ;
: _PCV.ROW ( v -- a ) 4 CELLS + ;
5 CELLS CONSTANT _PCV-SIZE

: _PCV-CALL ( pcm|0 first frames kind v -- )
    >R R@ _PCV.CLIP @ R@ _PCV.CTX @ R> _PCV.XT @ EXECUTE THROW ;
: _PCV-ROW ( row v -- )
    >R DUP R@ _PCV.ROW ! DUP _PR.KIND @ HISTORY-DATA <> IF
        0 OVER _PR.FIRST @ 2 PICK _PR.FRAMES @ 3 ROLL _PR.KIND @ R> _PCV-CALL EXIT THEN
    _PR.FRAMES @ 2* 0 BEGIN 2DUP U> WHILE
        DUP R@ _PCV.BYTES @ R@ _PCV.ROW @ R@ _PCV.CLIP @ _PC-PCM
        DUP 0= IF -24 THROW THEN DUP >R 2 PICK 2/ 2R@ DROP _PCV.ROW @ _PR.FIRST @ + SWAP 2/
        HISTORY-DATA 2R@ DROP _PCV-CALL R> +
    REPEAT 2DROP R> DROP ;
: _PCV-WALK ( block-frames xt context clip v -- )
    >R DUP _PC.RATE @ 0= IF -24 THROW THEN R@ _PCV.CLIP ! R@ _PCV.CTX !
    DUP 0= IF -24 THROW THEN R@ _PCV.XT !
    DUP 0> 0= OVER 0x3FFFFFFFFFFFFFFF U> OR IF -24 THROW THEN 2* R@ _PCV.BYTES !
    0 BEGIN DUP R@ _PCV.CLIP @ PCLIP-SPANS U< WHILE DUP R@ _PCV.CLIP @ _PC-NTH R@ _PCV-ROW 1+ REPEAT DROP R> DROP ;
: _PCV-RUN ( block-frames xt context clip -- ior )
    DUP _PC.VISITING @ IF 2DROP 2DROP -29 EXIT THEN
    _PCV-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP R> EXIT THEN
    DUP >R OVER _PC.VISITING ! DUP >R 2R@ DROP ['] _PCV-WALK CATCH DUP IF >R DROP 2DROP 2DROP R> THEN
    0 R> _PC.VISITING ! R> FREE ;
: PCLIP-VISIT-SAMPLES ( block-frames xt context clip -- ior )
    DUP _PC-BUSY? IF 2DROP 2DROP -29 EXIT THEN _PCV-RUN ;
