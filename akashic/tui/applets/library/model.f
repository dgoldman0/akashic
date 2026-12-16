\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  model.f - Pure bounded Library domain records
\ =====================================================================
\  Caller-owned shapes for the current Library domain values.
\  This module performs no VFS work, publishes no resource, and chooses no
\  store path or commit scheme.  Entry/origin/receipt/collection shapes
\  are pointer-free; only LIB-CONTENT is a transient borrowed-byte view.
\ =====================================================================

PROVIDED akashic-tui-library-model

REQUIRE ../../../math/sha3.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../interop/qualified-locator.f
REQUIRE ../../../utils/memory-span.f

\ ---------------------------------------------------------------------
\ Statuses and sealed qualification bounds
\ ---------------------------------------------------------------------

0 CONSTANT LIB-S-OK
1 CONSTANT LIB-S-INVALID
2 CONSTANT LIB-S-CAPACITY
3 CONSTANT LIB-S-CHECKSUM
4 CONSTANT LIB-S-UNSUPPORTED
5 CONSTANT LIB-S-INTEGRITY

\ A content value is persisted as a chunked blob and is therefore not limited
\ by a whole-value staging buffer.  This is only the bounded synchronous
\ window used by callers that choose to materialize a slice.
65536 CONSTANT LIB-CONTENT-WINDOW-MAX
-1 1 RSHIFT CONSTANT LIB-CONTENT-LENGTH-MAX
32    CONSTANT LIB-QUERY-PAGE-MAX
8     CONSTANT LIB-PROJECTION-MAX

128 CONSTANT LIB-TITLE-MAX
24  CONSTANT LIB-TAG-TEXT-MAX
64  CONSTANT LIB-COLLECTION-TITLE-MAX
255 CONSTANT LIB-VFS-PATH-MAX
32  CONSTANT LIB-OPERATION-KEY-SIZE
32  CONSTANT LIB-DIGEST-SIZE
-1 1 RSHIFT CONSTANT LIB-METADATA-LENGTH-MAX

16 CONSTANT LIB-METADATA-FACT-HEADER-SIZE
1  CONSTANT LIB-METADATA-FACT-TAG
2  CONSTANT LIB-METADATA-FACT-ORIGIN
3  CONSTANT LIB-METADATA-FACT-LINEAGE
\ The destination a draft is written for: the name of its destination's
\ profile, which the destination's owner keeps the rules of.  At most one.
4  CONSTANT LIB-METADATA-FACT-DESTINATION
\ A delivery of one exact version of the document to its destination, as
\ the destination's owner reported it: any number.
5  CONSTANT LIB-METADATA-FACT-DELIVERY

\ A delivery's outcome: the destination took the version and gave a
\ receipt, or its owner cannot say whether it did.
1  CONSTANT LIB-DELIVERY-DELIVERED
2  CONSTANT LIB-DELIVERY-UNCERTAIN

1 CONSTANT LIB-KIND-MANAGED-DOCUMENT
2 CONSTANT LIB-KIND-CAPTURE

1 CONSTANT LIB-LIFECYCLE-ACTIVE
2 CONSTANT LIB-LIFECYCLE-ARCHIVED
3 CONSTANT LIB-LIFECYCLE-TOMBSTONED

0 CONSTANT LIB-MEDIA-NONE
1 CONSTANT LIB-MEDIA-TEXT-PLAIN
2 CONSTANT LIB-MEDIA-TEXT-MARKDOWN
3 CONSTANT LIB-MEDIA-TEXT-CSV

1 CONSTANT LIB-IMPORT-CREATED
2 CONSTANT LIB-IMPORT-VFS-SNAPSHOT
3 CONSTANT LIB-IMPORT-SEMANTIC-SNAPSHOT
\ A capture of the text Akashic's document reader reads from a VFS file,
\ such as a PDF: its origin is the file, whose bytes its content is not.
4 CONSTANT LIB-IMPORT-VFS-TEXT

0 CONSTANT LIB-CLOCK-NONE
1 CONSTANT LIB-CLOCK-UNIX-MS
2 CONSTANT LIB-CLOCK-MUTATION-SEQUENCE

0 CONSTANT LIB-ORIGIN-NONE
1 CONSTANT LIB-ORIGIN-SEMANTIC
2 CONSTANT LIB-ORIGIN-VFS-SNAPSHOT

0 CONSTANT LIB-LINEAGE-RELATION-NONE
1 CONSTANT LIB-LINEAGE-RELATION-DERIVED-FROM

: LIB-VFS-SOURCE-OWNER$  ( -- a u ) S" vfs" ;
: LIB-VFS-IMPORT-CONTRACT$  ( -- a u )
    S" org.akashic.library.vfs-snapshot.v1" ;
\ A VFS text capture's content is the file's text as media/document-text.f
\ gives it: blocks a blank line apart, each page's start a line
\ "[page LABEL]" holding the label the file gives the page.
: LIB-VFS-TEXT-CONTRACT$  ( -- a u )
    S" org.akashic.library.vfs-document-text.v1" ;

: LIB-MEDIA$  ( media -- a u flag )
    CASE
        LIB-MEDIA-TEXT-PLAIN OF S" text/plain" -1 ENDOF
        LIB-MEDIA-TEXT-MARKDOWN OF S" text/markdown" -1 ENDOF
        LIB-MEDIA-TEXT-CSV OF S" text/csv" -1 ENDOF
        DROP 0 0 0 0
    ENDCASE ;

\ ---------------------------------------------------------------------
\ Exact VFS snapshot locator - 40 cells / 320 bytes
\ ---------------------------------------------------------------------

  0 CONSTANT _LIBV-PATH-U
  8 CONSTANT _LIBV-CONTENT-U
 16 CONSTANT _LIBV-DIGEST-KIND
 24 CONSTANT _LIBV-FLAGS
 32 CONSTANT _LIBV-CONTENT-DIGEST
 64 CONSTANT _LIBV-PATH
320 CONSTANT LIB-VFS-LOCATOR-SIZE

: LIBV.PATH-U          ( locator -- a ) _LIBV-PATH-U + ;
: LIBV.CONTENT-U       ( locator -- a ) _LIBV-CONTENT-U + ;
: LIBV.DIGEST-KIND     ( locator -- a ) _LIBV-DIGEST-KIND + ;
: LIBV.FLAGS           ( locator -- a ) _LIBV-FLAGS + ;
: LIBV.CONTENT-DIGEST  ( locator -- digest ) _LIBV-CONTENT-DIGEST + ;
: LIBV.PATH            ( locator -- a ) _LIBV-PATH + ;
: LIBV-PATH$  ( locator -- a u ) DUP LIBV.PATH SWAP LIBV.PATH-U @ ;
: LIB-VFS-LOCATOR-INIT  ( locator -- ) LIB-VFS-LOCATOR-SIZE 0 FILL ;

\ The one flag a VFS locator may hold: the capture holds the text of the
\ file the locator names, read by Akashic's document reader, and the
\ locator's size and digest are the file's bytes.
1 CONSTANT LIB-VFS-F-TEXT

\ ---------------------------------------------------------------------
\ Closed origin union - discriminator plus one exact 320-byte locator
\ ---------------------------------------------------------------------

  0 CONSTANT _LIBO-KIND
  8 CONSTANT _LIBO-LOCATOR
328 CONSTANT LIB-ORIGIN-SIZE

: LIBO.KIND      ( origin -- a ) _LIBO-KIND + ;
: LIBO.SEMANTIC  ( origin -- qloc ) _LIBO-LOCATOR + ;
: LIBO.VFS       ( origin -- vfs-locator ) _LIBO-LOCATOR + ;
: LIB-ORIGIN-INIT  ( origin -- ) LIB-ORIGIN-SIZE 0 FILL ;

\ How a capture of a VFS origin was made, and the contract its receipt
\ names: the file's text when the locator says so, else its bytes.
: LIB-VFS-METHOD  ( origin -- method )
    LIBO.VFS LIBV.FLAGS @ LIB-VFS-F-TEXT = IF
        LIB-IMPORT-VFS-TEXT
    ELSE
        LIB-IMPORT-VFS-SNAPSHOT
    THEN ;
: LIB-VFS-CONTRACT$  ( origin -- a u )
    LIBO.VFS LIBV.FLAGS @ LIB-VFS-F-TEXT = IF
        LIB-VFS-TEXT-CONTRACT$
    ELSE
        LIB-VFS-IMPORT-CONTRACT$
    THEN ;

\ ---------------------------------------------------------------------
\ Typed lineage slot - only derived-from is admitted initially
\ ---------------------------------------------------------------------

  0 CONSTANT _LIBLN-RELATION
  8 CONSTANT _LIBLN-LOCATOR
328 CONSTANT LIB-LINEAGE-SIZE

: LIBLN.RELATION  ( lineage -- a ) _LIBLN-RELATION + ;
: LIBLN.LOCATOR   ( lineage -- qloc ) _LIBLN-LOCATOR + ;
: LIB-LINEAGE-INIT  ( lineage -- ) LIB-LINEAGE-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Immutable operation/import receipt - 40 cells / 320 bytes
\ ---------------------------------------------------------------------
\  Initial facts plus a domain-separated canonical request seal make
\  same-key/different-request detectable even after metadata changes,
\  content pruning, later revisions, archive, and tombstoning.

  0 CONSTANT _LIBR-OPERATION-KEY
 32 CONSTANT _LIBR-METHOD
 40 CONSTANT _LIBR-INITIAL-CONTENT-REVISION
 48 CONSTANT _LIBR-INITIAL-CONTENT-U
 56 CONSTANT _LIBR-INITIAL-MEDIA
 64 CONSTANT _LIBR-ORIGIN-REVISION
 72 CONSTANT _LIBR-ORIGIN-DIGEST-KIND
 80 CONSTANT _LIBR-FLAGS
 88 CONSTANT _LIBR-INITIAL-CONTENT-DIGEST
120 CONSTANT _LIBR-ORIGIN-STATE-DIGEST
152 CONSTANT _LIBR-LOCATOR-DIGEST
184 CONSTANT _LIBR-SOURCE-OWNER-U
192 CONSTANT _LIBR-SOURCE-OWNER
256 CONSTANT _LIBR-REQUEST-SEAL
288 CONSTANT _LIBR-IMPORT-CONTRACT-DIGEST
320 CONSTANT LIB-RECEIPT-SIZE

: LIBR.OPERATION-KEY            ( receipt -- key ) _LIBR-OPERATION-KEY + ;
: LIBR.METHOD                   ( receipt -- a ) _LIBR-METHOD + ;
: LIBR.INITIAL-CONTENT-REVISION ( receipt -- a ) _LIBR-INITIAL-CONTENT-REVISION + ;
: LIBR.INITIAL-CONTENT-U        ( receipt -- a ) _LIBR-INITIAL-CONTENT-U + ;
: LIBR.INITIAL-MEDIA            ( receipt -- a ) _LIBR-INITIAL-MEDIA + ;
: LIBR.ORIGIN-REVISION          ( receipt -- a ) _LIBR-ORIGIN-REVISION + ;
: LIBR.ORIGIN-DIGEST-KIND       ( receipt -- a ) _LIBR-ORIGIN-DIGEST-KIND + ;
: LIBR.FLAGS                    ( receipt -- a ) _LIBR-FLAGS + ;
: LIBR.INITIAL-CONTENT-DIGEST   ( receipt -- digest ) _LIBR-INITIAL-CONTENT-DIGEST + ;
: LIBR.ORIGIN-STATE-DIGEST      ( receipt -- digest ) _LIBR-ORIGIN-STATE-DIGEST + ;
: LIBR.LOCATOR-DIGEST           ( receipt -- digest ) _LIBR-LOCATOR-DIGEST + ;
: LIBR.SOURCE-OWNER-U           ( receipt -- a ) _LIBR-SOURCE-OWNER-U + ;
: LIBR.SOURCE-OWNER             ( receipt -- a ) _LIBR-SOURCE-OWNER + ;
: LIBR.REQUEST-SEAL             ( receipt -- digest ) _LIBR-REQUEST-SEAL + ;
: LIBR.IMPORT-CONTRACT-DIGEST   ( receipt -- digest )
    _LIBR-IMPORT-CONTRACT-DIGEST + ;

: LIB-RECEIPT-INIT  ( receipt -- ) LIB-RECEIPT-SIZE 0 FILL ;

: LIBR-SOURCE-OWNER$  ( receipt -- a u )
    DUP LIBR.SOURCE-OWNER SWAP LIBR.SOURCE-OWNER-U @ ;

: LIB-RECEIPT-KEY=  ( a b -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    DUP LIB-RECEIPT-SIZE MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-RECEIPT-SIZE MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    LIBR.OPERATION-KEY SWAP LIBR.OPERATION-KEY RID= ;

\ ---------------------------------------------------------------------
\ Canonical caller-sourced metadata fact stream
\ ---------------------------------------------------------------------

\ Every fact is { kind:u64, payload-u:u64, payload[payload-u] } with no
\ padding.  Kinds and payload bytes are strictly increasing, which makes
\ duplicate and order rejection independent of chunking.  A stream admits
\ any number of tags and derived-from lineage links, but zero or one origin.

 0 CONSTANT _LIBMF-KIND
 8 CONSTANT _LIBMF-PAYLOAD-U
16 CONSTANT _LIBMF-PAYLOAD

: LIBMF.KIND       ( fact -- a ) _LIBMF-KIND + ;
: LIBMF.PAYLOAD-U  ( fact -- a ) _LIBMF-PAYLOAD-U + ;
: LIBMF.PAYLOAD    ( fact -- a ) _LIBMF-PAYLOAD + ;

\ A delivery fact's payload: its header of cells, then the destination's
\ name, the receipt's URI and its content identifier, each as long as its
\ length cell says, with no padding.
  0 CONSTANT _LIBDF-REVISION      \ the domain revision delivered
  8 CONSTANT _LIBDF-DIGEST        \ that version's content digest
 40 CONSTANT _LIBDF-ATTEMPT       \ the destination owner's attempt
 72 CONSTANT _LIBDF-OUTCOME
 80 CONSTANT _LIBDF-DESTINATION-U
 88 CONSTANT _LIBDF-URI-U
 96 CONSTANT _LIBDF-CID-U
104 CONSTANT LIB-DELIVERY-HEADER-SIZE

: LIBDF.REVISION       ( payload -- a ) _LIBDF-REVISION + ;
: LIBDF.DIGEST         ( payload -- digest ) _LIBDF-DIGEST + ;
: LIBDF.ATTEMPT        ( payload -- id ) _LIBDF-ATTEMPT + ;
: LIBDF.OUTCOME        ( payload -- a ) _LIBDF-OUTCOME + ;
: LIBDF.DESTINATION-U  ( payload -- a ) _LIBDF-DESTINATION-U + ;
: LIBDF.URI-U          ( payload -- a ) _LIBDF-URI-U + ;
: LIBDF.CID-U          ( payload -- a ) _LIBDF-CID-U + ;
: LIBDF-DESTINATION$  ( payload -- a u )
    DUP LIB-DELIVERY-HEADER-SIZE + SWAP LIBDF.DESTINATION-U @ ;
: LIBDF-URI$  ( payload -- a u )
    DUP LIB-DELIVERY-HEADER-SIZE + OVER LIBDF.DESTINATION-U @ +
    SWAP LIBDF.URI-U @ ;
: LIBDF-CID$  ( payload -- a u )
    DUP LIB-DELIVERY-HEADER-SIZE + OVER LIBDF.DESTINATION-U @ +
    OVER LIBDF.URI-U @ + SWAP LIBDF.CID-U @ ;

\ Transient caller-owned validation summary.  The first 64 bytes are the
\ compact durable summary.  Remaining fields retain parser state and the
\ borrowed origin pointer only for immediate receipt agreement checks,
\ and count the destination facts, of which a stream holds at most one.
 0 CONSTANT _LIBMS-FACTS-U
 8 CONSTANT _LIBMS-TAG-N
16 CONSTANT _LIBMS-ORIGIN-N
24 CONSTANT _LIBMS-LINEAGE-N
32 CONSTANT _LIBMS-DIGEST
64 CONSTANT _LIBMS-LAST-KIND
72 CONSTANT _LIBMS-LAST-A
80 CONSTANT _LIBMS-LAST-U
88 CONSTANT _LIBMS-ORIGIN-A
96 CONSTANT _LIBMS-DESTINATION-N
104 CONSTANT LIB-METADATA-SUMMARY-SIZE

: LIBMS.FACTS-U    ( summary -- a ) _LIBMS-FACTS-U + ;
: LIBMS.TAG-N      ( summary -- a ) _LIBMS-TAG-N + ;
: LIBMS.ORIGIN-N   ( summary -- a ) _LIBMS-ORIGIN-N + ;
: LIBMS.LINEAGE-N  ( summary -- a ) _LIBMS-LINEAGE-N + ;
: LIBMS.DIGEST     ( summary -- digest ) _LIBMS-DIGEST + ;
: _LIBMS.LAST-KIND ( summary -- a ) _LIBMS-LAST-KIND + ;
: _LIBMS.LAST-A    ( summary -- a ) _LIBMS-LAST-A + ;
: _LIBMS.LAST-U    ( summary -- a ) _LIBMS-LAST-U + ;
: LIBMS.ORIGIN-A   ( summary -- a ) _LIBMS-ORIGIN-A + ;

: LIB-METADATA-SUMMARY-INIT  ( summary -- )
    LIB-METADATA-SUMMARY-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Compact catalog entry - 90 cells / 720 bytes
\ ---------------------------------------------------------------------

   0 CONSTANT _LIBE-ID
  32 CONSTANT _LIBE-DOMAIN-REVISION
  40 CONSTANT _LIBE-KIND
  48 CONSTANT _LIBE-LIFECYCLE
  56 CONSTANT _LIBE-MEDIA
  64 CONSTANT _LIBE-CURRENT-CONTENT-REVISION
  72 CONSTANT _LIBE-OLDEST-CONTENT-REVISION
  80 CONSTANT _LIBE-CONTENT-U
  88 CONSTANT _LIBE-CONTENT-DIGEST
 120 CONSTANT _LIBE-MUTATION-SEQUENCE
 128 CONSTANT _LIBE-CREATED-CLOCK
 136 CONSTANT _LIBE-CREATED-VALUE
 144 CONSTANT _LIBE-IMPORTED-CLOCK
 152 CONSTANT _LIBE-IMPORTED-VALUE
 160 CONSTANT _LIBE-MODIFIED-CLOCK
 168 CONSTANT _LIBE-MODIFIED-VALUE
 176 CONSTANT _LIBE-DELETED-CLOCK
 184 CONSTANT _LIBE-DELETED-VALUE
192 CONSTANT _LIBE-TITLE-U
200 CONSTANT _LIBE-TAG-N
208 CONSTANT _LIBE-LINEAGE-N
 216 CONSTANT _LIBE-ORIGIN-N
 224 CONSTANT _LIBE-METADATA-U
 232 CONSTANT _LIBE-FLAGS
 240 CONSTANT _LIBE-METADATA-DIGEST
 272 CONSTANT _LIBE-TITLE
 400 CONSTANT _LIBE-RECEIPT
 720 CONSTANT LIB-ENTRY-SIZE

: LIBE.ID                       ( entry -- id ) _LIBE-ID + ;
: LIBE.DOMAIN-REVISION          ( entry -- a ) _LIBE-DOMAIN-REVISION + ;
: LIBE.KIND                     ( entry -- a ) _LIBE-KIND + ;
: LIBE.LIFECYCLE                ( entry -- a ) _LIBE-LIFECYCLE + ;
: LIBE.MEDIA                    ( entry -- a ) _LIBE-MEDIA + ;
: LIBE.CURRENT-CONTENT-REVISION ( entry -- a ) _LIBE-CURRENT-CONTENT-REVISION + ;
: LIBE.OLDEST-CONTENT-REVISION  ( entry -- a ) _LIBE-OLDEST-CONTENT-REVISION + ;
: LIBE.CONTENT-U                ( entry -- a ) _LIBE-CONTENT-U + ;
: LIBE.CONTENT-DIGEST           ( entry -- digest ) _LIBE-CONTENT-DIGEST + ;
: LIBE.MUTATION-SEQUENCE        ( entry -- a ) _LIBE-MUTATION-SEQUENCE + ;
: LIBE.CREATED-CLOCK            ( entry -- a ) _LIBE-CREATED-CLOCK + ;
: LIBE.CREATED-VALUE            ( entry -- a ) _LIBE-CREATED-VALUE + ;
: LIBE.IMPORTED-CLOCK           ( entry -- a ) _LIBE-IMPORTED-CLOCK + ;
: LIBE.IMPORTED-VALUE           ( entry -- a ) _LIBE-IMPORTED-VALUE + ;
: LIBE.MODIFIED-CLOCK           ( entry -- a ) _LIBE-MODIFIED-CLOCK + ;
: LIBE.MODIFIED-VALUE           ( entry -- a ) _LIBE-MODIFIED-VALUE + ;
: LIBE.DELETED-CLOCK            ( entry -- a ) _LIBE-DELETED-CLOCK + ;
: LIBE.DELETED-VALUE            ( entry -- a ) _LIBE-DELETED-VALUE + ;
: LIBE.TITLE-U                  ( entry -- a ) _LIBE-TITLE-U + ;
: LIBE.TAG-N                    ( entry -- a ) _LIBE-TAG-N + ;
: LIBE.LINEAGE-N                ( entry -- a ) _LIBE-LINEAGE-N + ;
: LIBE.ORIGIN-N                 ( entry -- a ) _LIBE-ORIGIN-N + ;
: LIBE.METADATA-U               ( entry -- a ) _LIBE-METADATA-U + ;
: LIBE.FLAGS                    ( entry -- a ) _LIBE-FLAGS + ;
: LIBE.METADATA-DIGEST          ( entry -- digest ) _LIBE-METADATA-DIGEST + ;
: LIBE.TITLE                    ( entry -- a ) _LIBE-TITLE + ;
: LIBE.RECEIPT                  ( entry -- receipt ) _LIBE-RECEIPT + ;

: LIBE-TITLE$   ( entry -- a u ) DUP LIBE.TITLE SWAP LIBE.TITLE-U @ ;

: LIB-ENTRY-INIT  ( entry -- ) LIB-ENTRY-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Collection - 27 cells / 216 bytes
\
\ Membership is not embedded in this record.  It is an unbounded keyset in
\ persistence, ordered by member creation sequence and member RID.  MEMBER-N
\ is the exact aggregate count maintained transactionally with that keyset.
\ CHANGES counts the membership changes persistence has recorded for the
\ collection, a member added or removed each, numbered from 1 in the order
\ they committed: it is the number of the last, and 0 for none.
\ ---------------------------------------------------------------------

   0 CONSTANT _LIBC-ID
  32 CONSTANT _LIBC-OPERATION-KEY
  64 CONSTANT _LIBC-REVISION
  72 CONSTANT _LIBC-MUTATION-SEQUENCE
  80 CONSTANT _LIBC-CREATED-SEQUENCE
  88 CONSTANT _LIBC-MEMBER-N
  96 CONSTANT _LIBC-TITLE-U
 104 CONSTANT _LIBC-FLAGS
 112 CONSTANT _LIBC-TITLE
 176 CONSTANT _LIBC-REQUEST-SEAL
 208 CONSTANT _LIBC-CHANGES
 216 CONSTANT LIB-COLLECTION-SIZE

: LIBC.ID                 ( collection -- id ) _LIBC-ID + ;
: LIBC.OPERATION-KEY      ( collection -- key ) _LIBC-OPERATION-KEY + ;
: LIBC.REVISION           ( collection -- a ) _LIBC-REVISION + ;
: LIBC.MUTATION-SEQUENCE  ( collection -- a ) _LIBC-MUTATION-SEQUENCE + ;
: LIBC.CREATED-SEQUENCE   ( collection -- a ) _LIBC-CREATED-SEQUENCE + ;
: LIBC.MEMBER-N           ( collection -- a ) _LIBC-MEMBER-N + ;
: LIBC.TITLE-U            ( collection -- a ) _LIBC-TITLE-U + ;
: LIBC.FLAGS              ( collection -- a ) _LIBC-FLAGS + ;
: LIBC.TITLE              ( collection -- a ) _LIBC-TITLE + ;
: LIBC.REQUEST-SEAL       ( collection -- digest ) _LIBC-REQUEST-SEAL + ;
: LIBC.CHANGES            ( collection -- a ) _LIBC-CHANGES + ;
: LIBC-TITLE$  ( collection -- a u ) DUP LIBC.TITLE SWAP LIBC.TITLE-U @ ;

: LIB-COLLECTION-INIT  ( collection -- ) LIB-COLLECTION-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Transient content-revision view - 16 cells / 128 bytes
\ ---------------------------------------------------------------------

  0 CONSTANT _LIBCT-ID
 32 CONSTANT _LIBCT-DOMAIN-REVISION
 40 CONSTANT _LIBCT-CONTENT-REVISION
 48 CONSTANT _LIBCT-KIND
 56 CONSTANT _LIBCT-MEDIA
 64 CONSTANT _LIBCT-DATA-A
 72 CONSTANT _LIBCT-DATA-U
 80 CONSTANT _LIBCT-DIGEST
112 CONSTANT _LIBCT-FLAGS
120 CONSTANT _LIBCT-RESERVED
128 CONSTANT LIB-CONTENT-SIZE

: LIBCT.ID                ( content -- id ) _LIBCT-ID + ;
: LIBCT.DOMAIN-REVISION   ( content -- a ) _LIBCT-DOMAIN-REVISION + ;
: LIBCT.CONTENT-REVISION  ( content -- a ) _LIBCT-CONTENT-REVISION + ;
: LIBCT.KIND              ( content -- a ) _LIBCT-KIND + ;
: LIBCT.MEDIA             ( content -- a ) _LIBCT-MEDIA + ;
: LIBCT.DATA-A            ( content -- a ) _LIBCT-DATA-A + ;
: LIBCT.DATA-U            ( content -- a ) _LIBCT-DATA-U + ;
: LIBCT.DIGEST            ( content -- digest ) _LIBCT-DIGEST + ;
: LIBCT.FLAGS             ( content -- a ) _LIBCT-FLAGS + ;
: LIBCT.RESERVED          ( content -- a ) _LIBCT-RESERVED + ;
: LIBCT-DATA$  ( content -- a u ) DUP LIBCT.DATA-A @ SWAP LIBCT.DATA-U @ ;

: LIB-CONTENT-INIT  ( content -- ) LIB-CONTENT-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Validation helpers
\ ---------------------------------------------------------------------

: _LIBM-ZERO?  ( address length -- flag )
    0 ?DO DUP I + C@ IF DROP 0 UNLOOP EXIT THEN LOOP DROP -1 ;

: _LIBM-REQUEST-HASH-FEED  ( entry -- )
    SHA3-256-BEGIN
    S" akashic.library.initial-request.facts" SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.METHOD 8 SHA3-256-ADD
    DUP LIBE.KIND 8 SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.INITIAL-CONTENT-REVISION
        8 SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.INITIAL-CONTENT-U 8 SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.INITIAL-MEDIA 8 SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.INITIAL-CONTENT-DIGEST
        LIB-DIGEST-SIZE SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.IMPORT-CONTRACT-DIGEST
        LIB-DIGEST-SIZE SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.SOURCE-OWNER-U 8 SHA3-256-ADD
    DUP LIBE.RECEIPT LIBR.SOURCE-OWNER
        QLOC-OWNER-MAX SHA3-256-ADD
    DUP LIBE.TITLE-U 8 SHA3-256-ADD
    DUP LIBE.TITLE LIB-TITLE-MAX SHA3-256-ADD
    DUP LIBE.TAG-N 8 SHA3-256-ADD
    DUP LIBE.LINEAGE-N 8 SHA3-256-ADD
    DUP LIBE.ORIGIN-N 8 SHA3-256-ADD
    DUP LIBE.METADATA-U 8 SHA3-256-ADD
    LIBE.METADATA-DIGEST LIB-DIGEST-SIZE SHA3-256-ADD
;

: _LIBM-REQUEST-HASH  ( entry destination -- )
    >R _LIBM-REQUEST-HASH-FEED R> SHA3-256-END ;

: _LIBM-REQUEST-SEAL-MATCHES?  ( entry -- flag )
    DUP _LIBM-REQUEST-HASH-FEED
    LIBE.RECEIPT LIBR.REQUEST-SEAL SHA3-256-END-COMPARE ;

: _LIBM-TEXT-SLOT?  ( address capacity length allow-empty? -- flag )
    >R
    DUP 0< IF DROP 2DROP R> DROP 0 EXIT THEN
    DUP 2 PICK > IF DROP 2DROP R> DROP 0 EXIT THEN
    DUP 0= R@ 0= AND IF DROP 2DROP R> DROP 0 EXIT THEN
    DUP IF
        2 PICK OVER UTF8-VALID? 0= IF
            DROP 2DROP R> DROP 0 EXIT
        THEN
    THEN
    TUCK - >R + R> _LIBM-ZERO?
    R> DROP ;

: _LIBM-KIND?  ( kind -- flag )
    DUP LIB-KIND-MANAGED-DOCUMENT = SWAP LIB-KIND-CAPTURE = OR ;

: _LIBM-LIFECYCLE?  ( lifecycle -- flag )
    DUP LIB-LIFECYCLE-ACTIVE =
    OVER LIB-LIFECYCLE-ARCHIVED = OR
    SWAP LIB-LIFECYCLE-TOMBSTONED = OR ;

: _LIBM-MEDIA?  ( media -- flag )
    DUP LIB-MEDIA-TEXT-PLAIN =
    OVER LIB-MEDIA-TEXT-MARKDOWN = OR
    SWAP LIB-MEDIA-TEXT-CSV = OR ;

: _LIBM-KIND-MEDIA?  ( kind media -- flag )
    OVER LIB-KIND-MANAGED-DOCUMENT = IF
        NIP DUP LIB-MEDIA-TEXT-PLAIN =
        SWAP LIB-MEDIA-TEXT-MARKDOWN = OR EXIT
    THEN
    SWAP LIB-KIND-CAPTURE = IF _LIBM-MEDIA? ELSE DROP 0 THEN ;

: _LIBM-TIME-REQUIRED?  ( clock value -- flag )
    OVER LIB-CLOCK-UNIX-MS = IF NIP 0>= EXIT THEN
    OVER LIB-CLOCK-MUTATION-SEQUENCE = IF NIP 0> EXIT THEN
    2DROP 0 ;

: _LIBM-TIME-NONE?  ( clock value -- flag )
    SWAP LIB-CLOCK-NONE = SWAP 0= AND ;

: _LIBM-MSEQ-AT-MOST?  ( clock value mutation-sequence -- flag )
    >R OVER LIB-CLOCK-MUTATION-SEQUENCE = IF
        NIP DUP 0> SWAP R@ <= AND R> DROP EXIT
    THEN
    2DROP R> DROP -1 ;

: _LIBM-MSEQ-EXACT?  ( clock value mutation-sequence -- flag )
    >R OVER LIB-CLOCK-MUTATION-SEQUENCE = IF
        NIP R> = EXIT
    THEN
    2DROP R> DROP -1 ;

: _LIBM-VFS-VALID?  ( locator -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-VFS-LOCATOR-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBV.PATH LIB-VFS-PATH-MAX 1+
        2 PICK LIBV.PATH-U @ 0 _LIBM-TEXT-SLOT? 0= IF DROP 0 EXIT THEN
    DUP LIBV.PATH-U @ LIB-VFS-PATH-MAX > IF DROP 0 EXIT THEN
    DUP LIBV.PATH C@ [CHAR] / <> IF DROP 0 EXIT THEN
    DUP LIBV.CONTENT-U @
        DUP 0< SWAP LIB-CONTENT-LENGTH-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP LIBV.DIGEST-KIND @ QLOC-DK-PROJECTION-CONTENT <> IF
        DROP 0 EXIT
    THEN
    DUP LIBV.FLAGS @ DUP 0<> SWAP LIB-VFS-F-TEXT <> AND IF DROP 0 EXIT THEN
    LIBV.CONTENT-DIGEST RID-PRESENT? ;

: _LIBM-SEMANTIC-EXACT?  ( qloc -- flag )
    DUP QLOC-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP QLOC-VALID? 0= IF DROP 0 EXIT THEN
    DUP QLOC.MODE @ QLOC-M-EXACT-DOMAIN =
    OVER QLOC.STATE-DIGEST RID-PRESENT? AND
    SWAP DROP ;

: _LIBM-ORIGIN-VALID?  ( origin -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-ORIGIN-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBO.KIND @
    DUP LIB-ORIGIN-NONE = IF
        DROP LIB-ORIGIN-SIZE _LIBM-ZERO? EXIT
    THEN
    DUP LIB-ORIGIN-SEMANTIC = IF
        DROP LIBO.SEMANTIC _LIBM-SEMANTIC-EXACT? EXIT
    THEN
    LIB-ORIGIN-VFS-SNAPSHOT = IF
        LIBO.VFS _LIBM-VFS-VALID? EXIT
    THEN
    DROP 0 ;

: _LIBM-RECEIPT-CREATED?  ( receipt -- flag )
    DUP LIBR.ORIGIN-REVISION @ 0= 0= IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-DIGEST-KIND @ QLOC-DK-NONE <> IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-STATE-DIGEST
        LIB-DIGEST-SIZE 2 * _LIBM-ZERO? 0= IF DROP 0 EXIT THEN
    DUP LIBR.SOURCE-OWNER-U @ 0<> IF DROP 0 EXIT THEN
    DUP LIBR.SOURCE-OWNER QLOC-OWNER-MAX _LIBM-ZERO? 0= IF DROP 0 EXIT THEN
    DUP LIBR.IMPORT-CONTRACT-DIGEST
        LIB-DIGEST-SIZE _LIBM-ZERO? 0= IF DROP 0 EXIT THEN
    DROP -1 ;

\ What the receipt of every import from a VFS file holds: no origin
\ revision, the digest of the file's bytes, the locator's digest, the
\ owner vfs and an import contract.  A text capture's receipt is no more.
: _LIBM-RECEIPT-VFS-FACTS?  ( receipt -- flag )
    DUP LIBR.ORIGIN-REVISION @ 0= 0= IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-DIGEST-KIND @
        QLOC-DK-PROJECTION-CONTENT <> IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-STATE-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.LOCATOR-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.SOURCE-OWNER QLOC-OWNER-MAX
        2 PICK LIBR.SOURCE-OWNER-U @ 0 _LIBM-TEXT-SLOT? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBR-SOURCE-OWNER$
        LIB-VFS-SOURCE-OWNER$ COMPARE IF DROP 0 EXIT THEN
    LIBR.IMPORT-CONTRACT-DIGEST RID-PRESENT? ;

\ A snapshot's content is the file's bytes, so its digest is the file's.
: _LIBM-RECEIPT-VFS?  ( receipt -- flag )
    DUP _LIBM-RECEIPT-VFS-FACTS? 0= IF DROP 0 EXIT THEN
    DUP LIBR.INITIAL-CONTENT-DIGEST
        OVER LIBR.ORIGIN-STATE-DIGEST SHA3-256-COMPARE
    NIP ;

: _LIBM-RECEIPT-SEMANTIC?  ( receipt -- flag )
    DUP LIBR.ORIGIN-REVISION @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-DIGEST-KIND @ DUP
        QLOC-DK-SEMANTIC-STATE =
    SWAP QLOC-DK-PROJECTION-CONTENT = OR 0= IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-STATE-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.LOCATOR-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.SOURCE-OWNER QLOC-OWNER-MAX
        2 PICK LIBR.SOURCE-OWNER-U @ 0 _LIBM-TEXT-SLOT? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBR.IMPORT-CONTRACT-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.ORIGIN-DIGEST-KIND @ QLOC-DK-PROJECTION-CONTENT = IF
        DUP LIBR.INITIAL-CONTENT-DIGEST
            OVER LIBR.ORIGIN-STATE-DIGEST SHA3-256-COMPARE 0= IF
            DROP 0 EXIT
        THEN
    THEN
    DROP -1 ;

: _LIBM-RECEIPT-VALID?  ( receipt -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-RECEIPT-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBR.OPERATION-KEY RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.INITIAL-CONTENT-REVISION @ 1 <> IF DROP 0 EXIT THEN
    DUP LIBR.INITIAL-CONTENT-U @ DUP 0<
        SWAP LIB-CONTENT-LENGTH-MAX > OR IF DROP 0 EXIT THEN
    DUP LIBR.INITIAL-MEDIA @ _LIBM-MEDIA? 0= IF DROP 0 EXIT THEN
    DUP LIBR.INITIAL-CONTENT-DIGEST RID-PRESENT? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBR.REQUEST-SEAL RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBR.FLAGS @ 0<> IF DROP 0 EXIT THEN
    DUP LIBR.METHOD @
    DUP LIB-IMPORT-CREATED = IF
        DROP _LIBM-RECEIPT-CREATED? EXIT
    THEN
    DUP LIB-IMPORT-VFS-SNAPSHOT = IF
        DROP _LIBM-RECEIPT-VFS? EXIT
    THEN
    DUP LIB-IMPORT-VFS-TEXT = IF
        DROP _LIBM-RECEIPT-VFS-FACTS? EXIT
    THEN
    LIB-IMPORT-SEMANTIC-SNAPSHOT = IF
        _LIBM-RECEIPT-SEMANTIC? EXIT
    THEN
    DROP 0 ;

: _LIBM-LINEAGE-VALUE?  ( lineage -- flag )
    DUP LIBLN.RELATION @ LIB-LINEAGE-RELATION-DERIVED-FROM =
    SWAP LIBLN.LOCATOR _LIBM-SEMANTIC-EXACT? AND ;

\ A run of LENGTH bytes at A that is UTF-8, of at least MINIMUM bytes.
: _LIBM-UTF8-RUN?  ( a length minimum -- flag )
    OVER > IF 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP -1 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    UTF8-VALID? ;

\ A delivery fact's payload: a positive revision and a present attempt;
\ the destination's name, 1 to LIB-TITLE-MAX bytes, then the receipt's
\ URI and content identifier, all UTF-8 and filling the payload exactly.
\ A delivery has a receipt URI; an uncertain one has no receipt at all.
: _LIBM-DELIVERY-PAYLOAD?  ( payload-a payload-u -- flag )
    DUP LIB-DELIVERY-HEADER-SIZE < IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    OVER LIBDF.REVISION @ 0> 0= IF 2DROP 0 EXIT THEN
    OVER LIBDF.ATTEMPT RID-PRESENT? 0= IF 2DROP 0 EXIT THEN
    OVER LIBDF.DESTINATION-U @ DUP 1 < SWAP LIB-TITLE-MAX > OR IF
        2DROP 0 EXIT
    THEN
    \ Each length lies within what is left, so their sum cannot wrap.
    LIB-DELIVERY-HEADER-SIZE - >R
    DUP LIBDF.DESTINATION-U @ R@ > IF DROP R> DROP 0 EXIT THEN
    R> OVER LIBDF.DESTINATION-U @ - >R
    DUP LIBDF.URI-U @ DUP 0< SWAP R@ > OR IF DROP R> DROP 0 EXIT THEN
    R> OVER LIBDF.URI-U @ - >R
    DUP LIBDF.CID-U @ R> <> IF DROP 0 EXIT THEN
    DUP LIBDF.OUTCOME @ CASE
        LIB-DELIVERY-DELIVERED OF DUP LIBDF.URI-U @ 0> ENDOF
        LIB-DELIVERY-UNCERTAIN OF
            DUP LIBDF.URI-U @ 0= OVER LIBDF.CID-U @ 0= AND
        ENDOF
        >R 0 R>
    ENDCASE
    0= IF DROP 0 EXIT THEN
    DUP LIBDF-DESTINATION$ 1 _LIBM-UTF8-RUN? 0= IF DROP 0 EXIT THEN
    DUP LIBDF-URI$ 0 _LIBM-UTF8-RUN? 0= IF DROP 0 EXIT THEN
    LIBDF-CID$ 0 _LIBM-UTF8-RUN? ;

: _LIBM-FACT-PAYLOAD?  ( payload-a payload-u kind -- flag )
    CASE
        LIB-METADATA-FACT-TAG OF
            DUP 1 < OVER LIB-TAG-TEXT-MAX > OR IF
                2DROP 0
            ELSE
                2DUP MSPAN-NONWRAPPING?
                IF UTF8-VALID? ELSE 2DROP 0 THEN
            THEN
        ENDOF
        LIB-METADATA-FACT-DESTINATION OF
            DUP LIB-TITLE-MAX > IF 2DROP 0 ELSE 1 _LIBM-UTF8-RUN? THEN
        ENDOF
        LIB-METADATA-FACT-DELIVERY OF _LIBM-DELIVERY-PAYLOAD? ENDOF
        LIB-METADATA-FACT-ORIGIN OF
            DUP LIB-ORIGIN-SIZE <> IF
                2DROP 0
            ELSE
                DROP _LIBM-ORIGIN-VALID?
            THEN
        ENDOF
        LIB-METADATA-FACT-LINEAGE OF
            DUP LIB-LINEAGE-SIZE <> IF
                2DROP 0
            ELSE
                DROP _LIBM-LINEAGE-VALUE?
            THEN
        ENDOF
        >R 2DROP 0 R>
    ENDCASE ;

: _LIBM-SUMMARY-CANONICAL?
  ( payload-a payload-u kind summary -- flag )
    >R
    DUP R@ _LIBMS.LAST-KIND @ < IF
        DROP 2DROP R> DROP 0 EXIT
    THEN
    DUP R@ _LIBMS.LAST-KIND @ > IF
        DROP 2DROP R> DROP -1 EXIT
    THEN
    DROP
    R@ _LIBMS.LAST-A @ R@ _LIBMS.LAST-U @
    3 PICK 3 PICK COMPARE 0<
    NIP NIP R> DROP ;

: _LIBM-SUMMARY-COUNT+?  ( count-a -- flag )
    DUP @ LIB-METADATA-LENGTH-MAX >= IF DROP 0 EXIT THEN
    1 SWAP +! -1 ;

: _LIBM-SUMMARY-NOTE
  ( payload-a payload-u kind summary -- status )
    >R
    2 PICK 2 PICK 2 PICK R@ _LIBM-SUMMARY-CANONICAL? 0= IF
        2DROP DROP R> DROP LIB-S-INVALID EXIT
    THEN
    2 PICK 2 PICK 2 PICK _LIBM-FACT-PAYLOAD? 0= IF
        2DROP DROP R> DROP LIB-S-INVALID EXIT
    THEN
    DUP LIB-METADATA-FACT-TAG = IF
        R@ LIBMS.TAG-N _LIBM-SUMMARY-COUNT+?
    ELSE
        DUP LIB-METADATA-FACT-ORIGIN = IF
            R@ LIBMS.ORIGIN-N DUP @ 0<> IF
                DROP 0
            ELSE
                _LIBM-SUMMARY-COUNT+?
            THEN
        ELSE
            DUP LIB-METADATA-FACT-LINEAGE = IF
                R@ LIBMS.LINEAGE-N _LIBM-SUMMARY-COUNT+?
            ELSE
                DUP LIB-METADATA-FACT-DESTINATION = IF
                    R@ _LIBMS-DESTINATION-N + DUP @ 0<> IF
                        DROP 0
                    ELSE
                        _LIBM-SUMMARY-COUNT+?
                    THEN
                ELSE
                    DUP LIB-METADATA-FACT-DELIVERY =
                THEN
            THEN
        THEN
    THEN
    0= IF 2DROP DROP R> DROP LIB-S-INVALID EXIT THEN
    DUP LIB-METADATA-FACT-ORIGIN = IF
        2 PICK R@ LIBMS.ORIGIN-A !
    THEN
    DUP R@ _LIBMS.LAST-KIND !
    2 PICK R@ _LIBMS.LAST-A !
    OVER R@ _LIBMS.LAST-U !
    2DROP DROP R> DROP LIB-S-OK ;

: _LIBM-FACT-STEP
  ( remaining-a remaining-u summary -- next-a next-u status )
    >R
    DUP LIB-METADATA-FACT-HEADER-SIZE < IF
        2DROP R> DROP 0 0 LIB-S-INVALID EXIT
    THEN
    OVER LIBMF.PAYLOAD-U @
    DUP 0< IF DROP 2DROP R> DROP 0 0 LIB-S-INVALID EXIT THEN
    DUP 2 PICK LIB-METADATA-FACT-HEADER-SIZE - > IF
        DROP 2DROP R> DROP 0 0 LIB-S-INVALID EXIT
    THEN
    2 PICK LIBMF.PAYLOAD
    OVER
    4 PICK LIBMF.KIND @
    R@ _LIBM-SUMMARY-NOTE
    DUP IF
        >R DROP 2DROP R> R> DROP 0 0 ROT EXIT
    THEN
    DROP
    LIB-METADATA-FACT-HEADER-SIZE + >R
    SWAP R@ + SWAP R> -
    R> DROP LIB-S-OK ;

: _LIBM-METADATA-SUMMARIZE
  ( facts-a facts-u summary -- status )
    >R
    R@ LIB-METADATA-SUMMARY-INIT
    DUP 0< OVER LIB-METADATA-LENGTH-MAX > OR IF
        2DROP R> DROP LIB-S-INVALID EXIT
    THEN
    OVER 0= OVER 0<> AND IF
        2DROP R> DROP LIB-S-INVALID EXIT
    THEN
    2DUP MSPAN-NONWRAPPING? 0= IF
        2DROP R> DROP LIB-S-INVALID EXIT
    THEN
    DUP R@ LIBMS.FACTS-U !
    2DUP R@ LIBMS.DIGEST SHA3-256-HASH
    BEGIN DUP WHILE
        R@ _LIBM-FACT-STEP
        DUP IF
            >R 2DROP R> R> DROP EXIT
        THEN
        DROP
    REPEAT
    2DROP R> DROP LIB-S-OK ;

\ The receipt's method is the one the locator names; a snapshot's content
\ is as long as the file, while a text capture's is the text's own.
: _LIBM-RECEIPT-MATCHES-VFS?  ( origin entry -- flag )
    >R
    DUP LIB-VFS-METHOD R@ LIBE.RECEIPT LIBR.METHOD @
        <> IF DROP R> DROP 0 EXIT THEN
    R@ LIBE.RECEIPT LIBR.ORIGIN-REVISION @ IF
        DROP R> DROP 0 EXIT
    THEN
    DUP LIBO.VFS LIBV.DIGEST-KIND @
        R@ LIBE.RECEIPT LIBR.ORIGIN-DIGEST-KIND @
        <> IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.VFS LIBV.FLAGS @ 0= IF
        DUP LIBO.VFS LIBV.CONTENT-U @
            R@ LIBE.RECEIPT LIBR.INITIAL-CONTENT-U @
            <> IF DROP R> DROP 0 EXIT THEN
    THEN
    DUP LIBO.VFS LIBV.CONTENT-DIGEST
        R@ LIBE.RECEIPT LIBR.ORIGIN-STATE-DIGEST
        SHA3-256-COMPARE 0= IF DROP R> DROP 0 EXIT THEN
    R@ LIBE.RECEIPT LIBR-SOURCE-OWNER$
        LIB-VFS-SOURCE-OWNER$ COMPARE 0=
    NIP R> DROP ;

: _LIBM-RECEIPT-MATCHES-SEMANTIC?  ( origin entry -- flag )
    >R
    R@ LIBE.RECEIPT LIBR.METHOD @
        LIB-IMPORT-SEMANTIC-SNAPSHOT <> IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.SEMANTIC QLOC.DOMAIN-REVISION @
        R@ LIBE.RECEIPT LIBR.ORIGIN-REVISION @
        <> IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.SEMANTIC QLOC.DIGEST-KIND @
        R@ LIBE.RECEIPT LIBR.ORIGIN-DIGEST-KIND @
        <> IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.SEMANTIC QLOC.STATE-DIGEST
        R@ LIBE.RECEIPT LIBR.ORIGIN-STATE-DIGEST
        SHA3-256-COMPARE 0= IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.SEMANTIC QLOC-OWNER$
        R@ LIBE.RECEIPT LIBR-SOURCE-OWNER$ COMPARE IF
        DROP R> DROP 0 EXIT
    THEN
    DUP LIBO.SEMANTIC QLOC-PROJECTION$
        R@ LIBE.RECEIPT LIBR.IMPORT-CONTRACT-DIGEST
        SHA3-256-HASH-COMPARE
    NIP R> DROP ;

: _LIBM-RECEIPT-MATCHES-ORIGIN?  ( origin entry -- flag )
    >R
    DUP LIB-ORIGIN-SIZE
        R@ LIBE.RECEIPT LIBR.LOCATOR-DIGEST
        SHA3-256-HASH-COMPARE 0= IF DROP R> DROP 0 EXIT THEN
    DUP LIBO.KIND @
    DUP LIB-ORIGIN-VFS-SNAPSHOT = IF
        DROP R> _LIBM-RECEIPT-MATCHES-VFS? EXIT
    THEN
    LIB-ORIGIN-SEMANTIC = IF
        R> _LIBM-RECEIPT-MATCHES-SEMANTIC? EXIT
    THEN
    DROP R> DROP 0 ;

: _LIBM-METADATA-SUMMARY-SHAPE?  ( summary -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-METADATA-SUMMARY-SIZE
        MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBMS.FACTS-U @ DUP 0<
        SWAP LIB-METADATA-LENGTH-MAX > OR IF DROP 0 EXIT THEN
    DUP LIBMS.TAG-N @ DUP 0<
        SWAP 2 PICK LIBMS.FACTS-U @
            LIB-METADATA-FACT-HEADER-SIZE / > OR IF DROP 0 EXIT THEN
    DUP LIBMS.LINEAGE-N @ DUP 0<
        SWAP 2 PICK LIBMS.FACTS-U @
            LIB-METADATA-FACT-HEADER-SIZE / > OR IF DROP 0 EXIT THEN
    DUP LIBMS.ORIGIN-N @ DUP 0< SWAP 1 > OR IF DROP 0 EXIT THEN
    LIBMS.DIGEST RID-PRESENT? ;

: _LIBM-METADATA-SUMMARY-MATCHES-ENTRY?  ( summary entry -- flag )
    >R
    DUP _LIBM-METADATA-SUMMARY-SHAPE? 0= IF DROP R> DROP 0 EXIT THEN
    DUP LIBMS.FACTS-U @ R@ LIBE.METADATA-U @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP LIBMS.TAG-N @ R@ LIBE.TAG-N @ <> IF DROP R> DROP 0 EXIT THEN
    DUP LIBMS.LINEAGE-N @ R@ LIBE.LINEAGE-N @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP LIBMS.ORIGIN-N @ R@ LIBE.ORIGIN-N @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP LIBMS.DIGEST R@ LIBE.METADATA-DIGEST
        SHA3-256-COMPARE 0= IF DROP R> DROP 0 EXIT THEN
    DUP LIBMS.ORIGIN-N @ 0= IF
        DROP
        R@ LIBE.RECEIPT LIBR.METHOD @ LIB-IMPORT-CREATED =
        R@ LIBE.KIND @ LIB-KIND-MANAGED-DOCUMENT = AND
        R> DROP EXIT
    THEN
    DUP LIBMS.ORIGIN-A @ DUP 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    SWAP DROP R> _LIBM-RECEIPT-MATCHES-ORIGIN? ;

: _LIBM-METADATA-SUMMARY-APPLY  ( summary entry -- status )
    >R
    DUP LIBMS.TAG-N @ R@ LIBE.TAG-N !
    DUP LIBMS.LINEAGE-N @ R@ LIBE.LINEAGE-N !
    DUP LIBMS.ORIGIN-N @ R@ LIBE.ORIGIN-N !
    DUP LIBMS.FACTS-U @ R@ LIBE.METADATA-U !
    DUP LIBMS.DIGEST R@ LIBE.METADATA-DIGEST
        LIB-DIGEST-SIZE MOVE
    DUP R@ _LIBM-METADATA-SUMMARY-MATCHES-ENTRY? IF
        DROP R> DROP LIB-S-OK EXIT
    THEN
    0 R@ LIBE.TAG-N !
    0 R@ LIBE.LINEAGE-N !
    0 R@ LIBE.ORIGIN-N !
    0 R@ LIBE.METADATA-U !
    R@ LIBE.METADATA-DIGEST LIB-DIGEST-SIZE 0 FILL
    DROP R> DROP LIB-S-INVALID ;

: _LIBM-ENTRY-TOMBSTONE?  ( entry -- flag )
    DUP LIBE.MEDIA @ LIB-MEDIA-NONE <> IF DROP 0 EXIT THEN
    DUP LIBE.CURRENT-CONTENT-REVISION @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.OLDEST-CONTENT-REVISION @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.CONTENT-U @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.CONTENT-DIGEST LIB-DIGEST-SIZE _LIBM-ZERO? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.CREATED-CLOCK @ OVER LIBE.CREATED-VALUE @
        _LIBM-TIME-NONE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.IMPORTED-CLOCK @ OVER LIBE.IMPORTED-VALUE @
        _LIBM-TIME-NONE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.MODIFIED-CLOCK @ OVER LIBE.MODIFIED-VALUE @
        _LIBM-TIME-NONE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.DELETED-CLOCK @ OVER LIBE.DELETED-VALUE @
        _LIBM-TIME-REQUIRED? 0= IF DROP 0 EXIT THEN
    DUP LIBE.DELETED-CLOCK @ OVER LIBE.DELETED-VALUE @
        2 PICK LIBE.MUTATION-SEQUENCE @ _LIBM-MSEQ-EXACT? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.TITLE-U @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.TITLE LIB-TITLE-MAX _LIBM-ZERO? 0= IF DROP 0 EXIT THEN
    DUP LIBE.TAG-N @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.LINEAGE-N @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.ORIGIN-N @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.METADATA-U @ 0<> IF DROP 0 EXIT THEN
    LIBE.METADATA-DIGEST LIB-DIGEST-SIZE _LIBM-ZERO? ;

: _LIBM-ENTRY-METADATA-SHAPE?  ( entry -- flag )
    DUP LIBE.METADATA-U @ DUP 0<
        SWAP LIB-METADATA-LENGTH-MAX > OR IF DROP 0 EXIT THEN
    DUP LIBE.TAG-N @ DUP 0<
        SWAP 2 PICK LIBE.METADATA-U @
            LIB-METADATA-FACT-HEADER-SIZE / > OR IF DROP 0 EXIT THEN
    DUP LIBE.LINEAGE-N @ DUP 0<
        SWAP 2 PICK LIBE.METADATA-U @
            LIB-METADATA-FACT-HEADER-SIZE / > OR IF DROP 0 EXIT THEN
    DUP LIBE.ORIGIN-N @ DUP 0< SWAP 1 > OR IF DROP 0 EXIT THEN
    \ The counts cover tags, lineage and origin; a stream may hold a
    \ destination and deliveries besides, which no count covers.
    DUP LIBE.METADATA-U @ 0= IF
        DUP LIBE.TAG-N @
        OVER LIBE.LINEAGE-N @ OR
        OVER LIBE.ORIGIN-N @ OR IF DROP 0 EXIT THEN
    THEN
    DUP LIBE.METADATA-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBE.RECEIPT LIBR.METHOD @ LIB-IMPORT-CREATED = IF
        DUP LIBE.KIND @ LIB-KIND-MANAGED-DOCUMENT =
        SWAP LIBE.ORIGIN-N @ 0= AND EXIT
    THEN
    DUP LIBE.KIND @ LIB-KIND-CAPTURE =
    SWAP LIBE.ORIGIN-N @ 1 = AND ;

\ The kept content revisions run from the entry's oldest kept revision to
\ its current one, and any oldest from the first up to the current one is
\ valid.  A capture has exactly one revision.
: _LIBM-ENTRY-REVISIONS?  ( entry -- flag )
    DUP LIBE.CURRENT-CONTENT-REVISION @ DUP 0> 0= IF
        2DROP 0 EXIT
    THEN
    OVER LIBE.DOMAIN-REVISION @ OVER < IF 2DROP 0 EXIT THEN
    OVER LIBE.KIND @ LIB-KIND-CAPTURE = IF
        DUP 1 <> IF 2DROP 0 EXIT THEN
        DROP LIBE.OLDEST-CONTENT-REVISION @ 1 = EXIT
    THEN
    SWAP LIBE.OLDEST-CONTENT-REVISION @
    DUP 0> 0= IF 2DROP 0 EXIT THEN
    >= ;

: _LIBM-ENTRY-LIVE?  ( entry -- flag )
    DUP LIBE.KIND @ OVER LIBE.MEDIA @
        _LIBM-KIND-MEDIA? 0= IF DROP 0 EXIT THEN
    DUP LIBE.MEDIA @
        OVER LIBE.RECEIPT LIBR.INITIAL-MEDIA @ <> IF DROP 0 EXIT THEN
    DUP _LIBM-ENTRY-REVISIONS? 0= IF DROP 0 EXIT THEN
    DUP LIBE.CONTENT-U @
        DUP 0< SWAP LIB-CONTENT-LENGTH-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP LIBE.CONTENT-DIGEST RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBE.CREATED-CLOCK @
        OVER LIBE.CREATED-VALUE @ _LIBM-TIME-REQUIRED? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.MODIFIED-CLOCK @
        OVER LIBE.MODIFIED-VALUE @ _LIBM-TIME-REQUIRED? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.CREATED-CLOCK @
        OVER LIBE.CREATED-VALUE @
        2 PICK LIBE.MUTATION-SEQUENCE @ _LIBM-MSEQ-AT-MOST? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.IMPORTED-CLOCK @
        OVER LIBE.IMPORTED-VALUE @
        2 PICK LIBE.MUTATION-SEQUENCE @ _LIBM-MSEQ-AT-MOST? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.MODIFIED-CLOCK @
        OVER LIBE.MODIFIED-VALUE @
        2 PICK LIBE.MUTATION-SEQUENCE @ _LIBM-MSEQ-EXACT? 0= IF
        DROP 0 EXIT
    THEN
    DUP LIBE.DELETED-CLOCK @
        OVER LIBE.DELETED-VALUE @ _LIBM-TIME-NONE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.TITLE LIB-TITLE-MAX
        2 PICK LIBE.TITLE-U @ 0 _LIBM-TEXT-SLOT? 0= IF DROP 0 EXIT THEN
    DUP _LIBM-ENTRY-METADATA-SHAPE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.KIND @
        OVER LIBE.RECEIPT LIBR.INITIAL-MEDIA @
        _LIBM-KIND-MEDIA? 0= IF DROP 0 EXIT THEN
    DUP LIBE.CURRENT-CONTENT-REVISION @ 1 = IF
        DUP LIBE.CONTENT-U @
            OVER LIBE.RECEIPT LIBR.INITIAL-CONTENT-U @
            <> IF DROP 0 EXIT THEN
        DUP LIBE.MEDIA @
            OVER LIBE.RECEIPT LIBR.INITIAL-MEDIA @
            <> IF DROP 0 EXIT THEN
        DUP LIBE.CONTENT-DIGEST
            OVER LIBE.RECEIPT LIBR.INITIAL-CONTENT-DIGEST
            SHA3-256-COMPARE 0= IF DROP 0 EXIT THEN
    THEN
    DUP LIBE.DOMAIN-REVISION @ 1 = IF
        DUP _LIBM-REQUEST-SEAL-MATCHES? 0= IF DROP 0 EXIT THEN
    THEN
    DUP LIBE.RECEIPT LIBR.METHOD @ LIB-IMPORT-CREATED = IF
        DUP LIBE.KIND @ LIB-KIND-CAPTURE = IF DROP 0 EXIT THEN
        DUP LIBE.IMPORTED-CLOCK @
            OVER LIBE.IMPORTED-VALUE @ _LIBM-TIME-NONE?
        NIP EXIT
    THEN
    DUP LIBE.IMPORTED-CLOCK @
        OVER LIBE.IMPORTED-VALUE @ _LIBM-TIME-REQUIRED? 0= IF
        DROP 0 EXIT
    THEN
    LIBE.ORIGIN-N @ 1 = ;

: _LIBM-ENTRY-VALID?  ( entry -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-ENTRY-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBE.ID RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBE.DOMAIN-REVISION @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBE.KIND @ _LIBM-KIND? 0= IF DROP 0 EXIT THEN
    DUP LIBE.LIFECYCLE @ _LIBM-LIFECYCLE? 0= IF DROP 0 EXIT THEN
    DUP LIBE.DOMAIN-REVISION @ 1 =
    OVER LIBE.LIFECYCLE @ LIB-LIFECYCLE-ACTIVE <> AND IF
        DROP 0 EXIT
    THEN
    DUP LIBE.MUTATION-SEQUENCE @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBE.FLAGS @ 0<> IF DROP 0 EXIT THEN
    DUP LIBE.RECEIPT _LIBM-RECEIPT-VALID? 0= IF DROP 0 EXIT THEN
    DUP LIBE.ID
        OVER LIBE.RECEIPT LIBR.OPERATION-KEY RID= IF DROP 0 EXIT THEN
    DUP LIBE.KIND @
        OVER LIBE.RECEIPT LIBR.INITIAL-MEDIA @
        _LIBM-KIND-MEDIA? 0= IF DROP 0 EXIT THEN
    DUP LIBE.LIFECYCLE @ LIB-LIFECYCLE-TOMBSTONED = IF
        _LIBM-ENTRY-TOMBSTONE?
    ELSE
        _LIBM-ENTRY-LIVE?
    THEN ;

: _LIBM-COLLECTION-VALID?  ( collection -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-COLLECTION-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBC.ID RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBC.OPERATION-KEY RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBC.ID OVER LIBC.OPERATION-KEY RID= IF DROP 0 EXIT THEN
    DUP LIBC.REQUEST-SEAL RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBC.REVISION @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBC.MUTATION-SEQUENCE @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBC.CREATED-SEQUENCE @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBC.MEMBER-N @ 0< IF DROP 0 EXIT THEN
    DUP LIBC.FLAGS @ 0<> IF DROP 0 EXIT THEN
    DUP LIBC.TITLE LIB-COLLECTION-TITLE-MAX
        2 PICK LIBC.TITLE-U @ 0 _LIBM-TEXT-SLOT? 0= IF DROP 0 EXIT THEN
    LIBC.CHANGES @ 0< 0= ;

: _LIBM-CONTENT-SHAPE?  ( content -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP LIB-CONTENT-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBCT.ID RID-PRESENT? 0= IF DROP 0 EXIT THEN
    DUP LIBCT.DOMAIN-REVISION @ 0> 0= IF DROP 0 EXIT THEN
    DUP LIBCT.CONTENT-REVISION @ DUP 0> 0= IF 2DROP 0 EXIT THEN
    OVER LIBCT.DOMAIN-REVISION @ OVER < IF 2DROP 0 EXIT THEN
    DROP
    DUP LIBCT.KIND @ OVER LIBCT.MEDIA @
        _LIBM-KIND-MEDIA? 0= IF DROP 0 EXIT THEN
    DUP LIBCT.KIND @ LIB-KIND-CAPTURE =
    OVER LIBCT.CONTENT-REVISION @ 1 <> AND IF DROP 0 EXIT THEN
    DUP LIBCT.DATA-U @
        DUP 0< SWAP LIB-CONTENT-LENGTH-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP LIBCT.DATA-U @ 0>
    OVER LIBCT.DATA-A @ 0= AND IF DROP 0 EXIT THEN
    DUP LIBCT-DATA$ MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP LIBCT.FLAGS @ 0<> IF DROP 0 EXIT THEN
    LIBCT.RESERVED 8 _LIBM-ZERO? ;

: _LIBM-CONTENT-VALID?  ( content -- flag )
    DUP _LIBM-CONTENT-SHAPE? 0= IF DROP 0 EXIT THEN
    DUP LIBCT-DATA$ 2DUP UTF8-VALID? 0= IF
        2DROP DROP 0 EXIT
    THEN
    2 PICK LIBCT.DIGEST SHA3-256-HASH-COMPARE
    NIP ;

: _LIBM-CONTENT-DIGEST!  ( content -- status )
    DUP _LIBM-CONTENT-SHAPE? 0= IF DROP LIB-S-INVALID EXIT THEN
    DUP LIBCT-DATA$ 2DUP UTF8-VALID? 0= IF
        2DROP DROP LIB-S-INVALID EXIT
    THEN
    2 PICK LIBCT.DIGEST SHA3-256-HASH
    DROP LIB-S-OK ;

: _LIBM-ENTRY-REQUEST-SEAL!  ( entry -- status )
    DUP 0= IF DROP LIB-S-INVALID EXIT THEN
    DUP LIB-ENTRY-SIZE MSPAN-NONWRAPPING? 0= IF DROP LIB-S-INVALID EXIT THEN
    DUP LIBE.DOMAIN-REVISION @ 1 <> IF DROP LIB-S-INVALID EXIT THEN
    DUP LIBE.LIFECYCLE @ LIB-LIFECYCLE-ACTIVE <> IF
        DROP LIB-S-INVALID EXIT
    THEN
    DUP DUP LIBE.RECEIPT LIBR.REQUEST-SEAL _LIBM-REQUEST-HASH
    DUP _LIBM-ENTRY-VALID? IF DROP LIB-S-OK EXIT THEN
    LIBE.RECEIPT LIBR.REQUEST-SEAL LIB-DIGEST-SIZE 0 FILL
    LIB-S-INVALID ;

: LIB-VFS-LOCATOR-VALID?  ( locator -- flag )
    _LIBM-VFS-VALID? ;
: LIB-ORIGIN-VALID?  ( origin -- flag )
    _LIBM-ORIGIN-VALID? ;
: LIB-RECEIPT-VALID?  ( receipt -- flag )
    _LIBM-RECEIPT-VALID? ;
: LIB-METADATA-SUMMARIZE
  ( facts-a facts-u summary -- status )
    _LIBM-METADATA-SUMMARIZE ;
\ Whether a delivery fact's payload is well formed (see _LIBDF-).
: LIB-DELIVERY-PAYLOAD?  ( payload-a payload-u -- flag )
    _LIBM-DELIVERY-PAYLOAD? ;
: LIB-METADATA-SUMMARY-APPLY
  ( summary entry -- status )
    _LIBM-METADATA-SUMMARY-APPLY ;
: LIB-METADATA-SUMMARY-MATCHES-ENTRY?
  ( summary entry -- flag )
    _LIBM-METADATA-SUMMARY-MATCHES-ENTRY? ;
: LIB-ENTRY-VALID?  ( entry -- flag )
    _LIBM-ENTRY-VALID? ;
: LIB-COLLECTION-VALID?  ( collection -- flag )
    _LIBM-COLLECTION-VALID? ;
: LIB-CONTENT-VALID?  ( content -- flag )
    _LIBM-CONTENT-VALID? ;
: LIB-CONTENT-DIGEST!  ( content -- status )
    _LIBM-CONTENT-DIGEST! ;
: LIB-ENTRY-REQUEST-SEAL!  ( initial-entry -- status )
    _LIBM-ENTRY-REQUEST-SEAL! ;

: LIB-COLLECTION-KEY=  ( a b -- flag )
    DUP LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    LIBC.OPERATION-KEY SWAP LIBC.OPERATION-KEY RID= ;

: LIB-COLLECTION-REQUEST=  ( a b -- flag )
    DUP LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    LIBC.REQUEST-SEAL SWAP LIBC.REQUEST-SEAL SHA3-256-COMPARE ;

: LIB-COLLECTION-RETRY=  ( a b -- flag )
    DUP LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-COLLECTION-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP LIBC.OPERATION-KEY SWAP LIBC.OPERATION-KEY RID= >R
    LIBC.REQUEST-SEAL SWAP LIBC.REQUEST-SEAL SHA3-256-COMPARE R> AND ;

: LIB-RECEIPT=  ( a b -- flag )
    DUP LIB-RECEIPT-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-RECEIPT-VALID? 0= IF 2DROP 0 EXIT THEN
    SWAP LIB-RECEIPT-SIZE ROT LIB-RECEIPT-SIZE COMPARE 0= ;

: LIB-RECEIPT-REQUEST=  ( a b -- flag )
    DUP LIB-RECEIPT-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER LIB-RECEIPT-VALID? 0= IF 2DROP 0 EXIT THEN
    LIBR.REQUEST-SEAL SWAP LIBR.REQUEST-SEAL SHA3-256-COMPARE ;

: LIB-RECEIPT-RETRY=  ( a b -- flag )
    LIB-RECEIPT= ;
