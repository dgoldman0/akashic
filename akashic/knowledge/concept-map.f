\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  concept-map.f - Caller-bounded Study concept map & link suggestions
\ =====================================================================
\  Implements a caller-bounded knowledge graph for Study (Parts 9d & 9f):
\    - Concepts with IDs 1..max-concepts, UTF-8 titles (<= 64 B),
\      source document URI (<= 128 B) and revision provenance,
\      deterministic 64-byte signed 8-bit text feature vectors
\      (CMAP-VECTORIZE-TEXT), and optional LM-1 managed-data handles
\      created inside short CHIPLET-OBJ-OPEN/CLOSE windows when
\      CHIPLET-MANAGED? is true.
\    - Typed undirected/directed links with duplicate prevention,
\      degree, shared-neighbor count, and 2-hop reachability queries.
\    - Score-guided link suggestions (CMAP-SUGGEST-LINKS) combining
\      hardware-scored vector similarity via SSEARCH-KERNEL-SIMILAR
\      (registered under the map's owner token via
\      CHIPLET-SCORER-REGISTER) with graph & provenance features
\      [sim, shared, hop2, cooccur] ranked by SSEARCH-RANK.
\    - Deterministic on-machine preference learning (CMAP-FEEDBACK via
\      SSEARCH-LEARN-MARGIN-STEP) and CMAP-RESET-WEIGHTS.
\    - Clean resource teardown (CMAP-CLOSE) unregistering the scorer
\      via CHIPLET-SCORER-UNREGISTER and releasing any managed handles.
\
\  Prefix: CMAP- (public), _CM- / _CMC- / _CML- / _CMV- (internal)
\ =====================================================================

PROVIDED akashic-concept-map

REQUIRE ../runtime/chiplet-bridge.f
REQUIRE ../search/scored-search.f
REQUIRE ../utils/memory-span.f

\ =====================================================================
\  Status codes, relation kinds, and default weights
\ =====================================================================

0 CONSTANT CMAP-S-OK
1 CONSTANT CMAP-S-INVALID
2 CONSTANT CMAP-S-CAPACITY
3 CONSTANT CMAP-S-FULL
4 CONSTANT CMAP-S-NOT-FOUND
5 CONSTANT CMAP-S-DUP
6 CONSTANT CMAP-S-OWNER
7 CONSTANT CMAP-S-SCORER
8 CONSTANT CMAP-S-CLOSED

1 CONSTANT CMAP-REL-RELATED
2 CONSTANT CMAP-REL-ORBITS
3 CONSTANT CMAP-REL-PART-OF
4 CONSTANT CMAP-REL-DERIVES
5 CONSTANT CMAP-REL-CONTRASTS

64  CONSTANT CMAP-TITLE-MAX
128 CONSTANT CMAP-URI-MAX
64  CONSTANT CMAP-VEC-BYTES

\ Shipped hand-set signed 8-bit weights for [sim, shared, hop2, cooccur].
20 CONSTANT CMAP-DEF-W-SIM
14 CONSTANT CMAP-DEF-W-SHARED
10 CONSTANT CMAP-DEF-W-HOP2
12 CONSTANT CMAP-DEF-W-COOCCUR

0x434D415056313030 CONSTANT _CM-MAGIC  \ "CMAPV100"
5 CONSTANT _CM-OBJ-NIL                 \ LM-1 managed-data NIL tag

\ =====================================================================
\  Record and header layouts
\ =====================================================================

\ Concept record (232 bytes = 29 cells)
  0 CONSTANT _CMC-ID
  8 CONSTANT _CMC-TITLE-LEN
 16 CONSTANT _CMC-URI-LEN
 24 CONSTANT _CMC-SRC-REV
 32 CONSTANT _CMC-HANDLE
 40 CONSTANT _CMC-TITLE
104 CONSTANT _CMC-URI
232 CONSTANT _CMC-SIZE

\ Link record (40 bytes = 5 cells)
 0 CONSTANT _CML-SRC
 8 CONSTANT _CML-DST
16 CONSTANT _CML-REL
24 CONSTANT _CML-WEIGHT
32 CONSTANT _CML-ACCEPTED
40 CONSTANT _CML-SIZE

\ Map header (704 bytes = 11 * 64, 64-byte aligned at start)
  0 CONSTANT _CM-HDR-MAGIC
  8 CONSTANT _CM-HDR-SELF
 16 CONSTANT _CM-HDR-TOTAL
 24 CONSTANT _CM-HDR-MAX-C
 32 CONSTANT _CM-HDR-MAX-L
 40 CONSTANT _CM-HDR-COUNT-C
 48 CONSTANT _CM-HDR-COUNT-L
 56 CONSTANT _CM-HDR-OID
 64 CONSTANT _CM-HDR-OGEN
 72 CONSTANT _CM-HDR-SIM-KID
 80 CONSTANT _CM-HDR-VECS
 88 CONSTANT _CM-HDR-CONCEPTS
 96 CONSTANT _CM-HDR-LINKS
104 CONSTANT _CM-HDR-CAND-IDS
112 CONSTANT _CM-HDR-SIM-IDXS
120 CONSTANT _CM-HDR-SIM-OUT
128 CONSTANT _CM-HDR-SIM-SCR
136 CONSTANT _CM-HDR-RANK-IDX
144 CONSTANT _CM-HDR-WS
152 CONSTANT _CM-HDR-TARGET
160 CONSTANT _CM-HDR-SIM-P       \ SSEARCH-SIMILAR-SIZE (48)
208 CONSTANT _CM-HDR-SIM-S       \ SSEARCH-SCORER-SIZE  (48)
256 CONSTANT _CM-HDR-LIN-P       \ SSEARCH-LINEAR-SIZE  (40)
296 CONSTANT _CM-HDR-LIN-S       \ SSEARCH-SCORER-SIZE  (48)
344 CONSTANT _CM-HDR-PROB        \ SSEARCH-PROBLEM-SIZE (72)
416 CONSTANT _CM-HDR-WS-RAW
424 CONSTANT _CM-HDR-WS-LEN
448 CONSTANT _CM-HDR-QUERY       \ 64-byte aligned query tile
512 CONSTANT _CM-HDR-WEIGHTS     \ 64-byte aligned 4-weight tile
576 CONSTANT _CM-HDR-POS-ROW     \ 64-byte aligned feedback pos row
640 CONSTANT _CM-HDR-NEG-ROW     \ 64-byte aligned feedback neg row
704 CONSTANT _CM-HDR-SIZE

\ =====================================================================
\  Deterministic 64-byte text vectorizer (CMAP-VECTORIZE-TEXT)
\ =====================================================================

CREATE _CMV-ACC 64 CELLS ALLOT
CREATE _CMV-WORD 64 ALLOT
VARIABLE _CMV-WLEN

: _CM-LOWER  ( c -- c' )
    DUP [CHAR] A >= OVER [CHAR] Z <= AND IF 32 + THEN ;

: _CM-ALNUM?  ( c -- flag )
    DUP [CHAR] a >= OVER [CHAR] z <= AND
    OVER [CHAR] 0 >= ROT [CHAR] 9 <= AND OR ;

: _CM-FNV1A  ( addr len -- hash )
    0xCBF29CE484222325
    SWAP 0 ?DO
        OVER I + C@ XOR
        0x100000001B3 *
    LOOP
    NIP ;

: _CM-ACC-ADD  ( hash weight -- )
    OVER 0x100 AND IF NEGATE THEN
    SWAP 63 AND CELLS _CMV-ACC + +! ;

: _CM-FLUSH-WORD  ( len -- )
    DUP 2 < IF DROP EXIT THEN
    _CMV-WORD OVER _CM-FNV1A
    DUP 4 _CM-ACC-ADD
    10 RSHIFT 3 _CM-ACC-ADD
    DUP 3 >= IF
        2 - 0 ?DO
            _CMV-WORD I + 3 _CM-FNV1A 2 _CM-ACC-ADD
        LOOP
    ELSE
        DROP
    THEN ;

: CMAP-VECTORIZE-TEXT  ( text-a text-u out-64 -- )
    DUP 0= IF DROP 2DROP EXIT THEN
    _CMV-ACC 64 CELLS 0 FILL
    0 _CMV-WLEN !
    >R
    DUP 0> OVER 0<> AND IF
        0 ?DO
            DUP I + C@ _CM-LOWER
            DUP _CM-ALNUM? IF
                _CMV-WLEN @ 64 < IF
                    _CMV-WORD _CMV-WLEN @ + C!
                    1 _CMV-WLEN +!
                ELSE
                    DROP
                THEN
            ELSE
                DROP
                _CMV-WLEN @ _CM-FLUSH-WORD
                0 _CMV-WLEN !
            THEN
        LOOP
        DROP
    ELSE
        2DROP
    THEN
    _CMV-WLEN @ _CM-FLUSH-WORD
    0 _CMV-WLEN !
    R>
    64 0 ?DO
        _CMV-ACC I CELLS + @ -64 MAX 64 MIN 0xFF AND
        OVER I + C!
    LOOP
    DROP ;

\ =====================================================================
\  Alignment, validation, measurement, and initialization
\ =====================================================================

: _CM-ALIGN64  ( n -- n' )
    63 + 63 INVERT AND ;

: _CM-WS-BYTES  ( -- bytes )
    0 0 64 64 SSEARCH-WS-BYTES ;

: _CM-SIM-OUT-BYTES  ( max-c -- bytes )
    63 + 64 / 256 * ;

: CMAP-MEASURE  ( max-concepts max-links -- bytes )
    OVER 1 < OVER 0< OR IF 2DROP 0 EXIT THEN
    _CML-SIZE * >R
    DUP 64 *
    OVER _CM-SIM-OUT-BYTES +
    OVER _CMC-SIZE * +
    SWAP 32 * +
    R> +
    _CM-HDR-SIZE + 64 +
    _CM-WS-BYTES + 128 + ;

: CMAP-VALID?  ( map -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP 63 AND IF DROP FALSE EXIT THEN
    DUP _CM-HDR-MAGIC + @ _CM-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _CM-HDR-SELF + @ = ;

: _CM-CONCEPT  ( id map -- rec )
    _CM-HDR-CONCEPTS + @ SWAP 1- _CMC-SIZE * + ;

: _CM-VEC  ( id map -- vec )
    _CM-HDR-VECS + @ SWAP 1- CMAP-VEC-BYTES * + ;

: _CM-LINK  ( idx map -- rec )
    _CM-HDR-LINKS + @ SWAP _CML-SIZE * + ;

: _CM-ID-OK?  ( id map -- flag )
    OVER 1 < IF 2DROP FALSE EXIT THEN
    _CM-HDR-COUNT-C + @ <= ;

: CMAP-RESET-WEIGHTS  ( map -- status )
    DUP CMAP-VALID? 0= IF DROP CMAP-S-INVALID EXIT THEN
    _CM-HDR-WEIGHTS +
    DUP 64 0 FILL
    CMAP-DEF-W-SIM     OVER 0 + C!
    CMAP-DEF-W-SHARED  OVER 1 + C!
    CMAP-DEF-W-HOP2    OVER 2 + C!
    CMAP-DEF-W-COOCCUR SWAP 3 + C!
    CMAP-S-OK ;

: CMAP-WEIGHT@  ( idx map -- w )
    DUP CMAP-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER DUP 0< SWAP 63 > OR IF 2DROP 0 EXIT THEN
    _CM-HDR-WEIGHTS + + C@
    0xFF AND DUP 0x80 AND IF 0xFF INVERT OR THEN ;

: CMAP-WEIGHT!  ( val idx map -- status )
    DUP CMAP-VALID? 0= IF DROP 2DROP CMAP-S-INVALID EXIT THEN
    OVER DUP 0< SWAP 63 > OR IF DROP 2DROP CMAP-S-INVALID EXIT THEN
    _CM-HDR-WEIGHTS + +
    SWAP -127 MAX 127 MIN 0xFF AND SWAP C!
    CMAP-S-OK ;

: CMAP-LINK@  ( idx map -- src dst rel weight accepted? ok? )
    DUP CMAP-VALID? 0= IF 2DROP 0 0 0 0 0 0 EXIT THEN
    OVER DUP 0< SWAP 2 PICK _CM-HDR-COUNT-L + @ >= OR IF
        2DROP 0 0 0 0 0 0 EXIT
    THEN
    _CM-LINK
    DUP _CML-SRC + @
    OVER _CML-DST + @
    2 PICK _CML-REL + @
    3 PICK _CML-WEIGHT + @
    4 ROLL _CML-ACCEPTED + @
    TRUE ;

\ =====================================================================
\  Link-suggestion feature callback (invoked by SSEARCH-RANK)
\ =====================================================================

: CMAP-LINK-EXISTS?  ( a b map -- flag )
    DUP CMAP-VALID? 0= IF DROP 2DROP FALSE EXIT THEN
    2 PICK 2 PICK = IF DROP 2DROP FALSE EXIT THEN
    DUP _CM-HDR-COUNT-L + @ 0 ?DO
        I OVER _CM-LINK
        DUP _CML-SRC + @ 4 PICK = OVER _CML-DST + @ 4 PICK = AND
        OVER _CML-SRC + @ 4 PICK = ROT _CML-DST + @ 5 PICK = AND OR IF
            DROP 2DROP TRUE UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP FALSE ;

VARIABLE _CMDEG-ID
VARIABLE _CMDEG-MAP
VARIABLE _CMDEG-CNT

: CMAP-DEGREE  ( id map -- deg )
    DUP CMAP-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 EXIT THEN
    _CMDEG-MAP ! _CMDEG-ID !
    0 _CMDEG-CNT !
    _CMDEG-MAP @ _CM-HDR-COUNT-L + @ 0 ?DO
        I _CMDEG-MAP @ _CM-LINK
        DUP _CML-SRC + @ _CMDEG-ID @ = SWAP _CML-DST + @ _CMDEG-ID @ = OR IF
            1 _CMDEG-CNT +!
        THEN
    LOOP
    _CMDEG-CNT @ ;

VARIABLE _CMSH-A
VARIABLE _CMSH-B
VARIABLE _CMSH-MAP
VARIABLE _CMSH-CNT

: CMAP-SHARED-NEIGHBORS  ( a b map -- count )
    DUP CMAP-VALID? 0= IF DROP 2DROP 0 EXIT THEN
    _CMSH-MAP ! _CMSH-B ! _CMSH-A !
    _CMSH-A @ _CMSH-B @ = IF 0 EXIT THEN
    _CMSH-A @ _CMSH-MAP @ _CM-ID-OK? 0=
    _CMSH-B @ _CMSH-MAP @ _CM-ID-OK? 0= OR IF 0 EXIT THEN
    0 _CMSH-CNT !
    _CMSH-MAP @ _CM-HDR-COUNT-C + @ 0 ?DO
        I 1+ DUP _CMSH-A @ <> OVER _CMSH-B @ <> AND IF
            DUP _CMSH-A @ _CMSH-MAP @ CMAP-LINK-EXISTS?
            SWAP _CMSH-B @ _CMSH-MAP @ CMAP-LINK-EXISTS? AND IF
                1 _CMSH-CNT +!
            THEN
        ELSE
            DROP
        THEN
    LOOP
    _CMSH-CNT @ ;

: CMAP-DISTANCE-2?  ( a b map -- flag )
    DUP CMAP-VALID? 0= IF DROP 2DROP FALSE EXIT THEN
    2 PICK 2 PICK = IF DROP 2DROP FALSE EXIT THEN
    2 PICK 2 PICK 2 PICK CMAP-LINK-EXISTS? IF DROP 2DROP FALSE EXIT THEN
    CMAP-SHARED-NEIGHBORS 0> ;

: _CM-SAME-URI?  ( a b map -- flag )
    >R
    SWAP R@ _CM-CONCEPT
    SWAP R> _CM-CONCEPT
    OVER _CMC-URI-LEN + @ DUP 0= IF DROP 2DROP FALSE EXIT THEN
    OVER _CMC-URI-LEN + @ <> IF 2DROP FALSE EXIT THEN
    OVER _CMC-URI +
    OVER _CMC-URI-LEN + @
    ROT _CMC-URI +
    SWAP COMPARE 0= ;

VARIABLE _CMBF-T
VARIABLE _CMBF-C
VARIABLE _CMBF-ROW
VARIABLE _CMBF-MAP

: _CM-BUILD-PAIR-ROW  ( target-id cand-id row-addr map -- )
    _CMBF-MAP ! _CMBF-ROW ! _CMBF-C ! _CMBF-T !
    _CMBF-ROW @ 64 0 FILL
    \ Feature 0: scaled similarity from registered SSEARCH-KERNEL-SIMILAR
    _CMBF-MAP @ _CM-HDR-SIM-SCR + @ _CMBF-C @ 1- 8 * + @
    4 / -127 MAX 127 MIN 0xFF AND
    _CMBF-ROW @ 0 + C!
    \ Feature 1: shared neighbors in concept graph
    _CMBF-T @ _CMBF-C @ _CMBF-MAP @ CMAP-SHARED-NEIGHBORS
    16 * 127 MIN 0xFF AND
    _CMBF-ROW @ 1 + C!
    \ Feature 2: 2-hop reachability
    _CMBF-T @ _CMBF-C @ _CMBF-MAP @ CMAP-DISTANCE-2? IF 32 ELSE 0 THEN
    _CMBF-ROW @ 2 + C!
    \ Feature 3: corpus provenance co-occurrence + degree balance
    _CMBF-T @ _CMBF-C @ _CMBF-MAP @ _CM-SAME-URI? IF 32 ELSE 0 THEN
    _CMBF-T @ _CMBF-MAP @ CMAP-DEGREE
    _CMBF-C @ _CMBF-MAP @ CMAP-DEGREE
    2DUP 0> SWAP 0> AND IF
        - ABS 8 SWAP - 0 MAX +
    ELSE
        2DROP
    THEN
    127 MIN 0xFF AND
    _CMBF-ROW @ 3 + C! ;

: _CM-RANK-FEAT-CB  ( cand-id row-addr ctx -- )
    >R R@ _CM-HDR-TARGET + @ -ROT R> _CM-BUILD-PAIR-ROW ;

\ =====================================================================
\  Map initialization and cleanup
\ =====================================================================

VARIABLE _CMI-BUF
VARIABLE _CMI-BYTES
VARIABLE _CMI-MAXC
VARIABLE _CMI-MAXL
VARIABLE _CMI-OID
VARIABLE _CMI-OGEN
VARIABLE _CMI-MAP
VARIABLE _CMI-CUR

: _CM-INIT-SCORERS  ( map -- status )
    >R
    R@ _CM-HDR-VECS + @
    R@ _CM-HDR-MAX-C + @
    1
    R@ _CM-HDR-QUERY +
    SSEARCH-MODE-S8
    R@ _CM-HDR-SIM-P +
    SSEARCH-SIMILAR-INIT IF R> DROP CMAP-S-SCORER EXIT THEN
    ['] SSEARCH-KERNEL-SIMILAR
    R@ _CM-HDR-SIM-P +
    DUP SSEARCH-SIMILAR-FLAGS
    R@ _CM-HDR-OID + @
    R@ _CM-HDR-OGEN + @
    CHIPLET-SCORER-REGISTER IF
        DROP R> DROP CMAP-S-SCORER EXIT
    THEN
    DUP R@ _CM-HDR-SIM-KID + !
    R@ _CM-HDR-SIM-P + SSEARCH-SIMILAR-FLAGS
    R@ _CM-HDR-SIM-S +
    SSEARCH-SCORER-FROM-KID IF
        R@ _CM-HDR-SIM-KID + @
        R@ _CM-HDR-OID + @ R@ _CM-HDR-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
        R> DROP CMAP-S-SCORER EXIT
    THEN
    R@ _CM-HDR-WEIGHTS +
    1 0 SSEARCH-MODE-S8
    R@ _CM-HDR-LIN-P +
    SSEARCH-LINEAR-INIT IF
        R@ _CM-HDR-SIM-KID + @
        R@ _CM-HDR-OID + @ R@ _CM-HDR-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
        R> DROP CMAP-S-SCORER EXIT
    THEN
    ['] SSEARCH-KERNEL-LINEAR
    R@ _CM-HDR-LIN-P +
    DUP SSEARCH-LINEAR-FLAGS
    R@ _CM-HDR-LIN-S +
    SSEARCH-SCORER-FROM-XT IF
        R@ _CM-HDR-SIM-KID + @
        R@ _CM-HDR-OID + @ R@ _CM-HDR-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
        R> DROP CMAP-S-SCORER EXIT
    THEN
    R@ _CM-HDR-PROB + SSEARCH-PROBLEM-INIT
    ['] _CM-RANK-FEAT-CB R@ _CM-HDR-PROB + SSEARCH-PROBLEM.FEATURES!
    R@ R@ _CM-HDR-PROB + SSEARCH-PROBLEM.CTX!
    R@ _CM-HDR-WS-RAW + @ R@ _CM-HDR-WS-LEN + @
    0 0 64 64 SSEARCH-WS-INIT IF
        DROP
        R@ _CM-HDR-SIM-KID + @
        R@ _CM-HDR-OID + @ R@ _CM-HDR-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
        R> DROP CMAP-S-SCORER EXIT
    THEN
    R> _CM-HDR-WS + !
    CMAP-S-OK ;

: CMAP-INIT  ( buf bytes max-concepts max-links owner-id owner-gen -- map status )
    _CMI-OGEN ! _CMI-OID ! _CMI-MAXL ! _CMI-MAXC ! _CMI-BYTES ! _CMI-BUF !
    _CMI-OID @ 0> _CMI-OGEN @ 0> AND 0= IF 0 CMAP-S-OWNER EXIT THEN
    _CMI-MAXC @ 1 < _CMI-MAXL @ 0< OR IF 0 CMAP-S-INVALID EXIT THEN
    _CMI-BUF @ 0= _CMI-BYTES @ 0< OR IF 0 CMAP-S-INVALID EXIT THEN
    _CMI-BUF @ _CMI-BYTES @ MSPAN-NONWRAPPING? 0= IF 0 CMAP-S-INVALID EXIT THEN
    _CMI-MAXC @ _CMI-MAXL @ CMAP-MEASURE
    DUP 0= IF DROP 0 CMAP-S-INVALID EXIT THEN
    _CMI-BYTES @ U> IF 0 CMAP-S-CAPACITY EXIT THEN
    _CMI-BUF @ _CM-ALIGN64 _CMI-MAP !
    _CMI-MAP @ _CM-HDR-SIZE 0 FILL
    _CMI-MAP @    _CMI-MAP @ _CM-HDR-SELF + !
    _CMI-BYTES @  _CMI-MAP @ _CM-HDR-TOTAL + !
    _CMI-MAXC @   _CMI-MAP @ _CM-HDR-MAX-C + !
    _CMI-MAXL @   _CMI-MAP @ _CM-HDR-MAX-L + !
    _CMI-OID @    _CMI-MAP @ _CM-HDR-OID + !
    _CMI-OGEN @   _CMI-MAP @ _CM-HDR-OGEN + !
    _CMI-MAP @ _CM-HDR-SIZE + _CMI-CUR !
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-VECS + !
    _CMI-MAXC @ CMAP-VEC-BYTES * DUP _CMI-CUR @ SWAP 0 FILL _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-SIM-OUT + !
    _CMI-MAXC @ _CM-SIM-OUT-BYTES _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-CONCEPTS + !
    _CMI-MAXC @ _CMC-SIZE * DUP _CMI-CUR @ SWAP 0 FILL _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-LINKS + !
    _CMI-MAXL @ _CML-SIZE * DUP _CMI-CUR @ SWAP 0 FILL _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-CAND-IDS + !
    _CMI-MAXC @ 8 * _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-SIM-IDXS + !
    _CMI-MAXC @ 8 * _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-SIM-SCR + !
    _CMI-MAXC @ 8 * _CMI-CUR +!
    _CMI-CUR @ _CMI-MAP @ _CM-HDR-RANK-IDX + !
    _CMI-MAXC @ 8 * _CMI-CUR +!
    _CMI-CUR @ _CM-ALIGN64 DUP _CMI-MAP @ _CM-HDR-WS-RAW + !
    _CM-WS-BYTES 64 + _CMI-MAP @ _CM-HDR-WS-LEN + !
    DROP
    _CM-MAGIC _CMI-MAP @ _CM-HDR-MAGIC + !
    _CMI-MAP @ CMAP-RESET-WEIGHTS DROP
    _CMI-MAP @ _CM-INIT-SCORERS ?DUP IF
        0 _CMI-MAP @ _CM-HDR-MAGIC + !
        0 SWAP EXIT
    THEN
    _CMI-MAP @ CMAP-S-OK ;

VARIABLE _CMCL-MAP

: CMAP-CLOSE  ( map -- status )
    DUP CMAP-VALID? 0= IF DROP CMAP-S-CLOSED EXIT THEN
    _CMCL-MAP !
    _CMCL-MAP @ _CM-HDR-SIM-KID + @ ?DUP IF
        _CMCL-MAP @ _CM-HDR-OID + @ _CMCL-MAP @ _CM-HDR-OGEN + @
        CHIPLET-SCORER-UNREGISTER DROP
        0 _CMCL-MAP @ _CM-HDR-SIM-KID + !
    THEN
    CHIPLET-MANAGED? IF
        CHIPLET-OBJ-OPEN 0= IF
            _CMCL-MAP @ _CM-HDR-COUNT-C + @ 0 ?DO
                I 1+ _CMCL-MAP @ _CM-CONCEPT DUP _CMC-HANDLE + @ ?DUP IF
                    CHIPLET-OBJ-DROP DROP
                    0 SWAP _CMC-HANDLE + !
                ELSE
                    DROP
                THEN
            LOOP
            CHIPLET-OBJ-CLOSE
        THEN
    THEN
    0 _CMCL-MAP @ _CM-HDR-MAGIC + !
    CMAP-S-OK ;

\ =====================================================================
\  Concept CRUD & queries
\ =====================================================================

: CMAP-CONCEPT-COUNT  ( map -- n )
    DUP CMAP-VALID? IF _CM-HDR-COUNT-C + @ ELSE DROP 0 THEN ;

: CMAP-LINK-COUNT  ( map -- n )
    DUP CMAP-VALID? IF _CM-HDR-COUNT-L + @ ELSE DROP 0 THEN ;

: CMAP-SIM-KID@  ( map -- kid )
    DUP CMAP-VALID? IF _CM-HDR-SIM-KID + @ ELSE DROP 0 THEN ;

VARIABLE _CMCA-TA
VARIABLE _CMCA-TU
VARIABLE _CMCA-UA
VARIABLE _CMCA-UU
VARIABLE _CMCA-REV
VARIABLE _CMCA-XA
VARIABLE _CMCA-XU
VARIABLE _CMCA-MAP
VARIABLE _CMCA-ID
VARIABLE _CMCA-REC

\ Add a concept with title, source URI, source revision, and text body
\ used to build its 64-byte feature vector.
: CMAP-CONCEPT-ADD
  ( title-a title-u uri-a uri-u src-rev text-a text-u map -- id|0 status )
    _CMCA-MAP ! _CMCA-XU ! _CMCA-XA ! _CMCA-REV !
    _CMCA-UU ! _CMCA-UA ! _CMCA-TU ! _CMCA-TA !
    _CMCA-MAP @ CMAP-VALID? 0= IF 0 CMAP-S-INVALID EXIT THEN
    _CMCA-TU @ 1 < _CMCA-TU @ CMAP-TITLE-MAX > OR _CMCA-TA @ 0= OR IF
        0 CMAP-S-INVALID EXIT
    THEN
    _CMCA-UU @ 0< _CMCA-UU @ CMAP-URI-MAX > OR IF 0 CMAP-S-INVALID EXIT THEN
    _CMCA-UU @ 0> _CMCA-UA @ 0= AND IF 0 CMAP-S-INVALID EXIT THEN
    _CMCA-MAP @ _CM-HDR-COUNT-C + @
    _CMCA-MAP @ _CM-HDR-MAX-C + @ >= IF 0 CMAP-S-FULL EXIT THEN
    _CMCA-MAP @ _CM-HDR-COUNT-C + @ 1+ _CMCA-ID !
    _CMCA-ID @ _CMCA-MAP @ _CM-CONCEPT _CMCA-REC !
    _CMCA-REC @ _CMC-SIZE 0 FILL
    _CMCA-ID @  _CMCA-REC @ _CMC-ID + !
    _CMCA-TU @  _CMCA-REC @ _CMC-TITLE-LEN + !
    _CMCA-UU @  _CMCA-REC @ _CMC-URI-LEN + !
    _CMCA-REV @ _CMCA-REC @ _CMC-SRC-REV + !
    _CMCA-TA @  _CMCA-REC @ _CMC-TITLE + _CMCA-TU @ MOVE
    _CMCA-UU @ 0> IF
        _CMCA-UA @ _CMCA-REC @ _CMC-URI + _CMCA-UU @ MOVE
    THEN
    \ Vectorize text (or title if text is empty) into concept's 64-byte slot.
    _CMCA-XU @ 0> _CMCA-XA @ 0<> AND IF
        _CMCA-XA @ _CMCA-XU @
    ELSE
        _CMCA-TA @ _CMCA-TU @
    THEN
    _CMCA-ID @ _CMCA-MAP @ _CM-VEC CMAP-VECTORIZE-TEXT
    \ Acquire optional LM-1 managed-data handle inside a short window.
    CHIPLET-MANAGED? IF
        CHIPLET-OBJ-OPEN 0= IF
            _CM-OBJ-NIL
            _CMCA-MAP @ _CM-HDR-OID + @
            _CMCA-MAP @ _CM-HDR-OGEN + @
            CHIPLET-OBJ-HANDLE 0= IF
                _CMCA-REC @ _CMC-HANDLE + !
            ELSE
                DROP
            THEN
            CHIPLET-OBJ-CLOSE
        THEN
    THEN
    1 _CMCA-MAP @ _CM-HDR-COUNT-C + +!
    _CMCA-ID @ CMAP-S-OK ;

: CMAP-CONCEPT-TITLE@  ( id map -- addr len )
    DUP CMAP-VALID? 0= IF 2DROP 0 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 0 EXIT THEN
    _CM-CONCEPT DUP _CMC-TITLE + SWAP _CMC-TITLE-LEN + @ ;

: CMAP-CONCEPT-URI@  ( id map -- addr len )
    DUP CMAP-VALID? 0= IF 2DROP 0 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 0 EXIT THEN
    _CM-CONCEPT DUP _CMC-URI + SWAP _CMC-URI-LEN + @ ;

: CMAP-CONCEPT-REV@  ( id map -- rev )
    DUP CMAP-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 EXIT THEN
    _CM-CONCEPT _CMC-SRC-REV + @ ;

: CMAP-CONCEPT-HANDLE@  ( id map -- h )
    DUP CMAP-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 EXIT THEN
    _CM-CONCEPT _CMC-HANDLE + @ ;

: CMAP-CONCEPT-VEC@  ( id map -- vec|0 )
    DUP CMAP-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP _CM-ID-OK? 0= IF 2DROP 0 EXIT THEN
    _CM-VEC ;

\ =====================================================================
\  Link CRUD
\ =====================================================================

VARIABLE _CMLA-SRC
VARIABLE _CMLA-DST
VARIABLE _CMLA-REL
VARIABLE _CMLA-W
VARIABLE _CMLA-ACC
VARIABLE _CMLA-MAP

: CMAP-LINK-ADD  ( src-id dst-id rel-kind weight accepted? map -- status )
    _CMLA-MAP ! _CMLA-ACC ! _CMLA-W ! _CMLA-REL ! _CMLA-DST ! _CMLA-SRC !
    _CMLA-MAP @ CMAP-VALID? 0= IF CMAP-S-INVALID EXIT THEN
    _CMLA-SRC @ _CMLA-DST @ = IF CMAP-S-INVALID EXIT THEN
    _CMLA-SRC @ _CMLA-MAP @ _CM-ID-OK? 0=
    _CMLA-DST @ _CMLA-MAP @ _CM-ID-OK? 0= OR IF CMAP-S-NOT-FOUND EXIT THEN
    _CMLA-SRC @ _CMLA-DST @ _CMLA-MAP @ CMAP-LINK-EXISTS? IF CMAP-S-DUP EXIT THEN
    _CMLA-MAP @ _CM-HDR-COUNT-L + @
    _CMLA-MAP @ _CM-HDR-MAX-L + @ >= IF CMAP-S-FULL EXIT THEN
    _CMLA-MAP @ _CM-HDR-COUNT-L + @ _CMLA-MAP @ _CM-LINK
    _CMLA-SRC @       OVER _CML-SRC + !
    _CMLA-DST @       OVER _CML-DST + !
    _CMLA-REL @       OVER _CML-REL + !
    _CMLA-W @         OVER _CML-WEIGHT + !
    _CMLA-ACC @ 0<>   SWAP _CML-ACCEPTED + !
    1 _CMLA-MAP @ _CM-HDR-COUNT-L + +!
    CMAP-S-OK ;

\ =====================================================================
\  Score-guided link suggestions & on-machine preference learning
\ =====================================================================

VARIABLE _CMSS-MAP
VARIABLE _CMSS-N

: _CM-SCORE-SIM-ALL  ( target-id map -- status )
    _CMSS-MAP !
    _CMSS-MAP @ _CM-VEC _CMSS-MAP @ _CM-HDR-QUERY + CMAP-VEC-BYTES MOVE
    _CMSS-MAP @ _CM-HDR-COUNT-C + @ _CMSS-N !
    _CMSS-N @ 0= IF CMAP-S-OK EXIT THEN
    _CMSS-N @ 0 ?DO
        I _CMSS-MAP @ _CM-HDR-SIM-IDXS + @ I 8 * + !
    LOOP
    _CMSS-MAP @ _CM-HDR-SIM-IDXS + @
    _CMSS-N @
    _CMSS-MAP @ _CM-HDR-SIM-OUT + @
    _CMSS-MAP @ _CM-HDR-SIM-S +
    SSEARCH-SCORE-BATCH NIP
    IF CMAP-S-SCORER EXIT THEN
    _CMSS-N @ 0 ?DO
        _CMSS-MAP @ _CM-HDR-SIM-OUT + @ I SSEARCH-SCORE@
        _CMSS-MAP @ _CM-HDR-SIM-SCR + @ I 8 * + !
    LOOP
    CMAP-S-OK ;

VARIABLE _CMSG-TID
VARIABLE _CMSG-OIDS
VARIABLE _CMSG-OSCR
VARIABLE _CMSG-K
VARIABLE _CMSG-MAP
VARIABLE _CMSG-NCAND
VARIABLE _CMSG-FOUND

: CMAP-SUGGEST-LINKS  ( target-id out-ids out-scores k map -- found status )
    _CMSG-MAP ! _CMSG-K ! _CMSG-OSCR ! _CMSG-OIDS ! _CMSG-TID !
    _CMSG-MAP @ CMAP-VALID? 0= IF 0 CMAP-S-INVALID EXIT THEN
    _CMSG-TID @ _CMSG-MAP @ _CM-ID-OK? 0= IF 0 CMAP-S-NOT-FOUND EXIT THEN
    _CMSG-K @ 0< IF 0 CMAP-S-INVALID EXIT THEN
    _CMSG-K @ 0= IF 0 CMAP-S-OK EXIT THEN
    _CMSG-OIDS @ 0= _CMSG-OSCR @ 0= OR IF 0 CMAP-S-INVALID EXIT THEN
    \ Stage 1: score vector similarity via registered SSEARCH-KERNEL-SIMILAR.
    _CMSG-TID @ _CMSG-MAP @ _CM-SCORE-SIM-ALL ?DUP IF 0 SWAP EXIT THEN
    \ Collect all unlinked candidate concept IDs.
    0 _CMSG-NCAND !
    _CMSG-MAP @ _CM-HDR-COUNT-C + @ 0 ?DO
        I 1+ DUP _CMSG-TID @ <> IF
            DUP _CMSG-TID @ _CMSG-MAP @ CMAP-LINK-EXISTS? 0= IF
                _CMSG-MAP @ _CM-HDR-CAND-IDS + @ _CMSG-NCAND @ 8 * + !
                1 _CMSG-NCAND +!
            ELSE
                DROP
            THEN
        ELSE
            DROP
        THEN
    LOOP
    _CMSG-NCAND @ 0= IF 0 CMAP-S-OK EXIT THEN
    _CMSG-TID @ _CMSG-MAP @ _CM-HDR-TARGET + !
    \ Stage 2: rank candidates with linear scorer + SSEARCH-RANK.
    _CMSG-MAP @ _CM-HDR-CAND-IDS + @
    _CMSG-NCAND @
    _CMSG-MAP @ _CM-HDR-PROB +
    _CMSG-MAP @ _CM-HDR-LIN-S +
    _CMSG-K @ _CMSG-NCAND @ MIN
    _CMSG-MAP @ _CM-HDR-RANK-IDX + @
    _CMSG-OSCR @
    _CMSG-MAP @ _CM-HDR-WS + @
    SSEARCH-RANK IF DROP 0 CMAP-S-SCORER EXIT THEN
    _CMSG-FOUND !
    _CMSG-FOUND @ 0 ?DO
        _CMSG-MAP @ _CM-HDR-RANK-IDX + @ I 8 * + @
        8 * _CMSG-MAP @ _CM-HDR-CAND-IDS + @ + @
        _CMSG-OIDS @ I 8 * + !
    LOOP
    _CMSG-FOUND @ CMAP-S-OK ;

VARIABLE _CMFB-TID
VARIABLE _CMFB-ACC
VARIABLE _CMFB-REJ
VARIABLE _CMFB-LR
VARIABLE _CMFB-MARG
VARIABLE _CMFB-MAP

: CMAP-FEEDBACK-STEP
  ( target-id accepted-id rejected-id lr margin map -- updated? status )
    _CMFB-MAP ! _CMFB-MARG ! _CMFB-LR ! _CMFB-REJ ! _CMFB-ACC ! _CMFB-TID !
    _CMFB-MAP @ CMAP-VALID? 0= IF FALSE CMAP-S-INVALID EXIT THEN
    _CMFB-LR @ 1 < IF FALSE CMAP-S-INVALID EXIT THEN
    _CMFB-TID @ _CMFB-MAP @ _CM-ID-OK? 0=
    _CMFB-ACC @ _CMFB-MAP @ _CM-ID-OK? 0= OR
    _CMFB-REJ @ _CMFB-MAP @ _CM-ID-OK? 0= OR IF FALSE CMAP-S-NOT-FOUND EXIT THEN
    _CMFB-ACC @ _CMFB-REJ @ =
    _CMFB-ACC @ _CMFB-TID @ = OR
    _CMFB-REJ @ _CMFB-TID @ = OR IF FALSE CMAP-S-INVALID EXIT THEN
    _CMFB-TID @ _CMFB-MAP @ _CM-SCORE-SIM-ALL ?DUP IF FALSE SWAP EXIT THEN
    _CMFB-TID @ _CMFB-ACC @ _CMFB-MAP @ _CM-HDR-POS-ROW + _CMFB-MAP @ _CM-BUILD-PAIR-ROW
    _CMFB-TID @ _CMFB-REJ @ _CMFB-MAP @ _CM-HDR-NEG-ROW + _CMFB-MAP @ _CM-BUILD-PAIR-ROW
    _CMFB-MAP @ _CM-HDR-POS-ROW +
    _CMFB-MAP @ _CM-HDR-NEG-ROW +
    _CMFB-LR @
    _CMFB-MARG @
    _CMFB-MAP @ _CM-HDR-LIN-P +
    SSEARCH-LEARN-MARGIN-STEP
    CMAP-S-OK ;

: CMAP-FEEDBACK  ( target-id accepted-id rejected-id map -- updated? status )
    >R 1 64 R> CMAP-FEEDBACK-STEP ;
