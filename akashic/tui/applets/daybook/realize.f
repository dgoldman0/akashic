\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  daybook/realize.f - Daybook realizes its document for a Practice
\ =====================================================================
\  A Practice may bind Daybook's document, the owner org.akashic.daybook
\  of the component org.akashic.daybook, as its calendar.  Enrollment
\  asks this realize word to realize it (runtime/practice-realize.f).
\  The document is the one Daybook's resident opens inside Desk: named
\  from the Practice's identity (DAYBOOK-DOCUMENT-RID) and kept in the
\  file SDOC-PATH$ of the home of Daybook's stores (document-name.f).  A
\  seed that imports a file gives the document its first content, a
\  sample day for one, written as the owner writes it, through a checked
\  replacement, when the home holds no document yet; a document already
\  there is the person's and stays as it is.  The seed's file must be
\  UTF-8 text of at most SDOC-MAX-BYTES bytes, as the owner's own
\  replacement requires.  The answer is the document's identity locator.
\
\  The image tool puts this module into an image's enrollment boot when
\  the image holds Daybook's package; Desk's image itself does not load
\  it.
\ =====================================================================

PROVIDED akashic-daybook-realize

REQUIRE ../../../runtime/practice-realize.f
REQUIRE ../../../runtime/resource-ref.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../text/utf8.f
REQUIRE document-name.f

\ The component Daybook's descriptor names (daybook.f), whose realize
\ word this is.
: _DBZ-COMPONENT$  ( -- a u )  S" org.akashic.daybook" ;

VARIABLE _DBZ-REQ
VARIABLE _DBZ-FD
VARIABLE _DBZ-BUF
VARIABLE _DBZ-LEN
CREATE _DBZ-REF-RAW RREF-SIZE 7 + ALLOT
: _DBZ-REF  ( -- ref ) _DBZ-REF-RAW 7 + -8 AND ;
CREATE _DBZ-REPL-RAW VREPL-SIZE 7 + ALLOT
: _DBZ-REPL  ( -- replacement ) _DBZ-REPL-RAW 7 + -8 AND ;

\ Refuses the request, saying WHY.
: _DBZ-REFUSE  ( why-a why-u -- status )
    _DBZ-REQ @ PRQ-WHY! PREALIZE-S-REFUSED ;

\ Whether the home of Daybook's stores holds the document's file.
: _DBZ-KEPT?  ( home -- flag )
    >R SDOC-PATH$ VFS-FF-READ R> PLACE-OPEN IF DROP 0 ELSE VFS-CLOSE -1 THEN ;

\ Reads the seed's file whole into _DBZ-BUF and _DBZ-LEN, a buffer the
\ caller frees, 0 for an empty file.
: _DBZ-READ  ( -- status )
    0 _DBZ-BUF ! 0 _DBZ-LEN !
    _DBZ-REQ @ PRQ.IMPORT @ 0= IF S" its seed's place cannot be read" _DBZ-REFUSE EXIT THEN
    _DBZ-REQ @ PRQ-PATH$ VFS-FF-READ _DBZ-REQ @ PRQ.IMPORT @ PLACE-OPEN IF
        DROP S" its seed's file cannot be read" _DBZ-REFUSE EXIT
    THEN
    _DBZ-FD !
    _DBZ-FD @ VFS-SIZE DUP _DBZ-LEN !
    DUP SDOC-MAX-BYTES > IF
        DROP _DBZ-FD @ VFS-CLOSE
        S" its seed's file is longer than a day book's 32768 bytes" _DBZ-REFUSE EXIT
    THEN
    ?DUP 0= IF _DBZ-FD @ VFS-CLOSE PREALIZE-S-OK EXIT THEN
    ALLOCATE IF DROP _DBZ-FD @ VFS-CLOSE PREALIZE-S-NOMEM EXIT THEN
    _DBZ-BUF !
    _DBZ-BUF @ _DBZ-LEN @ _DBZ-FD @ VFS-READ-EXACT
    _DBZ-FD @ VFS-CLOSE
    IF S" its seed's file cannot be read" _DBZ-REFUSE EXIT THEN
    _DBZ-BUF @ _DBZ-LEN @ UTF8-VALID? 0= IF
        S" its seed's file is not UTF-8 text" _DBZ-REFUSE EXIT
    THEN
    PREALIZE-S-OK ;

\ Writes the seed's bytes as the document, in HOME, through a checked
\ replacement, as the owner writes it.
: _DBZ-WRITE  ( home -- status )
    _DBZ-REPL VREPL-SIZE 0 FILL
    >R SDOC-PATH$ R> -1 _DBZ-REPL PLACE-VREPL! IF PREALIZE-S-IO EXIT THEN
    _DBZ-BUF @ _DBZ-LEN @ _DBZ-REPL VREPL-REPLACE
    DUP VREPL-S-OK = SWAP VREPL-S-COMMITTED-CLEANUP = OR
    _DBZ-REPL VREPL-FINI DROP
    IF PREALIZE-S-OK ELSE PREALIZE-S-IO THEN ;

\ Gives the document its first content from the seed's file when the
\ home holds no document yet.
: _DBZ-SEED  ( home -- status )
    DUP _DBZ-KEPT? IF DROP PREALIZE-S-OK EXIT THEN
    _DBZ-READ ?DUP IF NIP EXIT THEN
    _DBZ-LEN @ IF _DBZ-WRITE ELSE DROP PREALIZE-S-OK THEN ;

\ DAYBOOK-REALIZE ( request -- status )
\   Realizes Daybook's document for the Practice the request names.
: DAYBOOK-REALIZE  ( request -- status )
    _DBZ-REQ !
    _DBZ-REQ @ PRQ-OWNER$ DAYBOOK-OWNER$ STR-STR= 0= IF
        S" Daybook realizes its document, whose owner is org.akashic.daybook" _DBZ-REFUSE EXIT
    THEN
    _DBZ-REQ @ PRQ-URL$ NIP IF
        S" Daybook's document is seeded from a file, not a URL" _DBZ-REFUSE EXIT
    THEN
    _DBZ-REQ @ PRQ-HOME ?DUP 0= IF S" Daybook's stores have no home" _DBZ-REFUSE EXIT THEN
    _DBZ-REQ @ PRQ-PATH$ NIP IF
        _DBZ-SEED
        _DBZ-BUF @ ?DUP IF FREE THEN 0 _DBZ-BUF !
        ?DUP IF EXIT THEN
    ELSE
        DROP
    THEN
    _DBZ-REF RREF-INIT
    _DBZ-REQ @ PRQ.ID @ _DBZ-REF RREF.ID DAYBOOK-DOCUMENT-RID
    DAYBOOK-OWNER$ _DBZ-REF _DBZ-REQ @ PRQ.LOCATOR QLOC-IDENTITY!
    IF S" its locator cannot be made" _DBZ-REFUSE ELSE PREALIZE-S-OK THEN ;

_DBZ-COMPONENT$ ' DAYBOOK-REALIZE PREALIZE-REGISTER
