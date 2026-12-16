\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  daybook/document-name.f - What names Daybook's document
\ =====================================================================
\  Daybook keeps one document for a Practice: its day book, Markdown
\  text of at most SDOC-MAX-BYTES bytes in the file SDOC-PATH$ of the
\  home of Daybook's stores.  Its identity is drawn from the Practice's
\  own (DAYBOOK-DOCUMENT-RID), so each Practice's day book is its own
\  and the same code names it wherever it runs: Daybook's resident,
\  which opens the document's owner inside Desk (resident.f), the owner
\  itself (shared-document.f), and Daybook's realize word, which makes
\  the document when a Practice that binds it is enrolled (realize.f).
\  A qualified locator of the document names DAYBOOK-OWNER$ as its
\  owner.
\ =====================================================================

PROVIDED akashic-daybook-document-name

REQUIRE ../../../runtime/identity.f
REQUIRE ../../../math/sha3.f

\ SDOC-PATH$ ( -- a u )
\   The file the owner keeps Daybook's document in, a path in the place
\   it is given.  Desk records it in its held-files table, so an applet
\   that opens this file by its path reaches the document through its
\   owner instead (utils/fs/held-files.f).
: SDOC-PATH$  ( -- a u )  S" /daybook.md" ;

\ The most bytes the document holds.
32768 CONSTANT SDOC-MAX-BYTES

\ The owner a qualified locator of the document names.
: DAYBOOK-OWNER$  ( -- a u )  S" org.akashic.daybook" ;

\ The service that lends the document inside Desk, whose name is also
\ what the document's identity is drawn from.
: DAYBOOK-DOCUMENT$  ( -- a u )  S" org.akashic.resource.daybook" ;

\ DAYBOOK-DOCUMENT-RID ( practice-id rid -- )
\   The document's identity for the Practice whose identity, RID-SIZE
\   bytes, is at PRACTICE-ID: the SHA3-256 of that identity and
\   DAYBOOK-DOCUMENT$, at RID.
: DAYBOOK-DOCUMENT-RID  ( practice-id rid -- )
    >R SHA3-256-BEGIN RID-SIZE SHA3-256-ADD
    DAYBOOK-DOCUMENT$ SHA3-256-ADD
    R> SHA3-256-END ;
