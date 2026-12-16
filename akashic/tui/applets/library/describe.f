\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  library/describe.f - The exact state of a Library resource now
\ =====================================================================
\  Library's documents' owner names a describe word beside its attach
\  word in Desk's owner directory (interop/resource-owners.f).  Desk's
\  authority service asks it for the exact state of a collection a
\  Practice binds when an operation's scope carries that state: the
\  collection-scoped reads, library.document.query and
\  library.document.read, take a collection's domain revision and its
\  request seal beside its identity (capabilities.f).  LIBRARY-DESCRIBE
\  answers an exact locator of the collection: its domain revision, its
\  request seal as a semantic-state digest, and the state contract
\  LIBRARY-COLLECTION-CONTRACT$ that says what that digest is.  For a
\  document it answers the exact locator of its current version: its
\  domain revision and its content's digest under Library's projection
\  contract, the locator a lens snapshots it with (Pad's tab on a Library
\  document).  It reads through the publication's root and the root's own
\  service work.
\ =====================================================================

PROVIDED akashic-tui-library-describe

REQUIRE projection-adapter.f
REQUIRE ../../../interop/qualified-locator.f

\ The state contract of a collection's exact locator: its digest is the
\ collection's request seal.
: LIBRARY-COLLECTION-CONTRACT$  ( -- a u )
    S" org.akashic.library.collection-seal.v1" ;

CREATE _LDS-READ-RAW LIBRARY-COLLECTION-READ-REQUEST-SIZE 7 + ALLOT
CREATE _LDS-COLLECTION-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _LDS-REF-RAW RREF-SIZE 7 + ALLOT
: _LDS-READ        ( -- request )    _LDS-READ-RAW 7 + -8 AND ;
: _LDS-COLLECTION  ( -- collection ) _LDS-COLLECTION-RAW 7 + -8 AND ;
: _LDS-REF         ( -- ref )        _LDS-REF-RAW 7 + -8 AND ;
CREATE _LDS-DOC-READ-RAW LIBRARY-DOCUMENT-READ-REQUEST-SIZE 7 + ALLOT
CREATE _LDS-ENTRY-RAW LIB-ENTRY-SIZE 7 + ALLOT
CREATE _LDS-DESCRIPTOR-RAW LIBPA-CONTENT-DESCRIPTOR-SIZE 7 + ALLOT
: _LDS-DOC-READ    ( -- request )    _LDS-DOC-READ-RAW 7 + -8 AND ;
: _LDS-ENTRY       ( -- entry )      _LDS-ENTRY-RAW 7 + -8 AND ;
: _LDS-DESCRIPTOR  ( -- descriptor ) _LDS-DESCRIPTOR-RAW 7 + -8 AND ;
VARIABLE _LDS-LOC
VARIABLE _LDS-ROOT

\ The exact locator of the current version of the document LOCATOR
\ names, into RESULT; 0, or the read's status.
: _LDS-DOCUMENT  ( result -- status )
    >R
    _LDS-DOC-READ LIBRARY-DOCUMENT-READ-REQUEST-INIT
    _LDS-LOC @ QLOC.REF RREF.ID _LDS-DOC-READ LSDQR.RID RID-COPY
    _LDS-ENTRY _LDS-DOC-READ LSDQR.ENTRY !
    _LDS-DESCRIPTOR _LDS-DOC-READ LSDQR.DESCRIPTOR !
    _LDS-DOC-READ _LDS-ROOT @ LPR.SERVICE @ _LDS-ROOT @ LPR.WORK
        LIBRARY-SERVICE-READ-CURRENT ?DUP IF R> DROP EXIT THEN
    _LDS-REF RREF-INIT
    _LDS-ENTRY LIBE.ID _LDS-REF RREF.ID RID-COPY
    LIBRARY-PROJECTION-OWNER$ _LDS-REF
    _LDS-ENTRY LIBE.DOMAIN-REVISION @ _LDS-ENTRY LIBE.CONTENT-DIGEST
    QLOC-DK-PROJECTION-CONTENT LIBRARY-PROJECTION-CONTRACT$ R> QLOC-EXACT! ;

\ LIBRARY-DESCRIBE ( locator root result -- status )
\   Fills RESULT with the exact locator of the collection or document
\   LOCATOR names, read through ROOT, the publication's projection root,
\   and answers 0; or what refused it, such as a locator of another
\   owner, a resource Library does not hold, or a store not yet loaded.
: LIBRARY-DESCRIBE  ( locator root result -- status )
    >R _LDS-ROOT ! _LDS-LOC !
    _LDS-LOC @ QLOC-OWNER$ LIBRARY-PROJECTION-OWNER$ STR-STR= 0= IF
        R> DROP LIBRARY-SERVICE-S-INVALID EXIT
    THEN
    _LDS-READ LIBRARY-COLLECTION-READ-REQUEST-INIT
    _LDS-LOC @ QLOC.REF RREF.ID _LDS-READ LSCRR.RID RID-COPY
    _LDS-COLLECTION _LDS-READ LSCRR.RESULT !
    _LDS-READ _LDS-ROOT @ LPR.SERVICE @ _LDS-ROOT @ LPR.WORK
        LIBRARY-SERVICE-READ-COLLECTION
    DUP LIBRARY-SERVICE-S-NOT-FOUND = IF DROP R> _LDS-DOCUMENT EXIT THEN
    ?DUP IF R> DROP EXIT THEN
    _LDS-REF RREF-INIT
    _LDS-COLLECTION LIBPAC.ID _LDS-REF RREF.ID RID-COPY
    LIBRARY-PROJECTION-OWNER$ _LDS-REF
    _LDS-COLLECTION LIBPAC.REVISION @ _LDS-COLLECTION LIBPAC.REQUEST-SEAL
    QLOC-DK-SEMANTIC-STATE LIBRARY-COLLECTION-CONTRACT$ R> QLOC-EXACT! ;
