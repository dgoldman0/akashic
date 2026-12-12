\ =====================================================================
\  library/describe.f - The exact state of a Library collection now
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
\  LIBRARY-COLLECTION-CONTRACT$ that says what that digest is.  It reads
\  through the publication's root and the root's own service work.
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
VARIABLE _LDS-LOC
VARIABLE _LDS-ROOT

\ LIBRARY-DESCRIBE ( locator root result -- status )
\   Fills RESULT with the exact locator of the collection LOCATOR names,
\   read through ROOT, the publication's projection root, and answers 0;
\   or what refused it, such as a locator of another owner, a resource
\   that is not a collection, or a store not yet loaded.
: LIBRARY-DESCRIBE  ( locator root result -- status )
    >R _LDS-ROOT ! _LDS-LOC !
    _LDS-LOC @ QLOC-OWNER$ LIBRARY-PROJECTION-OWNER$ STR-STR= 0= IF
        R> DROP LIBRARY-SERVICE-S-INVALID EXIT
    THEN
    _LDS-READ LIBRARY-COLLECTION-READ-REQUEST-INIT
    _LDS-LOC @ QLOC.REF RREF.ID _LDS-READ LSCRR.RID RID-COPY
    _LDS-COLLECTION _LDS-READ LSCRR.RESULT !
    _LDS-READ _LDS-ROOT @ LPR.SERVICE @ _LDS-ROOT @ LPR.WORK
        LIBRARY-SERVICE-READ-COLLECTION ?DUP IF R> DROP EXIT THEN
    _LDS-REF RREF-INIT
    _LDS-COLLECTION LIBPAC.ID _LDS-REF RREF.ID RID-COPY
    LIBRARY-PROJECTION-OWNER$ _LDS-REF
    _LDS-COLLECTION LIBPAC.REVISION @ _LDS-COLLECTION LIBPAC.REQUEST-SEAL
    QLOC-DK-SEMANTIC-STATE LIBRARY-COLLECTION-CONTRACT$ R> QLOC-EXACT! ;
