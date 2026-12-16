\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  media/document-text.f — a document's text, a piece at a time
\ =====================================================================
\
\  DOC-TEXT-EACH reads a document (document.f) whole, in reading order,
\  and gives its text to a word of the caller's a piece at a time: each
\  block's text, with a blank line between two blocks, and for the start
\  of a page, which a PDF's reader puts before each page's blocks, a line
\  of its own, "[page LABEL]", holding the label the file gives the page
\  (pdf/labels.f), such as iv, or its number from 1; page-line.f defines
\  the line's form.  A block's text is the document's words as the reader
\  gives them, a heading's and a list item's alike; a block with no text,
\  such as a rule, gives nothing.
\  The caller decides what the text becomes and how much of it to keep,
\  so File Explorer can hand a PDF's text to the Agent and Library can
\  import it, with the same page markers, from this one definition.
\
\  A document in parts, a PDF a part for each page, is read a part at a
\  time; each part's contents are given back once its text is given, so
\  the memory the text takes is the caller's alone.  The document is
\  opened and closed here, its memory from MSRC; the caller owns SOURCE.
\  The document is closed and its memory given back on every path, a
\  throw from the caller's word included, which then goes on to the
\  caller.  One call runs at a time: the call keeps its state in this
\  module's variables, as the document reader it drives keeps its own.
\
\  Prefix: DOC-TEXT- (public), _DTX- (private)
\
\  Public API:
\    DOC-TEXT-EACH  ( source reader msrc xt context -- status )
\      XT ( a u context -- ior ) takes each piece.  A nonzero ior stops
\      the reading and is the answer.  Otherwise the answer is DOC-S-OK,
\      or the document's status: DOC-S-LOCKED for a file that needs a
\      password, DOC-S-READ for one that cannot be read, DOC-S-MEMORY
\      when MSRC refuses.
\ =====================================================================

REQUIRE document.f
REQUIRE page-line.f
REQUIRE ../utils/memory-source.f

PROVIDED akashic-media-document-text

VARIABLE _DTX-XT  ( holds: xt( a u context -- ior ) )
VARIABLE _DTX-CTX
VARIABLE _DTX-DOC      \ the open document, DOC-SIZE bytes from _DTX-MSRC
VARIABLE _DTX-MSRC
VARIABLE _DTX-ANY      \ whether a piece has been given, so the next block
                       \ starts after a blank line
VARIABLE _DTX-C

CREATE _DTX-BLANK 10 C, 10 C,

: _DTX-GIVE  ( a u -- ior )  _DTX-CTX @ _DTX-XT @ EXECUTE ;

\ The page's start: "[page LABEL]" (page-line.f).
: _DTX-PAGE  ( label-a label-u -- ior )
    PAGE-LINE-OPEN$ _DTX-GIVE ?DUP IF NIP NIP EXIT THEN
    _DTX-GIVE ?DUP IF EXIT THEN
    PAGE-LINE-CLOSE$ _DTX-GIVE ;

\ Gives block INDEX's text, after a blank line when a piece came before.
: _DTX-BLOCK  ( index -- ior )
    _DTX-DOC @ DOC-CONTENT ?DUP IF NIP EXIT THEN
    _DTX-C !
    _DTX-C @ DCT-TEXT NIP 0= IF 0 EXIT THEN
    _DTX-ANY @ IF _DTX-BLANK 2 _DTX-GIVE ?DUP IF EXIT THEN THEN
    -1 _DTX-ANY !
    _DTX-C @ DCT-KIND@ DOC-B-PAGE = IF _DTX-C @ DCT-TEXT _DTX-PAGE EXIT THEN
    _DTX-C @ DCT-TEXT _DTX-GIVE ;

\ Gives the text of the COUNT blocks from FIRST, then gives back their
\ contents.
: _DTX-BLOCKS  ( first count -- ior )
    OVER + SWAP ?DO
        I _DTX-BLOCK ?DUP IF UNLOOP EXIT THEN
    LOOP
    0 0 _DTX-DOC @ DOC-KEEP  0 ;

\ A document without parts holds its blocks from the start, in runs of
\ this many between the times their contents are given back.
64 CONSTANT _DTX-RUN

: _DTX-WHOLE  ( -- ior )
    0 BEGIN DUP _DTX-DOC @ DOC-COUNT < WHILE
        DUP _DTX-DOC @ DOC-COUNT OVER - _DTX-RUN MIN _DTX-BLOCKS
        ?DUP IF NIP EXIT THEN
        _DTX-RUN +
    REPEAT
    DROP 0 ;

: _DTX-PARTS  ( -- ior )
    _DTX-DOC @ DOC-PARTS 0 ?DO
        I _DTX-DOC @ DOC-READ-PART ?DUP IF UNLOOP EXIT THEN
        I _DTX-DOC @ DOC-PART-FIRST I _DTX-DOC @ DOC-PART-COUNT _DTX-BLOCKS
        ?DUP IF UNLOOP EXIT THEN
    LOOP
    0 ;

: _DTX-READ  ( -- ior )
    _DTX-DOC @ DOC-PARTS IF _DTX-PARTS ELSE _DTX-WHOLE THEN ;

: DOC-TEXT-EACH  ( source reader msrc xt context -- status )
    _DTX-CTX ! _DTX-XT ! DUP _DTX-MSRC !  0 _DTX-ANY !
    DOC-SIZE OVER MSRC-ALLOC DUP 0= IF 2DROP 2DROP DOC-S-MEMORY EXIT THEN
    DUP _DTX-DOC !                                ( source reader msrc doc )
    DOC-OPEN ?DUP IF
        _DTX-DOC @ DOC-SIZE _DTX-MSRC @ MSRC-FREE EXIT
    THEN
    \ The caller's word may throw: the document is closed and its memory
    \ given back all the same, and the throw goes on to the caller.
    ['] _DTX-READ CATCH
    _DTX-DOC @ DOC-CLOSE
    _DTX-DOC @ DOC-SIZE _DTX-MSRC @ MSRC-FREE
    ?DUP IF THROW THEN ;
