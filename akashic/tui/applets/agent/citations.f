\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  citations.f - The sources a run read, and what its text cites
\ =====================================================================
\  A run's sources are the exact reads its tool calls received: each
\  completed call of a capability that observes and carries
\  CAP-F-EXACT-READ, whose result names an exact version of a resource
\  and gives its text, in the form interop/exact-version.f defines.  The
\  runtime numbers a run's sources from 1 in the order their results
\  come back, and hands the model each one as {"source":N,"result":...}
\  (ACITE-WRAP), so the model can cite it.  The ledger keeps what a
\  citation names and none of the text: the resource, its domain revision
\  and content digest, its title, the text's length, and the labels of
\  the pages the text marks (media/page-line.f).
\
\  The model cites a source in its text as [N], or as [N, p. LABEL] for
\  a page its text marks with the line "[page LABEL]".  A citation
\  resolves against the run's ledger alone: the resource, the revision
\  and the page come from the read the run received, never from the
\  text.  A citation names nothing the run read when no source has its
\  number, or when its source marks no page with its label.
\
\  ACITE-CARD writes what a text's citations name, a line for each
\  distinct citation in the order it first appears, for the Agent's
\  SOURCES card.  ACITE-LINEAGE writes the exact versions a text cites as
\  a lineage (exact-version.f), for an operation that carries
\  CAP-F-LINEAGE; a citation that names nothing the run read refuses it,
\  and ACITE-REFUSAL$ says which.  One ledger is used at a time: the
\  words keep their working state in this module's variables.
\ =====================================================================

PROVIDED akashic-agent-citations

REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/exact-version.f
REQUIRE ../../../media/page-line.f
REQUIRE ../../../utils/string.f

0 CONSTANT ACITE-S-OK
1 CONSTANT ACITE-S-UNREAD      \ a citation names nothing the run read
2 CONSTANT ACITE-S-NOMEM

\ Why a citation resolves to no source.
0 CONSTANT ACITE-R-OK
1 CONSTANT ACITE-R-UNREAD      \ no source has its number
2 CONSTANT ACITE-R-NO-PAGE     \ its source marks no page with its label

\ The wrapper a source reaches the model in: {"source":N,"result":...}.
: ACITE-SOURCE-KEY$  ( -- a u ) S" source" ;
: ACITE-RESULT-KEY$  ( -- a u ) S" result" ;

\ =====================================================================
\  The ledger
\ =====================================================================

 0 CONSTANT _ACL-N
 8 CONSTANT _ACL-TABLE        \ the sources' records, or 0
16 CONSTANT _ACL-CAP          \ how many the table has room for
24 CONSTANT _ACL-REFUSAL-A    \ why the last lineage was refused, or 0 0
32 CONSTANT _ACL-REFUSAL-U
40 CONSTANT ACITE-SIZE

\ A source's record, one allocation: its numbers, its digest's 64
\ hexadecimal digits, then its resource, its title and its page labels,
\ each label ended by LF.
  0 CONSTANT _ACS-REVISION
  8 CONSTANT _ACS-BYTES
 16 CONSTANT _ACS-RESOURCE-U
 24 CONSTANT _ACS-TITLE-U
 32 CONSTANT _ACS-PAGES-U
 40 CONSTANT _ACS-DIGEST
_ACS-DIGEST SHA3-256-HEX-LEN + CONSTANT _ACS-STRINGS

: ACITE-N  ( ledger -- n ) _ACL-N + @ ;

\ Source N of the ledger, counted from 1, or 0.
: ACITE-SOURCE  ( n ledger -- source | 0 )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER 1 < IF 2DROP 0 EXIT THEN
    2DUP ACITE-N > IF 2DROP 0 EXIT THEN
    _ACL-TABLE + @ SWAP 1- CELLS + @ ;

: ACITES-REVISION  ( source -- n ) _ACS-REVISION + @ ;
: ACITES-BYTES  ( source -- n ) _ACS-BYTES + @ ;
: ACITES-DIGEST$  ( source -- a u ) _ACS-DIGEST + SHA3-256-HEX-LEN ;
: ACITES-RESOURCE$  ( source -- a u ) DUP _ACS-STRINGS + SWAP _ACS-RESOURCE-U + @ ;
: ACITES-TITLE$  ( source -- a u )
    DUP _ACS-STRINGS + OVER _ACS-RESOURCE-U + @ + SWAP _ACS-TITLE-U + @ ;
: ACITES-PAGES$  ( source -- a u )
    DUP ACITES-TITLE$ + SWAP _ACS-PAGES-U + @ ;

VARIABLE _ACP-LA
VARIABLE _ACP-LU

\ Whether the source's text marks a page with the label LABEL.
: ACITES-PAGE?  ( label-a label-u source -- flag )
    >R _ACP-LU ! _ACP-LA !
    R> ACITES-PAGES$ OVER + SWAP                ( end at )
    BEGIN 2DUP > WHILE
        DUP BEGIN DUP C@ 10 <> WHILE 1+ REPEAT  ( end at lf )
        2DUP OVER - _ACP-LA @ _ACP-LU @ COMPARE 0= IF 2DROP DROP -1 EXIT THEN
        NIP 1+
    REPEAT
    2DROP 0 ;

: ACITE-NEW  ( -- ledger ior )
    ACITE-SIZE ALLOCATE ?DUP IF EXIT THEN
    DUP ACITE-SIZE 0 FILL 0 ;

: ACITE-REFUSAL$  ( ledger -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP _ACL-REFUSAL-A + @ SWAP _ACL-REFUSAL-U + @ ;

: ACITE-REFUSAL-CLEAR  ( ledger -- )
    DUP 0= IF DROP EXIT THEN
    DUP _ACL-REFUSAL-A + @ ?DUP IF FREE THEN
    0 OVER _ACL-REFUSAL-A + ! 0 SWAP _ACL-REFUSAL-U + ! ;

\ Forgets every source, keeping the table's room.
: ACITE-CLEAR  ( ledger -- )
    DUP 0= IF DROP EXIT THEN
    DUP ACITE-N 0 ?DO
        DUP _ACL-TABLE + @ I CELLS + @ FREE
    LOOP
    0 OVER _ACL-N + !
    ACITE-REFUSAL-CLEAR ;

\ Forgets the last source recorded.
: ACITE-DROP-LAST  ( ledger -- )
    DUP ACITE-N 0= IF DROP EXIT THEN
    DUP DUP ACITE-N SWAP ACITE-SOURCE FREE
    -1 SWAP _ACL-N + +! ;

: ACITE-FREE  ( ledger -- )
    DUP 0= IF DROP EXIT THEN
    DUP ACITE-CLEAR
    DUP _ACL-TABLE + @ ?DUP IF FREE THEN
    FREE ;

\ =====================================================================
\  Recording a source
\ =====================================================================

VARIABLE _ACR-V            \ the result
VARIABLE _ACR-L            \ the ledger
VARIABLE _ACR-S            \ the record
VARIABLE _ACR-PU           \ the page labels' bytes
VARIABLE _ACR-AT           \ where the next label goes, or 0 to count

: _ACR-FIELD  ( key-a key-u -- value | 0 ) _ACR-V @ CV-MAP-FIND ;
: _ACR-TEXT  ( key-a key-u -- a u ) _ACR-FIELD DUP CV-DATA@ SWAP CV-LEN@ ;

\ Whether the result in _ACR-V names an exact version and gives its text.
: _ACR-FORM?  ( -- flag )
    _ACR-V @ DUP 0= IF EXIT THEN
    CV-TYPE@ CV-T-MAP <> IF 0 EXIT THEN
    XVER-RESOURCE$ _ACR-FIELD ?DUP 0= IF 0 EXIT THEN
        DUP CV-TYPE@ CV-T-RESOURCE <> IF DROP 0 EXIT THEN
        CV-LEN@ 1 < IF 0 EXIT THEN
    XVER-REVISION$ _ACR-FIELD ?DUP 0= IF 0 EXIT THEN
        DUP CV-TYPE@ CV-T-INT <> IF DROP 0 EXIT THEN
        CV-DATA@ 1 < IF 0 EXIT THEN
    XVER-DIGEST$ _ACR-FIELD ?DUP 0= IF 0 EXIT THEN
        DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 EXIT THEN
        DUP CV-DATA@ SWAP CV-LEN@ XVER-DIGEST-HEX? 0= IF 0 EXIT THEN
    XVER-CONTENT$ _ACR-FIELD ?DUP 0= IF 0 EXIT THEN
        CV-TYPE@ CV-T-STRING <> IF 0 EXIT THEN
    XVER-TITLE$ _ACR-FIELD ?DUP IF CV-TYPE@ CV-T-STRING = ELSE -1 THEN ;

\ Whether VALUE, the result of a completed call of CAP, is a source: the
\ capability observes alone and carries CAP-F-EXACT-READ, and the result
\ names an exact version and gives its text.
: ACITE-READ?  ( value cap -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    DUP CAP.FLAGS @ CAP-F-EXACT-READ AND 0= IF 2DROP 0 EXIT THEN
    CAP.EFFECTS @ CAP-E-OBSERVE <> IF DROP 0 EXIT THEN
    _ACR-V ! _ACR-FORM? ;

\ Counts, or copies at _ACR-AT, a page's label and its LF.
: _ACR-PAGE  ( label-a label-u context -- )
    DROP _ACR-AT @ IF
        DUP >R _ACR-AT @ SWAP MOVE R> _ACR-AT +!
        10 _ACR-AT @ C! 1 _ACR-AT +!
    ELSE
        NIP 1+ _ACR-PU +!
    THEN ;

\ Room in the ledger's table for one more source: it doubles, 8 at least.
: _ACR-ROOM  ( -- ior )
    _ACR-L @ ACITE-N _ACR-L @ _ACL-CAP + @ < IF 0 EXIT THEN
    _ACR-L @ _ACL-CAP + @ 2* 8 MAX
    DUP CELLS ALLOCATE IF 2DROP -1 EXIT THEN        ( cap table )
    _ACR-L @ _ACL-TABLE + @ ?DUP IF
        DUP 2 PICK _ACR-L @ ACITE-N CELLS MOVE FREE
    THEN
    _ACR-L @ _ACL-TABLE + ! _ACR-L @ _ACL-CAP + ! 0 ;

\ ACITE-RECORD ( value ledger -- n | 0 )
\   Records VALUE, a source's result (ACITE-READ?), as the ledger's next
\   source, and answers its number; 0 when memory refused it or VALUE
\   names no exact version, which leaves the ledger as it was.
: ACITE-RECORD  ( value ledger -- n | 0 )
    _ACR-L ! _ACR-V !
    _ACR-FORM? 0= IF 0 EXIT THEN
    _ACR-ROOM IF 0 EXIT THEN
    0 _ACR-PU ! 0 _ACR-AT !
    XVER-CONTENT$ _ACR-TEXT ['] _ACR-PAGE 0 PAGE-LINE-EACH
    _ACS-STRINGS XVER-RESOURCE$ _ACR-TEXT NIP +
    XVER-TITLE$ _ACR-FIELD ?DUP IF CV-LEN@ + THEN _ACR-PU @ +
    ALLOCATE IF DROP 0 EXIT THEN _ACR-S !
    XVER-REVISION$ _ACR-FIELD CV-DATA@ _ACR-S @ _ACS-REVISION + !
    XVER-CONTENT$ _ACR-TEXT NIP _ACR-S @ _ACS-BYTES + !
    XVER-DIGEST$ _ACR-TEXT DROP _ACR-S @ _ACS-DIGEST + SHA3-256-HEX-LEN MOVE
    XVER-RESOURCE$ _ACR-TEXT DUP _ACR-S @ _ACS-RESOURCE-U + !
        _ACR-S @ _ACS-STRINGS + SWAP MOVE
    XVER-TITLE$ _ACR-FIELD ?DUP IF DUP CV-DATA@ SWAP CV-LEN@ ELSE 0 0 THEN
        DUP _ACR-S @ _ACS-TITLE-U + !
        _ACR-S @ ACITES-TITLE$ DROP SWAP MOVE
    _ACR-PU @ _ACR-S @ _ACS-PAGES-U + !
    _ACR-S @ ACITES-PAGES$ DROP _ACR-AT !
    XVER-CONTENT$ _ACR-TEXT ['] _ACR-PAGE 0 PAGE-LINE-EACH
    _ACR-S @ _ACR-L @ _ACL-TABLE + @ _ACR-L @ ACITE-N CELLS + !
    1 _ACR-L @ _ACL-N + +!
    _ACR-L @ ACITE-N ;

\ =====================================================================
\  The wrapper a source reaches the model in
\ =====================================================================

\ The bytes the wrapper of source N adds to its result's compact JSON:
\ {"source":N,"result": before it and } after it, each key in quotes
\ with its colon, and the brace, the comma and the closing brace.
: ACITE-WRAP-BYTES  ( n -- u )
    NUM>STR NIP ACITE-SOURCE-KEY$ NIP + ACITE-RESULT-KEY$ NIP + 9 + ;

VARIABLE _ACW-N
VARIABLE _ACW-R
VARIABLE _ACW-W

\ ACITE-WRAP ( n result wrapper -- ior )
\   Makes WRAPPER, a value, {"source":N,"result":RESULT}.  The result is
\   borrowed: WRAPPER's free leaves it to its owner, so it must not
\   outlive RESULT.  0, or the value's ior, which leaves WRAPPER empty.
: ACITE-WRAP  ( n result wrapper -- ior )
    _ACW-W ! _ACW-R ! _ACW-N !
    2 _ACW-W @ CV-MAP! ?DUP IF EXIT THEN
    ACITE-SOURCE-KEY$ 0 _ACW-W @ CV-MAP-SLOT! ?DUP IF
        NIP _ACW-W @ CV-FREE EXIT
    THEN
    _ACW-N @ SWAP CV-INT!
    ACITE-RESULT-KEY$ 1 _ACW-W @ CV-MAP-SLOT! ?DUP IF
        NIP _ACW-W @ CV-FREE EXIT
    THEN
    _ACW-R @ OVER CV-SIZE MOVE
    CV.FLAGS DUP @ CV-F-OWNED INVERT AND SWAP !
    0 ;

\ =====================================================================
\  Citations in a text
\ =====================================================================

\ The citation ACITE-SCAN found last: its source's number, and its page's
\ label, 0 0 for none.
VARIABLE ACITE-M-NUMBER
VARIABLE ACITE-M-LA
VARIABLE ACITE-M-LU

: _ACITE-PAGE-MARK$  ( -- a u ) S" , p." ;

VARIABLE _ACM-A            \ the text left to scan
VARIABLE _ACM-END

: _ACM-DIGIT?  ( c -- flag ) DUP [CHAR] 0 >= SWAP [CHAR] 9 <= AND ;

\ The citation that starts at A, "[" already seen: its end, or 0.
: _ACM-AT  ( a -- end | 0 )
    1+ 0 ACITE-M-NUMBER ! 0 ACITE-M-LA ! 0 ACITE-M-LU !
    DUP                                         ( digits-start at )
    BEGIN DUP _ACM-END @ < IF DUP C@ _ACM-DIGIT? ELSE 0 THEN WHILE
        DUP C@ [CHAR] 0 - ACITE-M-NUMBER @ 10 * + ACITE-M-NUMBER !
        1+
    REPEAT
    TUCK SWAP - DUP 1 < SWAP 9 > OR IF DROP 0 EXIT THEN
    DUP _ACM-END @ >= IF DROP 0 EXIT THEN
    DUP C@ [CHAR] ] = IF 1+ EXIT THEN
    DUP _ACM-END @ OVER - _ACITE-PAGE-MARK$ STR-STARTS? 0= IF DROP 0 EXIT THEN
    _ACITE-PAGE-MARK$ NIP +
    DUP _ACM-END @ < IF DUP C@ BL = IF 1+ THEN THEN
    DUP ACITE-M-LA !
    BEGIN DUP _ACM-END @ < IF DUP C@ DUP [CHAR] ] <> SWAP 10 <> AND ELSE 0 THEN WHILE
        1+
    REPEAT
    DUP _ACM-END @ >= IF DROP 0 EXIT THEN
    DUP C@ [CHAR] ] <> IF DROP 0 EXIT THEN
    DUP ACITE-M-LA @ - DUP 1 < IF 2DROP 0 EXIT THEN
    ACITE-M-LU ! 1+ ;

\ ACITE-SCAN ( a u -- a' u' found? )
\   Finds the next citation in the text A U: "[", one to nine digits and
\   "]", or "[", the digits, ", p.", an optional space, a label and "]",
\   where the label holds at least one byte and no "]" or line end.  It
\   sets ACITE-M-NUMBER, ACITE-M-LA and ACITE-M-LU, and answers the text
\   after the citation; or the text's end and false.
: ACITE-SCAN  ( a u -- a' u' found? )
    OVER + _ACM-END ! _ACM-A !
    BEGIN _ACM-A @ _ACM-END @ < WHILE
        _ACM-A @ C@ [CHAR] [ = IF
            _ACM-A @ _ACM-AT ?DUP IF
                _ACM-END @ OVER - -1 EXIT
            THEN
        THEN
        1 _ACM-A +!
    REPEAT
    _ACM-END @ 0 0 ;

\ ACITE-RESOLVE ( number label-a label-u ledger -- source reason )
\   The source a citation names: source NUMBER of the ledger, when it is
\   there and, for a citation with a page, its text marks that page.
\   The reason is ACITE-R-OK, or ACITE-R-UNREAD or ACITE-R-NO-PAGE with
\   0 or the source.
: ACITE-RESOLVE  ( number label-a label-u ledger -- source reason )
    >R ROT R> ACITE-SOURCE ?DUP 0= IF 2DROP 0 ACITE-R-UNREAD EXIT THEN
    OVER 0= IF NIP NIP ACITE-R-OK EXIT THEN
    >R 2DUP R@ ACITES-PAGE? IF 2DROP R> ACITE-R-OK EXIT THEN
    2DROP R> ACITE-R-NO-PAGE ;

\ =====================================================================
\  Writing text: measured first, then written into a block of its size
\ =====================================================================

VARIABLE _ACT-A            \ the block, or 0 while measuring
VARIABLE _ACT-U

: _ACT+  ( a u -- )
    _ACT-A @ IF
        DUP >R _ACT-A @ _ACT-U @ + SWAP MOVE R> _ACT-U +!
    ELSE
        NIP _ACT-U +!
    THEN ;

: _ACT-N+  ( n -- ) NUM>STR _ACT+ ;

\ The citation scanned last, as the card writes it: [N] or [N, p. LABEL].
: _ACT-MARKER  ( -- )
    S" [" _ACT+ ACITE-M-NUMBER @ _ACT-N+
    ACITE-M-LU @ IF S" , p. " _ACT+ ACITE-M-LA @ ACITE-M-LU @ _ACT+ THEN
    S" ]" _ACT+ ;

\ A resource's identity, its text before any query: the query of an
\ Akashic resource reference is the revision it asks for, which a
\ citation states as the version's own domain revision.
: _ACT-IDENTITY  ( a u -- a u' )
    DUP 0 ?DO
        OVER I + C@ [CHAR] ? = IF DROP I LEAVE THEN
    LOOP ;

\ A source's title and revision: "TITLE, revision R".
: _ACT-VERSION  ( source -- )
    DUP ACITES-TITLE$ DUP IF _ACT+ ELSE 2DROP S" untitled" _ACT+ THEN
    S" , revision " _ACT+ ACITES-REVISION _ACT-N+ ;

\ =====================================================================
\  The SOURCES card
\ =====================================================================

VARIABLE _ACC-L            \ the ledger
VARIABLE _ACC-TA           \ the text
VARIABLE _ACC-TU
VARIABLE _ACC-N            \ citations written
VARIABLE _ACC-AT           \ where the citation being written starts
VARIABLE _ACC-NUMBER       \ the citation being written, kept while the
VARIABLE _ACC-LA           \ text before it is scanned again
VARIABLE _ACC-LU

\ Whether a citation like the one in _ACC-NUMBER, _ACC-LA and _ACC-LU
\ comes before _ACC-AT in the text.
: _ACC-SEEN?  ( -- flag )
    _ACC-TA @ _ACC-AT @ OVER -
    BEGIN ACITE-SCAN WHILE
        ACITE-M-NUMBER @ _ACC-NUMBER @ = IF
            ACITE-M-LA @ ACITE-M-LU @ _ACC-LA @ _ACC-LU @ STR-STR= IF
                2DROP -1 EXIT
            THEN
        THEN
    REPEAT
    2DROP 0 ;

\ The card's line for the citation in _ACC-NUMBER, _ACC-LA and _ACC-LU.
: _ACC-LINE  ( -- )
    _ACC-NUMBER @ ACITE-M-NUMBER ! _ACC-LA @ ACITE-M-LA ! _ACC-LU @ ACITE-M-LU !
    _ACC-N @ IF 10 _ACT-A @ IF _ACT-A @ _ACT-U @ + C! ELSE DROP THEN 1 _ACT-U +! THEN
    1 _ACC-N +!
    _ACT-MARKER
    _ACC-NUMBER @ _ACC-LA @ _ACC-LU @ _ACC-L @ ACITE-RESOLVE
    CASE
        ACITE-R-OK OF
            S"  " _ACT+ DUP _ACT-VERSION
            _ACC-LU @ IF S" , page " _ACT+ _ACC-LA @ _ACC-LU @ _ACT+ THEN
            S" : " _ACT+ ACITES-RESOURCE$ _ACT-IDENTITY _ACT+
        ENDOF
        ACITE-R-NO-PAGE OF
            S"  " _ACT+ _ACT-VERSION
            S" , marks no page " _ACT+ _ACC-LA @ _ACC-LU @ _ACT+
        ENDOF
        \ The selector goes, and ENDCASE takes the source, 0.
        DROP S"  names no source this run read" _ACT+
    ENDCASE ;

\ Writes a line for each distinct citation of the text.
: _ACC-WRITE  ( -- )
    0 _ACC-N ! 0 _ACT-U !
    _ACC-TA @ _ACC-TU @
    BEGIN 2DUP ACITE-SCAN WHILE                 ( a u a' u' )
        2SWAP 2DROP
        \ The citation found starts where the scan stopped looking.
        _ACM-A @ _ACC-AT !
        ACITE-M-NUMBER @ _ACC-NUMBER ! ACITE-M-LA @ _ACC-LA ! ACITE-M-LU @ _ACC-LU !
        2>R _ACC-SEEN? 0= IF _ACC-LINE THEN 2R>
    REPEAT
    2DROP 2DROP ;

\ ACITE-CARD ( text-a text-u ledger -- a u ior )
\   What the citations of TEXT name, a line for each distinct citation in
\   the order it first appears: "[N] TITLE, revision R: RESOURCE", with
\   ", page LABEL" before the colon for a page; or the citation and why
\   it names nothing the run read.  The lines are a block the caller
\   frees; 0 0 0 when TEXT cites nothing, and 0 0 ACITE-S-NOMEM when
\   memory refused the block.
: ACITE-CARD  ( text-a text-u ledger -- a u ior )
    _ACC-L ! _ACC-TU ! _ACC-TA !
    0 _ACT-A ! _ACC-WRITE
    _ACC-N @ 0= IF 0 0 ACITE-S-OK EXIT THEN
    _ACT-U @ ALLOCATE IF DROP 0 0 ACITE-S-NOMEM EXIT THEN _ACT-A !
    _ACC-WRITE
    _ACT-A @ _ACT-U @ 0 _ACT-A ! ACITE-S-OK ;

\ =====================================================================
\  A lineage from a text's citations
\ =====================================================================

VARIABLE _ACG-LIST         \ the lineage being written
VARIABLE _ACG-K            \ the versions written, or counted
VARIABLE _ACG-SRC

\ Whether two sources name one exact version.
: _ACG-SAME?  ( source source -- flag )
    2DUP ACITES-REVISION SWAP ACITES-REVISION <> IF 2DROP 0 EXIT THEN
    2DUP ACITES-DIGEST$ ROT ACITES-DIGEST$ STR-STR= 0= IF 2DROP 0 EXIT THEN
    ACITES-RESOURCE$ ROT ACITES-RESOURCE$ STR-STR= ;

\ Whether a citation before _ACC-AT names the exact version of _ACG-SRC.
: _ACG-SEEN?  ( -- flag )
    _ACC-TA @ _ACC-AT @ OVER -
    BEGIN ACITE-SCAN WHILE
        ACITE-M-NUMBER @ ACITE-M-LA @ ACITE-M-LU @ _ACC-L @ ACITE-RESOLVE
        DROP ?DUP IF _ACG-SRC @ _ACG-SAME? IF 2DROP -1 EXIT THEN THEN
    REPEAT
    2DROP 0 ;

\ The refusal: "The content cites [N], which names no source this run
\ read." or "The content cites [N, p. LABEL], but source N marks no page
\ LABEL.", into the ledger's refusal.
: _ACG-REFUSE  ( reason -- )
    _ACC-L @ ACITE-REFUSAL-CLEAR
    0 _ACT-A !
    2 0 DO
        0 _ACT-U !
        S" The content cites " _ACT+ _ACT-MARKER
        DUP ACITE-R-NO-PAGE = IF
            S" , but source " _ACT+ ACITE-M-NUMBER @ _ACT-N+
            S"  marks no page " _ACT+ ACITE-M-LA @ ACITE-M-LU @ _ACT+ S" ." _ACT+
        ELSE
            S" , which names no source this run read." _ACT+
        THEN
        I 0= IF
            _ACT-U @ ALLOCATE IF DROP LEAVE THEN _ACT-A !
        THEN
    LOOP
    DROP
    _ACT-A @ ?DUP IF
        _ACC-L @ ?DUP IF
            TUCK _ACL-REFUSAL-A + ! _ACT-U @ SWAP _ACL-REFUSAL-U + !
        ELSE
            FREE
        THEN
    THEN
    0 _ACT-A ! ;

\ Writes, or counts, the version of _ACG-SRC as the next lineage entry.
: _ACG-ENTRY  ( -- ior )
    _ACG-LIST @ 0= IF 1 _ACG-K +! 0 EXIT THEN
    _ACG-K @ _ACG-LIST @ CV-LIST-NTH 1 _ACG-K +!
    3 OVER CV-MAP! ?DUP IF NIP EXIT THEN
    XVER-RESOURCE$ 0 3 PICK CV-MAP-SLOT! ?DUP IF NIP NIP EXIT THEN
        _ACG-SRC @ ACITES-RESOURCE$ ROT CV-RESOURCE! ?DUP IF NIP EXIT THEN
    XVER-REVISION$ 1 3 PICK CV-MAP-SLOT! ?DUP IF NIP NIP EXIT THEN
        _ACG-SRC @ ACITES-REVISION SWAP CV-INT!
    XVER-DIGEST$ 2 3 ROLL CV-MAP-SLOT! ?DUP IF NIP EXIT THEN
        _ACG-SRC @ ACITES-DIGEST$ ROT CV-STRING! ;

\ Walks the text's citations, writing or counting each distinct version.
: _ACG-WALK  ( -- status )
    0 _ACG-K !
    _ACC-TA @ _ACC-TU @
    BEGIN 2DUP ACITE-SCAN WHILE
        2SWAP 2DROP
        _ACM-A @ _ACC-AT !
        ACITE-M-NUMBER @ ACITE-M-LA @ ACITE-M-LU @ _ACC-L @ ACITE-RESOLVE
        ?DUP IF NIP _ACG-REFUSE 2DROP ACITE-S-UNREAD EXIT THEN
        _ACG-SRC !
        2>R _ACG-SEEN? 0= IF
            _ACG-ENTRY IF 2R> 2DROP ACITE-S-NOMEM EXIT THEN
        THEN 2R>
    REPEAT
    2DROP 2DROP ACITE-S-OK ;

\ ACITE-LINEAGE ( text-a text-u list ledger -- status )
\   Makes LIST, a value, the exact versions TEXT cites, each once, in the
\   order it is first cited: maps of resource, domain_revision and
\   content_digest (exact-version.f), from the ledger's sources.  LIST is
\   an empty list when TEXT cites nothing.  ACITE-S-OK; ACITE-S-UNREAD
\   when a citation names nothing the run read, which ACITE-REFUSAL$
\   says, LIST left as it was; or ACITE-S-NOMEM, LIST emptied.
: ACITE-LINEAGE  ( text-a text-u list ledger -- status )
    _ACC-L ! >R _ACC-TU ! _ACC-TA !
    _ACC-L @ ACITE-REFUSAL-CLEAR
    0 _ACG-LIST ! _ACG-WALK ?DUP IF R> DROP EXIT THEN
    _ACG-K @ R@ CV-LIST! IF R> DROP ACITE-S-NOMEM EXIT THEN
    R@ _ACG-LIST ! _ACG-WALK
    DUP IF R@ CV-FREE THEN R> DROP ;
