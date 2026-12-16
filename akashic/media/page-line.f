\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  media/page-line.f — the line that marks a page's start in a text
\ =====================================================================
\
\  A document's text, as media/document-text.f gives it, marks the start
\  of each page with a line of its own, "[page LABEL]", holding the label
\  the file gives the page (pdf/labels.f), such as iv, or its number from
\  1.  Library keeps that text as a PDF's capture, and the Agent's
\  citations name a page by its label, so the line's form is defined here
\  once: document-text.f writes it, and PAGE-LINE-LABEL reads it.
\
\  Prefix: PAGE-LINE- (public), _PGL- (private)
\
\  Public API:
\    PAGE-LINE-OPEN$   ( -- a u )   "[page "
\    PAGE-LINE-CLOSE$  ( -- a u )   "]"
\    PAGE-LINE-LABEL   ( a u -- label-a label-u flag )
\      Whether the line A U is a page line, and its label.  A page line
\      begins with "[page ", ends with "]" and holds a label of at least
\      one byte between them; the label is everything between the two.
\    PAGE-LINE-EACH    ( text-a text-u xt context -- )
\      Gives XT ( label-a label-u context -- ) the label of each page
\      line of TEXT, in order.  Lines end at LF, as document-text.f
\      writes them.  One call runs at a time.
\    PAGE-LINE-HAS?    ( label-a label-u text-a text-u -- flag )
\      Whether TEXT holds a page line whose label is LABEL.
\ =====================================================================

PROVIDED akashic-media-page-line

: PAGE-LINE-OPEN$   ( -- a u ) S" [page " ;
: PAGE-LINE-CLOSE$  ( -- a u ) S" ]" ;

: PAGE-LINE-LABEL  ( a u -- label-a label-u flag )
    DUP PAGE-LINE-OPEN$ NIP PAGE-LINE-CLOSE$ NIP + > 0= IF 2DROP 0 0 0 EXIT THEN
    OVER PAGE-LINE-OPEN$ TUCK COMPARE IF 2DROP 0 0 0 EXIT THEN
    2DUP + PAGE-LINE-CLOSE$ NIP - PAGE-LINE-CLOSE$ TUCK COMPARE IF
        2DROP 0 0 0 EXIT
    THEN
    SWAP PAGE-LINE-OPEN$ NIP + SWAP
    PAGE-LINE-OPEN$ NIP - PAGE-LINE-CLOSE$ NIP - -1 ;

VARIABLE _PGL-XT  ( holds: xt( label-a label-u context -- ) )
VARIABLE _PGL-CTX
VARIABLE _PGL-A        \ where the line being looked at starts

\ Gives the label of the line from _PGL-A to END, when it is a page line.
: _PGL-LINE  ( end -- )
    _PGL-A @ TUCK - PAGE-LINE-LABEL IF
        _PGL-CTX @ _PGL-XT @ EXECUTE
    ELSE
        2DROP
    THEN ;

: PAGE-LINE-EACH  ( text-a text-u xt context -- )
    _PGL-CTX ! _PGL-XT ! OVER _PGL-A ! OVER + SWAP
    BEGIN 2DUP > WHILE
        DUP C@ 10 = IF DUP _PGL-LINE DUP 1+ _PGL-A ! THEN
        1+
    REPEAT
    NIP _PGL-LINE ;

VARIABLE _PGL-LA
VARIABLE _PGL-LU
VARIABLE _PGL-FOUND

: _PGL-MATCH  ( label-a label-u context -- )
    DROP _PGL-LA @ _PGL-LU @ COMPARE 0= IF -1 _PGL-FOUND ! THEN ;

: PAGE-LINE-HAS?  ( label-a label-u text-a text-u -- flag )
    2SWAP _PGL-LU ! _PGL-LA ! 0 _PGL-FOUND !
    _PGL-LU @ 1 < IF 2DROP 0 EXIT THEN
    ['] _PGL-MATCH 0 PAGE-LINE-EACH _PGL-FOUND @ ;
