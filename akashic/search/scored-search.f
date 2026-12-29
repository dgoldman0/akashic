\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scored-search.f - Score-guided search library and tile-engine kernels
\ =====================================================================
\
\  Provides:
\    1. Three tile-engine scoring kernels producing canonical 256-byte
\       INT32 score images (64 candidates per group, unused tail zeroed):
\         - SSEARCH-KERNEL-LINEAR   (8-bit linear dot + 32-bit bias)
\         - SSEARCH-KERNEL-NET2     (2-layer 8-bit ReLU net via TAMAC-SCALARS)
\         - SSEARCH-KERNEL-SIMILAR  (indexed 8-bit table similarity via TDOT)
\    2. Deterministic on-machine preference learning:
\         - SSEARCH-LEARN-STEP / SSEARCH-LEARN-MARGIN-STEP
\    3. Three deterministic, caller-bounded search forms:
\         - SSEARCH-RANK
\         - SSEARCH-BEAM
\         - SSEARCH-BEST-FIRST
\       plus path reconstruction (SSEARCH-EXTRACT-PATH).
\
\  All search tree storage, frontier heaps, visited tables, and batch
\  staging buffers live inside caller-provided workspaces sized via
\  SSEARCH-WS-BYTES and initialized via SSEARCH-WS-INIT.
\
\  Prefix: SSEARCH- (public), _SS- / _WS- / _RANK- (internal)

PROVIDED akashic-scored-search

REQUIRE ../runtime/chiplet-bridge.f
REQUIRE ../utils/memory-span.f

\ =====================================================================
\  Status codes, tile modes, and magic constants
\ =====================================================================

0 CONSTANT SSEARCH-S-OK
1 CONSTANT SSEARCH-S-BUDGET
2 CONSTANT SSEARCH-S-GOAL
3 CONSTANT SSEARCH-S-EMPTY
4 CONSTANT SSEARCH-S-CANCELLED
5 CONSTANT SSEARCH-S-FAILED
6 CONSTANT SSEARCH-S-CAPACITY
7 CONSTANT SSEARCH-S-INVALID

0x00 CONSTANT SSEARCH-MODE-U8
0x10 CONSTANT SSEARCH-MODE-S8

HEX
53534C494E000001 CONSTANT _SS-LIN-MAGIC
53534E4554000001 CONSTANT _SS-NET2-MAGIC
535353494D000001 CONSTANT _SS-SIM-MAGIC
5353534352000001 CONSTANT _SS-SCR-MAGIC
5353505242000001 CONSTANT _SS-PRB-MAGIC
5353575350000001 CONSTANT _SS-WS-MAGIC
DECIMAL

\ =====================================================================
\  Named callback effects for Uroko / language-checker verification
\ =====================================================================

( kind: ssearch-expand-xt xt( state child-buf max-children ctx -- n-children ) )
( kind: ssearch-feat-xt   xt( state row-addr ctx -- ) )
( kind: ssearch-index-xt  xt( state ctx -- idx ) )
( kind: ssearch-goal-xt   xt( state ctx -- flag ) )
( kind: ssearch-cost-xt   xt( parent child ctx -- cost ) )
( kind: ssearch-key-xt    xt( state ctx -- key ) )
( kind: ssearch-cancel-xt xt( ctx -- flag ) )

\ =====================================================================
\  Low-level sign extension, clamping, alignment, and TDOT helpers
\ =====================================================================

: _SS-SEXT8  ( u8 -- n )
    0xFF AND DUP 0x80 AND IF 0xFF INVERT OR THEN ;

: _SS-SEXT32  ( u32 -- n )
    0xFFFFFFFF AND DUP 0x80000000 AND IF 0xFFFFFFFF INVERT OR THEN ;

: _SS-CLAMP-I8  ( n -- i8 )
    -128 MAX 127 MIN ;

: _SS-CLAMP-U8  ( n -- u8 )
    0 MAX 255 MIN ;

: _SS-ALIGN64  ( addr -- addr' )
    63 + 63 INVERT AND ;

: _SS-MODE-OK?  ( mode -- flag )
    DUP SSEARCH-MODE-U8 = SWAP SSEARCH-MODE-S8 = OR ;

: _SS-ZERO-TILES  ( aligned-addr n-tiles -- )
    64 * 0 FILL ;

\ Two 64-byte aligned staging tiles used only when a caller passes a
\ non-64-byte-aligned vector address to TDOT.
CREATE _SS-STAGE-RAW 192 ALLOT

: _SS-STAGE0  ( -- addr )   _SS-STAGE-RAW _SS-ALIGN64 ;
: _SS-STAGE1  ( -- addr )   _SS-STAGE0 64 + ;

: _SS-STAGE-A  ( addr -- aligned )
    DUP 63 AND IF _SS-STAGE0 64 MOVE _SS-STAGE0 THEN ;

: _SS-STAGE-B  ( addr -- aligned )
    DUP 63 AND IF _SS-STAGE1 64 MOVE _SS-STAGE1 THEN ;

\ Tile-engine dot product over ROW-TILES consecutive 64-byte tiles.
VARIABLE _SSDT-A
VARIABLE _SSDT-B

: _SS-TDOT-TILES  ( a-addr b-addr row-tiles mode -- sum )
    TMODE!
    -ROT _SSDT-B ! _SSDT-A !
    2 TCTRL!
    0 ?DO
        I 0> IF 1 TCTRL! THEN
        _SSDT-A @ I 64 * + _SS-STAGE-A TSRC0!
        _SSDT-B @ I 64 * + _SS-STAGE-B TSRC1!
        TDOT
    LOOP
    ACC@ ;

\ Fill a canonical 256-byte INT32 image with BIAS in lanes 0..COUNT-1
\ and 0 in unused tail lanes COUNT..63.
: _SS-FILL-BIAS-IMG  ( bias count img-addr -- )
    OVER 0 ?DO
        2 PICK OVER I 4 * + L!
    LOOP
    SWAP DUP 64 < IF
        SWAP OVER 4 * + SWAP 64 SWAP - 4 * 0 FILL
    ELSE
        2DROP
    THEN
    DROP ;

\ Read signed 32-bit score for candidate IDX across consecutive 256-byte
\ canonical INT32 images starting at OUT-ADDR.
: SSEARCH-SCORE@  ( out-addr idx -- score )
    4 * + L@ _SS-SEXT32 ;

\ =====================================================================
\  Kernel 1: Linear 8-bit scorer (SSEARCH-KERNEL-LINEAR)
\ =====================================================================

 0 CONSTANT _SSLP-WEIGHTS
 8 CONSTANT _SSLP-RTILES
16 CONSTANT _SSLP-BIAS
24 CONSTANT _SSLP-MODE
32 CONSTANT _SSLP-MAGIC
40 CONSTANT SSEARCH-LINEAR-SIZE

: _SS-LIN-VALID?  ( param -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    DUP _SSLP-MAGIC + @ _SS-LIN-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _SSLP-WEIGHTS + @ 0= IF DROP FALSE EXIT THEN
    DUP _SSLP-RTILES + @ 1 < IF DROP FALSE EXIT THEN
    _SSLP-MODE + @ _SS-MODE-OK? ;

VARIABLE _SSLI-P

: SSEARCH-LINEAR-INIT  ( weights row-tiles bias mode param -- status )
    DUP 0= IF DROP 2DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    DUP 7 AND IF DROP 2DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    _SSLI-P !
    DUP _SS-MODE-OK? 0= IF 2DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    _SSLI-P @ _SSLP-MODE + !
    _SSLI-P @ _SSLP-BIAS + !
    DUP 1 < IF 2DROP SSEARCH-S-INVALID EXIT THEN
    _SSLI-P @ _SSLP-RTILES + !
    DUP 0= IF DROP SSEARCH-S-INVALID EXIT THEN
    _SSLI-P @ _SSLP-WEIGHTS + !
    _SS-LIN-MAGIC _SSLI-P @ _SSLP-MAGIC + !
    SSEARCH-S-OK ;

: SSEARCH-LINEAR-FLAGS  ( param -- flags )
    _SSLP-RTILES + @ FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS ;

VARIABLE _SSKL-IN
VARIABLE _SSKL-CNT
VARIABLE _SSKL-OUT
VARIABLE _SSKL-P
VARIABLE _SSKL-RBYTES

: SSEARCH-KERNEL-LINEAR  ( in-addr count param out-addr -- status )
    _SSKL-OUT ! _SSKL-P ! _SSKL-CNT ! _SSKL-IN !
    _SSKL-P @ _SS-LIN-VALID? 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKL-OUT @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKL-CNT @ DUP 0< SWAP 64 > OR IF SSEARCH-S-INVALID EXIT THEN
    _SSKL-CNT @ 0= IF _SSKL-OUT @ 256 0 FILL SSEARCH-S-OK EXIT THEN
    _SSKL-IN @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKL-P @ _SSLP-RTILES + @ 64 * _SSKL-RBYTES !
    _SSKL-CNT @ 0 ?DO
        _SSKL-IN @ I _SSKL-RBYTES @ * +
        _SSKL-P @ _SSLP-WEIGHTS + @
        _SSKL-P @ _SSLP-RTILES + @
        _SSKL-P @ _SSLP-MODE + @
        _SS-TDOT-TILES
        _SSKL-P @ _SSLP-BIAS + @ +
        _SSKL-OUT @ I 4 * + L!
    LOOP
    _SSKL-CNT @ 64 < IF
        _SSKL-OUT @ _SSKL-CNT @ 4 * +
        64 _SSKL-CNT @ - 4 * 0 FILL
    THEN
    SSEARCH-S-OK ;

\ =====================================================================
\  On-machine linear preference learning (SSEARCH-LEARN-STEP)
\ =====================================================================

VARIABLE _SSLN-POS
VARIABLE _SSLN-NEG
VARIABLE _SSLN-LR
VARIABLE _SSLN-MARG
VARIABLE _SSLN-P
VARIABLE _SSLN-W
VARIABLE _SSLN-NFEAT
VARIABLE _SSLN-MODE

: SSEARCH-LEARN-MARGIN-STEP  ( pos-row neg-row lr margin linear-param -- updated? )
    _SSLN-P ! _SSLN-MARG ! _SSLN-LR ! _SSLN-NEG ! _SSLN-POS !
    _SSLN-P @ _SS-LIN-VALID? 0= IF FALSE EXIT THEN
    _SSLN-POS @ 0= _SSLN-NEG @ 0= OR _SSLN-LR @ 1 < OR IF FALSE EXIT THEN
    _SSLN-P @ _SSLP-WEIGHTS + @ _SSLN-W !
    _SSLN-P @ _SSLP-RTILES + @ 64 * _SSLN-NFEAT !
    _SSLN-P @ _SSLP-MODE + @ _SSLN-MODE !
    _SSLN-POS @ _SSLN-W @ _SSLN-P @ _SSLP-RTILES + @ _SSLN-MODE @ _SS-TDOT-TILES
    _SSLN-NEG @ _SSLN-W @ _SSLN-P @ _SSLP-RTILES + @ _SSLN-MODE @ _SS-TDOT-TILES
    - _SSLN-MARG @ > IF FALSE EXIT THEN
    _SSLN-MODE @ SSEARCH-MODE-S8 = IF
        _SSLN-NFEAT @ 0 ?DO
            _SSLN-POS @ I + C@ _SS-SEXT8
            _SSLN-NEG @ I + C@ _SS-SEXT8 -
            _SSLN-LR @ *
            _SSLN-W @ I + C@ _SS-SEXT8 +
            _SS-CLAMP-I8 0xFF AND
            _SSLN-W @ I + C!
        LOOP
    ELSE
        _SSLN-NFEAT @ 0 ?DO
            _SSLN-POS @ I + C@
            _SSLN-NEG @ I + C@ -
            _SSLN-LR @ *
            _SSLN-W @ I + C@ +
            _SS-CLAMP-U8
            _SSLN-W @ I + C!
        LOOP
    THEN
    TRUE ;

: SSEARCH-LEARN-STEP  ( pos-row neg-row lr linear-param -- updated? )
    >R 0 R> SSEARCH-LEARN-MARGIN-STEP ;

\ =====================================================================
\  Kernel 2: Two-layer 8-bit ReLU network (SSEARCH-KERNEL-NET2)
\ =====================================================================
\
\  Computes for each candidate c in 0..count-1:
\    h_j = clamp_i8(max(0, (sum_i x_i * W1[j,i] + b1[j]) >> shift1))
\    score = sum_j h_j * W2[j] + b2
\  using hardware TACC + TAMAC-SCALARS over transposed feature tiles.

 0 CONSTANT _SSNP-NIN
 8 CONSTANT _SSNP-NHID
16 CONSTANT _SSNP-W1
24 CONSTANT _SSNP-B1
32 CONSTANT _SSNP-SHIFT1
40 CONSTANT _SSNP-W2
48 CONSTANT _SSNP-B2
56 CONSTANT _SSNP-SCR
64 CONSTANT _SSNP-SCRLEN
72 CONSTANT _SSNP-RTILES
80 CONSTANT _SSNP-MAGIC
88 CONSTANT SSEARCH-NET2-SIZE

: SSEARCH-NET2-SCRATCH-BYTES  ( n-in n-hid -- bytes )
    OVER 1 < OVER 0< OR IF 2DROP 0 EXIT THEN
    + 64 * 320 + ;

: _SS-NET2-VALID?  ( param -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    DUP _SSNP-MAGIC + @ _SS-NET2-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _SSNP-NIN + @ 1 < IF DROP FALSE EXIT THEN
    DUP _SSNP-NHID + @ 0< IF DROP FALSE EXIT THEN
    DUP _SSNP-SHIFT1 + @ DUP 0< SWAP 31 > OR IF DROP FALSE EXIT THEN
    DUP _SSNP-SCR + @ 0= IF DROP FALSE EXIT THEN
    DUP _SSNP-NIN + @ OVER _SSNP-NHID + @ SSEARCH-NET2-SCRATCH-BYTES
    OVER _SSNP-SCRLEN + @ U> IF DROP FALSE EXIT THEN
    DUP _SSNP-NHID + @ 0> IF
        DUP _SSNP-W1 + @ 0= OVER _SSNP-B1 + @ 0= OR OVER _SSNP-W2 + @ 0= OR IF
            DROP FALSE EXIT
        THEN
    THEN
    DROP TRUE ;

VARIABLE _SSNI-P

: SSEARCH-NET2-INIT  ( n-in n-hid w1 b1 shift1 w2 b2 scratch scratch-len param -- status )
    DUP 0= IF
        DROP 2DROP 2DROP 2DROP 2DROP DROP SSEARCH-S-INVALID EXIT
    THEN
    DUP 7 AND IF
        DROP 2DROP 2DROP 2DROP 2DROP DROP SSEARCH-S-INVALID EXIT
    THEN
    _SSNI-P !
    _SSNI-P @ SSEARCH-NET2-SIZE 0 FILL
    _SSNI-P @ _SSNP-SCRLEN + !
    _SSNI-P @ _SSNP-SCR    + !
    _SSNI-P @ _SSNP-B2     + !
    _SSNI-P @ _SSNP-W2     + !
    _SSNI-P @ _SSNP-SHIFT1 + !
    _SSNI-P @ _SSNP-B1     + !
    _SSNI-P @ _SSNP-W1     + !
    _SSNI-P @ _SSNP-NHID   + !
    _SSNI-P @ _SSNP-NIN    + !
    _SSNI-P @ _SSNP-NIN + @ 63 + 64 / _SSNI-P @ _SSNP-RTILES + !
    _SS-NET2-MAGIC _SSNI-P @ _SSNP-MAGIC + !
    _SSNI-P @ _SS-NET2-VALID? 0= IF
        0 _SSNI-P @ _SSNP-MAGIC + !
        SSEARCH-S-INVALID EXIT
    THEN
    SSEARCH-S-OK ;

: SSEARCH-NET2-FLAGS  ( param -- flags )
    _SSNP-RTILES + @ FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS ;

VARIABLE _SSKN-IN
VARIABLE _SSKN-CNT
VARIABLE _SSKN-OUT
VARIABLE _SSKN-P
VARIABLE _SSKN-NIN
VARIABLE _SSKN-NHID
VARIABLE _SSKN-RBYTES
VARIABLE _SSKN-XTILES
VARIABLE _SSKN-HTILES
VARIABLE _SSKN-IMG
VARIABLE _SSKN-SHIFT

: _SS-NET2-TRANSPOSE  ( -- )
    _SSKN-XTILES @ _SSKN-NIN @ _SS-ZERO-TILES
    _SSKN-CNT @ 0 ?DO
        _SSKN-IN @ I _SSKN-RBYTES @ * +
        _SSKN-NIN @ 0 ?DO
            DUP I + C@
            _SSKN-XTILES @ I 64 * + J + C!
        LOOP
        DROP
    LOOP ;

: _SS-NET2-RELU-UNIT  ( htile -- )
    _SSKN-CNT @ 0 ?DO
        _SSKN-IMG @ I 4 * + L@ _SS-SEXT32
        DUP 0> IF _SSKN-SHIFT @ RSHIFT 127 MIN ELSE DROP 0 THEN
        OVER I + C!
    LOOP
    _SSKN-CNT @ 64 < IF
        _SSKN-CNT @ + 64 _SSKN-CNT @ - 0 FILL
    ELSE
        DROP
    THEN ;

: SSEARCH-KERNEL-NET2  ( in-addr count param out-addr -- status )
    _SSKN-OUT ! _SSKN-P ! _SSKN-CNT ! _SSKN-IN !
    _SSKN-P @ _SS-NET2-VALID? 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKN-OUT @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKN-CNT @ DUP 0< SWAP 64 > OR IF SSEARCH-S-INVALID EXIT THEN
    _SSKN-CNT @ 0= IF _SSKN-OUT @ 256 0 FILL SSEARCH-S-OK EXIT THEN
    _SSKN-IN @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKN-P @ _SSNP-NIN + @ _SSKN-NIN !
    _SSKN-P @ _SSNP-NHID + @ _SSKN-NHID !
    _SSKN-P @ _SSNP-RTILES + @ 64 * _SSKN-RBYTES !
    _SSKN-P @ _SSNP-SHIFT1 + @ _SSKN-SHIFT !
    _SSKN-P @ _SSNP-SCR + @ _SS-ALIGN64 _SSKN-XTILES !
    _SSKN-XTILES @ _SSKN-NIN @ 64 * + _SSKN-HTILES !
    _SSKN-HTILES @ _SSKN-NHID @ 64 * + _SSKN-IMG !
    _SS-NET2-TRANSPOSE
    TACC-CLAIM? 0= IF SSEARCH-S-FAILED EXIT THEN
    SSEARCH-MODE-S8 TMODE!
    _SSKN-NHID @ 0 ?DO
        _SSKN-P @ _SSNP-B1 + @ I 4 * + L@
        _SSKN-CNT @ _SSKN-IMG @ _SS-FILL-BIAS-IMG
        _SSKN-IMG @ TSRC0! TACC-LOAD
        _SSKN-XTILES @
        _SSKN-P @ _SSNP-W1 + @ I _SSKN-NIN @ * +
        _SSKN-NIN @ TAMAC-SCALARS
        _SSKN-IMG @ TDST! TACC-STORE
        _SSKN-HTILES @ I 64 * + _SS-NET2-RELU-UNIT
    LOOP
    _SSKN-P @ _SSNP-B2 + @ _SSKN-CNT @ _SSKN-IMG @ _SS-FILL-BIAS-IMG
    _SSKN-IMG @ TSRC0! TACC-LOAD
    _SSKN-HTILES @ _SSKN-P @ _SSNP-W2 + @ _SSKN-NHID @ TAMAC-SCALARS
    _SSKN-OUT @ 63 AND 0= IF
        _SSKN-OUT @ TDST! TACC-STORE
    ELSE
        _SSKN-IMG @ TDST! TACC-STORE
        _SSKN-IMG @ _SSKN-OUT @ 256 MOVE
    THEN
    TACC-RELEASE
    SSEARCH-S-OK ;

\ =====================================================================
\  Kernel 3: Indexed vector similarity (SSEARCH-KERNEL-SIMILAR)
\ =====================================================================

 0 CONSTANT _SSSP-TABLE
 8 CONSTANT _SSSP-TCOUNT
16 CONSTANT _SSSP-RTILES
24 CONSTANT _SSSP-QUERY
32 CONSTANT _SSSP-MODE
40 CONSTANT _SSSP-MAGIC
48 CONSTANT SSEARCH-SIMILAR-SIZE

: _SS-SIM-VALID?  ( param -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    DUP _SSSP-MAGIC + @ _SS-SIM-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _SSSP-TABLE + @ 0= IF DROP FALSE EXIT THEN
    DUP _SSSP-TCOUNT + @ 1 < IF DROP FALSE EXIT THEN
    DUP _SSSP-RTILES + @ 1 < IF DROP FALSE EXIT THEN
    DUP _SSSP-QUERY + @ 0= IF DROP FALSE EXIT THEN
    _SSSP-MODE + @ _SS-MODE-OK? ;

VARIABLE _SSSI-P

: SSEARCH-SIMILAR-INIT  ( table table-count row-tiles query mode param -- status )
    DUP 0= IF DROP 2DROP 2DROP DROP SSEARCH-S-INVALID EXIT THEN
    DUP 7 AND IF DROP 2DROP 2DROP DROP SSEARCH-S-INVALID EXIT THEN
    _SSSI-P !
    _SSSI-P @ SSEARCH-SIMILAR-SIZE 0 FILL
    _SSSI-P @ _SSSP-MODE   + !
    _SSSI-P @ _SSSP-QUERY  + !
    _SSSI-P @ _SSSP-RTILES + !
    _SSSI-P @ _SSSP-TCOUNT + !
    _SSSI-P @ _SSSP-TABLE  + !
    _SS-SIM-MAGIC _SSSI-P @ _SSSP-MAGIC + !
    _SSSI-P @ _SS-SIM-VALID? 0= IF
        0 _SSSI-P @ _SSSP-MAGIC + !
        SSEARCH-S-INVALID EXIT
    THEN
    SSEARCH-S-OK ;

: SSEARCH-SIMILAR-FLAGS  ( param -- flags )
    _SSSP-RTILES + @ TRUE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS ;

VARIABLE _SSKS-IN
VARIABLE _SSKS-CNT
VARIABLE _SSKS-OUT
VARIABLE _SSKS-P
VARIABLE _SSKS-RBYTES

: SSEARCH-KERNEL-SIMILAR  ( in-addr count param out-addr -- status )
    _SSKS-OUT ! _SSKS-P ! _SSKS-CNT ! _SSKS-IN !
    _SSKS-P @ _SS-SIM-VALID? 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKS-OUT @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKS-CNT @ DUP 0< SWAP 64 > OR IF SSEARCH-S-INVALID EXIT THEN
    _SSKS-CNT @ 0= IF _SSKS-OUT @ 256 0 FILL SSEARCH-S-OK EXIT THEN
    _SSKS-IN @ 0= IF SSEARCH-S-INVALID EXIT THEN
    _SSKS-CNT @ 0 ?DO
        _SSKS-IN @ I 8 * + @
        _SSKS-P @ _SSSP-TCOUNT + @ U< 0= IF
            SSEARCH-S-INVALID UNLOOP EXIT
        THEN
    LOOP
    _SSKS-P @ _SSSP-RTILES + @ 64 * _SSKS-RBYTES !
    _SSKS-CNT @ 0 ?DO
        _SSKS-IN @ I 8 * + @ _SSKS-RBYTES @ *
        _SSKS-P @ _SSSP-TABLE + @ +
        _SSKS-P @ _SSSP-QUERY + @
        _SSKS-P @ _SSSP-RTILES + @
        _SSKS-P @ _SSSP-MODE + @
        _SS-TDOT-TILES
        _SSKS-OUT @ I 4 * + L!
    LOOP
    _SSKS-CNT @ 64 < IF
        _SSKS-OUT @ _SSKS-CNT @ 4 * +
        64 _SSKS-CNT @ - 4 * 0 FILL
    THEN
    SSEARCH-S-OK ;

\ =====================================================================
\  Scorer handle (dispatches through CHIPLET-SCORER-RUN or direct XT)
\ =====================================================================

 0 CONSTANT _SSSCR-USE-KID
 8 CONSTANT _SSSCR-KID
16 CONSTANT _SSSCR-XT      ( holds: chiplet-scorer-xt )
24 CONSTANT _SSSCR-PARAM
32 CONSTANT _SSSCR-FLAGS
40 CONSTANT _SSSCR-MAGIC
48 CONSTANT SSEARCH-SCORER-SIZE

: _SS-SCORER-VALID?  ( scorer -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    DUP _SSSCR-MAGIC + @ _SS-SCR-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _SSSCR-FLAGS + @ CHIPLET-SCORER-GROUP-SIZE 0= IF DROP FALSE EXIT THEN
    DUP _SSSCR-USE-KID + @ IF
        DROP TRUE
    ELSE
        _SSSCR-XT + @ 0<>
    THEN ;

: SSEARCH-SCORER-FROM-KID  ( kid flags scorer -- status )
    DUP 0= IF DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    DUP 7 AND IF DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    OVER CHIPLET-SCORER-GROUP-SIZE 0= IF DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    DUP SSEARCH-SCORER-SIZE 0 FILL
    TRUE OVER _SSSCR-USE-KID + !
    TUCK _SSSCR-FLAGS + !
    TUCK _SSSCR-KID + !
    _SS-SCR-MAGIC SWAP _SSSCR-MAGIC + !
    SSEARCH-S-OK ;

VARIABLE _SSSX-S

: SSEARCH-SCORER-FROM-XT  ( xt: chiplet-scorer-xt param flags scorer -- status )
    DUP 0= IF DROP 2DROP DROP SSEARCH-S-INVALID EXIT THEN
    DUP 7 AND IF DROP 2DROP DROP SSEARCH-S-INVALID EXIT THEN
    _SSSX-S !
    DUP CHIPLET-SCORER-GROUP-SIZE 0= IF DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    2 PICK 0= IF DROP 2DROP SSEARCH-S-INVALID EXIT THEN
    _SSSX-S @ SSEARCH-SCORER-SIZE 0 FILL
    FALSE _SSSX-S @ _SSSCR-USE-KID + !
    _SSSX-S @ _SSSCR-FLAGS + !
    _SSSX-S @ _SSSCR-PARAM + !
    _SSSX-S @ _SSSCR-XT + !
    _SS-SCR-MAGIC _SSSX-S @ _SSSCR-MAGIC + !
    SSEARCH-S-OK ;

VARIABLE _SSSB-IN
VARIABLE _SSSB-CNT
VARIABLE _SSSB-OUT
VARIABLE _SSSB-SCR
VARIABLE _SSSB-GSIZE
VARIABLE _SSSB-EBYTES
VARIABLE _SSSB-DONE
VARIABLE _SSSB-IMGS

: SSEARCH-SCORE-BATCH  ( in-addr count out-addr scorer -- images status )
    DUP _SS-SCORER-VALID? 0= IF DROP 2DROP DROP 0 SSEARCH-S-INVALID EXIT THEN
    DUP _SSSCR-USE-KID + @ IF
        _SSSCR-KID + @ CHIPLET-SCORER-RUN
        DUP 0<> IF DROP SSEARCH-S-FAILED THEN EXIT
    THEN
    _SSSB-SCR ! _SSSB-OUT ! _SSSB-CNT ! _SSSB-IN !
    _SSSB-CNT @ 0< IF 0 SSEARCH-S-INVALID EXIT THEN
    _SSSB-CNT @ 0= IF 0 SSEARCH-S-OK EXIT THEN
    _SSSB-IN @ 0= _SSSB-OUT @ 0= OR IF 0 SSEARCH-S-INVALID EXIT THEN
    _SSSB-SCR @ _SSSCR-FLAGS + @ CHIPLET-SCORER-GROUP-SIZE _SSSB-GSIZE !
    _SSSB-SCR @ _SSSCR-FLAGS + @ CHIPLET-SCORER-ENTRY-BYTES _SSSB-EBYTES !
    0 _SSSB-DONE !
    0 _SSSB-IMGS !
    BEGIN
        _SSSB-DONE @ _SSSB-CNT @ <
    WHILE
        _SSSB-CNT @ _SSSB-DONE @ - _SSSB-GSIZE @ MIN
        _SSSB-IN @ OVER
        _SSSB-SCR @ _SSSCR-PARAM + @
        _SSSB-OUT @
        _SSSB-SCR @ _SSSCR-XT + @ EXECUTE
        ?DUP IF
            NIP _SSSB-IMGS @ SWAP EXIT
        THEN
        DUP _SSSB-DONE +!
        _SSSB-EBYTES @ * _SSSB-IN +!
        256 _SSSB-OUT +!
        1 _SSSB-IMGS +!
    REPEAT
    _SSSB-IMGS @ SSEARCH-S-OK ;

\ =====================================================================
\  Problem, Budget, and Result descriptors
\ =====================================================================

 0 CONSTANT _SSPB-EXPAND  ( holds: ssearch-expand-xt )
 8 CONSTANT _SSPB-FEAT    ( holds: ssearch-feat-xt )
16 CONSTANT _SSPB-INDEX   ( holds: ssearch-index-xt )
24 CONSTANT _SSPB-GOAL    ( holds: ssearch-goal-xt )
32 CONSTANT _SSPB-COST    ( holds: ssearch-cost-xt )
40 CONSTANT _SSPB-KEY     ( holds: ssearch-key-xt )
48 CONSTANT _SSPB-CANCEL  ( holds: ssearch-cancel-xt )
56 CONSTANT _SSPB-CTX
64 CONSTANT _SSPB-MAGIC
72 CONSTANT SSEARCH-PROBLEM-SIZE

: SSEARCH-PROBLEM-INIT  ( prob -- )
    DUP SSEARCH-PROBLEM-SIZE 0 FILL
    _SS-PRB-MAGIC SWAP _SSPB-MAGIC + ! ;

: SSEARCH-PROBLEM.EXPAND!    ( xt: ssearch-expand-xt prob -- ) _SSPB-EXPAND + ! ;
: SSEARCH-PROBLEM.FEATURES!  ( xt: ssearch-feat-xt   prob -- ) _SSPB-FEAT   + ! ;
: SSEARCH-PROBLEM.INDEX!     ( xt: ssearch-index-xt  prob -- ) _SSPB-INDEX  + ! ;
: SSEARCH-PROBLEM.GOAL!      ( xt: ssearch-goal-xt   prob -- ) _SSPB-GOAL   + ! ;
: SSEARCH-PROBLEM.COST!      ( xt: ssearch-cost-xt   prob -- ) _SSPB-COST   + ! ;
: SSEARCH-PROBLEM.KEY!       ( xt: ssearch-key-xt    prob -- ) _SSPB-KEY    + ! ;
: SSEARCH-PROBLEM.CANCEL!    ( xt: ssearch-cancel-xt prob -- ) _SSPB-CANCEL + ! ;
: SSEARCH-PROBLEM.CTX!       ( ctx prob -- )                   _SSPB-CTX    + ! ;

: _SS-PROBLEM-VALID?  ( prob -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    _SSPB-MAGIC + @ _SS-PRB-MAGIC = ;

 0 CONSTANT _SSBG-MAX-EXP
 8 CONSTANT _SSBG-MAX-DEPTH
16 CONSTANT _SSBG-WIDTH
24 CONSTANT _SSBG-BATCH
32 CONSTANT SSEARCH-BUDGET-SIZE

: SSEARCH-BUDGET-INIT  ( max-exp max-depth width batch-size budget -- )
    TUCK _SSBG-BATCH + !
    TUCK _SSBG-WIDTH + !
    TUCK _SSBG-MAX-DEPTH + !
    _SSBG-MAX-EXP + ! ;

 0 CONSTANT _SSRS-STATE
 8 CONSTANT _SSRS-SCORE
16 CONSTANT _SSRS-COST
24 CONSTANT _SSRS-DEPTH
32 CONSTANT _SSRS-NODE
40 CONSTANT _SSRS-EXPANSIONS
48 CONSTANT _SSRS-GENERATED
56 CONSTANT _SSRS-BATCHES
64 CONSTANT _SSRS-STATUS
72 CONSTANT SSEARCH-RESULT-SIZE

: SSEARCH-RES.STATE@       ( res -- state )  _SSRS-STATE + @ ;
: SSEARCH-RES.SCORE@       ( res -- score )  _SSRS-SCORE + @ ;
: SSEARCH-RES.COST@        ( res -- cost )   _SSRS-COST + @ ;
: SSEARCH-RES.DEPTH@       ( res -- depth )  _SSRS-DEPTH + @ ;
: SSEARCH-RES.NODE@        ( res -- node )   _SSRS-NODE + @ ;
: SSEARCH-RES.EXPANSIONS@  ( res -- n )      _SSRS-EXPANSIONS + @ ;
: SSEARCH-RES.GENERATED@   ( res -- n )      _SSRS-GENERATED + @ ;
: SSEARCH-RES.BATCHES@     ( res -- n )      _SSRS-BATCHES + @ ;
: SSEARCH-RES.STATUS@      ( res -- status ) _SSRS-STATUS + @ ;

\ =====================================================================
\  Caller-bounded workspace (SSEARCH-WS-BYTES / SSEARCH-WS-INIT)
\ =====================================================================

 0 CONSTANT _WS-MAGIC
 8 CONSTANT _WS-MAX-NODES
16 CONSTANT _WS-MAX-CHILDREN
24 CONSTANT _WS-MAX-BATCH
32 CONSTANT _WS-ENTRY-BYTES
40 CONSTANT _WS-VIS-CAP
48 CONSTANT _WS-NODES
56 CONSTANT _WS-FRONTIER
64 CONSTANT _WS-AUX
72 CONSTANT _WS-VIS
80 CONSTANT _WS-CHBUF
88 CONSTANT _WS-BIN
96 CONSTANT _WS-BOUT
104 CONSTANT _WS-NCOUNT
112 CONSTANT _WS-HLEN
120 CONSTANT _WS-BEST
128 CONSTANT _WS-EXP
136 CONSTANT _WS-BATCHES
144 CONSTANT _WS-PROB
152 CONSTANT _WS-SCR
160 CONSTANT _WS-BUD
168 CONSTANT _WS-RES
176 CONSTANT _WS-AUXLEN
184 CONSTANT _WS-FIRST-CH
192 CONSTANT _WS-CAP-HIT
200 CONSTANT _WS-BUD-HIT
208 CONSTANT _WS-GOAL-NID
216 CONSTANT _WS-RANK-IDX
224 CONSTANT _WS-RANK-SCR
232 CONSTANT _WS-RANK-K
240 CONSTANT _WS-RANK-LEN
248 CONSTANT _WS-CUR-DEPTH
256 CONSTANT _WS-HDR-SIZE

\ Node record (40 bytes / 5 cells)
 0 CONSTANT _ND-STATE
 8 CONSTANT _ND-PARENT
16 CONSTANT _ND-SCORE
24 CONSTANT _ND-COST
32 CONSTANT _ND-DEPTH
40 CONSTANT _ND-SIZE

\ Visited hash entry (24 bytes / 3 cells)
 0 CONSTANT _VS-USED
 8 CONSTANT _VS-KEY
16 CONSTANT _VS-COST
24 CONSTANT _VS-SIZE

: _SS-VIS-CAP  ( max-nodes -- cap )
    DUP 0= IF EXIT THEN
    2* 16 MAX
    1 BEGIN 2DUP U> WHILE 2* REPEAT NIP ;

: _SS-OUT-IMAGES  ( max-batch -- n-images )
    63 + 64 / ;

: SSEARCH-WS-BYTES  ( max-nodes max-children max-batch entry-bytes -- bytes )
    DUP 8 < IF 2DROP 2DROP 0 EXIT THEN
    OVER 1 < IF 2DROP 2DROP 0 EXIT THEN
    2 PICK 0< IF 2DROP 2DROP 0 EXIT THEN
    3 PICK 0< IF 2DROP 2DROP 0 EXIT THEN
    OVER _SS-OUT-IMAGES 256 * >R
    *
    R> + 192 +
    SWAP 8 * +
    SWAP DUP 56 *
    SWAP _SS-VIS-CAP _VS-SIZE * +
    + _WS-HDR-SIZE + ;

: _SS-WS-VALID?  ( ws -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 7 AND IF DROP FALSE EXIT THEN
    _WS-MAGIC + @ _SS-WS-MAGIC = ;

VARIABLE _SSWI-BUF
VARIABLE _SSWI-LEN
VARIABLE _SSWI-MN
VARIABLE _SSWI-MC
VARIABLE _SSWI-MB
VARIABLE _SSWI-EB
VARIABLE _SSWI-CUR
VARIABLE _SSWI-WS

: SSEARCH-WS-INIT  ( buf buf-len max-nodes max-children max-batch entry-bytes -- ws status )
    _SSWI-EB ! _SSWI-MB ! _SSWI-MC ! _SSWI-MN ! _SSWI-LEN ! _SSWI-BUF !
    _SSWI-BUF @ 0= IF 0 SSEARCH-S-INVALID EXIT THEN
    _SSWI-LEN @ 0< IF 0 SSEARCH-S-INVALID EXIT THEN
    _SSWI-BUF @ _SSWI-LEN @ MSPAN-NONWRAPPING? 0= IF 0 SSEARCH-S-INVALID EXIT THEN
    _SSWI-MN @ _SSWI-MC @ _SSWI-MB @ _SSWI-EB @ SSEARCH-WS-BYTES
    DUP 0= IF DROP 0 SSEARCH-S-INVALID EXIT THEN
    _SSWI-LEN @ U> IF 0 SSEARCH-S-CAPACITY EXIT THEN
    _SSWI-BUF @ _SS-ALIGN64 _SSWI-WS !
    _SSWI-WS @ _WS-HDR-SIZE 0 FILL
    _SS-WS-MAGIC  _SSWI-WS @ _WS-MAGIC + !
    _SSWI-MN @    _SSWI-WS @ _WS-MAX-NODES + !
    _SSWI-MC @    _SSWI-WS @ _WS-MAX-CHILDREN + !
    _SSWI-MB @    _SSWI-WS @ _WS-MAX-BATCH + !
    _SSWI-EB @    _SSWI-WS @ _WS-ENTRY-BYTES + !
    _SSWI-MN @ _SS-VIS-CAP _SSWI-WS @ _WS-VIS-CAP + !
    _SSWI-WS @ _WS-HDR-SIZE + _SSWI-CUR !
    _SSWI-CUR @ _SSWI-WS @ _WS-NODES + !
    _SSWI-MN @ _ND-SIZE * _SSWI-CUR +!
    _SSWI-CUR @ _SSWI-WS @ _WS-FRONTIER + !
    _SSWI-MN @ 8 * _SSWI-CUR +!
    _SSWI-CUR @ _SSWI-WS @ _WS-AUX + !
    _SSWI-MN @ 8 * _SSWI-CUR +!
    _SSWI-CUR @ _SSWI-WS @ _WS-VIS + !
    _SSWI-WS @ _WS-VIS-CAP + @ _VS-SIZE * _SSWI-CUR +!
    _SSWI-CUR @ _SSWI-WS @ _WS-CHBUF + !
    _SSWI-MC @ 8 * _SSWI-CUR +!
    _SSWI-CUR @ _SS-ALIGN64 DUP _SSWI-WS @ _WS-BIN + !
    _SSWI-MB @ _SSWI-EB @ * + _SSWI-CUR !
    _SSWI-CUR @ _SS-ALIGN64 _SSWI-WS @ _WS-BOUT + !
    _SSWI-WS @ SSEARCH-S-OK ;

\ =====================================================================
\  Internal node, priority, visited table, and callback wrappers
\ =====================================================================

: _WS-NODE  ( nid ws -- addr )
    _WS-NODES + @ SWAP _ND-SIZE * + ;

: _WS-NODE-PRIO  ( nid ws -- prio )
    _WS-NODE DUP _ND-SCORE + @ SWAP _ND-COST + @ - ;

\ Strict total order: higher priority (score - cost) wins;
\ ties are broken by smaller nid (earlier creation order).
: _WS-BETTER?  ( nid-a nid-b ws -- flag )
    >R 2DUP R@ _WS-NODE-PRIO SWAP R> _WS-NODE-PRIO
    2DUP < IF 2DROP 2DROP TRUE EXIT THEN
    > IF 2DROP FALSE EXIT THEN
    < ;

: _WS-WORSE?  ( nid-a nid-b ws -- flag )
    >R SWAP R> _WS-BETTER? ;

: _WS-RESET  ( ws -- )
    0 OVER _WS-NCOUNT + !
    0 OVER _WS-HLEN + !
    -1 OVER _WS-BEST + !
    0 OVER _WS-EXP + !
    0 OVER _WS-BATCHES + !
    0 OVER _WS-AUXLEN + !
    FALSE OVER _WS-CAP-HIT + !
    FALSE OVER _WS-BUD-HIT + !
    -1 OVER _WS-GOAL-NID + !
    DUP _WS-VIS-CAP + @ DUP 0> IF
        _VS-SIZE * SWAP _WS-VIS + @ SWAP 0 FILL
    ELSE
        2DROP
    THEN ;

: _WS-ADD-NODE  ( state parent cost depth ws -- nid )
    >R
    R@ _WS-NCOUNT + @
    DUP 1+ R@ _WS-NCOUNT + !
    DUP R> _WS-NODE >R
    SWAP R@ _ND-DEPTH + !
    SWAP R@ _ND-COST + !
    SWAP R@ _ND-PARENT + !
    SWAP R@ _ND-STATE + !
    0 R> _ND-SCORE + ! ;

: _WS-UPDATE-BEST  ( nid ws -- )
    DUP _WS-BEST + @ DUP 0< IF
        DROP SWAP _WS-BEST + ! EXIT
    THEN
    2 PICK SWAP 2 PICK _WS-BETTER? IF
        _WS-BEST + !
    ELSE
        2DROP
    THEN ;

: _WS-CANCELLED?  ( ws -- flag )
    _WS-PROB + @ DUP _SSPB-CANCEL + @ ?DUP IF
        SWAP _SSPB-CTX + @ SWAP EXECUTE 0<>
    ELSE
        DROP FALSE
    THEN ;

: _WS-GOAL?  ( state ws -- flag )
    _WS-PROB + @ DUP _SSPB-GOAL + @ ?DUP IF
        SWAP _SSPB-CTX + @ SWAP EXECUTE 0<>
    ELSE
        2DROP FALSE
    THEN ;

: _WS-STEP-COST  ( parent-state child-state ws -- cost )
    _WS-PROB + @ DUP _SSPB-COST + @ ?DUP IF
        SWAP _SSPB-CTX + @ SWAP EXECUTE
    ELSE
        DROP 2DROP 0
    THEN ;

: _WS-STATE-KEY  ( state ws -- key has-key? )
    _WS-PROB + @ DUP _SSPB-KEY + @ ?DUP IF
        SWAP _SSPB-CTX + @ SWAP EXECUTE TRUE
    ELSE
        2DROP 0 FALSE
    THEN ;

: _SS-HASH  ( key -- h )
    DUP 30 RSHIFT XOR
    0x2545F4914F6CDD1D *
    DUP 27 RSHIFT XOR ;

VARIABLE _VSC-KEY
VARIABLE _VSC-COST
VARIABLE _VSC-BASE
VARIABLE _VSC-MASK

: _WS-VIS-TRY  ( key cost ws -- accept? )
    DUP _WS-VIS-CAP + @ DUP 0= IF DROP 2DROP DROP TRUE EXIT THEN
    DUP 1- _VSC-MASK !
    SWAP _WS-VIS + @ _VSC-BASE !
    -ROT _VSC-COST ! _VSC-KEY !
    _VSC-KEY @ _SS-HASH _VSC-MASK @ AND
    SWAP 0 ?DO
        DUP _VS-SIZE * _VSC-BASE @ +
        DUP _VS-USED + @ 0= IF
            TRUE OVER _VS-USED + !
            _VSC-KEY @ OVER _VS-KEY + !
            _VSC-COST @ SWAP _VS-COST + !
            DROP TRUE UNLOOP EXIT
        THEN
        DUP _VS-KEY + @ _VSC-KEY @ = IF
            DUP _VS-COST + @ _VSC-COST @ > IF
                _VSC-COST @ SWAP _VS-COST + !
                DROP TRUE UNLOOP EXIT
            THEN
            2DROP FALSE UNLOOP EXIT
        THEN
        DROP 1+ _VSC-MASK @ AND
    LOOP
    DROP FALSE ;

: _WS-VIS-STALE?  ( key cost ws -- stale? )
    DUP _WS-VIS-CAP + @ DUP 0= IF DROP 2DROP DROP FALSE EXIT THEN
    DUP 1- _VSC-MASK !
    SWAP _WS-VIS + @ _VSC-BASE !
    -ROT _VSC-COST ! _VSC-KEY !
    _VSC-KEY @ _SS-HASH _VSC-MASK @ AND
    SWAP 0 ?DO
        DUP _VS-SIZE * _VSC-BASE @ +
        DUP _VS-USED + @ 0= IF 2DROP FALSE UNLOOP EXIT THEN
        DUP _VS-KEY + @ _VSC-KEY @ = IF
            _VS-COST + @ _VSC-COST @ < NIP UNLOOP EXIT
        THEN
        DROP 1+ _VSC-MASK @ AND
    LOOP
    DROP FALSE ;

\ =====================================================================
\  Batch scoring helpers (BEGIN loops only when R holds ws)
\ =====================================================================

: _WS-FILL-ONE-INPUT  ( state slot-idx ws -- )
    >R
    R@ _WS-SCR + @ _SSSCR-FLAGS + @ CHIPLET-SCORER-F-INDEXED AND IF
        SWAP R@ _WS-PROB + @ DUP _SSPB-INDEX + @ ?DUP IF
            SWAP _SSPB-CTX + @ SWAP EXECUTE
        ELSE
            DROP
        THEN
        SWAP 8 * R> _WS-BIN + @ + !
    ELSE
        R@ _WS-SCR + @ _SSSCR-FLAGS + @ CHIPLET-SCORER-ENTRY-BYTES
        * R@ _WS-BIN + @ +
        R> _WS-PROB + @ DUP _SSPB-CTX + @ SWAP _SSPB-FEAT + @ EXECUTE
    THEN ;

: _WS-INPUT-VALID?  ( prob scorer ws -- flag )
    >R
    DUP _SSSCR-FLAGS + @ CHIPLET-SCORER-ENTRY-BYTES
    R> _WS-ENTRY-BYTES + @ U> IF 2DROP FALSE EXIT THEN
    _SSSCR-FLAGS + @ CHIPLET-SCORER-F-INDEXED AND IF
        DROP TRUE
    ELSE
        _SSPB-FEAT + @ 0<>
    THEN ;

: _WS-ZERO-BATCH-IN  ( chunk ws -- )
    DUP _WS-SCR + @ _SSSCR-FLAGS + @ CHIPLET-SCORER-F-INDEXED AND IF
        2DROP EXIT
    THEN
    DUP _WS-BIN + @
    ROT ROT _WS-SCR + @ _SSSCR-FLAGS + @ CHIPLET-SCORER-ENTRY-BYTES *
    0 FILL ;

: _WS-FILL-NODE-BATCH  ( first-nid chunk ws -- )
    2DUP _WS-ZERO-BATCH-IN
    >R 0 BEGIN
        2DUP >
    WHILE
        2 PICK OVER + R@ _WS-NODE _ND-STATE + @
        OVER R@ _WS-FILL-ONE-INPUT
        1+
    REPEAT
    DROP 2DROP R> DROP ;

: _WS-READ-NODE-SCORES  ( first-nid chunk ws -- )
    >R 0 BEGIN
        2DUP >
    WHILE
        R@ _WS-BOUT + @ OVER SSEARCH-SCORE@
        3 PICK 2 PICK + R@ _WS-NODE _ND-SCORE + !
        1+
    REPEAT
    DROP 2DROP R> DROP ;

: _WS-SCORE-RANGE  ( first-nid count ws -- status )
    >R 0 BEGIN
        2DUP >
    WHILE
        2DUP - R@ _WS-MAX-BATCH + @ MIN
        3 PICK 2 PICK + OVER R@ _WS-FILL-NODE-BATCH
        R@ _WS-BIN + @ OVER R@ _WS-BOUT + @ R@ _WS-SCR + @
        SSEARCH-SCORE-BATCH
        1 R@ _WS-BATCHES + +!
        NIP ?DUP IF
            NIP NIP NIP NIP R> DROP EXIT
        THEN
        3 PICK 2 PICK + OVER R@ _WS-READ-NODE-SCORES
        +
    REPEAT
    DROP 2DROP R> DROP SSEARCH-S-OK ;

\ =====================================================================
\  Result publication & path reconstruction
\ =====================================================================

: _WS-WRITE-RESULT  ( status ws -- status )
    >R
    R@ _WS-RES + @ DUP SSEARCH-RESULT-SIZE 0 FILL
    OVER OVER _SSRS-STATUS + !
    R@ _WS-EXP + @ OVER _SSRS-EXPANSIONS + !
    R@ _WS-NCOUNT + @ OVER _SSRS-GENERATED + !
    R@ _WS-BATCHES + @ OVER _SSRS-BATCHES + !
    R@ _WS-BEST + @ DUP 0< IF
        -1 ROT _SSRS-NODE + !
        DROP
    ELSE
        DUP 2 PICK _SSRS-NODE + !
        R@ _WS-NODE
        DUP _ND-STATE + @ 2 PICK _SSRS-STATE + !
        DUP _ND-SCORE + @ 2 PICK _SSRS-SCORE + !
        DUP _ND-COST  + @ 2 PICK _SSRS-COST  + !
        _ND-DEPTH + @ SWAP _SSRS-DEPTH + !
    THEN
    R> DROP ;

VARIABLE _SEP-WS
VARIABLE _SEP-BUF
VARIABLE _SEP-CUR
VARIABLE _SEP-LEN

: SSEARCH-EXTRACT-PATH  ( node-id ws path-buf max-len -- path-len status )
    DUP 0< IF 2DROP 2DROP 0 SSEARCH-S-INVALID EXIT THEN
    2 PICK _SS-WS-VALID? 0= IF 2DROP 2DROP 0 SSEARCH-S-INVALID EXIT THEN
    3 PICK 0< 4 PICK 4 PICK _WS-NCOUNT + @ >= OR IF
        2DROP 2DROP 0 SSEARCH-S-INVALID EXIT
    THEN
    DUP 0> 2 PICK 0= AND IF 2DROP 2DROP 0 SSEARCH-S-INVALID EXIT THEN
    >R _SEP-BUF ! _SEP-WS ! _SEP-CUR !
    0 _SEP-LEN !
    _SEP-CUR @ BEGIN
        DUP 0< 0=
    WHILE
        1 _SEP-LEN +!
        _SEP-LEN @ _SEP-WS @ _WS-NCOUNT + @ > IF
            DROP R> DROP 0 SSEARCH-S-FAILED EXIT
        THEN
        _SEP-WS @ _WS-NODE _ND-PARENT + @
    REPEAT
    DROP
    _SEP-LEN @ R> > IF
        _SEP-LEN @ SSEARCH-S-CAPACITY EXIT
    THEN
    _SEP-LEN @ _SEP-CUR @ SWAP
    BEGIN
        DUP 0>
    WHILE
        1-
        OVER _SEP-WS @ _WS-NODE
        DUP _ND-STATE + @ 2 PICK 8 * _SEP-BUF @ + !
        _ND-PARENT + @
        ROT DROP SWAP
    REPEAT
    2DROP _SEP-LEN @ SSEARCH-S-OK ;

\ =====================================================================
\  Search Form 1: SSEARCH-RANK (top-k deterministic ranking)
\ =====================================================================

\ Strict rank order: (idx-a, scr-a) WORSE than (idx-b, scr-b)
\ iff scr-a < scr-b OR (scr-a = scr-b AND idx-a > idx-b).
: _RANK-PAIR-WORSE?  ( idx-a scr-a idx-b scr-b -- flag )
    ROT 2DUP > IF 2DROP 2DROP TRUE EXIT THEN
    < IF 2DROP FALSE EXIT THEN
    > ;

: _RANK-SLOT-WORSE?  ( pos-a pos-b ws -- flag )
    >R
    OVER 8 * R@ _WS-RANK-IDX + @ + @
    2 PICK 8 * R@ _WS-RANK-SCR + @ + @
    2 PICK 8 * R@ _WS-RANK-IDX + @ + @
    3 PICK 8 * R> _WS-RANK-SCR + @ + @
    _RANK-PAIR-WORSE?
    NIP NIP ;

: _RANK-SWAP  ( pos-a pos-b ws -- )
    >R
    2DUP 8 * R@ _WS-RANK-IDX + @ + SWAP 8 * R@ _WS-RANK-IDX + @ +
    2DUP @ >R @ SWAP ! R> SWAP !
    8 * R@ _WS-RANK-SCR + @ + SWAP 8 * R> _WS-RANK-SCR + @ +
    2DUP @ >R @ SWAP ! R> SWAP ! ;

VARIABLE _RKS-WS
VARIABLE _RKS-LEN
VARIABLE _RKS-POS
VARIABLE _RKS-WORST

: _RANK-SIFT-UP  ( pos ws -- )
    _RKS-WS ! _RKS-POS !
    BEGIN
        _RKS-POS @ 0>
    WHILE
        _RKS-POS @ 1- 1 RSHIFT
        _RKS-POS @ OVER _RKS-WS @ _RANK-SLOT-WORSE? IF
            _RKS-POS @ OVER _RKS-WS @ _RANK-SWAP
            _RKS-POS !
        ELSE
            DROP EXIT
        THEN
    REPEAT ;

: _RANK-SIFT-DOWN  ( pos len ws -- )
    _RKS-WS ! _RKS-LEN ! _RKS-POS !
    BEGIN
        _RKS-POS @ 2* 1+ DUP _RKS-LEN @ <
    WHILE
        _RKS-POS @ _RKS-WORST !
        DUP _RKS-WORST @ _RKS-WS @ _RANK-SLOT-WORSE? IF
            DUP _RKS-WORST !
        THEN
        1+ DUP _RKS-LEN @ < IF
            DUP _RKS-WORST @ _RKS-WS @ _RANK-SLOT-WORSE? IF
                DUP _RKS-WORST !
            THEN
        THEN
        DROP
        _RKS-WORST @ _RKS-POS @ = IF EXIT THEN
        _RKS-POS @ _RKS-WORST @ _RKS-WS @ _RANK-SWAP
        _RKS-WORST @ _RKS-POS !
    REPEAT
    DROP ;

: _RANK-OFFER  ( orig-idx score ws -- )
    >R
    R@ _WS-RANK-LEN + @ R@ _WS-RANK-K + @ < IF
        R@ _WS-RANK-LEN + @
        SWAP OVER 8 * R@ _WS-RANK-SCR + @ + !
        SWAP OVER 8 * R@ _WS-RANK-IDX + @ + !
        DUP 1+ R@ _WS-RANK-LEN + !
        R> _RANK-SIFT-UP EXIT
    THEN
    \ Compare root (worst of current top-k) against (orig-idx, score).
    R@ _WS-RANK-IDX + @ @
    R@ _WS-RANK-SCR + @ @
    3 PICK 3 PICK _RANK-PAIR-WORSE? IF
        R@ _WS-RANK-SCR + @ !
        R@ _WS-RANK-IDX + @ !
        0 R@ _WS-RANK-LEN + @ R> _RANK-SIFT-DOWN
    ELSE
        2DROP R> DROP
    THEN ;

: _RANK-SORT-FINISH  ( ws -- )
    >R
    R@ _WS-RANK-LEN + @
    BEGIN
        DUP 1 >
    WHILE
        1-
        0 OVER R@ _RANK-SWAP
        0 OVER R@ _RANK-SIFT-DOWN
    REPEAT
    DROP R> DROP ;

: _WS-FILL-STATE-BATCH  ( states-addr base-idx chunk ws -- )
    2DUP _WS-ZERO-BATCH-IN
    >R 0 BEGIN
        2DUP >
    WHILE
        \ ( states base chunk i )  R: ws
        3 PICK 3 PICK 2 PICK + 8 * + @
        OVER R@ _WS-FILL-ONE-INPUT
        1+
    REPEAT
    DROP DROP 2DROP R> DROP ;

: SSEARCH-RANK  ( states-addr n problem scorer k out-indices out-scores ws -- out-count status )
    DUP _SS-WS-VALID? 0= IF 2DROP 2DROP 2DROP 2DROP 0 SSEARCH-S-INVALID EXIT THEN
    >R
    R@ _WS-RANK-SCR + !
    R@ _WS-RANK-IDX + !
    R@ _WS-RANK-K   + !
    R@ _WS-SCR      + !
    R@ _WS-PROB     + !
    \ Stack: ( states-addr n )  R: ws
    DUP 0< R@ _WS-RANK-K + @ 0< OR IF
        2DROP R> DROP 0 SSEARCH-S-INVALID EXIT
    THEN
    R@ _WS-PROB + @ _SS-PROBLEM-VALID? 0=
    R@ _WS-SCR  + @ _SS-SCORER-VALID?  0= OR IF
        2DROP R> DROP 0 SSEARCH-S-INVALID EXIT
    THEN
    R@ _WS-PROB + @ R@ _WS-SCR + @ R@ _WS-INPUT-VALID? 0= IF
        2DROP R> DROP 0 SSEARCH-S-INVALID EXIT
    THEN
    DUP 0= R@ _WS-RANK-K + @ 0= OR IF
        2DROP R> DROP 0 SSEARCH-S-OK EXIT
    THEN
    OVER 0= R@ _WS-RANK-IDX + @ 0= OR R@ _WS-RANK-SCR + @ 0= OR IF
        2DROP R> DROP 0 SSEARCH-S-INVALID EXIT
    THEN
    0 R@ _WS-RANK-LEN + !
    0 R@ _WS-BATCHES + !
    0 BEGIN
        2DUP >
    WHILE
        \ ( states n done )  R: ws
        R@ _WS-CANCELLED? IF
            DROP 2DROP R@ _RANK-SORT-FINISH
            R> _WS-RANK-LEN + @ SSEARCH-S-CANCELLED EXIT
        THEN
        2DUP - R@ _WS-MAX-BATCH + @ MIN
        \ ( states n done chunk )
        3 PICK 2 PICK 2 PICK R@ _WS-FILL-STATE-BATCH
        R@ _WS-BIN + @ OVER R@ _WS-BOUT + @ R@ _WS-SCR + @
        SSEARCH-SCORE-BATCH
        1 R@ _WS-BATCHES + +!
        NIP ?DUP IF
            NIP NIP NIP NIP R> DROP 0 SWAP EXIT
        THEN
        \ Offer each scored item in chunk to top-k heap.
        0 BEGIN
            2DUP >
        WHILE
            \ ( states n done chunk i )
            2 PICK OVER +
            R@ _WS-BOUT + @ 2 PICK SSEARCH-SCORE@
            R@ _RANK-OFFER
            1+
        REPEAT
        DROP +
    REPEAT
    DROP 2DROP
    R@ _RANK-SORT-FINISH
    R> _WS-RANK-LEN + @ SSEARCH-S-OK ;

\ =====================================================================
\  Node Priority Heaps (Frontier max-heap & Beam worst-on-top heap)
\ =====================================================================

VARIABLE _NH-WS
VARIABLE _NH-ARR
VARIABLE _NH-LEN
VARIABLE _NH-POS
VARIABLE _NH-SEL

: _NH-SWAP  ( p1 p2 arr -- )
    >R
    8 * R@ + SWAP 8 * R> +
    2DUP @ >R @ SWAP ! R> SWAP ! ;

\ --- Frontier max-heap (best node at index 0) ---

: _WS-FHEAP-PUSH  ( nid ws -- )
    _NH-WS !
    _NH-WS @ _WS-FRONTIER + @ _NH-ARR !
    _NH-WS @ _WS-HLEN + @ DUP _NH-POS !
    DUP 1+ _NH-WS @ _WS-HLEN + !
    8 * _NH-ARR @ + !
    BEGIN
        _NH-POS @ 0>
    WHILE
        _NH-POS @ 1- 1 RSHIFT
        _NH-POS @ 8 * _NH-ARR @ + @
        OVER 8 * _NH-ARR @ + @
        _NH-WS @ _WS-BETTER? IF
            _NH-POS @ OVER _NH-ARR @ _NH-SWAP
            _NH-POS !
        ELSE
            DROP EXIT
        THEN
    REPEAT ;

: _WS-FHEAP-SIFT-DOWN  ( pos len ws -- )
    _NH-WS ! _NH-LEN ! _NH-POS !
    _NH-WS @ _WS-FRONTIER + @ _NH-ARR !
    BEGIN
        _NH-POS @ 2* 1+ DUP _NH-LEN @ <
    WHILE
        _NH-POS @ _NH-SEL !
        DUP 8 * _NH-ARR @ + @
        _NH-SEL @ 8 * _NH-ARR @ + @
        _NH-WS @ _WS-BETTER? IF DUP _NH-SEL ! THEN
        1+ DUP _NH-LEN @ < IF
            DUP 8 * _NH-ARR @ + @
            _NH-SEL @ 8 * _NH-ARR @ + @
            _NH-WS @ _WS-BETTER? IF DUP _NH-SEL ! THEN
        THEN
        DROP
        _NH-SEL @ _NH-POS @ = IF EXIT THEN
        _NH-POS @ _NH-SEL @ _NH-ARR @ _NH-SWAP
        _NH-SEL @ _NH-POS !
    REPEAT
    DROP ;

: _WS-FHEAP-POP  ( ws -- nid )
    DUP _WS-FRONTIER + @ @ >R
    DUP _WS-HLEN + @ 1- 2DUP SWAP _WS-HLEN + !
    DUP 0> IF
        DUP 8 * 2 PICK _WS-FRONTIER + @ + @
        2 PICK _WS-FRONTIER + @ !
        0 SWAP ROT _WS-FHEAP-SIFT-DOWN
    ELSE
        2DROP
    THEN
    R> ;

\ --- Beam worst-on-top min-heap in AUX (worst of top-w at index 0) ---

: _WS-BHEAP-SIFT-UP  ( pos ws -- )
    _NH-WS ! _NH-POS !
    _NH-WS @ _WS-AUX + @ _NH-ARR !
    BEGIN
        _NH-POS @ 0>
    WHILE
        _NH-POS @ 1- 1 RSHIFT
        _NH-POS @ 8 * _NH-ARR @ + @
        OVER 8 * _NH-ARR @ + @
        _NH-WS @ _WS-WORSE? IF
            _NH-POS @ OVER _NH-ARR @ _NH-SWAP
            _NH-POS !
        ELSE
            DROP EXIT
        THEN
    REPEAT ;

: _WS-BHEAP-SIFT-DOWN  ( pos len ws -- )
    _NH-WS ! _NH-LEN ! _NH-POS !
    _NH-WS @ _WS-AUX + @ _NH-ARR !
    BEGIN
        _NH-POS @ 2* 1+ DUP _NH-LEN @ <
    WHILE
        _NH-POS @ _NH-SEL !
        DUP 8 * _NH-ARR @ + @
        _NH-SEL @ 8 * _NH-ARR @ + @
        _NH-WS @ _WS-WORSE? IF DUP _NH-SEL ! THEN
        1+ DUP _NH-LEN @ < IF
            DUP 8 * _NH-ARR @ + @
            _NH-SEL @ 8 * _NH-ARR @ + @
            _NH-WS @ _WS-WORSE? IF DUP _NH-SEL ! THEN
        THEN
        DROP
        _NH-SEL @ _NH-POS @ = IF EXIT THEN
        _NH-POS @ _NH-SEL @ _NH-ARR @ _NH-SWAP
        _NH-SEL @ _NH-POS !
    REPEAT
    DROP ;

: _WS-BHEAP-OFFER  ( nid width ws -- )
    >R
    R@ _WS-AUXLEN + @ OVER < IF
        DROP
        R@ _WS-AUXLEN + @
        SWAP OVER 8 * R@ _WS-AUX + @ + !
        DUP 1+ R@ _WS-AUXLEN + !
        R> _WS-BHEAP-SIFT-UP EXIT
    THEN
    DROP
    DUP R@ _WS-AUX + @ @ R@ _WS-BETTER? IF
        R@ _WS-AUX + @ !
        0 R@ _WS-AUXLEN + @ R> _WS-BHEAP-SIFT-DOWN
    ELSE
        DROP R> DROP
    THEN ;

: _WS-BHEAP-FINISH-TO-FRONTIER  ( ws -- )
    >R
    R@ _WS-AUXLEN + @
    BEGIN
        DUP 1 >
    WHILE
        1-
        0 OVER R@ _WS-AUX + @ _NH-SWAP
        0 OVER R@ _WS-BHEAP-SIFT-DOWN
    REPEAT
    DROP
    R@ _WS-AUXLEN + @ DUP R@ _WS-HLEN + !
    DUP 0> IF
        8 * R@ _WS-AUX + @ R@ _WS-FRONTIER + @ ROT MOVE
    ELSE
        DROP
    THEN
    R> DROP ;

\ =====================================================================
\  Shared parent expansion helper
\ =====================================================================

: _WS-EXPAND-ONE  ( p-nid ws -- status )
    >R
    DUP R@ _WS-NODE _ND-STATE + @
    R@ _WS-CHBUF + @
    R@ _WS-MAX-CHILDREN + @
    R@ _WS-PROB + @ DUP _SSPB-CTX + @ SWAP _SSPB-EXPAND + @ EXECUTE
    DUP 0< IF 2DROP R> DROP SSEARCH-S-FAILED EXIT THEN
    DUP R@ _WS-MAX-CHILDREN + @ > IF 2DROP R> DROP SSEARCH-S-CAPACITY EXIT THEN
    1 R@ _WS-EXP + +!
    \ Stack: ( p-nid n-ch )  R: ws
    0 BEGIN
        2DUP >
    WHILE
        \ ( p-nid n-ch ci )  R: ws
        DUP 8 * R@ _WS-CHBUF + @ + @
        \ ( p-nid n-ch ci c-state )
        3 PICK R@ _WS-NODE _ND-STATE + @ OVER R@ _WS-STEP-COST
        4 PICK R@ _WS-NODE _ND-COST + @ +
        \ ( p-nid n-ch ci c-state c-cost )
        OVER R@ _WS-STATE-KEY IF
            OVER R@ _WS-VIS-TRY 0= IF
                2DROP
            ELSE
                R@ _WS-NCOUNT + @ R@ _WS-MAX-NODES + @ >= IF
                    2DROP TRUE R@ _WS-CAP-HIT + !
                    DROP 2DROP R> DROP SSEARCH-S-OK EXIT
                THEN
                \ Add node: ( c-state p-nid c-cost p-depth+1 ws )
                SWAP 4 PICK ROT
                5 PICK R@ _WS-NODE _ND-DEPTH + @ 1+
                R@ _WS-ADD-NODE DROP
            THEN
        ELSE
            DROP
            R@ _WS-NCOUNT + @ R@ _WS-MAX-NODES + @ >= IF
                2DROP TRUE R@ _WS-CAP-HIT + !
                DROP 2DROP R> DROP SSEARCH-S-OK EXIT
            THEN
            SWAP 4 PICK ROT
            5 PICK R@ _WS-NODE _ND-DEPTH + @ 1+
            R@ _WS-ADD-NODE DROP
        THEN
        1+
    REPEAT
    DROP 2DROP R> DROP SSEARCH-S-OK ;

\ Common search initialization: validates, binds ws, creates & scores root.
\ Returns TRUE if search finished immediately (status already in result),
\ FALSE to continue searching.
: _WS-SEARCH-START  ( root-state problem scorer budget ws result -- status done? )
    DUP 0= OVER 7 AND OR IF
        2DROP 2DROP 2DROP SSEARCH-S-INVALID TRUE EXIT
    THEN
    OVER _SS-WS-VALID? 0= IF
        2DROP 2DROP 2DROP SSEARCH-S-INVALID TRUE EXIT
    THEN
    2 PICK 0= 3 PICK 7 AND OR IF
        2DROP 2DROP 2DROP SSEARCH-S-INVALID TRUE EXIT
    THEN
    SWAP >R
    R@ _WS-RES  + !
    R@ _WS-BUD  + !
    R@ _WS-SCR  + !
    R@ _WS-PROB + !
    R@ _WS-PROB + @ _SS-PROBLEM-VALID? 0=
    R@ _WS-SCR  + @ _SS-SCORER-VALID?  0= OR
    R@ _WS-MAX-NODES + @ 1 < OR
    R@ _WS-PROB + @ _SSPB-EXPAND + @ 0= OR
    R@ _WS-BUD  + @ _SSBG-MAX-EXP + @ 0< OR
    R@ _WS-BUD  + @ _SSBG-MAX-DEPTH + @ 0< OR IF
        DROP SSEARCH-S-INVALID R> _WS-WRITE-RESULT TRUE EXIT
    THEN
    R@ _WS-PROB + @ R@ _WS-SCR + @ R@ _WS-INPUT-VALID? 0= IF
        DROP SSEARCH-S-INVALID R> _WS-WRITE-RESULT TRUE EXIT
    THEN
    R@ _WS-RESET
    DUP -1 0 0 R@ _WS-ADD-NODE DROP
    0 1 R@ _WS-SCORE-RANGE ?DUP IF
        NIP R> _WS-WRITE-RESULT TRUE EXIT
    THEN
    0 R@ _WS-BEST + !
    DUP R@ _WS-STATE-KEY IF
        0 R@ _WS-VIS-TRY DROP
    ELSE
        DROP
    THEN
    R@ _WS-GOAL? IF
        SSEARCH-S-GOAL R> _WS-WRITE-RESULT TRUE EXIT
    THEN
    R> DROP SSEARCH-S-OK FALSE ;

\ =====================================================================
\  Search Form 2: SSEARCH-BEAM
\ =====================================================================

: _WS-BEAM-EXPAND-LEVEL  ( ws -- status )
    >R
    R@ _WS-NCOUNT + @ R@ _WS-FIRST-CH + !
    FALSE R@ _WS-CAP-HIT + !
    FALSE R@ _WS-BUD-HIT + !
    0 BEGIN
        DUP R@ _WS-HLEN + @ <
    WHILE
        R@ _WS-EXP + @ R@ _WS-BUD + @ _SSBG-MAX-EXP + @ >= IF
            TRUE R@ _WS-BUD-HIT + !
            DROP R> DROP SSEARCH-S-OK EXIT
        THEN
        DUP 8 * R@ _WS-FRONTIER + @ + @
        R@ _WS-EXPAND-ONE ?DUP IF
            NIP R> DROP EXIT
        THEN
        R@ _WS-CAP-HIT + @ IF
            DROP R> DROP SSEARCH-S-OK EXIT
        THEN
        1+
    REPEAT
    DROP R> DROP SSEARCH-S-OK ;

: _WS-BEAM-SCAN-CHILDREN  ( ws -- )
    >R
    -1 R@ _WS-GOAL-NID + !
    0 R@ _WS-AUXLEN + !
    R@ _WS-FIRST-CH + @ BEGIN
        DUP R@ _WS-NCOUNT + @ <
    WHILE
        DUP R@ _WS-UPDATE-BEST
        DUP R@ _WS-NODE _ND-STATE + @ R@ _WS-GOAL? IF
            R@ _WS-GOAL-NID + @ DUP 0< IF
                DROP DUP R@ _WS-GOAL-NID + !
            ELSE
                2DUP R@ _WS-BETTER? IF
                    DROP DUP R@ _WS-GOAL-NID + !
                ELSE
                    DROP
                THEN
            THEN
        THEN
        DUP R@ _WS-BUD + @ _SSBG-WIDTH + @ R@ _WS-BHEAP-OFFER
        1+
    REPEAT
    DROP R> DROP ;

: SSEARCH-BEAM  ( root-state problem scorer budget ws result -- status )
    OVER >R
    _WS-SEARCH-START IF R> DROP EXIT THEN
    DROP
    R@ _WS-BUD + @ _SSBG-WIDTH + @ 1 < IF
        SSEARCH-S-INVALID R> _WS-WRITE-RESULT EXIT
    THEN
    0 R@ _WS-FRONTIER + @ !
    1 R@ _WS-HLEN + !
    0 R@ _WS-CUR-DEPTH + !
    BEGIN
        R@ _WS-CUR-DEPTH + @ R@ _WS-BUD + @ _SSBG-MAX-DEPTH + @ <
    WHILE
        R@ _WS-CANCELLED? IF
            SSEARCH-S-CANCELLED R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-HLEN + @ 0= IF
            SSEARCH-S-EMPTY R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-BEAM-EXPAND-LEVEL ?DUP IF
            R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-NCOUNT + @ R@ _WS-FIRST-CH + @ -
        DUP 0= IF
            DROP
            R@ _WS-CAP-HIT + @ IF SSEARCH-S-CAPACITY R> _WS-WRITE-RESULT EXIT THEN
            R@ _WS-BUD-HIT + @ IF SSEARCH-S-BUDGET R> _WS-WRITE-RESULT EXIT THEN
            SSEARCH-S-EMPTY R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-FIRST-CH + @ SWAP R@ _WS-SCORE-RANGE ?DUP IF
            R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-BEAM-SCAN-CHILDREN
        R@ _WS-GOAL-NID + @ DUP 0< 0= IF
            R@ _WS-BEST + !
            SSEARCH-S-GOAL R> _WS-WRITE-RESULT EXIT
        THEN
        DROP
        R@ _WS-CAP-HIT + @ IF SSEARCH-S-CAPACITY R> _WS-WRITE-RESULT EXIT THEN
        R@ _WS-BUD-HIT + @ IF SSEARCH-S-BUDGET R> _WS-WRITE-RESULT EXIT THEN
        R@ _WS-BHEAP-FINISH-TO-FRONTIER
        1 R@ _WS-CUR-DEPTH + +!
    REPEAT
    SSEARCH-S-OK R> _WS-WRITE-RESULT ;

\ =====================================================================
\  Search Form 3: SSEARCH-BEST-FIRST
\ =====================================================================

: _WS-NODE-STALE?  ( nid ws -- flag )
    >R
    R@ _WS-NODE
    DUP _ND-STATE + @ R@ _WS-STATE-KEY IF
        SWAP _ND-COST + @ R> _WS-VIS-STALE?
    ELSE
        2DROP R> DROP FALSE
    THEN ;

: _WS-BF-POP-BATCH  ( ws -- status )
    >R
    0 R@ _WS-AUXLEN + !
    R@ _WS-BUD + @ _SSBG-MAX-EXP + @ R@ _WS-EXP + @ - 0 MAX
    R@ _WS-BUD + @ _SSBG-BATCH + @ MIN
    \ Stack: ( want )  R: ws
    BEGIN
        R@ _WS-HLEN + @ 0>
    WHILE
        R@ _WS-FHEAP-POP
        DUP R@ _WS-NODE-STALE? IF
            DROP
        ELSE
            DUP R@ _WS-NODE _ND-STATE + @ R@ _WS-GOAL? IF
                R@ _WS-BEST + !
                DROP R> DROP SSEARCH-S-GOAL EXIT
            THEN
            OVER 0= IF
                2DROP R> DROP SSEARCH-S-BUDGET EXIT
            THEN
            R@ _WS-AUXLEN + @
            SWAP OVER 8 * R@ _WS-AUX + @ + !
            1+ DUP R@ _WS-AUXLEN + !
            OVER >= IF
                DROP R> DROP SSEARCH-S-OK EXIT
            THEN
        THEN
    REPEAT
    DROP
    R@ _WS-AUXLEN + @ 0= IF
        R> DROP SSEARCH-S-EMPTY
    ELSE
        R> DROP SSEARCH-S-OK
    THEN ;

: _WS-BF-EXPAND-BATCH  ( ws -- status )
    >R
    R@ _WS-NCOUNT + @ R@ _WS-FIRST-CH + !
    FALSE R@ _WS-CAP-HIT + !
    0 BEGIN
        DUP R@ _WS-AUXLEN + @ <
    WHILE
        DUP 8 * R@ _WS-AUX + @ + @
        R@ _WS-BUD + @ _SSBG-MAX-DEPTH + @ DUP 0> IF
            OVER R@ _WS-NODE _ND-DEPTH + @ <=
        ELSE
            DROP FALSE
        THEN
        IF
            DROP
        ELSE
            R@ _WS-EXPAND-ONE ?DUP IF
                NIP R> DROP EXIT
            THEN
            R@ _WS-CAP-HIT + @ IF
                DROP R> DROP SSEARCH-S-OK EXIT
            THEN
        THEN
        1+
    REPEAT
    DROP R> DROP SSEARCH-S-OK ;

: _WS-BF-PUSH-CHILDREN  ( ws -- )
    >R
    R@ _WS-FIRST-CH + @ BEGIN
        DUP R@ _WS-NCOUNT + @ <
    WHILE
        DUP R@ _WS-UPDATE-BEST
        DUP R@ _WS-FHEAP-PUSH
        1+
    REPEAT
    DROP R> DROP ;

: SSEARCH-BEST-FIRST  ( root-state problem scorer budget ws result -- status )
    OVER >R
    _WS-SEARCH-START IF R> DROP EXIT THEN
    DROP
    R@ _WS-BUD + @ _SSBG-BATCH + @ 1 < IF
        SSEARCH-S-INVALID R> _WS-WRITE-RESULT EXIT
    THEN
    0 R@ _WS-FHEAP-PUSH
    BEGIN
        R@ _WS-CANCELLED? IF
            SSEARCH-S-CANCELLED R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-BF-POP-BATCH
        DUP SSEARCH-S-OK <> IF
            R> _WS-WRITE-RESULT EXIT
        THEN
        DROP
        R@ _WS-BF-EXPAND-BATCH ?DUP IF
            R> _WS-WRITE-RESULT EXIT
        THEN
        R@ _WS-NCOUNT + @ R@ _WS-FIRST-CH + @ -
        DUP 0> IF
            R@ _WS-FIRST-CH + @ SWAP R@ _WS-SCORE-RANGE ?DUP IF
                R> _WS-WRITE-RESULT EXIT
            THEN
            R@ _WS-BF-PUSH-CHILDREN
        ELSE
            DROP
        THEN
        R@ _WS-CAP-HIT + @ IF
            SSEARCH-S-CAPACITY R> _WS-WRITE-RESULT EXIT
        THEN
    AGAIN ;
