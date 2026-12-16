\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ xml.f — XML reader & builder vocabulary
\
\ Builds on akashic-markup-core for XML-specific parsing.
\ Case-sensitive tag matching.  Strict well-formedness.
\
\ Prefix: XML-   (public API)
\         _XML-  (internal helpers)
\
\ Load with:   REQUIRE xml.f

PROVIDED akashic-xml
REQUIRE core.f

\ =====================================================================
\  XML Reader
\ =====================================================================

\ XML-ENTER ( addr len -- addr' len' )
\   Enter an element: skip past the opening tag.
: XML-ENTER  ( addr len -- addr' len' )
    MU-ENTER ;

\ XML-TEXT ( addr len -- txt-a txt-u )
\   Extract text content of the current element.
\   Cursor must be at the opening tag.
\   Returns the text before any child element or close tag.
: XML-TEXT  ( addr len -- txt-a txt-u )
    MU-ENTER
    MU-GET-TEXT 2SWAP 2DROP ;

\ XML-INNER ( addr len -- inner-a inner-u )
\   Extract everything between open and close tags.
: XML-INNER  ( addr len -- inner-a inner-u )
    MU-INNER ;

\ XML-CHILD ( addr len name-a name-u -- addr' len' )
\   Find a child element by tag name.
\   Cursor must be at the PARENT's opening tag.
\   After: cursor at the child's opening tag.
\   Aborts if not found.
VARIABLE _XC-NA  VARIABLE _XC-NL

: XML-CHILD  ( addr len name-a name-u -- addr' len' )
    _XC-NL !  _XC-NA !
    MU-ENTER
    _XC-NA @ _XC-NL @ MU-FIND-TAG
    0= IF MU-E-NOT-FOUND MU-FAIL THEN ;

\ XML-CHILD? ( addr len name-a name-u -- addr' len' flag )
\   Like XML-CHILD but returns flag instead of aborting.
: XML-CHILD?  ( addr len name-a name-u -- addr' len' flag )
    _XC-NL !  _XC-NA !
    MU-ENTER
    _XC-NA @ _XC-NL @ MU-FIND-TAG ;

\ XML-ATTR ( tag-a tag-u attr-a attr-u -- val-a val-u )
\   Get attribute value from a tag.  Cursor at opening '<'.
\   Aborts if attribute not found.
: XML-ATTR  ( tag-a tag-u attr-a attr-u -- val-a val-u )
    2>R
    MU-GET-TAG-BODY MU-SKIP-NAME
    2R> MU-ATTR-FIND
    0= IF 2DROP MU-E-NOT-FOUND MU-FAIL 0 0 THEN ;

\ XML-ATTR? ( tag-a tag-u attr-a attr-u -- val-a val-u flag )
\   Like XML-ATTR but returns flag.
: XML-ATTR?  ( tag-a tag-u attr-a attr-u -- val-a val-u flag )
    2>R
    MU-GET-TAG-BODY MU-SKIP-NAME
    2R> MU-ATTR-FIND ;

\ XML-SKIP-PI ( addr len -- addr' len' )
\   Skip a processing instruction <?...?>.
: XML-SKIP-PI  ( addr len -- addr' len' )
    MU-SKIP-PI ;

\ XML-SKIP-CDATA ( addr len -- addr' len' )
\   Skip a CDATA section <![CDATA[...]]>.
: XML-SKIP-CDATA  ( addr len -- addr' len' )
    MU-SKIP-CDATA ;

\ XML-GET-CDATA ( addr len -- txt-a txt-u )
\   Extract the content of a CDATA section (without delimiters).
\   Cursor must be at '<![CDATA['.
VARIABLE _XGC-A
: XML-GET-CDATA  ( addr len -- txt-a txt-u )
    DUP 9 < IF 2DROP 0 0 EXIT THEN
    9 /STRING                        \ skip '<![CDATA['
    OVER _XGC-A !
    BEGIN
        DUP 0> WHILE
        DUP 3 >= IF
            OVER _XGC-A @ = 0= IF   \ not at start  (skip)
            THEN
            OVER C@ 93 =            \ ]
            IF OVER 1+ C@ 93 =      \ ]
            IF OVER 2 + C@ 62 = IF  \ >
                DROP _XGC-A @ -      \ content length
                _XGC-A @ SWAP EXIT
            THEN THEN THEN
        THEN
        1 /STRING
    REPEAT
    \ no closing ]]> found
    DROP _XGC-A @ -
    _XGC-A @ SWAP ;

\ XML-PATH ( addr len path-a path-u -- addr' len' )
\   Navigate a slash-separated path: "a/b/c"
\   Cursor should be at or before the root element.
\   Intermediate segments: MU-FIND-TAG + MU-ENTER.
\   Last segment: MU-FIND-TAG only (cursor left AT element).
VARIABLE _XP-PA  VARIABLE _XP-PL   \ remaining path
VARIABLE _XP-SA  VARIABLE _XP-SL   \ current segment

: XML-PATH  ( addr len path-a path-u -- addr' len' )
    _XP-PL !  _XP-PA !
    _XP-PA @ _XP-SA !
    0 _XP-SL !
    BEGIN
        _XP-PL @ 0> WHILE
        _XP-PA @ C@ 47 = IF     \ '/'
            1 _XP-PA +!  -1 _XP-PL +!
            _XP-SL @ 0> IF
                _XP-SA @ _XP-SL @ MU-FIND-TAG
                IF MU-ENTER THEN
            THEN
            _XP-PA @ _XP-SA !
            0 _XP-SL !
        ELSE
            1 _XP-SL +!
            1 _XP-PA +!  -1 _XP-PL +!
        THEN
    REPEAT
    \ last segment (no trailing slash)
    _XP-SL @ 0> IF
        _XP-SA @ _XP-SL @ MU-FIND-TAG DROP
    THEN ;

\ XML-EACH-CHILD ( addr len -- addr' len' name-a name-u flag )
\   Iterate child elements.  Call with cursor INSIDE an element
\   (past the opening tag).
\   Returns: cursor at next sibling, current child's tag name, flag.
\   flag = -1 if a child found, 0 if no more.
\   To iterate, use the returned cursor for the next call after
\   skipping the current child with MU-SKIP-ELEMENT.
VARIABLE _XEC-NA  VARIABLE _XEC-NL

: XML-EACH-CHILD  ( addr len -- addr' len' name-a name-u flag )
    MU-SKIP-WS
    MU-SKIP-TO-TAG
    DUP 0= IF 0 0 0 EXIT THEN
    2DUP MU-TAG-TYPE
    DUP MU-T-CLOSE = OVER MU-T-TEXT = OR IF
        DROP 0 0 0 EXIT              \ end of children
    THEN
    DUP MU-T-COMMENT = IF
        DROP MU-SKIP-COMMENT RECURSE EXIT
    THEN
    DUP MU-T-PI = IF
        DROP MU-SKIP-PI RECURSE EXIT
    THEN
    DROP
    2DUP MU-GET-TAG-NAME _XEC-NL ! _XEC-NA ! 2DROP
    _XEC-NA @ _XEC-NL @ -1 ;

\ =====================================================================
\  XML Builder
\ =====================================================================

\ Output goes into the caller's buffer.  Bytes past its end are counted
\ but not written: XML-OUTPUT-NEED is the size a buffer needs to hold all
\ the builder wrote since XML-SET-OUTPUT, and XML-OUTPUT-OK? says whether
\ it all fit, so 0 0 XML-SET-OUTPUT measures a document.  The builder
\ escapes markup; it does not check that text is UTF-8 or holds only the
\ characters XML allows, which a caller taking text from outside checks.
VARIABLE _XB-BUF   VARIABLE _XB-MAX   VARIABLE _XB-POS   VARIABLE _XB-SPILL

: XML-SET-OUTPUT  ( addr max -- )
    _XB-MAX !  _XB-BUF !  0 _XB-POS !  0 _XB-SPILL ! ;

: XML-OUTPUT-RESET  ( -- )
    0 _XB-POS !  0 _XB-SPILL ! ;

: XML-OUTPUT-RESULT  ( -- addr len )
    _XB-BUF @ _XB-POS @ ;

\ Whether all the builder wrote fit in the buffer.
: XML-OUTPUT-OK?  ( -- flag )  _XB-SPILL @ 0= ;

\ The bytes the builder wrote, kept or not.
: XML-OUTPUT-NEED  ( -- u )  _XB-POS @ _XB-SPILL @ + ;

: _XML-EMIT  ( char -- )
    _XB-POS @ _XB-MAX @ < IF
        _XB-BUF @ _XB-POS @ + C!
        1 _XB-POS +!
    ELSE
        DROP 1 _XB-SPILL +!
    THEN ;

: _XML-TYPE  ( addr len -- )
    0 ?DO
        DUP I + C@ _XML-EMIT
    LOOP DROP ;

\ XML-< ( name-a name-u -- )
\   Start an opening tag: outputs '<' + name
: XML-<  ( name-a name-u -- )
    60 _XML-EMIT                     \ '<'
    _XML-TYPE ;

\ XML-> ( -- )
\   Close an opening tag: outputs '>'
: XML->  ( -- )
    62 _XML-EMIT ;                   \ '>'

\ XML-/> ( -- )
\   Self-closing tag end: outputs '/>'
: XML-/>  ( -- )
    47 _XML-EMIT  62 _XML-EMIT ;    \ '/>'

\ XML-</ ( name-a name-u -- )
\   Closing tag: outputs '</name>'
: XML-</  ( name-a name-u -- )
    60 _XML-EMIT  47 _XML-EMIT      \ '</'
    _XML-TYPE
    62 _XML-EMIT ;                   \ '>'

: _XML-DECIMAL  ( u -- )
    DUP 10 U< IF 48 + _XML-EMIT EXIT THEN
    10 /MOD RECURSE 48 + _XML-EMIT ;

\ XML-CHAR-REF! ( cp -- )
\   Emit the character reference &#N; for code point CP.
: XML-CHAR-REF!  ( cp -- )
    38 _XML-EMIT 35 _XML-EMIT _XML-DECIMAL 59 _XML-EMIT ;

\ _XML-ESCAPE-CHAR ( char attr? -- )
\   Emit CHAR escaped for character data, or for a double-quoted
\   attribute value when ATTR? is true.
: _XML-ESCAPE-CHAR  ( char attr? -- )
    >R
    DUP 38 = IF DROP R> DROP S" &amp;" _XML-TYPE EXIT THEN
    DUP 60 = IF DROP R> DROP S" &lt;" _XML-TYPE EXIT THEN
    DUP 62 = IF DROP R> DROP S" &gt;" _XML-TYPE EXIT THEN
    DUP 13 = IF R> DROP XML-CHAR-REF! EXIT THEN
    R> IF
        DUP 34 = IF DROP S" &quot;" _XML-TYPE EXIT THEN
        DUP 9 = OVER 10 = OR IF XML-CHAR-REF! EXIT THEN
    THEN
    _XML-EMIT ;

\ XML-TEXT! ( txt-a txt-u -- )
\   Emit character data: & < > as entities, and CR as &#13;, which a
\   reader's end-of-line handling would otherwise turn into LF.
: XML-TEXT!  ( txt-a txt-u -- )
    0 ?DO
        DUP I + C@ 0 _XML-ESCAPE-CHAR
    LOOP DROP ;

\ XML-ATTR-TEXT! ( txt-a txt-u -- )
\   Emit text for a double-quoted attribute value: & < > " as entities,
\   and tab, LF and CR as references, which attribute-value normalization
\   would otherwise turn into spaces.
: XML-ATTR-TEXT!  ( txt-a txt-u -- )
    0 ?DO
        DUP I + C@ -1 _XML-ESCAPE-CHAR
    LOOP DROP ;

\ XML-ATTR! ( name-a name-u val-a val-u -- )
\   Add attribute to current tag: outputs ' name="value"', the value
\   escaped as XML-ATTR-TEXT! escapes it.
: XML-ATTR!  ( name-a name-u val-a val-u -- )
    2>R
    32 _XML-EMIT                     \ space
    _XML-TYPE                        \ name
    61 _XML-EMIT                     \ '='
    34 _XML-EMIT                     \ '"'
    2R> XML-ATTR-TEXT!               \ value
    34 _XML-EMIT ;                   \ '"'

\ XML-RAW! ( txt-a txt-u -- )
\   Emit raw text (no escaping).
: XML-RAW!  ( txt-a txt-u -- )
    _XML-TYPE ;

\ XML-COMMENT! ( txt-a txt-u -- )
\   Emit <!-- text -->
: XML-COMMENT!  ( txt-a txt-u -- )
    60 _XML-EMIT 33 _XML-EMIT       \ '<!'
    45 _XML-EMIT 45 _XML-EMIT       \ '--'
    32 _XML-EMIT                     \ space
    _XML-TYPE                        \ text
    32 _XML-EMIT                     \ space
    45 _XML-EMIT 45 _XML-EMIT       \ '--'
    62 _XML-EMIT ;                   \ '>'

\ XML-PI! ( target-a tu data-a du -- )
\   Emit <?target data?>
: XML-PI!  ( target-a tu data-a du -- )
    2>R
    60 _XML-EMIT 63 _XML-EMIT       \ '<?'
    _XML-TYPE                        \ target
    32 _XML-EMIT                     \ space
    2R> _XML-TYPE                    \ data
    63 _XML-EMIT 62 _XML-EMIT ;     \ '?>'

\ ── guard ────────────────────────────────────────────────
[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _xml-guard

' XML-ENTER       CONSTANT _xml-enter-xt
' XML-TEXT        CONSTANT _xml-text-xt
' XML-INNER       CONSTANT _xml-inner-xt
' XML-CHILD       CONSTANT _xml-child-xt
' XML-CHILD?      CONSTANT _xml-child-q-xt
' XML-ATTR        CONSTANT _xml-attr-xt
' XML-ATTR?       CONSTANT _xml-attr-q-xt
' XML-SKIP-PI     CONSTANT _xml-skip-pi-xt
' XML-SKIP-CDATA  CONSTANT _xml-skip-cdata-xt
' XML-GET-CDATA   CONSTANT _xml-get-cdata-xt
' XML-PATH        CONSTANT _xml-path-xt
' XML-EACH-CHILD  CONSTANT _xml-each-child-xt
' XML-SET-OUTPUT  CONSTANT _xml-set-output-xt
' XML-OUTPUT-RESET CONSTANT _xml-output-reset-xt
' XML-OUTPUT-RESULT CONSTANT _xml-output-result-xt
' XML-OUTPUT-OK?  CONSTANT _xml-output-ok-q-xt
' XML-OUTPUT-NEED CONSTANT _xml-output-need-xt
' XML-<           CONSTANT _xml-from-xt
' XML->           CONSTANT _xml-to-xt
' XML-/>          CONSTANT _xml-div-to-xt
' XML-</          CONSTANT _xml-from-div-xt
' XML-CHAR-REF!   CONSTANT _xml-char-ref-s-xt
' XML-ATTR-TEXT!  CONSTANT _xml-attr-text-s-xt
' XML-ATTR!       CONSTANT _xml-attr-s-xt
' XML-TEXT!       CONSTANT _xml-text-s-xt
' XML-RAW!        CONSTANT _xml-raw-s-xt
' XML-COMMENT!    CONSTANT _xml-comment-s-xt
' XML-PI!         CONSTANT _xml-pi-s-xt

: XML-ENTER       _xml-enter-xt _xml-guard WITH-GUARD ;
: XML-TEXT        _xml-text-xt _xml-guard WITH-GUARD ;
: XML-INNER       _xml-inner-xt _xml-guard WITH-GUARD ;
: XML-CHILD       _xml-child-xt _xml-guard WITH-GUARD ;
: XML-CHILD?      _xml-child-q-xt _xml-guard WITH-GUARD ;
: XML-ATTR        _xml-attr-xt _xml-guard WITH-GUARD ;
: XML-ATTR?       _xml-attr-q-xt _xml-guard WITH-GUARD ;
: XML-SKIP-PI     _xml-skip-pi-xt _xml-guard WITH-GUARD ;
: XML-SKIP-CDATA  _xml-skip-cdata-xt _xml-guard WITH-GUARD ;
: XML-GET-CDATA   _xml-get-cdata-xt _xml-guard WITH-GUARD ;
: XML-PATH        _xml-path-xt _xml-guard WITH-GUARD ;
: XML-EACH-CHILD  _xml-each-child-xt _xml-guard WITH-GUARD ;
: XML-SET-OUTPUT  _xml-set-output-xt _xml-guard WITH-GUARD ;
: XML-OUTPUT-RESET _xml-output-reset-xt _xml-guard WITH-GUARD ;
: XML-OUTPUT-RESULT _xml-output-result-xt _xml-guard WITH-GUARD ;
: XML-OUTPUT-OK?  _xml-output-ok-q-xt _xml-guard WITH-GUARD ;
: XML-OUTPUT-NEED _xml-output-need-xt _xml-guard WITH-GUARD ;
: XML-<           _xml-from-xt _xml-guard WITH-GUARD ;
: XML->           _xml-to-xt _xml-guard WITH-GUARD ;
: XML-/>          _xml-div-to-xt _xml-guard WITH-GUARD ;
: XML-</          _xml-from-div-xt _xml-guard WITH-GUARD ;
: XML-CHAR-REF!   _xml-char-ref-s-xt _xml-guard WITH-GUARD ;
: XML-ATTR-TEXT!  _xml-attr-text-s-xt _xml-guard WITH-GUARD ;
: XML-ATTR!       _xml-attr-s-xt _xml-guard WITH-GUARD ;
: XML-TEXT!       _xml-text-s-xt _xml-guard WITH-GUARD ;
: XML-RAW!        _xml-raw-s-xt _xml-guard WITH-GUARD ;
: XML-COMMENT!    _xml-comment-s-xt _xml-guard WITH-GUARD ;
: XML-PI!         _xml-pi-s-xt _xml-guard WITH-GUARD ;
[THEN] [THEN]
