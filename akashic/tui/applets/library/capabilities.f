\ =====================================================================
\  capabilities.f - Exact public capability surface for Desk/Library
\ =====================================================================
\  Six static descriptors expose the Library owner.  A request reaches
\  Library's live lens, or Library's resident while it holds the store
\  (resident.f), and its handler works through that one's owner runtime
\  and capability work.  Handlers borrow CBR.ARGS for one synchronous
\  call and publish only owned CV result graphs.  No handler provisions
\  on status, discovers a VFS path, or touches CINST; request-bus owns
\  target revision publication for fresh mutations.
\
\  library.document.create may name the collection the document goes
\  into, which it joins in the same call, and the exact versions of
\  Library documents it derives from, its lineage, which Library checks
\  and records as the document's derived-from facts; it carries
\  CAP-F-LINEAGE.  library.document.query and library.document.read see
\  every active text member of a collection, managed documents and
\  captures alike, and a read answers the exact version it read, its
\  title and its text in the form interop/exact-version.f defines; it
\  carries CAP-F-EXACT-READ, so an Agent's run can cite it.
\  library.collection.open is Library's resource.open: it declares the
\  owner org.akashic.library and the kind collection (intent.f), and
\  shows the collection a qualified locator names in the lens; the
\  resident, which shows nothing, refuses it.
\ =====================================================================

PROVIDED akashic-lib-caps

REQUIRE capability-work.f
REQUIRE controller.f
REQUIRE resident.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/qualified-locator.f
REQUIRE ../../../interop/request-bus.f
REQUIRE ../../../interop/schema-common.f
REQUIRE ../../../interop/exact-version.f
REQUIRE ../../../interop/profiles/library-read-v1.f

\ =====================================================================
\ Frozen capability encoding bounds (plain / typed IVJSON)
\ =====================================================================
\ These are the complete public capability maps, not the narrower peer-body
\ projections used by a fixed-scope Rabbit profile.  Semantic maxima use the
\ handler's canonical R0, lowercase H64, and text-media invariants;
\ schema-wide maxima include the worst JSON escaping admitted by each coarse
\ text/resource shape.  Rabbit results use the schema-wide plain maxima.

\ =====================================================================
\ Static schemas and descriptors
\ =====================================================================

CREATE _LCAP-NULL-SCHEMA          CS-SIZE ALLOT
CREATE _LCAP-BOOL-SCHEMA          CS-SIZE ALLOT
CREATE _LCAP-NONNEG-SCHEMA        CS-SIZE ALLOT
CREATE _LCAP-REVISION-SCHEMA      CS-SIZE ALLOT
CREATE _LCAP-LIMIT-SCHEMA         CS-SIZE ALLOT
CREATE _LCAP-CONTENT-BYTES-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-R0-SCHEMA            CS-SIZE ALLOT
CREATE _LCAP-H64-SCHEMA           CS-SIZE ALLOT
CREATE _LCAP-TITLE128-SCHEMA      CS-SIZE ALLOT
CREATE _LCAP-TITLE64-SCHEMA       CS-SIZE ALLOT
CREATE _LCAP-MEDIA-SCHEMA         CS-SIZE ALLOT
CREATE _LCAP-CREATE-CONTENT-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-READ-CONTENT-SCHEMA  CS-SIZE ALLOT

CREATE _LCAP-MEMBERS-SCHEMA       CS-SIZE ALLOT
CREATE _LCAP-CURSOR-SCHEMA        CS-SIZE ALLOT
CREATE _LCAP-NULLABLE-CURSOR-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-ROW-SCHEMA           CS-SIZE ALLOT
CREATE _LCAP-ROWS-SCHEMA          CS-SIZE ALLOT
CREATE _LCAP-STATUS-OUT-SCHEMA    CS-SIZE ALLOT
CREATE _LCAP-DOCUMENT-CREATE-IN-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-DOCUMENT-CREATE-OUT-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-COLLECTION-CREATE-IN-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-COLLECTION-CREATE-OUT-SCHEMA CS-SIZE ALLOT
CREATE _LCAP-QUERY-IN-SCHEMA      CS-SIZE ALLOT
CREATE _LCAP-QUERY-OUT-SCHEMA     CS-SIZE ALLOT
CREATE _LCAP-READ-IN-SCHEMA       CS-SIZE ALLOT
CREATE _LCAP-READ-OUT-SCHEMA      CS-SIZE ALLOT
CREATE _LCAP-LINEAGE-ITEM-SCHEMA  CS-SIZE ALLOT
CREATE _LCAP-LINEAGE-SCHEMA       CS-SIZE ALLOT

CREATE _LCAP-CURSOR-FIELDS 6 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-ROW-FIELDS 6 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-STATUS-OUT-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-DOCUMENT-CREATE-IN-FIELDS 6 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-LINEAGE-FIELDS 3 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-DOCUMENT-CREATE-OUT-FIELDS 7 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-COLLECTION-CREATE-IN-FIELDS 3 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-COLLECTION-CREATE-OUT-FIELDS 4 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-QUERY-IN-FIELDS 5 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-QUERY-OUT-FIELDS 5 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-READ-IN-FIELDS 5 CS-FIELD-SIZE * ALLOT
CREATE _LCAP-READ-OUT-FIELDS 10 CS-FIELD-SIZE * ALLOT

6 CONSTANT LIBRARY-APPLET-CAPABILITY-COUNT
CREATE _LIBRARY-APPLET-CAPABILITIES-RAW
    LIBRARY-APPLET-CAPABILITY-COUNT CAP-DESC * 7 + ALLOT

: LIBRARY-APPLET-CAPABILITIES  ( -- caps )
    _LIBRARY-APPLET-CAPABILITIES-RAW 7 + -8 AND ;

: LIBRARY-CAP-STATUS  ( -- cap ) LIBRARY-APPLET-CAPABILITIES ;
: LIBRARY-CAP-DOCUMENT-CREATE  ( -- cap )
    LIBRARY-APPLET-CAPABILITIES CAP-DESC + ;
: LIBRARY-CAP-COLLECTION-CREATE  ( -- cap )
    LIBRARY-APPLET-CAPABILITIES CAP-DESC 2 * + ;
: LIBRARY-CAP-DOCUMENT-QUERY  ( -- cap )
    LIBRARY-APPLET-CAPABILITIES CAP-DESC 3 * + ;
: LIBRARY-CAP-DOCUMENT-READ  ( -- cap )
    LIBRARY-APPLET-CAPABILITIES CAP-DESC 4 * + ;
: LIBRARY-CAP-COLLECTION-OPEN  ( -- cap )
    LIBRARY-APPLET-CAPABILITIES CAP-DESC 5 * + ;

\ Library's intent table: resource.open on a collection, by owner and
\ kind, so the router gives it only a locator of Library's.
1 CONSTANT LIBRARY-APPLET-INTENT-COUNT
CREATE _LIBRARY-APPLET-INTENTS-RAW CINT-DESC-SIZE 7 + ALLOT
: LIBRARY-APPLET-INTENTS  ( -- intents ) _LIBRARY-APPLET-INTENTS-RAW 7 + -8 AND ;
: LIBRARY-COLLECTION-KIND$  ( -- a u ) S" collection" ;

: LIBRARY-APPLET-CAPS@  ( -- caps count )
    LIBRARY-APPLET-CAPABILITIES LIBRARY-APPLET-CAPABILITY-COUNT ;

: _LCAP-REQUIRED!  ( key-a key-u schema field -- )
    >R
    R@ CS-FIELD-SIZE 0 FILL
    CSF-F-REQUIRED R@ CSF.FLAGS !
    DUP R@ CSF.SCHEMA ! DROP
    DUP R@ CSF.KEY-U !
    SWAP R@ CSF.KEY-A ! DROP
    R> DROP ;

\ A field a request may leave out.
: _LCAP-OPTIONAL!  ( key-a key-u schema field -- )
    DUP >R _LCAP-REQUIRED! 0 R> CSF.FLAGS ! ;

: _LCAP-MAP-SCHEMA!  ( fields count schema -- )
    >R
    R@ CS-INIT CV-T-MAP R@ CS-ALLOW!
    DUP R@ CS-MAX-LEN!
    OVER R@ CS.FIELDS !
    DUP R@ CS.FIELD-N !
    2DROP R> DROP ;

: _LCAP-LIST-SCHEMA!  ( item-schema max-count schema -- )
    >R
    R@ CS-INIT CV-T-LIST R@ CS-ALLOW!
    DUP R@ CS-MAX-LEN!
    OVER R@ CS.ITEM !
    2DROP R> DROP ;

: _LCAP-NULLABLE-MAP!  ( fields count schema -- )
    >R
    R@ CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-MAP CS-TYPE-BIT OR
        R@ CS-ALLOW-MASK!
    DUP R@ CS-MAX-LEN!
    OVER R@ CS.FIELDS !
    DUP R@ CS.FIELD-N !
    2DROP R> DROP ;

: _LCAP-SCHEMA-ASSERT  ( schema -- )
    DUP CS-SCHEMA-VALIDATE ?DUP IF NIP THROW THEN
    IVJSON-SCHEMA-COMPATIBLE? 0= IF -4901 THROW THEN ;

: _LCAP-SCHEMA-SETUP  ( -- )
    _LCAP-NULL-SCHEMA CSC-NULL!
    _LCAP-BOOL-SCHEMA CSC-BOOL!
    _LCAP-NONNEG-SCHEMA CSC-NONNEG-INT!
    _LCAP-REVISION-SCHEMA CSC-POSITIVE-REVISION!
    _LCAP-LIMIT-SCHEMA CSC-POSITIVE-REVISION!
    32 _LCAP-LIMIT-SCHEMA CS-MAX!
    _LCAP-CONTENT-BYTES-SCHEMA CSC-NONNEG-INT!
    _LCAP-R0-SCHEMA CSC-SEMANTIC-RREF!
    SHA3-256-HEX-LEN _LCAP-H64-SCHEMA CSC-UTF8!
    LIB-TITLE-MAX _LCAP-TITLE128-SCHEMA CSC-UTF8!
    LIB-COLLECTION-TITLE-MAX _LCAP-TITLE64-SCHEMA CSC-UTF8!
    13 _LCAP-MEDIA-SCHEMA CSC-UTF8!
    \ A created document's content and a collection's members are bounded
    \ only by the value format; the request bus's canonical argument bound
    \ is the tighter bound a request meets.
    CV-MAX-STRING-LEN _LCAP-CREATE-CONTENT-SCHEMA CSC-UTF8!
    LIBRARY-CAPABILITY-READ-CONTENT-MAX
        _LCAP-READ-CONTENT-SCHEMA CSC-UTF8!

    _LCAP-R0-SCHEMA CV-MAX-CONTAINER-LEN
        _LCAP-MEMBERS-SCHEMA _LCAP-LIST-SCHEMA!

    S" fingerprint" _LCAP-H64-SCHEMA
        _LCAP-CURSOR-FIELDS _LCAP-REQUIRED!
    S" observed_logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-CURSOR-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" first_order_sequence" _LCAP-REVISION-SCHEMA
        _LCAP-CURSOR-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    S" first_resource" _LCAP-R0-SCHEMA
        _LCAP-CURSOR-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    S" last_order_sequence" _LCAP-REVISION-SCHEMA
        _LCAP-CURSOR-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    S" last_resource" _LCAP-R0-SCHEMA
        _LCAP-CURSOR-FIELDS CS-FIELD-SIZE 5 * + _LCAP-REQUIRED!
    _LCAP-CURSOR-FIELDS 6 _LCAP-CURSOR-SCHEMA _LCAP-MAP-SCHEMA!
    _LCAP-CURSOR-FIELDS 6 _LCAP-NULLABLE-CURSOR-SCHEMA
        _LCAP-NULLABLE-MAP!

    S" resource" _LCAP-R0-SCHEMA
        _LCAP-ROW-FIELDS _LCAP-REQUIRED!
    S" domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-ROW-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" title" _LCAP-TITLE128-SCHEMA
        _LCAP-ROW-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    S" media_type" _LCAP-MEDIA-SCHEMA
        _LCAP-ROW-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    S" content_bytes" _LCAP-CONTENT-BYTES-SCHEMA
        _LCAP-ROW-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    S" content_digest" _LCAP-H64-SCHEMA
        _LCAP-ROW-FIELDS CS-FIELD-SIZE 5 * + _LCAP-REQUIRED!
    _LCAP-ROW-FIELDS 6 _LCAP-ROW-SCHEMA _LCAP-MAP-SCHEMA!
    _LCAP-ROW-SCHEMA LIBRARY-CAPABILITY-QUERY-MAX
        _LCAP-ROWS-SCHEMA _LCAP-LIST-SCHEMA!

    S" ready" _LCAP-BOOL-SCHEMA
        _LCAP-STATUS-OUT-FIELDS _LCAP-REQUIRED!
    S" logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-STATUS-OUT-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    _LCAP-STATUS-OUT-FIELDS 2 _LCAP-STATUS-OUT-SCHEMA
        _LCAP-MAP-SCHEMA!

    S" expected_logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS _LCAP-REQUIRED!
    S" title" _LCAP-TITLE128-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" media_type" _LCAP-MEDIA-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS CS-FIELD-SIZE 2 * +
        _LCAP-REQUIRED!
    S" content" _LCAP-CREATE-CONTENT-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS CS-FIELD-SIZE 3 * +
        _LCAP-REQUIRED!
    S" collection" _LCAP-R0-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS CS-FIELD-SIZE 4 * +
        _LCAP-OPTIONAL!
    \ The lineage: exact versions, in the form exact-version.f defines.
    XVER-RESOURCE$ _LCAP-R0-SCHEMA _LCAP-LINEAGE-FIELDS _LCAP-REQUIRED!
    XVER-REVISION$ _LCAP-REVISION-SCHEMA
        _LCAP-LINEAGE-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    XVER-DIGEST$ _LCAP-H64-SCHEMA
        _LCAP-LINEAGE-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    _LCAP-LINEAGE-FIELDS 3 _LCAP-LINEAGE-ITEM-SCHEMA _LCAP-MAP-SCHEMA!
    _LCAP-LINEAGE-ITEM-SCHEMA CV-MAX-CONTAINER-LEN
        _LCAP-LINEAGE-SCHEMA _LCAP-LIST-SCHEMA!
    XVER-LINEAGE$ _LCAP-LINEAGE-SCHEMA
        _LCAP-DOCUMENT-CREATE-IN-FIELDS CS-FIELD-SIZE 5 * +
        _LCAP-OPTIONAL!
    _LCAP-DOCUMENT-CREATE-IN-FIELDS 6
        _LCAP-DOCUMENT-CREATE-IN-SCHEMA _LCAP-MAP-SCHEMA!

    S" resource" _LCAP-R0-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS _LCAP-REQUIRED!
    S" domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE +
        _LCAP-REQUIRED!
    S" logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE 2 * +
        _LCAP-REQUIRED!
    S" operation_receipt" _LCAP-H64-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE 3 * +
        _LCAP-REQUIRED!
    S" content_digest" _LCAP-H64-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE 4 * +
        _LCAP-REQUIRED!
    \ A create that names a collection gives the collection's exact state
    \ after the document joined it, under the keys a collection-scoped
    \ read takes.
    S" collection_domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE 5 * +
        _LCAP-OPTIONAL!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-DOCUMENT-CREATE-OUT-FIELDS CS-FIELD-SIZE 6 * +
        _LCAP-OPTIONAL!
    _LCAP-DOCUMENT-CREATE-OUT-FIELDS 7
        _LCAP-DOCUMENT-CREATE-OUT-SCHEMA _LCAP-MAP-SCHEMA!

    S" expected_logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-COLLECTION-CREATE-IN-FIELDS _LCAP-REQUIRED!
    S" title" _LCAP-TITLE64-SCHEMA
        _LCAP-COLLECTION-CREATE-IN-FIELDS CS-FIELD-SIZE +
        _LCAP-REQUIRED!
    S" members" _LCAP-MEMBERS-SCHEMA
        _LCAP-COLLECTION-CREATE-IN-FIELDS CS-FIELD-SIZE 2 * +
        _LCAP-REQUIRED!
    _LCAP-COLLECTION-CREATE-IN-FIELDS 3
        _LCAP-COLLECTION-CREATE-IN-SCHEMA _LCAP-MAP-SCHEMA!

    S" resource" _LCAP-R0-SCHEMA
        _LCAP-COLLECTION-CREATE-OUT-FIELDS _LCAP-REQUIRED!
    S" domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-COLLECTION-CREATE-OUT-FIELDS CS-FIELD-SIZE +
        _LCAP-REQUIRED!
    S" logical_generation" _LCAP-NONNEG-SCHEMA
        _LCAP-COLLECTION-CREATE-OUT-FIELDS CS-FIELD-SIZE 2 * +
        _LCAP-REQUIRED!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-COLLECTION-CREATE-OUT-FIELDS CS-FIELD-SIZE 3 * +
        _LCAP-REQUIRED!
    _LCAP-COLLECTION-CREATE-OUT-FIELDS 4
        _LCAP-COLLECTION-CREATE-OUT-SCHEMA _LCAP-MAP-SCHEMA!

    S" collection" _LCAP-R0-SCHEMA
        _LCAP-QUERY-IN-FIELDS _LCAP-REQUIRED!
    S" collection_domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-QUERY-IN-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-QUERY-IN-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    S" after" _LCAP-NULLABLE-CURSOR-SCHEMA
        _LCAP-QUERY-IN-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    S" limit" _LCAP-LIMIT-SCHEMA
        _LCAP-QUERY-IN-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    _LCAP-QUERY-IN-FIELDS 5 _LCAP-QUERY-IN-SCHEMA _LCAP-MAP-SCHEMA!

    S" collection" _LCAP-R0-SCHEMA
        _LCAP-QUERY-OUT-FIELDS _LCAP-REQUIRED!
    S" collection_domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-QUERY-OUT-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-QUERY-OUT-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    S" documents" _LCAP-ROWS-SCHEMA
        _LCAP-QUERY-OUT-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    S" next" _LCAP-NULLABLE-CURSOR-SCHEMA
        _LCAP-QUERY-OUT-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    _LCAP-QUERY-OUT-FIELDS 5 _LCAP-QUERY-OUT-SCHEMA
        _LCAP-MAP-SCHEMA!

    S" collection" _LCAP-R0-SCHEMA
        _LCAP-READ-IN-FIELDS _LCAP-REQUIRED!
    S" collection_domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-READ-IN-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-READ-IN-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    S" resource" _LCAP-R0-SCHEMA
        _LCAP-READ-IN-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    S" domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-READ-IN-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    _LCAP-READ-IN-FIELDS 5 _LCAP-READ-IN-SCHEMA _LCAP-MAP-SCHEMA!

    S" collection" _LCAP-R0-SCHEMA
        _LCAP-READ-OUT-FIELDS _LCAP-REQUIRED!
    S" collection_domain_revision" _LCAP-REVISION-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE + _LCAP-REQUIRED!
    S" request_digest" _LCAP-H64-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 2 * + _LCAP-REQUIRED!
    \ The version read, its title and its text, in the form
    \ exact-version.f defines.
    XVER-RESOURCE$ _LCAP-R0-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 3 * + _LCAP-REQUIRED!
    XVER-REVISION$ _LCAP-REVISION-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 4 * + _LCAP-REQUIRED!
    XVER-TITLE$ _LCAP-TITLE128-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 5 * + _LCAP-REQUIRED!
    S" media_type" _LCAP-MEDIA-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 6 * + _LCAP-REQUIRED!
    S" content_bytes" _LCAP-CONTENT-BYTES-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 7 * + _LCAP-REQUIRED!
    XVER-DIGEST$ _LCAP-H64-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 8 * + _LCAP-REQUIRED!
    XVER-CONTENT$ _LCAP-READ-CONTENT-SCHEMA
        _LCAP-READ-OUT-FIELDS CS-FIELD-SIZE 9 * + _LCAP-REQUIRED!
    _LCAP-READ-OUT-FIELDS 10 _LCAP-READ-OUT-SCHEMA _LCAP-MAP-SCHEMA!

    _LCAP-STATUS-OUT-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-DOCUMENT-CREATE-IN-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-DOCUMENT-CREATE-OUT-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-COLLECTION-CREATE-IN-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-COLLECTION-CREATE-OUT-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-QUERY-IN-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-QUERY-OUT-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-READ-IN-SCHEMA _LCAP-SCHEMA-ASSERT
    _LCAP-READ-OUT-SCHEMA _LCAP-SCHEMA-ASSERT ;

\ Handler entry points are defined below descriptor setup.
DEFER _LCAP-STATUS-HANDLER
DEFER _LCAP-DOCUMENT-CREATE-HANDLER
DEFER _LCAP-COLLECTION-CREATE-HANDLER
DEFER _LCAP-DOCUMENT-QUERY-HANDLER
DEFER _LCAP-DOCUMENT-READ-HANDLER
DEFER _LCAP-COLLECTION-OPEN-HANDLER

: _LCAP-CAP-TEXT!  ( id-a id-u title-a title-u desc-a desc-u cap -- )
    >R
    R@ CAP.DESC-U ! R@ CAP.DESC-A !
    R@ CAP.TITLE-U ! R@ CAP.TITLE-A !
    R@ CAP.ID-U ! R@ CAP.ID-A !
    R> DROP ;

: _LCAP-CAP-SETUP  ( -- )
    _LCAP-SCHEMA-SETUP

    LIBRARY-CAP-STATUS CAP-DESC-INIT
    S" library.status" S" Library status"
    S" Report authoritative Library readiness without provisioning"
        LIBRARY-CAP-STATUS _LCAP-CAP-TEXT!
    CAP-K-RESOURCE LIBRARY-CAP-STATUS CAP.KIND !
    _LCAP-NULL-SCHEMA LIBRARY-CAP-STATUS CAP.IN-SCHEMA !
    _LCAP-STATUS-OUT-SCHEMA LIBRARY-CAP-STATUS CAP.OUT-SCHEMA !
    CAP-E-OBSERVE LIBRARY-CAP-STATUS CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        LIBRARY-CAP-STATUS CAP.FLAGS !
    \ The largest results, in bytes of compact JSON: the status map, and
    \ the create receipts below, each with its locators at their longest.
    56 LIBRARY-CAP-STATUS CAP.MAX-RESULT !
    ['] _LCAP-STATUS-HANDLER LIBRARY-CAP-STATUS CAP.HANDLER-XT !

    LIBRARY-CAP-DOCUMENT-CREATE CAP-DESC-INIT
    S" library.document.create" S" Create Library document"
    S" Persist one invocation-stable managed text document, in a collection and with the exact documents it derives from when named"
        LIBRARY-CAP-DOCUMENT-CREATE _LCAP-CAP-TEXT!
    CAP-K-COMMAND LIBRARY-CAP-DOCUMENT-CREATE CAP.KIND !
    _LCAP-DOCUMENT-CREATE-IN-SCHEMA
        LIBRARY-CAP-DOCUMENT-CREATE CAP.IN-SCHEMA !
    _LCAP-DOCUMENT-CREATE-OUT-SCHEMA
        LIBRARY-CAP-DOCUMENT-CREATE CAP.OUT-SCHEMA !
    CAP-E-MUTATE CAP-E-PERSIST OR
        LIBRARY-CAP-DOCUMENT-CREATE CAP.EFFECTS !
    \ Its lineage names the exact versions its content derives from.
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-LINEAGE OR
        LIBRARY-CAP-DOCUMENT-CREATE CAP.FLAGS !
    \ The receipt of a create into a collection, with the collection's
    \ revision and request seal.
    490 LIBRARY-CAP-DOCUMENT-CREATE CAP.MAX-RESULT !
    ['] _LCAP-DOCUMENT-CREATE-HANDLER
        LIBRARY-CAP-DOCUMENT-CREATE CAP.HANDLER-XT !

    LIBRARY-CAP-COLLECTION-CREATE CAP-DESC-INIT
    S" library.collection.create" S" Create Library collection"
    S" Persist one invocation-stable exact collection"
        LIBRARY-CAP-COLLECTION-CREATE _LCAP-CAP-TEXT!
    CAP-K-COMMAND LIBRARY-CAP-COLLECTION-CREATE CAP.KIND !
    _LCAP-COLLECTION-CREATE-IN-SCHEMA
        LIBRARY-CAP-COLLECTION-CREATE CAP.IN-SCHEMA !
    _LCAP-COLLECTION-CREATE-OUT-SCHEMA
        LIBRARY-CAP-COLLECTION-CREATE CAP.OUT-SCHEMA !
    CAP-E-MUTATE CAP-E-PERSIST OR
        LIBRARY-CAP-COLLECTION-CREATE CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        LIBRARY-CAP-COLLECTION-CREATE CAP.FLAGS !
    270 LIBRARY-CAP-COLLECTION-CREATE CAP.MAX-RESULT !
    ['] _LCAP-COLLECTION-CREATE-HANDLER
        LIBRARY-CAP-COLLECTION-CREATE CAP.HANDLER-XT !

    LIBRARY-CAP-DOCUMENT-QUERY CAP-DESC-INIT
    S" library.document.query" S" Query collection documents"
    S" Read one exact collection-scoped page of the collection's documents and captures"
        LIBRARY-CAP-DOCUMENT-QUERY _LCAP-CAP-TEXT!
    CAP-K-RESOURCE LIBRARY-CAP-DOCUMENT-QUERY CAP.KIND !
    _LCAP-QUERY-IN-SCHEMA LIBRARY-CAP-DOCUMENT-QUERY CAP.IN-SCHEMA !
    _LCAP-QUERY-OUT-SCHEMA LIBRARY-CAP-DOCUMENT-QUERY CAP.OUT-SCHEMA !
    CAP-E-OBSERVE LIBRARY-CAP-DOCUMENT-QUERY CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        LIBRARY-CAP-DOCUMENT-QUERY CAP.FLAGS !
    \ A page of documents and a document's content: no bound of their own.
    CAP-RESULT-ANY LIBRARY-CAP-DOCUMENT-QUERY CAP.MAX-RESULT !
    ['] _LCAP-DOCUMENT-QUERY-HANDLER
        LIBRARY-CAP-DOCUMENT-QUERY CAP.HANDLER-XT !

    LIBRARY-CAP-DOCUMENT-READ CAP-DESC-INIT
    S" library.document.read" S" Read collection document"
    S" Read one exact text member, a document or a capture, with its title and bounded content"
        LIBRARY-CAP-DOCUMENT-READ _LCAP-CAP-TEXT!
    CAP-K-RESOURCE LIBRARY-CAP-DOCUMENT-READ CAP.KIND !
    _LCAP-READ-IN-SCHEMA LIBRARY-CAP-DOCUMENT-READ CAP.IN-SCHEMA !
    _LCAP-READ-OUT-SCHEMA LIBRARY-CAP-DOCUMENT-READ CAP.OUT-SCHEMA !
    CAP-E-OBSERVE LIBRARY-CAP-DOCUMENT-READ CAP.EFFECTS !
    \ It answers the exact version it read, with that version's text.
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-EXACT-READ OR
        LIBRARY-CAP-DOCUMENT-READ CAP.FLAGS !
    CAP-RESULT-ANY LIBRARY-CAP-DOCUMENT-READ CAP.MAX-RESULT !
    ['] _LCAP-DOCUMENT-READ-HANDLER
        LIBRARY-CAP-DOCUMENT-READ CAP.HANDLER-XT !

    LIBRARY-CAP-COLLECTION-OPEN CAP-DESC-INIT
    S" library.collection.open" S" Open Library collection"
    S" Show the collection a qualified locator names in this Library"
        LIBRARY-CAP-COLLECTION-OPEN _LCAP-CAP-TEXT!
    CAP-K-COMMAND LIBRARY-CAP-COLLECTION-OPEN CAP.KIND !
    QLOC-VALUE-SCHEMA LIBRARY-CAP-COLLECTION-OPEN CAP.IN-SCHEMA !
    _LCAP-NULL-SCHEMA LIBRARY-CAP-COLLECTION-OPEN CAP.OUT-SCHEMA !
    CAP-E-NAVIGATE LIBRARY-CAP-COLLECTION-OPEN CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        LIBRARY-CAP-COLLECTION-OPEN CAP.FLAGS !
    \ Its answer is JSON null.
    4 LIBRARY-CAP-COLLECTION-OPEN CAP.MAX-RESULT !
    ['] _LCAP-COLLECTION-OPEN-HANDLER
        LIBRARY-CAP-COLLECTION-OPEN CAP.HANDLER-XT !

    LIBRARY-APPLET-INTENTS CINT-DESC-INIT
    S" resource.open" LIBRARY-APPLET-INTENTS DUP >R CINTD.ID-U ! R> CINTD.ID-A !
    LIBRARY-PROJECTION-OWNER$
        LIBRARY-APPLET-INTENTS DUP >R CINTD.OWNER-U ! R> CINTD.OWNER-A !
    LIBRARY-COLLECTION-KIND$
        LIBRARY-APPLET-INTENTS DUP >R CINTD.KIND-U ! R> CINTD.KIND-A !
    LIBRARY-CAP-COLLECTION-OPEN LIBRARY-APPLET-INTENTS CINTD.CAP ! ;

\ =====================================================================
\ Handler boundary, semantic decoding, and owned result construction
\ =====================================================================

CREATE _LCAP-NUL 0 C,

\ =====================================================================
\ The context a handler works in
\ =====================================================================
\ A request reaches Library's live lens, or Library's resident while it
\ holds the store and answers Library's operations (resident.f).  Either
\ lends the handler the owner runtime it works through and a capability
\ work of its own; the lens keeps its own readiness besides, which its
\ provisioning and status consult.  The context holds for one handler
\ call.

VARIABLE _LCAP-RT             \ the owner runtime
VARIABLE _LCAP-W              \ the capability work
VARIABLE _LCAP-LENS?          \ whether the lens answers

: _LCAP-WORK  ( -- work ) _LCAP-W @ ;
: _LCAP-REQUEST  ( -- request ) _LCAP-WORK LCAPW.REQUEST @ ;
: _LCAP-SERVICE  ( -- service ) _LCAP-RT @ LIBRARY-RUNTIME-SERVICE ;
: _LCAP-SERVICE-WORK  ( -- work ) _LCAP-RT @ LIBRARY-RUNTIME-SERVICE-WORK ;

\ The store, ready for a change: the lens's provisioning, or the
\ resident's runtime's.
: _LCAP-ENSURE  ( -- service-status )
    _LCAP-LENS? @ IF _LAPP-ENSURE-PROVISIONED EXIT THEN
    _LCAP-RT @ LIBRARY-RUNTIME-ENSURE ;

\ Whether the store is ready and its logical generation: the lens's
\ word, or the resident's runtime's, which loads a store not loaded yet
\ and calls a home without one not ready.
: _LCAP-STATUS3  ( -- ready? logical-generation service-status )
    _LCAP-LENS? @ IF _LAPP-CAPABILITY-STATUS EXIT THEN
    _LCAP-RT @ DUP LIBRARY-RUNTIME-READY? 0= IF
        DUP LIBRARY-RUNTIME-OPEN? 0= IF
            LIBRARY-RUNTIME-STATUS@ ?DUP 0= IF LIBRARY-SERVICE-S-INVALID THEN
            0 0 ROT EXIT
        THEN
        DUP LIBRARY-RUNTIME-LOAD DUP LIBRARY-SERVICE-S-ABSENT = IF
            2DROP 0 0 LIBRARY-SERVICE-S-OK EXIT
        THEN
        ?DUP IF NIP 0 0 ROT EXIT THEN
    THEN
    LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@
    DUP 0< IF DROP 0 0 LIBRARY-SERVICE-S-CORRUPT EXIT THEN
    -1 SWAP LIBRARY-SERVICE-S-OK ;

\ Takes the context of the lens the controller has activated.
: _LCAP-LENS-CONTEXT  ( -- )
    _LAPP-OWNER@ _LCAP-RT ! _LAPP-CAPABILITY-WORK _LCAP-W ! -1 _LCAP-LENS? ! ;

\ Takes the context of INSTANCE: the resident's, or the live lens's.
: _LCAP-CONTEXT  ( instance -- service-status )
    DUP LIBRARY-RESIDENT-CONTEXT DUP IF
        _LCAP-W ! _LCAP-RT ! DROP 0 _LCAP-LENS? ! LIBRARY-SERVICE-S-OK EXIT
    THEN
    2DROP
    _LAPP-CAPABILITY-ACTIVATE DUP IF EXIT THEN DROP
    _LCAP-LENS-CONTEXT LIBRARY-SERVICE-S-OK ;
: _LCAP-ARGS  ( -- args ) _LCAP-REQUEST CBR.ARGS ;

: _LCAP-SERVICE>CBUS  ( service-status request -- bus-status )
    >R
    DUP S" Library service operation failed" ROT R@ CBR-ERROR!
    CASE
        LIBRARY-SERVICE-S-INVALID OF CBUS-S-INVALID ENDOF
        LIBRARY-SERVICE-S-BUSY OF CBUS-S-BUSY ENDOF
        LIBRARY-SERVICE-S-ABSENT OF CBUS-S-NOT-FOUND ENDOF
        LIBRARY-SERVICE-S-NOT-FOUND OF CBUS-S-NOT-FOUND ENDOF
        LIBRARY-SERVICE-S-TOMBSTONED OF CBUS-S-NOT-FOUND ENDOF
        LIBRARY-SERVICE-S-GONE OF CBUS-S-NOT-FOUND ENDOF
        CBUS-S-FAILED SWAP
    ENDCASE
    R> DROP ;

: _LCAP-CONSTRUCTION-FAIL  ( status -- bus-status )
    S" Library capability result construction failed" ROT
        _LCAP-REQUEST CBR-ERROR!
    CBUS-S-FAILED ;

: _LCAP-INVALID-ARGS  ( -- bus-status )
    S" Library capability arguments are semantically invalid"
        LIBRARY-SERVICE-S-INVALID _LCAP-REQUEST CBR-ERROR!
    CBUS-S-INVALID ;

: _LCAP-NOMEM  ( -- bus-status )
    S" Library capability could not take memory for its request"
        CBUILD-S-NOMEM _LCAP-REQUEST CBR-ERROR!
    CBUS-S-NOMEM ;

: _LCAP-BUILD-FAIL!  ( status -- )
    DUP 0= IF DROP EXIT THEN
    _LCAP-WORK LCAPW.BUILD-STATUS @ IF DROP EXIT THEN
    _LCAP-WORK LCAPW.BUILD-STATUS ! ;

: _LCAP-RESULT-BEGIN  ( field-count -- root|0 )
    _LCAP-WORK LCAPW.BUILDER CVB-BEGIN-MAP
    DUP IF _LCAP-BUILD-FAIL! 0 EXIT THEN DROP
    _LCAP-WORK LCAPW.BUILDER CVB-CANDIDATE
    DUP _LCAP-WORK LCAPW.ROOT ! ;

: _LCAP-MAP-VALUE!  ( count value -- )
    DUP 0= IF 2DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-MAP! ?DUP IF _LCAP-BUILD-FAIL! THEN ;

: _LCAP-LIST-VALUE!  ( count value -- )
    DUP 0= IF 2DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-LIST! ?DUP IF _LCAP-BUILD-FAIL! THEN ;

: _LCAP-SLOT  ( key-a key-u index map -- child|0 )
    _LCAP-WORK LCAPW.BUILD-STATUS @ IF 2DROP 2DROP 0 EXIT THEN
    CV-MAP-SLOT! DUP IF
        _LCAP-BUILD-FAIL! DROP 0
    ELSE
        DROP
    THEN ;

: _LCAP-INT!  ( n value -- )
    DUP 0= IF 2DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-INT! ;

: _LCAP-BOOL!  ( flag value -- )
    DUP 0= IF 2DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-BOOL! ;

: _LCAP-NULL!  ( value -- )
    DUP 0= IF DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-NULL! ;

: _LCAP-STRING!  ( a u value -- )
    DUP 0= IF 2DROP DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    CV-STRING! ?DUP IF _LCAP-BUILD-FAIL! THEN ;

: _LCAP-RESOURCE!  ( ref value -- )
    DUP 0= IF 2DROP CBUILD-S-INVALID _LCAP-BUILD-FAIL! EXIT THEN
    IRES-RREF! DUP IRES-S-OK <> IF _LCAP-BUILD-FAIL! ELSE DROP THEN ;

: _LCAP-DIGEST-STRING!  ( digest value scratch -- )
    >R
    SWAP R@ SHA3-256->HEX DROP
    R@ SHA3-256-HEX-LEN ROT _LCAP-STRING!
    R> DROP ;

: _LCAP-RID-RESOURCE!  ( rid value -- )
    >R
    _LCAP-WORK LCAPW.REF2 RREF-INIT
    _LCAP-WORK LCAPW.REF2 RREF.ID RID-COPY
    _LCAP-WORK LCAPW.REF2 R> _LCAP-RESOURCE! ;

: _LCAP-RESULT-SEAL  ( schema -- bus-status )
    _LCAP-WORK LCAPW.BUILD-STATUS @ ?DUP IF
        NIP _LCAP-WORK LCAPW.BUILDER CVB-ABORT DROP
        _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.BUILDER CVB-SEAL DUP IF
        _LCAP-WORK LCAPW.BUILDER CVB-ABORT DROP
        _LCAP-CONSTRUCTION-FAIL EXIT
    THEN DROP CBUS-S-OK ;

: _LCAP-RESULT-PREPARED  ( -- bus-status )
    _LCAP-WORK LCAPW.BUILD-STATUS @ ?DUP IF
        _LCAP-WORK LCAPW.BUILDER CVB-ABORT DROP
        _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    CBUS-S-OK ;

: _LCAP-RESULT-PUBLISH-SEALED  ( -- bus-status )
    _LCAP-REQUEST CBR.RESULT _LCAP-WORK LCAPW.BUILDER CVB-PUBLISH
    DUP IF _LCAP-CONSTRUCTION-FAIL ELSE DROP CBUS-S-OK THEN ;

: _LCAP-RESULT-PUBLISH  ( schema -- bus-status )
    _LCAP-RESULT-SEAL DUP CBUS-S-OK <> IF EXIT THEN DROP
    _LCAP-RESULT-PUBLISH-SEALED ;

: _LCAP-HANDLER-RUN  ( request instance body-xt -- status )
    >R
    _LCAP-CONTEXT
    DUP IF SWAP _LCAP-SERVICE>CBUS R> DROP EXIT THEN DROP
    _LCAP-WORK DUP LIBRARY-CAPABILITY-WORK-VALID? 0= IF
        DROP
        >R S" Library capability workspace is unavailable" 0
        R@ CBR-ERROR! R> DROP
        R> DROP CBUS-S-FAILED EXIT
    THEN
    DUP LIBRARY-CAPABILITY-WORK-RESET ?DUP IF
        2DROP DROP R> DROP CBUS-S-FAILED EXIT
    THEN
    2DUP LCAPW.REQUEST !
    2DROP
    \ The whole handler is one call over the store, which checks it
    \ whole once, however many of Library's words it reaches.
    R> _LCAP-RT @ DUP IF LIBRARY-RUNTIME-REPOSITORY-WORK THEN
    DUP >R LIBRARY-REPOSITORY-CALL-BEGIN
    CATCH
    R> LIBRARY-REPOSITORY-CALL-END
    ?DUP IF
        S" Library capability handler threw" ROT
            _LCAP-REQUEST CBR-ERROR!
        CBUS-S-FAILED
    THEN
    >R
    _LCAP-WORK LIBRARY-CAPABILITY-WORK-RESET ?DUP IF
        S" Library capability workspace cleanup failed" ROT
            _LCAP-REQUEST CBR-ERROR!
        R> DROP CBUS-S-FAILED EXIT
    THEN
    R> ;

: _LCAP-ARG  ( key-a key-u -- value|0 )
    _LCAP-ARGS CV-MAP-FIND ;

: _LCAP-R0@  ( value ref -- flag )
    2DUP IRES-RREF@ IRES-S-OK <> IF 2DROP 0 EXIT THEN
    NIP RREF.REVISION @ 0= ;

: _LCAP-HEX-NIBBLE  ( c -- nibble flag )
    DUP [CHAR] 0 >= OVER [CHAR] 9 <= AND IF
        [CHAR] 0 - -1 EXIT
    THEN
    DUP [CHAR] a >= OVER [CHAR] f <= AND IF
        [CHAR] a - 10 + -1 EXIT
    THEN
    DROP 0 0 ;

: _LCAP-H64@  ( value digest -- flag )
    _LCAP-WORK LCAPW.DESTINATION !
    DUP 0= IF DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 EXIT THEN
    DUP CV-LEN@ SHA3-256-HEX-LEN <> IF DROP 0 EXIT THEN
    CV-DATA@ DUP 0= IF DROP 0 EXIT THEN
    _LCAP-WORK LCAPW.SOURCE !
    LIB-DIGEST-SIZE 0 DO
        _LCAP-WORK LCAPW.SOURCE @ I 2 * + C@
            _LCAP-HEX-NIBBLE 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        _LCAP-WORK LCAPW.TEMP !
        _LCAP-WORK LCAPW.SOURCE @ I 2 * 1+ + C@
            _LCAP-HEX-NIBBLE 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        _LCAP-WORK LCAPW.TEMP @ 4 LSHIFT OR
        _LCAP-WORK LCAPW.DESTINATION @ I + C!
    LOOP
    -1 ;

: _LCAP-MEDIA@  ( value -- media flag )
    DUP 0= IF DROP 0 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@
    2DUP S" text/plain" STR-STR= IF
        2DROP LIB-MEDIA-TEXT-PLAIN -1 EXIT
    THEN
    S" text/markdown" STR-STR= IF
        LIB-MEDIA-TEXT-MARKDOWN -1
    ELSE
        0 0
    THEN ;

\ A member's text media type, as a query row and a read give it: plain
\ text or Markdown for a managed document, or CSV too for a capture.
: _LCAP-TEXT-MEDIA$  ( media -- a u flag ) LIB-MEDIA$ ;

: _LCAP-DERIVE-ID  ( domain-a domain-u invocation destination -- )
    >R >R
    SHA3-256-BEGIN
    SHA3-256-ADD
    _LCAP-NUL 1 SHA3-256-ADD
    R@ LIB-DIGEST-SIZE SHA3-256-ADD
    R> DROP R> SHA3-256-END ;

: _LCAP-PATCH-INT  ( n node -- flag )
    OVER 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-INT <> IF 2DROP 0 EXIT THEN
    CV.DATA ! -1 ;

: _LCAP-PATCH-LOGICAL  ( generation -- flag )
    _LCAP-WORK LCAPW.LOGICAL-NODE @ _LCAP-PATCH-INT ;

: _LCAP-PATCH-DIGEST  ( digest node -- flag )
    _LCAP-WORK LCAPW.SOURCE !
    _LCAP-WORK LCAPW.SOURCE @ DUP 0= IF 2DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF 2DROP 0 EXIT THEN
    DUP CV-LEN@ SHA3-256-HEX-LEN <> IF 2DROP 0 EXIT THEN
    CV-DATA@ DUP 0= IF 2DROP 0 EXIT THEN
    SHA3-256->HEX SHA3-256-HEX-LEN = ;

\ =====================================================================
\ Status and document-create handlers
\ =====================================================================

: _LCAP-STATUS-RESULT  ( ready generation -- status )
    _LCAP-WORK LCAPW.EXPECTED !
    _LCAP-WORK LCAPW.TEMP !
    2 _LCAP-RESULT-BEGIN DUP 0= IF
        DROP CBUILD-S-NOMEM _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.ROOT !
    S" ready" 0 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.TEMP @ SWAP _LCAP-BOOL!
    S" logical_generation" 1 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.EXPECTED @ SWAP _LCAP-INT!
    _LCAP-STATUS-OUT-SCHEMA _LCAP-RESULT-PUBLISH ;

: _LCAP-STATUS-BODY  ( -- status )
    _LCAP-STATUS3
    DUP IF
        >R 2DROP R> _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    DUP 0< IF 2DROP CBUS-S-FAILED EXIT THEN
    OVER 0= IF DROP 0 THEN
    _LCAP-STATUS-RESULT ;

: _LCAP-REQUIRE-READY  ( -- service-status )
    _LCAP-STATUS3
    DUP IF >R 2DROP R> EXIT THEN DROP
    OVER 0= IF 2DROP LIBRARY-SERVICE-S-ABSENT EXIT THEN
    2DROP LIBRARY-SERVICE-S-OK ;

:NONAME  ( request instance -- status )
    ['] _LCAP-STATUS-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-STATUS-HANDLER

: _LCAP-DOCUMENT-RESULT  ( -- status )
    _LCAP-WORK LCAPW.INTO @ IF 7 ELSE 5 THEN _LCAP-RESULT-BEGIN DUP 0= IF
        DROP CBUILD-S-NOMEM _LCAP-CONSTRUCTION-FAIL EXIT
    THEN DROP
    S" resource" 0 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.DOCUMENT-ENTRY LIBE.ID SWAP
        _LCAP-RID-RESOURCE!
    S" domain_revision" 1 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.CHILD !
        _LCAP-WORK LCAPW.DOCUMENT-ENTRY LIBE.DOMAIN-REVISION @ SWAP
        _LCAP-INT!
    S" logical_generation" 2 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.LOGICAL-NODE !
        0 SWAP _LCAP-INT!
    S" operation_receipt" 3 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.DOCUMENT-ENTRY LIBE.RECEIPT
            LIBR.REQUEST-SEAL
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    S" content_digest" 4 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.NESTED !
        _LCAP-WORK LCAPW.DOCUMENT-CONTENT LIBCT.DIGEST
        SWAP _LCAP-WORK LCAPW.HEX1 _LCAP-DIGEST-STRING!
    \ The collection's revision, which the addition patches once the
    \ document has joined it, and its request seal, which joining keeps.
    _LCAP-WORK LCAPW.INTO @ IF
        S" collection_domain_revision" 5 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
            DUP _LCAP-WORK LCAPW.INTO-NODE !
            _LCAP-WORK LCAPW.COLLECTION-RESULT LIBPAC.REVISION @ SWAP _LCAP-INT!
        S" request_digest" 6 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
            _LCAP-WORK LCAPW.COLLECTION-RESULT LIBPAC.REQUEST-SEAL
            SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    THEN
    _LCAP-RESULT-PREPARED ;

: _LCAP-DOCUMENT-ARGS  ( -- flag )
    S" expected_logical_generation" _LCAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.EXPECTED !
    S" title" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    DUP CV-LEN@ DUP 1 < OVER LIB-TITLE-MAX > OR IF
        2DROP 0 EXIT
    THEN
    DUP _LCAP-WORK LCAPW.COUNT !
    DROP CV-DATA@ _LCAP-WORK LCAPW.SOURCE !
    S" media_type" _LCAP-ARG _LCAP-MEDIA@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.MEDIA !
    S" content" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    DUP CV-LEN@ DUP 0< IF 2DROP 0 EXIT THEN
    DUP _LCAP-WORK LCAPW.LIMIT !
    DROP CV-DATA@ _LCAP-WORK LCAPW.DESTINATION !
    -1 ;

\ ---------------------------------------------------------------------
\ The collection a created document goes into, and its lineage
\ ---------------------------------------------------------------------

\ The collection the request names, its identity in REF1, with INTO
\ set; no collection leaves INTO clear.  False for a collection operand
\ that is not a semantic reference.
: _LCAP-INTO@  ( -- flag )
    0 _LCAP-WORK LCAPW.INTO !
    S" collection" _LCAP-ARG ?DUP 0= IF -1 EXIT THEN
    _LCAP-WORK LCAPW.REF1 _LCAP-R0@ 0= IF 0 EXIT THEN
    -1 _LCAP-WORK LCAPW.INTO ! -1 ;

\ A refusal of the operands with its reason: the bus status, with the
\ Library status that names it on the request.
: _LCAP-REFUSE  ( a u status -- bus-status )
    >R R@ CBUS-S-NOT-FOUND = IF LIBRARY-SERVICE-S-NOT-FOUND ELSE LIBRARY-SERVICE-S-INVALID THEN
    _LCAP-REQUEST CBR-ERROR! R> ;

\ The collection the document goes into is there: 0, or the bus status.
: _LCAP-INTO-CHECK  ( -- 0 | bus-status )
    _LCAP-WORK LCAPW.INTO @ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.COLLECTION-READ-REQUEST >R
    R@ LIBRARY-COLLECTION-READ-REQUEST-INIT
    _LCAP-WORK LCAPW.REF1 RREF.ID R@ LSCRR.RID RID-COPY
    _LCAP-WORK LCAPW.COLLECTION-RESULT R@ LSCRR.RESULT !
    R> _LCAP-SERVICE _LCAP-SERVICE-WORK LIBRARY-SERVICE-READ-COLLECTION
    DUP LIBRARY-SERVICE-S-NOT-FOUND = IF
        DROP S" The collection is not in this Library" CBUS-S-NOT-FOUND _LCAP-REFUSE EXIT
    THEN
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN ;

\ Adds the created document to the collection, at the logical generation
\ its create left: 0, or the bus status.
: _LCAP-INTO-ADD  ( -- 0 | bus-status )
    _LCAP-WORK LCAPW.INTO @ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.COLLECTION-ADD-REQUEST >R
    R@ LIBRARY-COLLECTION-ADD-REQUEST-INIT
    _LCAP-WORK LCAPW.REF1 RREF.ID R@ LSCAR.COLLECTION RID-COPY
    _LCAP-WORK LCAPW.DOCUMENT-RESULT LIBE.ID R@ LSCAR.MEMBER RID-COPY
    _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.LOGICAL-GENERATION @
        R@ LSCAR.EXPECTED-LOGICAL !
    _LCAP-WORK LCAPW.COLLECTION-RESULT R@ LSCAR.RESULT !
    R> _LCAP-SERVICE _LCAP-SERVICE-WORK LIBRARY-SERVICE-ADD-COLLECTION-MEMBER
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN ;

\ The collection's revision once the created document joined it, into the
\ result's slot for it; a create naming no collection has none.
: _LCAP-INTO-PATCH  ( -- flag )
    _LCAP-WORK LCAPW.INTO @ 0= IF -1 EXIT THEN
    _LCAP-WORK LCAPW.COLLECTION-RESULT LIBPAC.REVISION @
        _LCAP-WORK LCAPW.INTO-NODE @ _LCAP-PATCH-INT ;

\ A lineage fact: its header, then a derived-from slot holding the exact
\ locator of the version it names.
LIB-METADATA-FACT-HEADER-SIZE LIB-LINEAGE-SIZE + CONSTANT _LCAP-FACT-SIZE
: _LCAP-FACT  ( index -- fact ) _LCAP-FACT-SIZE * _LCAP-WORK LCAPW.FACTS + ;
: _LCAP-FACT-PAYLOAD$  ( index -- a u ) _LCAP-FACT LIBMF.PAYLOAD LIB-LINEAGE-SIZE ;

\ The 64 lowercase hex digits of VALUE as LIB-DIGEST-SIZE bytes at
\ DIGEST; false for anything else.  It takes none of the work's cells.
: _LCAP-HEX@  ( value digest -- flag )
    SWAP DUP 0= IF 2DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF 2DROP 0 EXIT THEN
    DUP CV-LEN@ SHA3-256-HEX-LEN <> IF 2DROP 0 EXIT THEN
    CV-DATA@ DUP 0= IF 2DROP 0 EXIT THEN SWAP
    LIB-DIGEST-SIZE 0 DO
        OVER I 2* + C@ _LCAP-HEX-NIBBLE 0= IF DROP 2DROP 0 UNLOOP EXIT THEN
        4 LSHIFT
        2 PICK I 2* 1+ + C@ _LCAP-HEX-NIBBLE 0= IF 2DROP 2DROP 0 UNLOOP EXIT THEN
        OR OVER I + C!
    LOOP
    2DROP -1 ;

\ Whether Library holds the version of the document REF0 names at the
\ domain revision in LCAPW.INDEX with the content digest in HEX1: its
\ current version, or one it retains.  0, or the bus status.  The
\ lineage takes INDEX and HEX1, which a create leaves alone, so the
\ document's own operands stay as they were read.
: _LCAP-VERSION-HELD  ( -- 0 | bus-status )
    _LCAP-WORK LCAPW.DOCUMENT-READ-REQUEST >R
    R@ LIBRARY-DOCUMENT-READ-REQUEST-INIT
    _LCAP-WORK LCAPW.REF0 RREF.ID R@ LSDQR.RID RID-COPY
    _LCAP-WORK LCAPW.READ-ENTRY R@ LSDQR.ENTRY !
    _LCAP-WORK LCAPW.READ-DESCRIPTOR R@ LSDQR.DESCRIPTOR !
    R> _LCAP-SERVICE _LCAP-SERVICE-WORK LIBRARY-SERVICE-READ-CURRENT
    DUP LIBRARY-SERVICE-S-NOT-FOUND = OVER LIBRARY-SERVICE-S-TOMBSTONED = OR IF
        DROP S" A lineage entry names a document not in this Library"
        CBUS-S-NOT-FOUND _LCAP-REFUSE EXIT
    THEN
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN DROP
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.DOMAIN-REVISION @
    _LCAP-WORK LCAPW.INDEX @ = IF
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.CONTENT-DIGEST
        _LCAP-WORK LCAPW.HEX1 SHA3-256-COMPARE IF 0 EXIT THEN
    ELSE
        _LCAP-WORK LCAPW.INDEX @
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.DOMAIN-REVISION @ < IF
            _LCAP-WORK LCAPW.RETAINED-READ-REQUEST >R
            R@ LIBRARY-RETAINED-READ-REQUEST-INIT
            _LCAP-WORK LCAPW.REF0 RREF.ID R@ LSHRR.RID RID-COPY
            _LCAP-WORK LCAPW.INDEX @ R@ LSHRR.DOMAIN !
            _LCAP-WORK LCAPW.READ-DESCRIPTOR R@ LSHRR.DESCRIPTOR !
            R> _LCAP-SERVICE _LCAP-SERVICE-WORK
                LIBRARY-SERVICE-READ-RETAINED-EXACT
            ?DUP 0= IF
                _LCAP-WORK LCAPW.READ-DESCRIPTOR LIBPA-CONTENT-DIGEST@ ?DUP IF
                    _LCAP-WORK LCAPW.HEX1 SHA3-256-COMPARE IF 0 EXIT THEN
                THEN
            ELSE
                DUP LIBRARY-SERVICE-S-GONE <> IF
                    _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
                THEN DROP
            THEN
        THEN
    THEN
    S" A lineage entry names a version Library does not hold" CBUS-S-INVALID _LCAP-REFUSE ;

\ Fact INDEX for lineage entry VALUE: the entry's version checked and its
\ exact locator, of the owner org.akashic.library under its projection
\ contract.  0, or the bus status.
: _LCAP-LINEAGE-FACT  ( value index -- 0 | bus-status )
    >R DUP 0= IF R> 2DROP S" A lineage entry is not a map" CBUS-S-INVALID _LCAP-REFUSE EXIT THEN
    DUP S" resource" ROT CV-MAP-FIND _LCAP-WORK LCAPW.REF0 _LCAP-R0@ 0= IF
        R> 2DROP S" A lineage entry's resource is not a reference" CBUS-S-INVALID _LCAP-REFUSE EXIT
    THEN
    DUP S" domain_revision" ROT CV-MAP-FIND DUP 0= IF
        R> 2DROP DROP S" A lineage entry has no domain revision" CBUS-S-INVALID _LCAP-REFUSE EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.INDEX !
    S" content_digest" ROT CV-MAP-FIND _LCAP-WORK LCAPW.HEX1 _LCAP-HEX@ 0= IF
        R> DROP S" A lineage entry's content digest is not 64 hex digits" CBUS-S-INVALID _LCAP-REFUSE EXIT
    THEN
    _LCAP-VERSION-HELD ?DUP IF R> DROP EXIT THEN
    R> _LCAP-FACT >R
    LIB-METADATA-FACT-LINEAGE R@ LIBMF.KIND !
    LIB-LINEAGE-SIZE R@ LIBMF.PAYLOAD-U !
    LIB-LINEAGE-RELATION-DERIVED-FROM R@ LIBMF.PAYLOAD LIBLN.RELATION !
    LIBRARY-PROJECTION-OWNER$ _LCAP-WORK LCAPW.REF0
    _LCAP-WORK LCAPW.INDEX @ _LCAP-WORK LCAPW.HEX1
    QLOC-DK-PROJECTION-CONTENT LIBRARY-PROJECTION-CONTRACT$
    R> LIBMF.PAYLOAD LIBLN.LOCATOR QLOC-EXACT!
    QLOC-S-OK <> IF S" A lineage entry cannot be named exactly" CBUS-S-INVALID _LCAP-REFUSE EXIT THEN
    0 ;

\ The facts in the order the store keeps them, ascending by their bytes,
\ each placed in turn from the spare, which is wiped after.  A version
\ named twice is refused.  0, or the bus status.
CREATE _LCAP-SPARE _LCAP-FACT-SIZE ALLOT
: _LCAP-SPARE-PAYLOAD$  ( -- a u ) _LCAP-SPARE LIBMF.PAYLOAD LIB-LINEAGE-SIZE ;

: _LCAP-FACTS-ORDER  ( n -- 0 | bus-status )
    DUP 1 ?DO
        I _LCAP-FACT _LCAP-SPARE _LCAP-FACT-SIZE MOVE
        I
        BEGIN
            DUP 0> IF
                DUP 1- _LCAP-FACT-PAYLOAD$ _LCAP-SPARE-PAYLOAD$ COMPARE 0>
            ELSE 0 THEN
        WHILE
            DUP 1- _LCAP-FACT OVER _LCAP-FACT _LCAP-FACT-SIZE MOVE
            1-
        REPEAT
        _LCAP-SPARE SWAP _LCAP-FACT _LCAP-FACT-SIZE MOVE
    LOOP
    _LCAP-SPARE _LCAP-FACT-SIZE 0 FILL
    1 ?DO
        I 1- _LCAP-FACT-PAYLOAD$ I _LCAP-FACT-PAYLOAD$ COMPARE 0= IF
            S" The lineage names one version twice" CBUS-S-INVALID _LCAP-REFUSE
            UNLOOP EXIT
        THEN
    LOOP
    0 ;

\ The lineage the request names, as derived-from facts in a buffer of
\ their own: each entry a version of a Library document Library holds.
\ No lineage leaves no facts.  0, or the bus status.
: _LCAP-LINEAGE@  ( -- 0 | bus-status )
    S" lineage" _LCAP-ARG ?DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-LIST <> IF DROP _LCAP-INVALID-ARGS EXIT THEN
    DUP CV-LEN@ DUP 0= IF 2DROP 0 EXIT THEN
    DUP _LCAP-FACT-SIZE * _LCAP-WORK LIBRARY-CAPABILITY-WORK-FACTS 0= IF
        2DROP _LCAP-NOMEM EXIT
    THEN
    DUP 0 ?DO
        I 2 PICK CV-LIST-NTH I _LCAP-LINEAGE-FACT ?DUP IF
            NIP NIP UNLOOP EXIT
        THEN
    LOOP
    NIP _LCAP-FACTS-ORDER ;

: _LCAP-DOCUMENT-PREPARE  ( -- service-status )
    _LCAP-REQUEST CBR.INVOCATION-ID RID-PRESENT? 0= IF
        LIBRARY-SERVICE-S-INVALID EXIT
    THEN
    _LCAP-WORK LCAPW.DOCUMENT-DRAFT
        LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    S" akashic.library.cap.document-create.resource.v1"
        _LCAP-REQUEST CBR.INVOCATION-ID
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.ID _LCAP-DERIVE-ID
    S" akashic.library.cap.document-create.operation.v1"
        _LCAP-REQUEST CBR.INVOCATION-ID
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.OPERATION-KEY
        _LCAP-DERIVE-ID
    LIB-KIND-MANAGED-DOCUMENT
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.KIND !
    _LCAP-WORK LCAPW.MEDIA @
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.MEDIA !
    _LCAP-SERVICE-WORK LIBRARY-SERVICE-NEXT-MUTATION@
    DUP 0< IF DROP LIBRARY-SERVICE-S-CONFLICT EXIT THEN
    _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.MUTATION-SEQUENCE !
    _LCAP-WORK LCAPW.DESTINATION @
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.CONTENT-A !
    _LCAP-WORK LCAPW.LIMIT @
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.CONTENT-U !
    _LCAP-WORK LCAPW.COUNT @ DUP
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.TITLE-U !
    _LCAP-WORK LCAPW.SOURCE @
        _LCAP-WORK LCAPW.DOCUMENT-DRAFT LSDID.TITLE ROT CMOVE
    \ The lineage's facts, which the entry's metadata summary follows.
    _LCAP-WORK LCAPW.FACTS-U IF
        _LCAP-WORK LCAPW.FACTS _LCAP-WORK LCAPW.FACTS-U
            _LCAP-WORK LCAPW.DOCUMENT-DRAFT LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        ?DUP IF EXIT THEN
    THEN
    _LCAP-WORK LCAPW.DOCUMENT-DRAFT
    _LCAP-WORK LCAPW.DOCUMENT-ENTRY
    _LCAP-WORK LCAPW.DOCUMENT-CONTENT
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE ;

: _LCAP-DOCUMENT-REQUEST!  ( -- )
    _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST
        LIBRARY-DOCUMENT-CREATE-REQUEST-INIT
    _LCAP-WORK LCAPW.DOCUMENT-ENTRY
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.ENTRY !
    _LCAP-WORK LCAPW.DOCUMENT-CONTENT
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.CONTENT !
    _LCAP-WORK LCAPW.FACTS
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.FACTS-A !
    _LCAP-WORK LCAPW.FACTS-U
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.FACTS-U !
    _LCAP-WORK LCAPW.EXPECTED @
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST
            LSDCR.EXPECTED-LOGICAL !
    _LCAP-WORK LCAPW.DOCUMENT-RESULT
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.RESULT ! ;

: _LCAP-DOCUMENT-CREATE-BODY  ( -- status )
    _LCAP-DOCUMENT-ARGS 0= IF _LCAP-INVALID-ARGS EXIT THEN
    _LCAP-INTO@ 0= IF _LCAP-INVALID-ARGS EXIT THEN
    _LCAP-ENSURE DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-INTO-CHECK ?DUP IF EXIT THEN
    _LCAP-LINEAGE@ ?DUP IF EXIT THEN
    _LCAP-DOCUMENT-PREPARE DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-DOCUMENT-REQUEST!
    _LCAP-DOCUMENT-RESULT DUP CBUS-S-OK <> IF EXIT THEN DROP
    _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST
        _LCAP-SERVICE _LCAP-SERVICE-WORK
        LIBRARY-SERVICE-CREATE-MANAGED
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN DROP
    \ Generic Library replay follows the operation receipt and may return an
    \ authoritative object even when a caller proposed another RID.  This
    \ capability derives both identities from one invocation, so accepting
    \ such a collision would mix a proposed resource with authoritative
    \ revision/digest fields in the preflighted result graph.
    _LCAP-WORK LCAPW.DOCUMENT-RESULT LIBE.ID
    _LCAP-WORK LCAPW.DOCUMENT-ENTRY LIBE.ID RID= 0= IF
        LIBRARY-SERVICE-S-IDEMPOTENCY-MISMATCH
            _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN
    \ The document joins its collection; a retry whose create replays
    \ adds it there if the first call stopped short.
    _LCAP-INTO-ADD ?DUP IF EXIT THEN
    _LCAP-INTO-PATCH 0= IF CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT THEN
    _LCAP-WORK LCAPW.DOCUMENT-RESULT LIBE.DOMAIN-REVISION @
        _LCAP-WORK LCAPW.CHILD @ _LCAP-PATCH-INT 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.INTO @ IF
        _LCAP-WORK LCAPW.COLLECTION-ADD-REQUEST LSCAR.LOGICAL-GENERATION @
    ELSE
        _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.LOGICAL-GENERATION @
    THEN
        _LCAP-PATCH-LOGICAL 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.DOCUMENT-RESULT LIBE.CONTENT-DIGEST
        _LCAP-WORK LCAPW.NESTED @ _LCAP-PATCH-DIGEST 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.DOCUMENT-CREATE-REQUEST LSDCR.CHANGED @
    _LCAP-WORK LCAPW.INTO @ IF
        _LCAP-WORK LCAPW.COLLECTION-ADD-REQUEST LSCAR.CHANGED @ OR
    THEN
        _LCAP-WORK LCAPW.TEMP !
    _LCAP-DOCUMENT-CREATE-OUT-SCHEMA _LCAP-RESULT-PUBLISH
    DUP CBUS-S-OK <> IF EXIT THEN DROP
    _LCAP-WORK LCAPW.TEMP @ IF
        CBUS-S-OK
    ELSE
        CBUS-S-NO-EFFECT
    THEN ;

:NONAME  ( request instance -- status )
    ['] _LCAP-DOCUMENT-CREATE-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-DOCUMENT-CREATE-HANDLER

\ =====================================================================
\ Collection-create handler
\ =====================================================================

\ The members' RIDs, in ascending order, in a buffer of their count.  A
\ buffer memory cannot hold leaves CBUILD-S-NOMEM as the build status.
: _LCAP-COLLECTION-MEMBERS@  ( value -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-LIST <> IF DROP 0 EXIT THEN
    DUP CV-LEN@ DUP 0< IF 2DROP 0 EXIT THEN
    DUP _LCAP-WORK LCAPW.LIMIT !
    DROP _LCAP-WORK LCAPW.DESTINATION !
    _LCAP-WORK LCAPW.LIMIT @ _LCAP-WORK LIBRARY-CAPABILITY-WORK-MEMBERS
    0= IF CBUILD-S-NOMEM _LCAP-BUILD-FAIL! 0 EXIT THEN
    _LCAP-WORK LCAPW.LIMIT @ 0 ?DO
        I _LCAP-WORK LCAPW.DESTINATION @ CV-LIST-NTH
        _LCAP-WORK LCAPW.REF0 _LCAP-R0@ 0= IF
            0 UNLOOP EXIT
        THEN
        _LCAP-WORK LCAPW.REF0 RREF.ID
        _LCAP-WORK LCAPW.MEMBERS I RID-SIZE * + RID-COPY
        I IF
            _LCAP-WORK LCAPW.MEMBERS I 1- RID-SIZE * + RID-SIZE
            _LCAP-WORK LCAPW.MEMBERS I RID-SIZE * + RID-SIZE
                COMPARE 0< 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
    LOOP
    -1 ;

: _LCAP-COLLECTION-ARGS  ( -- flag )
    S" expected_logical_generation" _LCAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.EXPECTED !
    S" title" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    DUP CV-LEN@ DUP 1 < OVER LIB-COLLECTION-TITLE-MAX > OR IF
        2DROP 0 EXIT
    THEN
    DUP _LCAP-WORK LCAPW.COUNT !
    DROP CV-DATA@ _LCAP-WORK LCAPW.SOURCE !
    S" members" _LCAP-ARG _LCAP-COLLECTION-MEMBERS@ ;

: _LCAP-COLLECTION-PREPARE  ( -- service-status )
    _LCAP-REQUEST CBR.INVOCATION-ID RID-PRESENT? 0= IF
        LIBRARY-SERVICE-S-INVALID EXIT
    THEN
    _LCAP-WORK LCAPW.COLLECTION-DRAFT
        LIBRARY-COLLECTION-INITIAL-DRAFT-INIT
    S" akashic.library.cap.collection-create.resource.v1"
        _LCAP-REQUEST CBR.INVOCATION-ID
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.ID _LCAP-DERIVE-ID
    S" akashic.library.cap.collection-create.operation.v1"
        _LCAP-REQUEST CBR.INVOCATION-ID
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.OPERATION-KEY
        _LCAP-DERIVE-ID
    _LCAP-SERVICE-WORK LIBRARY-SERVICE-NEXT-MUTATION@
    DUP 0< IF DROP LIBRARY-SERVICE-S-CONFLICT EXIT THEN
    _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.MUTATION-SEQUENCE !
    _LCAP-WORK LCAPW.MEMBERS
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.MEMBERS-A !
    _LCAP-WORK LCAPW.LIMIT @
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.MEMBER-N !
    _LCAP-WORK LCAPW.COUNT @ DUP
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.TITLE-U !
    _LCAP-WORK LCAPW.SOURCE @
        _LCAP-WORK LCAPW.COLLECTION-DRAFT LSCID.TITLE ROT CMOVE
    _LCAP-WORK LCAPW.COLLECTION-DRAFT
    _LCAP-WORK LCAPW.COLLECTION
        LIBRARY-SERVICE-PREPARE-COLLECTION-CREATE ;

: _LCAP-COLLECTION-REQUEST!  ( -- )
    _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST
        LIBRARY-COLLECTION-WRITE-REQUEST-INIT
    _LCAP-WORK LCAPW.COLLECTION
        _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST LSCWR.COLLECTION !
    _LCAP-WORK LCAPW.MEMBERS
        _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST LSCWR.MEMBERS !
    _LCAP-WORK LCAPW.LIMIT @
        _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST LSCWR.MEMBER-N !
    _LCAP-WORK LCAPW.EXPECTED @
        _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST
            LSCWR.EXPECTED-LOGICAL !
    0 _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST
        LSCWR.EXPECTED-REVISION !
    _LCAP-WORK LCAPW.COLLECTION-RESULT
        _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST LSCWR.RESULT ! ;

: _LCAP-COLLECTION-RESULT  ( -- status )
    4 _LCAP-RESULT-BEGIN DUP 0= IF
        DROP CBUILD-S-NOMEM _LCAP-CONSTRUCTION-FAIL EXIT
    THEN DROP
    S" resource" 0 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.COLLECTION LIBC.ID SWAP
        _LCAP-RID-RESOURCE!
    S" domain_revision" 1 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.CHILD !
        _LCAP-WORK LCAPW.COLLECTION LIBC.REVISION @ SWAP _LCAP-INT!
    S" logical_generation" 2 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.LOGICAL-NODE !
        0 SWAP _LCAP-INT!
    S" request_digest" 3 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.COLLECTION LIBC.REQUEST-SEAL
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    _LCAP-RESULT-PREPARED ;

: _LCAP-COLLECTION-CREATE-BODY  ( -- status )
    _LCAP-COLLECTION-ARGS 0= IF
        _LCAP-WORK LCAPW.BUILD-STATUS @ CBUILD-S-NOMEM = IF
            _LCAP-NOMEM
        ELSE
            _LCAP-INVALID-ARGS
        THEN EXIT
    THEN
    _LCAP-ENSURE DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-COLLECTION-PREPARE DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-COLLECTION-REQUEST!
    _LCAP-COLLECTION-RESULT DUP CBUS-S-OK <> IF EXIT THEN DROP
    _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST
        _LCAP-SERVICE _LCAP-SERVICE-WORK
        LIBRARY-SERVICE-CREATE-COLLECTION
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN DROP
    _LCAP-WORK LCAPW.COLLECTION-RESULT LIBC.ID
    _LCAP-WORK LCAPW.COLLECTION LIBC.ID RID= 0= IF
        LIBRARY-SERVICE-S-CONFLICT
            _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN
    \ The service operation lookup intentionally returns the current object.
    \ A create retry is exact only while that object is still the initial
    \ revision; after any collection replacement, the original create call is
    \ historical and must not be reported as a fresh no-effect success.
    _LCAP-WORK LCAPW.COLLECTION-RESULT LIBC.REVISION @
    _LCAP-WORK LCAPW.COLLECTION LIBC.REVISION @ <> IF
        LIBRARY-SERVICE-S-CONFLICT
            _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN
    _LCAP-WORK LCAPW.COLLECTION-RESULT LIBC.REVISION @
        _LCAP-WORK LCAPW.CHILD @ _LCAP-PATCH-INT 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST
        LSCWR.LOGICAL-GENERATION @ _LCAP-PATCH-LOGICAL 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.COLLECTION-WRITE-REQUEST LSCWR.CHANGED @
        _LCAP-WORK LCAPW.TEMP !
    _LCAP-COLLECTION-CREATE-OUT-SCHEMA _LCAP-RESULT-PUBLISH
    DUP CBUS-S-OK <> IF EXIT THEN DROP
    _LCAP-WORK LCAPW.TEMP @ IF
        CBUS-S-OK
    ELSE
        CBUS-S-NO-EFFECT
    THEN ;

:NONAME  ( request instance -- status )
    ['] _LCAP-COLLECTION-CREATE-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-COLLECTION-CREATE-HANDLER

\ =====================================================================
\ Exact collection scope and cursor helpers
\ =====================================================================

: _LCAP-SCOPE@  ( scope -- flag )
    _LCAP-WORK LCAPW.NESTED !
    _LCAP-WORK LCAPW.NESTED @ LIBRARY-EXACT-COLLECTION-SCOPE-INIT
    S" collection" _LCAP-ARG
        _LCAP-WORK LCAPW.REF0 _LCAP-R0@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.REF0 RREF.ID
        _LCAP-WORK LCAPW.NESTED @ LSECS.COLLECTION RID-COPY
    S" collection_domain_revision" _LCAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.NESTED @ LSECS.DOMAIN-REVISION !
    S" request_digest" _LCAP-ARG
        _LCAP-WORK LCAPW.NESTED @ LSECS.REQUEST-SEAL
        _LCAP-H64@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.NESTED @
        LIBRARY-EXACT-COLLECTION-SCOPE-VALID? ;

: _LCAP-MAP-ARG  ( key-a key-u -- value|0 )
    _LCAP-WORK LCAPW.ARGS @ CV-MAP-FIND ;

: _LCAP-CURSOR@  ( value continuation -- flag )
    _LCAP-WORK LCAPW.NESTED !
    DUP 0= IF DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 0 EXIT THEN
    _LCAP-WORK LCAPW.ARGS !
    _LCAP-WORK LCAPW.NESTED @ LIBRARY-QUERY-CONTINUATION-INIT
    S" fingerprint" _LCAP-MAP-ARG
        _LCAP-WORK LCAPW.NESTED @ LIBQC.FINGERPRINT
        _LCAP-H64@ 0= IF 0 EXIT THEN
    S" observed_logical_generation" _LCAP-MAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.NESTED @
        LIBQC.OBSERVED-LOGICAL-GENERATION !
    S" first_order_sequence" _LCAP-MAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.NESTED @
        LIBQC.FIRST-ORDER-SEQUENCE !
    S" first_resource" _LCAP-MAP-ARG
        _LCAP-WORK LCAPW.REF0 _LCAP-R0@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.REF0 RREF.ID
        _LCAP-WORK LCAPW.NESTED @ LIBQC.FIRST-RID RID-COPY
    S" last_order_sequence" _LCAP-MAP-ARG DUP 0= IF
        DROP 0 EXIT
    THEN
    CV-DATA@ _LCAP-WORK LCAPW.NESTED @
        LIBQC.LAST-ORDER-SEQUENCE !
    S" last_resource" _LCAP-MAP-ARG
        _LCAP-WORK LCAPW.REF1 _LCAP-R0@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.REF1 RREF.ID
        _LCAP-WORK LCAPW.NESTED @ LIBQC.LAST-RID RID-COPY
    LIBRARY-QUERY-CONTINUATION-F-READY
    LIBRARY-QUERY-CONTINUATION-F-ROWS OR
    LIBRARY-QUERY-CONTINUATION-F-AFTER OR
        _LCAP-WORK LCAPW.NESTED @ LIBQC.FLAGS !
    _LCAP-WORK LCAPW.NESTED @
        LIBRARY-QUERY-CONTINUATION-VALID? ;

: _LCAP-CURSOR-VALUE!  ( continuation value -- )
    _LCAP-WORK LCAPW.INDEX !
    _LCAP-WORK LCAPW.ARGS !
    6 _LCAP-WORK LCAPW.INDEX @ _LCAP-MAP-VALUE!
    S" fingerprint" 0 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQC.FINGERPRINT
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    S" observed_logical_generation" 1
        _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @
            LIBQC.OBSERVED-LOGICAL-GENERATION @ SWAP _LCAP-INT!
    S" first_order_sequence" 2
        _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQC.FIRST-ORDER-SEQUENCE @
        SWAP _LCAP-INT!
    S" first_resource" 3 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQC.FIRST-RID SWAP
        _LCAP-RID-RESOURCE!
    S" last_order_sequence" 4
        _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQC.LAST-ORDER-SEQUENCE @
        SWAP _LCAP-INT!
    S" last_resource" 5 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQC.LAST-RID SWAP
        _LCAP-RID-RESOURCE! ;

: _LCAP-ROW-VALUE!  ( summary value -- )
    _LCAP-WORK LCAPW.INDEX !
    _LCAP-WORK LCAPW.ARGS !
    6 _LCAP-WORK LCAPW.INDEX @ _LCAP-MAP-VALUE!
    S" resource" 0 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQS.REF SWAP _LCAP-RESOURCE!
    S" domain_revision" 1 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQS.DOMAIN-REVISION @
        SWAP _LCAP-INT!
    S" title" 2 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQS-TITLE$ ROT _LCAP-STRING!
    S" media_type" 3 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.CHILD !
    _LCAP-WORK LCAPW.ARGS @ LIBQS.MEDIA @ _LCAP-TEXT-MEDIA$
    0= IF
        2DROP CBUILD-S-VALUE _LCAP-BUILD-FAIL!
    ELSE
        _LCAP-WORK LCAPW.CHILD @ _LCAP-STRING!
    THEN
    S" content_bytes" 4 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQS.CONTENT-U @ SWAP _LCAP-INT!
    S" content_digest" 5 _LCAP-WORK LCAPW.INDEX @ _LCAP-SLOT
        _LCAP-WORK LCAPW.ARGS @ LIBQS.CONTENT-DIGEST
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING! ;

\ =====================================================================
\ Exact collection-scoped document query
\ =====================================================================

: _LCAP-QUERY-PREPARE  ( -- flag )
    _LCAP-WORK LCAPW.SCOPED-QUERY
        LIBRARY-SCOPED-QUERY-REQUEST-INIT
    _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.SCOPE
        _LCAP-SCOPE@ 0= IF 0 EXIT THEN

    S" limit" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    CV-DATA@ DUP 1 < OVER LIBRARY-CAPABILITY-QUERY-MAX > OR IF
        DROP 0 EXIT
    THEN
    _LCAP-WORK LCAPW.LIMIT !

    _LCAP-WORK LCAPW.CORPUS-QUERY
        LIBRARY-CORPUS-QUERY-REQUEST-INIT
    LIBRARY-CORPUS-LIFECYCLE-ACTIVE
        _LCAP-WORK LCAPW.CORPUS-QUERY LIBCQR.LIFECYCLE-MASK !
    \ Every text member: managed documents and captures, of any text media.
    LIBRARY-CORPUS-KIND-ALL
        _LCAP-WORK LCAPW.CORPUS-QUERY LIBCQR.KIND-MASK !
    LIBRARY-CORPUS-MEDIA-ALL
        _LCAP-WORK LCAPW.CORPUS-QUERY LIBCQR.MEDIA-MASK !
    _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.SCOPE LSECS.COLLECTION
        _LCAP-WORK LCAPW.CORPUS-QUERY LIBCQR.COLLECTION RID-COPY

    _LCAP-WORK LCAPW.QUERY-ROWS
    _LCAP-WORK LCAPW.LIMIT @
    _LCAP-WORK LCAPW.QUERY-PAGE LIBRARY-CORPUS-PAGE-INIT
    DUP IF DROP 0 EXIT THEN DROP

    S" after" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-NULL = IF
        DROP 0 _LCAP-WORK LCAPW.HAS-AFTER !
    ELSE
        _LCAP-WORK LCAPW.QUERY-PAGE LIBQP.CONTINUATION
            _LCAP-CURSOR@ 0= IF 0 EXIT THEN
        \ A query page carrying a rows-bearing continuation must itself be
        \ structurally valid until the domain layer snapshots that cursor.
        1 _LCAP-WORK LCAPW.QUERY-PAGE LIBQP.COUNT !
        -1 _LCAP-WORK LCAPW.HAS-AFTER !
    THEN

    _LCAP-WORK LCAPW.CORPUS-QUERY
        _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.QUERY !
    _LCAP-WORK LCAPW.QUERY-PAGE
        _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.PAGE !
    _LCAP-WORK LCAPW.SCOPED-QUERY
        LIBRARY-SCOPED-QUERY-REQUEST-VALID? ;

: _LCAP-QUERY-RESULT  ( -- status )
    _LCAP-WORK LCAPW.QUERY-PAGE LIBRARY-CORPUS-PAGE-VALID? 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.QUERY-PAGE LIBQP.COUNT @ DUP 0<
    OVER _LCAP-WORK LCAPW.LIMIT @ > OR IF
        DROP CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    _LCAP-WORK LCAPW.COUNT !
    5 _LCAP-RESULT-BEGIN DUP 0= IF
        DROP CBUILD-S-NOMEM _LCAP-CONSTRUCTION-FAIL EXIT
    THEN DROP
    S" collection" 0 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.SCOPE LSECS.COLLECTION
        SWAP _LCAP-RID-RESOURCE!
    S" collection_domain_revision" 1
        _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.SCOPE
            LSECS.DOMAIN-REVISION @ SWAP _LCAP-INT!
    S" request_digest" 2 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-QUERY LSSQR.SCOPE
            LSECS.REQUEST-SEAL
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    S" documents" 3 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        DUP _LCAP-WORK LCAPW.NESTED !
        _LCAP-WORK LCAPW.COUNT @ SWAP _LCAP-LIST-VALUE!
    _LCAP-WORK LCAPW.COUNT @ 0 ?DO
        I _LCAP-WORK LCAPW.QUERY-PAGE LIBRARY-CORPUS-PAGE-ROW
        I _LCAP-WORK LCAPW.NESTED @ CV-LIST-NTH
        OVER LIBRARY-QUERY-SUMMARY-VALID? 0= IF
            2DROP CBUILD-S-VALUE _LCAP-BUILD-FAIL!
        ELSE
            _LCAP-ROW-VALUE!
        THEN
    LOOP
    S" next" 4 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
    _LCAP-WORK LCAPW.QUERY-PAGE LIBQP.CONTINUATION
        LIBRARY-QUERY-CONTINUATION-HAS-AFTER? IF
        _LCAP-WORK LCAPW.QUERY-PAGE LIBQP.CONTINUATION
            SWAP _LCAP-CURSOR-VALUE!
    ELSE
        _LCAP-NULL!
    THEN
    _LCAP-QUERY-OUT-SCHEMA _LCAP-RESULT-PUBLISH ;

: _LCAP-DOCUMENT-QUERY-BODY  ( -- status )
    _LCAP-QUERY-PREPARE 0= IF _LCAP-INVALID-ARGS EXIT THEN
    _LCAP-REQUIRE-READY DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-WORK LCAPW.HAS-AFTER @ IF
        _LCAP-WORK LCAPW.SCOPED-QUERY
            _LCAP-SERVICE _LCAP-SERVICE-WORK
            LIBRARY-SERVICE-COLLECTION-DOCUMENTS-AFTER
    ELSE
        _LCAP-WORK LCAPW.SCOPED-QUERY
            _LCAP-SERVICE _LCAP-SERVICE-WORK
            LIBRARY-SERVICE-COLLECTION-DOCUMENTS-FIRST
    THEN
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN DROP
    _LCAP-QUERY-RESULT ;

:NONAME  ( request instance -- status )
    ['] _LCAP-DOCUMENT-QUERY-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-DOCUMENT-QUERY-HANDLER

\ =====================================================================
\ Exact collection-scoped document read
\ =====================================================================

: _LCAP-READ-PREPARE  ( -- flag )
    _LCAP-WORK LCAPW.SCOPED-READ LIBRARY-SCOPED-READ-REQUEST-INIT
    _LCAP-WORK LCAPW.SCOPED-READ LSSRR.SCOPE
        _LCAP-SCOPE@ 0= IF 0 EXIT THEN
    S" resource" _LCAP-ARG
        _LCAP-WORK LCAPW.REF1 _LCAP-R0@ 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.REF1 RREF.ID
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.RID RID-COPY
    S" domain_revision" _LCAP-ARG DUP 0= IF DROP 0 EXIT THEN
    CV-DATA@ _LCAP-WORK LCAPW.SCOPED-READ LSSRR.EXPECTED-DOMAIN !
    _LCAP-WORK LCAPW.READ-ENTRY LIB-ENTRY-INIT
    _LCAP-WORK LCAPW.READ-DESCRIPTOR
        LIBRARY-SERVICE-CONTENT-DESCRIPTOR-SIZE 0 FILL
    _LCAP-WORK LCAPW.READ-ENTRY
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.ENTRY !
    _LCAP-WORK LCAPW.READ-DESCRIPTOR
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.DESCRIPTOR !
    _LCAP-WORK LCAPW.CONTENT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.CONTENT-A !
    LIBRARY-CAPABILITY-READ-CONTENT-MAX
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.CONTENT-CAPACITY !
    _LCAP-WORK LCAPW.SCOPED-READ
        LIBRARY-SCOPED-READ-REQUEST-VALID? ;

: _LCAP-READ-OUTPUT-VALID?  ( -- flag )
    _LCAP-WORK LCAPW.SCOPED-READ
        LIBRARY-SCOPED-READ-REQUEST-VALID? 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIB-ENTRY-VALID? 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.ID
    _LCAP-WORK LCAPW.SCOPED-READ LSSRR.RID RID= 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.DOMAIN-REVISION @
    _LCAP-WORK LCAPW.SCOPED-READ LSSRR.EXPECTED-DOMAIN @
        <> IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-DESCRIPTOR
        LIBPA-CONTENT-DESCRIPTOR-VALID? 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.SCOPED-READ LSSRR.CONTENT-U @ DUP 0<
    OVER LIBRARY-CAPABILITY-READ-CONTENT-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP _LCAP-WORK LCAPW.READ-ENTRY LIBE.CONTENT-U @ <> IF
        DROP 0 EXIT
    THEN
    DUP _LCAP-WORK LCAPW.READ-DESCRIPTOR
        LIBPA-CONTENT-SIZE@ <> IF DROP 0 EXIT THEN
    _LCAP-WORK LCAPW.CONTENT SWAP UTF8-VALID? 0= IF 0 EXIT THEN
    \ A managed document or a capture, active, of a text media type.
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.KIND @ DUP
        LIB-KIND-MANAGED-DOCUMENT =
    SWAP LIB-KIND-CAPTURE = OR 0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.LIFECYCLE @
        LIB-LIFECYCLE-ACTIVE <> IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.MEDIA @ _LCAP-TEXT-MEDIA$ NIP NIP
        0= IF 0 EXIT THEN
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.CONTENT-DIGEST
    _LCAP-WORK LCAPW.READ-DESCRIPTOR LIBPA-CONTENT-DIGEST@
        SHA3-256-COMPARE ;

: _LCAP-READ-RESULT  ( -- status )
    _LCAP-READ-OUTPUT-VALID? 0= IF
        CBUILD-S-VALUE _LCAP-CONSTRUCTION-FAIL EXIT
    THEN
    10 _LCAP-RESULT-BEGIN DUP 0= IF
        DROP CBUILD-S-NOMEM _LCAP-CONSTRUCTION-FAIL EXIT
    THEN DROP
    S" collection" 0 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.SCOPE LSECS.COLLECTION
        SWAP _LCAP-RID-RESOURCE!
    S" collection_domain_revision" 1
        _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.SCOPE
            LSECS.DOMAIN-REVISION @ SWAP _LCAP-INT!
    S" request_digest" 2 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.SCOPE
            LSECS.REQUEST-SEAL
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    XVER-RESOURCE$ 3 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.ID SWAP
        _LCAP-RID-RESOURCE!
    XVER-REVISION$ 4 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.DOMAIN-REVISION @
        SWAP _LCAP-INT!
    XVER-TITLE$ 5 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.TITLE
        _LCAP-WORK LCAPW.READ-ENTRY LIBE.TITLE-U @ ROT _LCAP-STRING!
    S" media_type" 6 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.CHILD !
    _LCAP-WORK LCAPW.READ-ENTRY LIBE.MEDIA @ _LCAP-TEXT-MEDIA$
    0= IF
        2DROP CBUILD-S-VALUE _LCAP-BUILD-FAIL!
    ELSE
        _LCAP-WORK LCAPW.CHILD @ _LCAP-STRING!
    THEN
    S" content_bytes" 7 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.CONTENT-U @
        SWAP _LCAP-INT!
    XVER-DIGEST$ 8 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.READ-DESCRIPTOR LIBPA-CONTENT-DIGEST@
        SWAP _LCAP-WORK LCAPW.HEX0 _LCAP-DIGEST-STRING!
    XVER-CONTENT$ 9 _LCAP-WORK LCAPW.ROOT @ _LCAP-SLOT
        _LCAP-WORK LCAPW.CONTENT
        _LCAP-WORK LCAPW.SCOPED-READ LSSRR.CONTENT-U @
        ROT _LCAP-STRING!
    _LCAP-READ-OUT-SCHEMA _LCAP-RESULT-PUBLISH ;

: _LCAP-DOCUMENT-READ-BODY  ( -- status )
    _LCAP-READ-PREPARE 0= IF _LCAP-INVALID-ARGS EXIT THEN
    _LCAP-REQUIRE-READY DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-WORK LCAPW.SCOPED-READ
        _LCAP-SERVICE _LCAP-SERVICE-WORK
        LIBRARY-SERVICE-READ-COLLECTION-MEMBER-EXACT
    DUP IF _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT THEN DROP
    _LCAP-READ-RESULT ;

:NONAME  ( request instance -- status )
    ['] _LCAP-DOCUMENT-READ-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-DOCUMENT-READ-HANDLER

\ =====================================================================
\ Collection-open handler
\ =====================================================================

CREATE _LCAP-LOC-RAW QLOC-SIZE 7 + ALLOT
: _LCAP-LOC  ( -- locator ) _LCAP-LOC-RAW 7 + -8 AND ;

\ Shows in the lens the collection the request's qualified locator names:
\ the documents of every state filtered to it, as choosing it among the
\ collections does.  The resident shows nothing; a locator of another
\ owner, or of no collection Library holds, is refused; a store not made
\ yet holds no collection, and opening one makes none.
: _LCAP-COLLECTION-OPEN-BODY  ( -- status )
    _LCAP-LENS? @ 0= IF
        S" Library's resident shows no collection" CBUS-S-NO-HANDLER _LCAP-REFUSE EXIT
    THEN
    _LCAP-ARGS _LCAP-LOC QLOC-VALUE@ QLOC-S-OK <> IF _LCAP-INVALID-ARGS EXIT THEN
    _LCAP-LOC QLOC-OWNER$ LIBRARY-PROJECTION-OWNER$ STR-STR= 0= IF
        S" The locator names another owner's resource" CBUS-S-NOT-FOUND _LCAP-REFUSE EXIT
    THEN
    _LCAP-LOC QLOC.REF _LCAP-WORK LCAPW.REF1 RREF-COPY IF _LCAP-INVALID-ARGS EXIT THEN
    -1 _LCAP-WORK LCAPW.INTO !
    _LCAP-REQUIRE-READY DUP IF
        _LCAP-REQUEST _LCAP-SERVICE>CBUS EXIT
    THEN DROP
    _LCAP-INTO-CHECK ?DUP IF EXIT THEN
    _LCAP-WORK LCAPW.REF1 RREF.ID _LAPP-FILTER-ID RID-COPY
    -1 _LAPP-FILTER-ACTIVE !
    _LAPP-V-ALL _LAPP-VIEW ! _LAPP-V-ALL _LAPP-RETURN-VIEW !
    _LAPP-CLEAR-PAGES _LAPP-RESET-PAGE DROP
    _LAPP-INVALIDATE _LAPP-TOUCH
    CBUS-S-OK ;

:NONAME  ( request instance -- status )
    ['] _LCAP-COLLECTION-OPEN-BODY _LCAP-HANDLER-RUN ;
IS _LCAP-COLLECTION-OPEN-HANDLER

\ =====================================================================
\ Public static setup
\ =====================================================================

: LIBRARY-APPLET-CAPABILITIES-SETUP  ( -- )
    _LCAP-CAP-SETUP
    LIBRARY-APPLET-CAPABILITY-COUNT 0 ?DO
        I CAP-DESC * LIBRARY-APPLET-CAPABILITIES +
            CAP-DESC-VALID? 0= IF -4902 THROW THEN
    LOOP ;
