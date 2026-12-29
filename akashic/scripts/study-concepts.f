\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  study-concepts.f - Propose Study concepts from newly added captures
\ =====================================================================
\  A native Practice script (runtime/practice-script.f, release plan
\  item 5f Slice 7): when a capture or document is added to the bound
\  Study corpus collection (library.collection.changes, kind "added" or
\  "captured"), this script reads that exact document revision, checks
\  for non-empty content, extracts a candidate concept title (from a
\  leading Markdown "# Heading", the document title, or the first
\  non-empty line), derives a deterministic concept key and summary,
\  and finishes with a step-function completion payload naming the
\  proposed concept and its exact provenance revision.  The script is
\  strictly read-only and never mutates the corpus.
\
\  It holds two rows, in the policy's order:
\    0: library.collection.changes (trigger feed, scoped to corpus)
\    1: library.document.read      (scoped to corpus)
\ =====================================================================

PROVIDED akashic-script-study-concepts

REQUIRE ../runtime/practice-script.f
REQUIRE ../interop/value.f
REQUIRE ../interop/exact-version.f
REQUIRE ../text/grapheme.f

CREATE _SSC-OUT CV-SIZE ALLOT  _SSC-OUT CV-INIT

1 CONSTANT _SSC-OP-READ

64  CONSTANT _SSC-TITLE-MAX
48  CONSTANT _SSC-KEY-MAX
96  CONSTANT _SSC-SUMMARY-MAX
256 CONSTANT _SSC-NOTE-MAX

\ =====================================================================
\  Interop value inspection helpers (matching delivery-draft.f)
\ =====================================================================

: _SSC-AT  ( a u m -- v )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
    CV-MAP-FIND ;

: _SSC-TEXT  ( v -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

: _SSC-INT  ( v -- n )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-INT <> IF DROP 0 EXIT THEN
    CV-DATA@ ;

: _SSC-TRUE?  ( v -- flag )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP 0 EXIT THEN
    CV-DATA@ 0<> ;

: _SSC-LEND  ( source destination -- )
    TUCK CV-SIZE MOVE 0 SWAP CV.FLAGS ! ;

: _SSC-STATE  ( input -- state ) S" state" ROT _SSC-AT ;
: _SSC-PLACE  ( input -- i ) _SSC-STATE S" place" ROT _SSC-AT _SSC-INT ;

: _SSC-VALUE  ( input -- v )
    S" result" ROT _SSC-AT DUP S" ok" ROT _SSC-AT _SSC-TRUE? IF
        S" value" ROT _SSC-AT
    ELSE
        DROP 0
    THEN ;

: _SSC-CHANGE  ( input -- change )
    S" trigger" ROT _SSC-AT S" change" ROT _SSC-AT ;

: _SSC-TRIGGER-KIND?  ( input -- flag )
    S" trigger" ROT _SSC-AT S" kind" ROT _SSC-AT _SSC-TEXT
    2DUP S" added" STR-STR= >R
    S" captured" STR-STR= R> OR ;

\ =====================================================================
\  Text parsing: whitespace, heading extraction, slug key, summary
\ =====================================================================

: _SSC-WS?  ( c -- flag )
    DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR ;

: _SSC-HWS?  ( c -- flag )
    DUP 32 = SWAP 9 = OR ;

: _SSC-SKIP-WS  ( a u -- a' u' )
    BEGIN
        DUP 0> IF OVER C@ _SSC-WS? ELSE 0 THEN
    WHILE
        1 /STRING
    REPEAT ;

: _SSC-SKIP-HWS  ( a u -- a' u' )
    BEGIN
        DUP 0> IF OVER C@ _SSC-HWS? ELSE 0 THEN
    WHILE
        1 /STRING
    REPEAT ;

: _SSC-TRIM-R  ( a u -- a u' )
    BEGIN
        DUP 0> IF 2DUP 1- + C@ _SSC-WS? ELSE 0 THEN
    WHILE
        1-
    REPEAT ;

\ Return the first line (up to LF/CR) and the remainder after it.
VARIABLE _SSCL-A
VARIABLE _SSCL-U
VARIABLE _SSCL-I

: _SSC-FIRST-LINE  ( a u -- line-a line-u rest-a rest-u )
    _SSCL-U ! _SSCL-A !
    0 _SSCL-I !
    BEGIN
        _SSCL-I @ _SSCL-U @ < IF
            _SSCL-A @ _SSCL-I @ + C@ DUP 10 <> SWAP 13 <> AND
        ELSE
            0
        THEN
    WHILE
        1 _SSCL-I +!
    REPEAT
    _SSCL-A @ _SSCL-I @
    _SSCL-I @ _SSCL-U @ < IF
        _SSCL-A @ _SSCL-I @ + 1+
        _SSCL-U @ _SSCL-I @ - 1-
    ELSE
        _SSCL-A @ _SSCL-U @ + 0
    THEN ;

\ Check whether LINE starts with a Markdown ATX heading ("# ...").
\ If so, returns ( heading-a heading-u -1 ), else ( 0 0 0 ).
VARIABLE _SSCH-A
VARIABLE _SSCH-U

: _SSC-HEADING?  ( a u -- head-a head-u flag )
    _SSC-SKIP-HWS _SSC-TRIM-R
    DUP 2 < IF 2DROP 0 0 0 EXIT THEN
    OVER C@ [CHAR] # <> IF 2DROP 0 0 0 EXIT THEN
    BEGIN
        DUP 0> IF OVER C@ [CHAR] # = ELSE 0 THEN
    WHILE
        1 /STRING
    REPEAT
    DUP 0= IF 2DROP 0 0 0 EXIT THEN
    OVER C@ _SSC-HWS? 0= IF 2DROP 0 0 0 EXIT THEN
    _SSC-SKIP-HWS _SSC-TRIM-R
    DUP 0= IF 2DROP 0 0 0 EXIT THEN
    -1 ;

CREATE _SSC-CUR GR-CURSOR-SIZE ALLOT
VARIABLE _SSC-CL-BASE
VARIABLE _SSC-CL-MAXB
VARIABLE _SSC-CL-FIT

\ Clip text A U on a grapheme boundary to at most MAX-BYTES bytes.
: _SSC-CLIP  ( a u max-bytes -- a u' )
    _SSC-CL-MAXB !
    OVER _SSC-CL-BASE !
    2DUP GR-F-TEXT _SSC-CUR GR-CURSOR-INIT
    0 _SSC-CL-FIT !
    BEGIN _SSC-CUR GR-NEXT WHILE
        _SSC-CUR GR-C-ADDR _SSC-CUR GR-C-BYTES + _SSC-CL-BASE @ -
        DUP _SSC-CL-MAXB @ <= IF
            _SSC-CL-FIT !
        ELSE
            DROP DROP _SSC-CL-FIT @ EXIT
        THEN
    REPEAT
    DROP _SSC-CL-FIT @ ;

\ Copy sanitized single-line text into DST (up to MAXB), replacing ASCII
\ control bytes with spaces.  Returns length written.
VARIABLE _SSCS-DST
VARIABLE _SSCS-MAX
VARIABLE _SSCS-N

: _SSC-COPY-LINE  ( src-a src-u dst maxb -- len )
    _SSCS-MAX ! _SSCS-DST !
    _SSC-SKIP-WS _SSC-TRIM-R
    _SSCS-MAX @ _SSC-CLIP
    0 _SSCS-N !
    0 ?DO
        DUP I + C@
        DUP 32 < OVER 127 = OR IF DROP 32 THEN
        _SSCS-DST @ _SSCS-N @ + C!
        1 _SSCS-N +!
    LOOP
    DROP _SSCS-N @ ;

\ Build deterministic lowercase ASCII slug key from title into DST.
VARIABLE _SSCK-DST
VARIABLE _SSCK-N
VARIABLE _SSCK-DASH

: _SSC-BUILD-KEY  ( src-a src-u dst -- len )
    _SSCK-DST !
    0 _SSCK-N !
    0 _SSCK-DASH !
    0 ?DO
        DUP I + C@
        DUP [CHAR] A >= OVER [CHAR] Z <= AND IF 32 + THEN
        DUP [CHAR] a >= OVER [CHAR] z <= AND
        OVER [CHAR] 0 >= 2 PICK [CHAR] 9 <= AND OR IF
            _SSCK-N @ _SSC-KEY-MAX < IF
                _SSCK-DST @ _SSCK-N @ + C!
                1 _SSCK-N +!
                0 _SSCK-DASH !
            ELSE
                DROP
            THEN
        ELSE
            DROP
            _SSCK-N @ 0> _SSCK-DASH @ 0= AND _SSCK-N @ _SSC-KEY-MAX 1- < AND IF
                [CHAR] - _SSCK-DST @ _SSCK-N @ + C!
                1 _SSCK-N +!
                -1 _SSCK-DASH !
            THEN
        THEN
    LOOP
    DROP
    BEGIN
        _SSCK-N @ 0> IF _SSCK-DST @ _SSCK-N @ 1- + C@ [CHAR] - = ELSE 0 THEN
    WHILE
        -1 _SSCK-N +!
    REPEAT
    _SSCK-N @ 0= IF
        S" concept" _SSCK-DST @ SWAP DUP _SSCK-N ! MOVE
    THEN
    _SSCK-N @ ;

\ Format non-negative integer N as decimal ASCII into DST.
CREATE _SSC-REV-TMP 32 ALLOT
VARIABLE _SSCR-N
VARIABLE _SSCR-DST

: _SSC-FORMAT-INT  ( n dst -- len )
    _SSCR-DST !
    DUP 1 < IF DROP [CHAR] 0 _SSCR-DST @ C! 1 EXIT THEN
    0 _SSCR-N !
    BEGIN
        DUP 0>
    WHILE
        10 /MOD SWAP [CHAR] 0 +
        _SSC-REV-TMP _SSCR-N @ + C!
        1 _SSCR-N +!
    REPEAT
    DROP
    _SSCR-N @ 0 ?DO
        _SSC-REV-TMP _SSCR-N @ 1- I - + C@
        _SSCR-DST @ I + C!
    LOOP
    _SSCR-N @ ;

\ =====================================================================
\  Static scratch buffers & answer builders
\ =====================================================================

CREATE _SSC-TBUF _SSC-TITLE-MAX ALLOT
VARIABLE _SSC-TLEN
CREATE _SSC-KBUF _SSC-KEY-MAX ALLOT
VARIABLE _SSC-KLEN
CREATE _SSC-SBUF _SSC-SUMMARY-MAX ALLOT
VARIABLE _SSC-SLEN
CREATE _SSC-RBUF 32 ALLOT
VARIABLE _SSC-RLEN
CREATE _SSC-NBUF _SSC-NOTE-MAX ALLOT
VARIABLE _SSC-NLEN

: _SSC-NOTE-APPEND  ( a u -- )
    _SSC-NOTE-MAX _SSC-NLEN @ - MIN
    DUP 1 < IF 2DROP EXIT THEN
    DUP >R
    _SSC-NBUF _SSC-NLEN @ + SWAP MOVE
    R> _SSC-NLEN +! ;

: _SSC-DONE$  ( a u -- )
    2 _SSC-OUT CV-MAP! IF 2DROP EXIT THEN
    S" done" 0 _SSC-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN -1 SWAP CV-BOOL!
    S" note" 1 _SSC-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN CV-STRING! DROP ;

VARIABLE _SSC-S
: _SSC-ASK  ( op place n -- state input | 0 0 )
    2 _SSC-OUT CV-MAP! IF 2DROP DROP 0 0 EXIT THEN
    S" state" 0 _SSC-OUT CV-MAP-SLOT! IF DROP 2DROP DROP 0 0 EXIT THEN
    DUP _SSC-S ! CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" place" 0 _SSC-S @ CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN CV-INT!
    S" call" 1 _SSC-OUT CV-MAP-SLOT! IF 2DROP 0 0 EXIT THEN
    2 OVER CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" operation" 0 3 PICK CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN
    ROT SWAP CV-INT!
    S" input" 1 3 ROLL CV-MAP-SLOT! IF DROP 0 0 EXIT THEN
    _SSC-S @ SWAP ;

: _SSC-KEEP  ( v a u i m -- )
    4 PICK 0= IF 2DROP 2DROP DROP EXIT THEN
    CV-MAP-SLOT! IF 2DROP EXIT THEN _SSC-LEND ;

\ =====================================================================
\  Step phases
\ =====================================================================

\ Place 0: a newly added/captured corpus document asks for its exact read.
: _SSC-ASK-READ  ( input -- )
    DUP _SSC-TRIGGER-KIND? 0= IF
        DROP S" Nothing to propose" _SSC-DONE$ EXIT
    THEN
    _SSC-CHANGE
    DUP 0= IF DROP S" Nothing to propose" _SSC-DONE$ EXIT THEN
    DUP XVER-RESOURCE$ ROT _SSC-AT 0=
    OVER XVER-REVISION$ ROT _SSC-AT 0= OR IF
        DROP S" Nothing to propose" _SSC-DONE$ EXIT
    THEN
    _SSC-OP-READ 1 1 _SSC-ASK
    NIP DUP 0= IF 2DROP EXIT THEN
    2 OVER CV-MAP! IF 2DROP EXIT THEN
    XVER-RESOURCE$ 3 PICK _SSC-AT XVER-RESOURCE$ 0 4 PICK _SSC-KEEP
    XVER-REVISION$ 3 PICK _SSC-AT XVER-REVISION$ 1 4 PICK _SSC-KEEP
    2DROP ;

VARIABLE _SSCP-VAL
VARIABLE _SSCP-CA
VARIABLE _SSCP-CU
VARIABLE _SSCP-LA
VARIABLE _SSCP-LU
VARIABLE _SSCP-RA
VARIABLE _SSCP-RU
VARIABLE _SSCP-ST

: _SSC-EXTRACT-FIELDS  ( -- )
    _SSCP-CA @ _SSCP-CU @ _SSC-FIRST-LINE
    _SSCP-RU ! _SSCP-RA ! _SSCP-LU ! _SSCP-LA !
    \ Candidate title: Markdown heading > document title > first content line.
    _SSCP-LA @ _SSCP-LU @ _SSC-HEADING? IF
        _SSC-TBUF _SSC-TITLE-MAX _SSC-COPY-LINE _SSC-TLEN !
        \ Summary comes from the next non-empty line after heading (or heading).
        _SSCP-RA @ _SSCP-RU @ _SSC-SKIP-WS _SSC-FIRST-LINE 2DROP
        DUP 0> IF
            _SSC-SBUF _SSC-SUMMARY-MAX _SSC-COPY-LINE _SSC-SLEN !
        ELSE
            2DROP
            _SSC-TBUF _SSC-TLEN @ _SSC-SBUF _SSC-SUMMARY-MAX _SSC-COPY-LINE _SSC-SLEN !
        THEN
    ELSE
        2DROP
        XVER-TITLE$ _SSCP-VAL @ _SSC-AT _SSC-TEXT _SSC-SKIP-WS _SSC-TRIM-R
        DUP 0> IF
            _SSC-TBUF _SSC-TITLE-MAX _SSC-COPY-LINE _SSC-TLEN !
        ELSE
            2DROP
            _SSCP-LA @ _SSCP-LU @ _SSC-TBUF _SSC-TITLE-MAX _SSC-COPY-LINE _SSC-TLEN !
        THEN
        _SSCP-LA @ _SSCP-LU @ _SSC-SBUF _SSC-SUMMARY-MAX _SSC-COPY-LINE _SSC-SLEN !
    THEN
    _SSC-TLEN @ 0= IF
        S" Untitled concept" _SSC-TBUF SWAP DUP _SSC-TLEN ! MOVE
    THEN
    _SSC-TBUF _SSC-TLEN @ _SSC-KBUF _SSC-BUILD-KEY _SSC-KLEN !
    XVER-REVISION$ _SSCP-VAL @ _SSC-AT _SSC-INT _SSC-RBUF _SSC-FORMAT-INT _SSC-RLEN !
    0 _SSC-NLEN !
    S" Propose concept: " _SSC-NOTE-APPEND
    _SSC-TBUF _SSC-TLEN @ _SSC-NOTE-APPEND
    S"  [" _SSC-NOTE-APPEND
    _SSC-KBUF _SSC-KLEN @ _SSC-NOTE-APPEND
    S" ] (rev " _SSC-NOTE-APPEND
    _SSC-RBUF _SSC-RLEN @ _SSC-NOTE-APPEND
    S" )" _SSC-NOTE-APPEND ;

: _SSC-EMIT-PROPOSAL  ( -- )
    3 _SSC-OUT CV-MAP! IF EXIT THEN
    S" done" 0 _SSC-OUT CV-MAP-SLOT! IF DROP EXIT THEN -1 SWAP CV-BOOL!
    S" note" 1 _SSC-OUT CV-MAP-SLOT! IF DROP EXIT THEN
    >R _SSC-NBUF _SSC-NLEN @ R> CV-STRING! DROP
    S" state" 2 _SSC-OUT CV-MAP-SLOT! IF DROP EXIT THEN
    DUP _SSCP-ST ! 7 SWAP CV-MAP! IF EXIT THEN
    S" place" 0 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN 2 SWAP CV-INT!
    S" title" 1 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R _SSC-TBUF _SSC-TLEN @ R> CV-STRING! DROP
    S" key" 2 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R _SSC-KBUF _SSC-KLEN @ R> CV-STRING! DROP
    S" summary" 3 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R _SSC-SBUF _SSC-SLEN @ R> CV-STRING! DROP
    XVER-RESOURCE$ _SSCP-VAL @ _SSC-AT
    DUP IF
        XVER-RESOURCE$ 4 _SSCP-ST @ _SSC-KEEP
    ELSE
        DROP XVER-RESOURCE$ 4 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN CV-NULL!
    THEN
    XVER-REVISION$ _SSCP-VAL @ _SSC-AT
    DUP IF
        XVER-REVISION$ 5 _SSCP-ST @ _SSC-KEEP
    ELSE
        DROP XVER-REVISION$ 5 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN CV-NULL!
    THEN
    XVER-DIGEST$ _SSCP-VAL @ _SSC-AT
    DUP IF
        XVER-DIGEST$ 6 _SSCP-ST @ _SSC-KEEP
    ELSE
        DROP XVER-DIGEST$ 6 _SSCP-ST @ CV-MAP-SLOT! IF DROP EXIT THEN CV-NULL!
    THEN ;

\ Place 1: inspect the read document and propose a concept without mutating corpus.
: _SSC-PROPOSE  ( input -- )
    _SSC-VALUE DUP 0= IF
        DROP S" Could not read the capture" _SSC-DONE$ EXIT
    THEN
    _SSCP-VAL !
    XVER-CONTENT$ _SSCP-VAL @ _SSC-AT _SSC-TEXT _SSC-SKIP-WS _SSC-TRIM-R
    DUP 0= IF
        2DROP S" Skipped empty capture" _SSC-DONE$ EXIT
    THEN
    _SSCP-CU ! _SSCP-CA !
    _SSC-EXTRACT-FIELDS
    _SSC-EMIT-PROPOSAL ;

\ SCRIPT-STUDY-CONCEPTS-STEP ( input -- output status ):
\   Steps the Study concept-proposal script for newly added captures.
: SCRIPT-STUDY-CONCEPTS-STEP  ( input -- output status )
    _SSC-OUT CV-FREE
    DUP _SSC-PLACE CASE
        0 OF _SSC-ASK-READ ENDOF
        1 OF _SSC-PROPOSE ENDOF
        >R DROP S" Done" _SSC-DONE$ R>
    ENDCASE
    _SSC-OUT 0 ;

: _SSC-STEP  ( input -- output status )
    SCRIPT-STUDY-CONCEPTS-STEP ;

: _SSC-CODE$  ( -- a u ) S" org.akashic.script.study-concepts" ;
_SSC-CODE$ 1 ' SCRIPT-STUDY-CONCEPTS-STEP PSCRIPT-REGISTER
