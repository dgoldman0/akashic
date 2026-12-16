\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Focused authenticated AT Protocol ingress and outbox-egress qualification.
\
\ One real author-feed owner fetches a deterministic PDS page through the
\ authenticated XRPC stack.  Its decoded first item's text is then posted
\ as the version of a document through Streams' Bluesky destination
\ (post-destination.f): the outbox of Streams' operational store, opened
\ by the feed sources on a RAM volume, admits each post's envelope, and the
\ destination carries the oldest queued post out over an exchange the
\ account service lends the authenticated session to.  A second post's
\ transport loses its response, so whether it arrived is not known; the
\ same version sent again goes out once more with the same bytes and is
\ delivered.  A third post's transport refuses before anything is sent.
\ A post with a mention waits while its handle is looked up through
\ com.atproto.identity.resolveHandle on a lent session, and is admitted
\ with the DID; its first attempt is lost and its retry sends the same
\ bytes, with no second lookup.  A handle that names no account, and a
\ lookup with no answer in time, fail their posts naming the handle, and
\ closing while a lookup is under way drops its post.  Sending a
\ delivered version again answers its attempt and sends nothing.  All
\ capacities and polling bounds below are fixture-only caller choices,
\ never production instance limits.

REQUIRE at-xrpc-auth-read-test.f

PROVIDED at-bidir-vertical

1024 CONSTANT _ATBV-RESPONSE-RESERVE
64 CONSTANT _ATBV-POLL-LIMIT
1700000200123 CONSTANT _ATBV-EPOCH-A

AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 4096 + CONSTANT _ATBV-CAPTURE-CAPACITY
2048 CONSTANT _ATBV-WIRE-RESPONSE-CAPACITY
2048 CONSTANT _ATBV-EXPECTED-CAPACITY

1 CONSTANT _ATBV-PEER-SCRIPTED
2 CONSTANT _ATBV-PEER-LOSS
3 CONSTANT _ATBV-PEER-NO-SEND
4 CONSTANT _ATBV-PEER-SILENT    \ takes the request and never answers

  0 CONSTANT _ATBVC-EPOCH
  8 CONSTANT _ATBVC-CALLS
 16 CONSTANT _ATBVC-SIZE

: ATBVC.EPOCH  ( clock-context -- field ) _ATBVC-EPOCH + ;
: ATBVC.CALLS  ( clock-context -- field ) _ATBVC-CALLS + ;

  0 CONSTANT _ATBVT-EXCHANGE
  8 CONSTANT _ATBVT-MODE
 16 CONSTANT _ATBVT-RESPONSE-A
 24 CONSTANT _ATBVT-RESPONSE-CAP
 32 CONSTANT _ATBVT-RESPONSE-U
 40 CONSTANT _ATBVT-RESPONSE-POS
 48 CONSTANT _ATBVT-RESPONSE-END
 56 CONSTANT _ATBVT-FIRST-RESPONSE-U
 64 CONSTANT _ATBVT-CAPTURE-A
 72 CONSTANT _ATBVT-CAPTURE-CAP
 80 CONSTANT _ATBVT-CAPTURE-U
 88 CONSTANT _ATBVT-REQUEST-START
 96 CONSTANT _ATBVT-REQUEST1-U
104 CONSTANT _ATBVT-REQUEST2-U
112 CONSTANT _ATBVT-OPEN-COUNT
120 CONSTANT _ATBVT-CLOSE-COUNT
128 CONSTANT _ATBVT-LOSS-RECV-COUNT
136 CONSTANT _ATBVT-IO-N
144 CONSTANT _ATBVT-SIZE

: ATBVT.EXCHANGE          ( context -- field ) _ATBVT-EXCHANGE + ;
: ATBVT.MODE              ( context -- field ) _ATBVT-MODE + ;
: ATBVT.RESPONSE-A        ( context -- field ) _ATBVT-RESPONSE-A + ;
: ATBVT.RESPONSE-CAP      ( context -- field ) _ATBVT-RESPONSE-CAP + ;
: ATBVT.RESPONSE-U        ( context -- field ) _ATBVT-RESPONSE-U + ;
: ATBVT.RESPONSE-POS      ( context -- field ) _ATBVT-RESPONSE-POS + ;
: ATBVT.RESPONSE-END      ( context -- field ) _ATBVT-RESPONSE-END + ;
: ATBVT.FIRST-RESPONSE-U  ( context -- field )
    _ATBVT-FIRST-RESPONSE-U + ;
: ATBVT.CAPTURE-A         ( context -- field ) _ATBVT-CAPTURE-A + ;
: ATBVT.CAPTURE-CAP       ( context -- field ) _ATBVT-CAPTURE-CAP + ;
: ATBVT.CAPTURE-U         ( context -- field ) _ATBVT-CAPTURE-U + ;
: ATBVT.REQUEST-START     ( context -- field ) _ATBVT-REQUEST-START + ;
: ATBVT.REQUEST1-U        ( context -- field ) _ATBVT-REQUEST1-U + ;
: ATBVT.REQUEST2-U        ( context -- field ) _ATBVT-REQUEST2-U + ;
: ATBVT.OPEN-COUNT        ( context -- field ) _ATBVT-OPEN-COUNT + ;
: ATBVT.CLOSE-COUNT       ( context -- field ) _ATBVT-CLOSE-COUNT + ;
: ATBVT.LOSS-RECV-COUNT   ( context -- field )
    _ATBVT-LOSS-RECV-COUNT + ;
: ATBVT.IO-N              ( context -- field ) _ATBVT-IO-N + ;

VARIABLE _atbv-document-a
VARIABLE _atbv-document-u
VARIABLE _atbv-load-fd
VARIABLE _atbv-load-depth

VARIABLE _atbv-feed-owner
8 CONSTANT _ATBV-PAGE-ITEMS
VARIABLE _atbv-feed-request
VARIABLE _atbv-feed-body
VARIABLE _atbv-feed-response
VARIABLE _atbv-feed-response-cap
VARIABLE _atbv-feed-capture
VARIABLE _atbv-feed-expected
VARIABLE _atbv-feed-expected-u
VARIABLE _atbv-feed-step
VARIABLE _atbv-feed-polls

\ Each post's peer: its scripted response, what it captured, and the
\ request bytes the post is expected to send.
VARIABLE _atbv-response-a
VARIABLE _atbv-response-b
VARIABLE _atbv-response-c
VARIABLE _atbv-capture-a
VARIABLE _atbv-capture-b
VARIABLE _atbv-capture-c
VARIABLE _atbv-expected-a
VARIABLE _atbv-expected-b
VARIABLE _atbv-expected-u-a
VARIABLE _atbv-expected-u-b
\ The lost post's first request, which its retry repeats.
VARIABLE _atbv-first-b
VARIABLE _atbv-first-b-u

VARIABLE _atbv-build-context
VARIABLE _atbv-build-status-a
VARIABLE _atbv-build-status-u
VARIABLE _atbv-build-nonce-a
VARIABLE _atbv-build-nonce-u
VARIABLE _atbv-build-body-a
VARIABLE _atbv-build-body-u
VARIABLE _atbv-expected-target
VARIABLE _atbv-expected-cap
VARIABLE _atbv-expected-u
VARIABLE _atbv-exp-text-a
VARIABLE _atbv-exp-text-u
VARIABLE _atbv-exp-tid-a
VARIABLE _atbv-exp-time-a
VARIABLE _atbv-request-a
VARIABLE _atbv-request-u
VARIABLE _atbv-check-expected-a
VARIABLE _atbv-check-expected-u
VARIABLE _atbv-scan-a
VARIABLE _atbv-scan-u

\ The destination and what it is composed with.
VARIABLE _atbv-vfs
VARIABLE _atbv-arena
VARIABLE _atbv-peer          \ the peer the next lent exchange takes
VARIABLE _atbv-lends
VARIABLE _atbv-returns
VARIABLE _atbv-heard
VARIABLE _atbv-heard-outcome
VARIABLE _atbv-heard-revision
VARIABLE _atbv-heard-uri-u
VARIABLE _atbv-heard-cid-u
VARIABLE _atbv-now
VARIABLE _atbv-ticks
VARIABLE _atbv-d
VARIABLE _atbv-env-u
VARIABLE _atbv-response-d
VARIABLE _atbv-response-e
VARIABLE _atbv-capture-d
VARIABLE _atbv-capture-e
VARIABLE _atbv-first-m
VARIABLE _atbv-first-m-u
VARIABLE _atbv-expected-l
VARIABLE _atbv-expected-l-u

RID-SIZE XBUF _atbv-feed-id
RID-SIZE XBUF _atbv-feed-endpoint
RID-SIZE XBUF _atbv-resource-a
RID-SIZE XBUF _atbv-resource-b
RID-SIZE XBUF _atbv-resource-c
RID-SIZE XBUF _atbv-resource-d
RID-SIZE XBUF _atbv-resource-e
RID-SIZE XBUF _atbv-resource-f
RID-SIZE XBUF _atbv-resource-g
RID-SIZE XBUF _atbv-key-m
RID-SIZE XBUF _atbv-key-u
RID-SIZE XBUF _atbv-key-s
RID-SIZE XBUF _atbv-key-c
RID-SIZE XBUF _atbv-key-x
RID-SIZE XBUF _atbv-attempt-m
RID-SIZE XBUF _atbv-digest
RID-SIZE XBUF _atbv-heard-digest
RID-SIZE XBUF _atbv-attempt-a
RID-SIZE XBUF _atbv-attempt-b
RID-SIZE XBUF _atbv-attempt-c
\ The envelope a post's attempt carries, read back from the outbox: room
\ for the fixture's posts, a text and a few mentions.
AT-TEXT-POST-ENVELOPE-HEADER BSKY-TEXT-RECORD-TEXT-MAX + 1024 +
    CONSTANT _ATBV-ENVELOPE-CAPACITY
_ATBV-ENVELOPE-CAPACITY XBUF _atbv-envelope
16 XBUF _atbv-tid-a
16 XBUF _atbv-tid-b
16 XBUF _atbv-tid-m
ATURI-LENGTH-MAX XBUF _atbv-heard-uri
AT-CID-TEXT-LENGTH XBUF _atbv-heard-cid
_ATBVC-SIZE XBUF _atbv-clock-context
_ATBVT-SIZE XBUF _atbv-feed-context
_ATBVT-SIZE XBUF _atbv-context-a
_ATBVT-SIZE XBUF _atbv-context-b
_ATBVT-SIZE XBUF _atbv-context-c
_ATBVT-SIZE XBUF _atbv-context-d     \ the lookups' peer
_ATBVT-SIZE XBUF _atbv-context-e     \ the post with a mention's peer

XIO-OP-SIZE XBUF _atbv-feed-op
VFS-OPS-SIZE XBUF _atbv-ops
VFS-BINDING-DESC-SIZE XBUF _atbv-binding
FEEDSRC-SIZE XBUF _atbv-feeds
ATAS-SIZE XBUF _atbv-account
SPDEST-SIZE XBUF _atbv-dest

CREATE _atbv-receipt 512 ALLOT
CREATE _atbv-needle 256 ALLOT
VARIABLE _atbv-receipt-u
CREATE _atbv-crlf 13 C, 10 C,
CREATE _atbv-crlfcrlf 13 C, 10 C, 13 C, 10 C,

: _atbv-text-a$  ( -- address length )
    S" Injected fixtures make network behavior reviewable." ;

: _atbv-text-b$  ( -- address length )
    S" Second graph remains independent." ;

: _atbv-no-effect-text$  ( -- address length )
    S" This request must not reach the wire." ;

: _atbv-time$  ( -- address length ) S" 2023-11-14T22:16:40Z" ;
: _atbv-cid$  ( -- address length )
    S" bafyreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ;
: _atbv-did$  ( -- address length ) S" did:plc:abcdefghijklmnopqrstuvwx" ;

: _ATBV-LOAD  ( -- )
    DEPTH _atbv-load-depth !
    NAMEBUF 24 0 FILL
    S" atbv-feed.json" NAMEBUF SWAP CMOVE
    FIND-BY-NAME DUP -1 = ABORT" AT bidirectional fixture missing"
    OPEN-BY-SLOT DUP 0= ABORT" AT bidirectional fixture open failed"
    DUP _atbv-load-fd !
    FSIZE DUP 0= ABORT" AT bidirectional fixture empty"
    DUP _atbv-document-u !
    ALLOCATE ABORT" AT bidirectional fixture allocation failed"
    DUP _atbv-document-a !
    _atbv-document-u @ _atbv-load-fd @ FREAD
    _atbv-document-u @ <>
        ABORT" AT bidirectional fixture read failed"
    _atbv-load-fd @ FCLOSE
    0 _atbv-load-fd !
    DEPTH _atbv-load-depth @ <>
        ABORT" AT bidirectional fixture stack" ;

\ ---------------------------------------------------------------------
\ Deterministic clock and owner-routed fake PDS transport
\ ---------------------------------------------------------------------

: _atbv-peer-reset  ( mode context -- )
    >R
    R@ ATBVT.MODE !
    R@ ATBVT.RESPONSE-A @ R@ ATBVT.RESPONSE-CAP @ 0 FILL
    R@ ATBVT.CAPTURE-A @ R@ ATBVT.CAPTURE-CAP @ 0 FILL
    0 R@ ATBVT.RESPONSE-U !
    0 R@ ATBVT.RESPONSE-POS !
    0 R@ ATBVT.RESPONSE-END !
    0 R@ ATBVT.FIRST-RESPONSE-U !
    0 R@ ATBVT.CAPTURE-U !
    0 R@ ATBVT.REQUEST-START !
    0 R@ ATBVT.REQUEST1-U !
    0 R@ ATBVT.REQUEST2-U !
    0 R@ ATBVT.OPEN-COUNT !
    0 R@ ATBVT.CLOSE-COUNT !
    0 R@ ATBVT.LOSS-RECV-COUNT !
    R> DROP ;

: _atbv-open  ( context -- io-status )
    DUP ATBVT.MODE @ _ATBV-PEER-NO-SEND = IF
        DROP NIO-S-FAILED EXIT
    THEN
    DUP ATBVT.CAPTURE-U @ OVER ATBVT.REQUEST-START !
    1 OVER ATBVT.OPEN-COUNT +!
    DUP ATBVT.OPEN-COUNT @ 1 =
    OVER ATBVT.FIRST-RESPONSE-U @ 0> AND IF
        DUP ATBVT.FIRST-RESPONSE-U @
    ELSE
        DUP ATBVT.RESPONSE-U @
    THEN
    SWAP ATBVT.RESPONSE-END !
    NIO-S-OK ;

: _atbv-send  ( buffer length context -- count io-status )
    >R
    DUP R@ ATBVT.CAPTURE-U @ +
    R@ ATBVT.CAPTURE-CAP @ U> IF
        2DROP R> DROP 0 NIO-S-FAILED EXIT
    THEN
    OVER
    R@ ATBVT.CAPTURE-A @ R@ ATBVT.CAPTURE-U @ +
    2 PICK MOVE
    DUP R@ ATBVT.CAPTURE-U +!
    NIP R> DROP NIO-S-OK ;

: _atbv-recv  ( buffer capacity context -- count io-status )
    >R
    R@ ATBVT.MODE @ _ATBV-PEER-SILENT = IF
        2DROP R> DROP 0 NIO-S-OK EXIT
    THEN
    R@ ATBVT.MODE @ _ATBV-PEER-LOSS = IF
        1 R@ ATBVT.LOSS-RECV-COUNT +!
        2DROP R> DROP 0 NIO-S-FAILED EXIT
    THEN
    R@ ATBVT.RESPONSE-END @ R@ ATBVT.RESPONSE-POS @ -
    DUP 0= IF
        DROP 2DROP R> DROP 0 NIO-S-EOF EXIT
    THEN
    MIN DUP R@ ATBVT.IO-N !
    R@ ATBVT.RESPONSE-A @ R@ ATBVT.RESPONSE-POS @ +
    2 PICK R@ ATBVT.IO-N @ MOVE
    R@ ATBVT.IO-N @ R@ ATBVT.RESPONSE-POS +!
    NIP R> DROP NIO-S-OK ;

: _atbv-port-poll  ( context -- ) DROP ;
: _atbv-port-cancel  ( context -- ) DROP ;

: _atbv-close  ( context -- io-status )
    DUP ATBVT.CAPTURE-U @ OVER ATBVT.REQUEST-START @ -
    OVER ATBVT.CLOSE-COUNT @ 0= IF
        OVER ATBVT.REQUEST1-U !
    ELSE
        OVER ATBVT.CLOSE-COUNT @ 1 = IF
            OVER ATBVT.REQUEST2-U !
        ELSE
            DROP 0 _atxr-assert
        THEN
    THEN
    1 OVER ATBVT.CLOSE-COUNT +!
    DROP NIO-S-OK ;

: _atbv-install-port  ( exchange context -- )
    2DUP ATBVT.EXCHANGE !
    OVER AT-XRPC-EXCHANGE-PORT DUP NIO-INIT
    1 PICK OVER NIO.CONTEXT !
    ['] _atbv-open OVER NIO.OPEN-START-XT !
    ['] _atbv-open OVER NIO.OPEN-POLL-XT !
    ['] _atbv-send OVER NIO.SEND-XT !
    ['] _atbv-recv OVER NIO.RECV-XT !
    ['] _atbv-port-poll OVER NIO.POLL-XT !
    ['] _atbv-port-cancel OVER NIO.CANCEL-XT !
    ['] _atbv-close OVER NIO.CLOSE-START-XT !
    ['] _atbv-close SWAP NIO.CLOSE-POLL-XT !
    2DROP ;


\ ---------------------------------------------------------------------
\ Bounded response, receipt, and expected-create builders
\ ---------------------------------------------------------------------

: _atbv-response+  ( address length -- )
    DUP _atbv-build-context @ ATBVT.RESPONSE-U @ +
    _atbv-build-context @ ATBVT.RESPONSE-CAP @ U> IF
        2DROP 0 _atxr-assert EXIT
    THEN
    DUP >R
    _atbv-build-context @ ATBVT.RESPONSE-A @
    _atbv-build-context @ ATBVT.RESPONSE-U @ + SWAP MOVE
    R> _atbv-build-context @ ATBVT.RESPONSE-U +! ;

: _atbv-response-crlf  ( -- ) _atbv-crlf 2 _atbv-response+ ;

: _atbv-append-http
  \ ( status-a status-u nonce-a nonce-u body-a body-u -- )
    _atbv-build-body-u ! _atbv-build-body-a !
    _atbv-build-nonce-u ! _atbv-build-nonce-a !
    _atbv-build-status-u ! _atbv-build-status-a !
    _atbv-build-status-a @ _atbv-build-status-u @ _atbv-response+
    _atbv-response-crlf
    S" Content-Type: application/json" _atbv-response+
    _atbv-response-crlf
    S" DPoP-Nonce: " _atbv-response+
    _atbv-build-nonce-a @ _atbv-build-nonce-u @ _atbv-response+
    _atbv-response-crlf
    S" Content-Length: " _atbv-response+
    _atbv-build-body-u @ NUM>STR _atbv-response+
    _atbv-response-crlf
    S" Connection: close" _atbv-response+
    _atbv-response-crlf _atbv-response-crlf
    _atbv-build-body-a @ _atbv-build-body-u @ _atbv-response+ ;

: _atbv-receipt+  ( address length -- )
    DUP _atbv-receipt-u @ + 512 U> IF
        2DROP 0 _atxr-assert EXIT
    THEN
    DUP >R
    _atbv-receipt _atbv-receipt-u @ + SWAP MOVE
    R> _atbv-receipt-u +! ;

: _atbv-receipt-c!  ( character -- )
    _atbv-receipt-u @ 512 U< 0= IF
        DROP 0 _atxr-assert EXIT
    THEN
    _atbv-receipt _atbv-receipt-u @ + C!
    1 _atbv-receipt-u +! ;

: _atbv-receipt-key  ( address length -- )
    34 _atbv-receipt-c! _atbv-receipt+
    34 _atbv-receipt-c! 58 _atbv-receipt-c! ;

: _atbv-receipt-string  ( address length -- )
    34 _atbv-receipt-c! _atbv-receipt+
    34 _atbv-receipt-c! ;

: _atbv-build-receipt  ( tid -- )
    _atbv-receipt 512 0 FILL
    0 _atbv-receipt-u !
    123 _atbv-receipt-c!
    S" uri" _atbv-receipt-key
    34 _atbv-receipt-c!
    S" at://" _atbv-receipt+ _atbv-did$ _atbv-receipt+
    S" /app.bsky.feed.post/" _atbv-receipt+ TID-LENGTH _atbv-receipt+
    34 _atbv-receipt-c!
    44 _atbv-receipt-c!
    S" cid" _atbv-receipt-key
    _atbv-cid$ _atbv-receipt-string
    44 _atbv-receipt-c!
    S" commit" _atbv-receipt-key
    123 _atbv-receipt-c!
    S" rev" _atbv-receipt-key
    S" x" _atbv-receipt-string
    125 _atbv-receipt-c!
    125 _atbv-receipt-c! ;

: _atbv-build-feed-responses  ( -- )
    _atbv-feed-context _atbv-build-context !
    _ATBV-PEER-SCRIPTED _atbv-feed-context _atbv-peer-reset
    _atbv-receipt 512 0 FILL
    0 _atbv-receipt-u !
    123 _atbv-receipt-c!
    S" error" _atbv-receipt-key
    S" use_dpop_nonce" _atbv-receipt-string
    125 _atbv-receipt-c!
    S" HTTP/1.1 400 Bad Request" S" pds-nonce-1"
    _atbv-receipt _atbv-receipt-u @ _atbv-append-http
    _atbv-feed-context ATBVT.RESPONSE-U @
        _atbv-feed-context ATBVT.FIRST-RESPONSE-U !
    S" HTTP/1.1 200 OK" S" pds-nonce-2"
    _atbv-document-a @ _atbv-document-u @ _atbv-append-http ;

\ A post's peer answers created, with a receipt naming record key TID.
: _atbv-build-post-response  ( tid context -- )
    DUP _atbv-build-context !
    _ATBV-PEER-SCRIPTED SWAP _atbv-peer-reset
    _atbv-build-receipt
    S" HTTP/1.1 200 OK" S" pds-post"
    _atbv-receipt _atbv-receipt-u @ _atbv-append-http ;

: _atbv-expected+  ( address length -- )
    DUP _atbv-expected-u @ + _atbv-expected-cap @ U> IF
        2DROP 0 _atxr-assert EXIT
    THEN
    DUP >R
    _atbv-expected-target @ _atbv-expected-u @ + SWAP MOVE
    R> _atbv-expected-u +! ;

: _atbv-expected-c!  ( character -- )
    _atbv-expected-u @ _atbv-expected-cap @ U< 0= IF
        DROP 0 _atxr-assert EXIT
    THEN
    _atbv-expected-target @ _atbv-expected-u @ + C!
    1 _atbv-expected-u +! ;

: _atbv-expected-key  ( address length -- )
    34 _atbv-expected-c! _atbv-expected+
    34 _atbv-expected-c! 58 _atbv-expected-c! ;

: _atbv-expected-string  ( address length -- )
    34 _atbv-expected-c! _atbv-expected+
    34 _atbv-expected-c! ;

: _atbv-build-expected-body  ( -- )
    _atbv-expected-target @ _atbv-expected-cap @ 0 FILL
    0 _atbv-expected-u !
    123 _atbv-expected-c!
    S" repo" _atbv-expected-key
    S" did:plc:abcdefghijklmnopqrstuvwx" _atbv-expected-string
    44 _atbv-expected-c!
    S" collection" _atbv-expected-key
    S" app.bsky.feed.post" _atbv-expected-string
    44 _atbv-expected-c!
    S" rkey" _atbv-expected-key
    _atbv-exp-tid-a @ TID-LENGTH _atbv-expected-string
    44 _atbv-expected-c!
    S" record" _atbv-expected-key
    123 _atbv-expected-c!
    S" $type" _atbv-expected-key
    S" app.bsky.feed.post" _atbv-expected-string
    44 _atbv-expected-c!
    S" text" _atbv-expected-key
    _atbv-exp-text-a @ _atbv-exp-text-u @ _atbv-expected-string
    44 _atbv-expected-c!
    S" createdAt" _atbv-expected-key
    _atbv-exp-time-a @ DT-RFC3339-UTC-S-LENGTH
        _atbv-expected-string
    125 _atbv-expected-c!
    125 _atbv-expected-c! ;

\ The request body a post of TEXT under record key TID sends.
: _atbv-build-expected  ( text-a text-u tid target -- u )
    _atbv-expected-target !
    _ATBV-EXPECTED-CAPACITY _atbv-expected-cap !
    _atbv-exp-tid-a !
    _atbv-exp-text-u ! _atbv-exp-text-a !
    _atbv-time$ DROP _atbv-exp-time-a !
    _atbv-build-expected-body
    _atbv-expected-u @ ;

: _atbv-build-feed-expected  ( -- )
    _atbv-feed-expected @ _atbv-expected-target !
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN _atbv-expected-cap !
    _atbv-expected-target @ _atbv-expected-cap @ 0 FILL
    0 _atbv-expected-u !
    S" GET /xrpc/app.bsky.feed.getAuthorFeed?actor=" _atbv-expected+
    S" did%3Aplc%3Aabcdefghijklmnopqrstuvwx" _atbv-expected+
    S" &limit=" _atbv-expected+
    _ATBV-PAGE-ITEMS NUM>STR _atbv-expected+
    S" &filter=posts_with_replies&includePins=false HTTP/1.1"
        _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Host: pds.example" _atbv-expected+ _atbv-crlf 2 _atbv-expected+
    S" Accept: application/json" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Authorization: DPoP access-vertical" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" DPoP: deterministic-dpop-proof" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" atproto-proxy: did:web:api.bsky.app#bsky_appview"
        _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Accept-Encoding: gzip" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" User-Agent: akashic-atproto/1" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Connection: close" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+ _atbv-crlf 2 _atbv-expected+
    _atbv-expected-u @ _atbv-feed-expected-u ! ;

\ ---------------------------------------------------------------------
\ Exact captured-request checks
\ ---------------------------------------------------------------------

: _atbv-http-body@
  \ ( request-a request-u -- body-a body-u found? )
    _atbv-scan-u ! _atbv-scan-a !
    BEGIN
        _atbv-scan-u @ 4 U< 0=
    WHILE
        _atbv-scan-a @ 4 _atbv-crlfcrlf 4 COMPARE 0= IF
            _atbv-scan-a @ 4 +
            _atbv-scan-u @ 4 - -1 EXIT
        THEN
        1 _atbv-scan-a +!
        -1 _atbv-scan-u +!
    REPEAT
    0 0 0 ;

: _atbv-request-contains?  ( needle-a needle-u -- flag )
    _atbv-request-a @ _atbv-request-u @ 2SWAP _atxr-contains? ;

: _atbv-check-create-request
  \ ( request-a request-u expected-a expected-u -- )
    _atbv-check-expected-u ! _atbv-check-expected-a !
    _atbv-request-u ! _atbv-request-a !
    S" POST /xrpc/com.atproto.repo.createRecord HTTP/1.1"
    _atbv-build-status-u ! _atbv-build-status-a !
    _atbv-request-u @ _atbv-build-status-u @ U< 0= _atxr-assert
    _atbv-request-a @ _atbv-build-status-u @
    _atbv-build-status-a @ _atbv-build-status-u @
        COMPARE 0= _atxr-assert
    S" Host: pds.example" _atbv-request-contains? _atxr-assert
    S" Content-Type: application/json"
        _atbv-request-contains? _atxr-assert
    S" Authorization: DPoP access-vertical"
        _atbv-request-contains? _atxr-assert
    S" DPoP: deterministic-dpop-proof"
        _atbv-request-contains? _atxr-assert
    _atbv-request-a @ _atbv-request-u @ _atbv-http-body@
    0= IF
        2DROP 0 _atxr-assert EXIT
    THEN
    DUP _atbv-check-expected-u @ = _atxr-assert
    _atbv-check-expected-a @ _atbv-check-expected-u @
        COMPARE 0= _atxr-assert ;

: _atbv-check-feed-wire  ( -- )
    _atbv-feed-context ATBVT.OPEN-COUNT @ 2 = _atxr-assert
    _atbv-feed-context ATBVT.CLOSE-COUNT @ 2 = _atxr-assert
    _atbv-feed-context ATBVT.REQUEST1-U @
        _atbv-feed-expected-u @ = _atxr-assert
    _atbv-feed-context ATBVT.REQUEST2-U @
        _atbv-feed-expected-u @ = _atxr-assert
    _atbv-feed-context ATBVT.CAPTURE-A @
    _atbv-feed-context ATBVT.REQUEST1-U @
    _atbv-feed-expected @ _atbv-feed-expected-u @
        COMPARE 0= _atxr-assert
    _atbv-feed-context ATBVT.CAPTURE-A @
    _atbv-feed-context ATBVT.REQUEST1-U @ +
    _atbv-feed-context ATBVT.REQUEST2-U @
    _atbv-feed-expected @ _atbv-feed-expected-u @
        COMPARE 0= _atxr-assert ;

: _atbv-check-post-wire  ( context expected-a expected-u -- )
    ROT >R
    R@ ATBVT.CAPTURE-U @ 0> _atxr-assert
    R@ ATBVT.CAPTURE-A @ R> ATBVT.CAPTURE-U @
    2SWAP _atbv-check-create-request ;

: _atbv-bind-exchange  ( exchange -- )
    >R
    _atxr-active-vault @
    _atoct-config
    _atopt-profile
    _atxr-active-session @
    R> AT-XRPC-EXCHANGE-BIND
    AT-XRPC-EXCHANGE-S-OK _atxr-status ;

: _atbv-init-context
  \ ( exchange response-a response-cap capture-a capture-cap context -- )
    >R
    R@ _ATBVT-SIZE 0 FILL
    R@ ATBVT.CAPTURE-CAP !
    R@ ATBVT.CAPTURE-A !
    R@ ATBVT.RESPONSE-CAP !
    R@ ATBVT.RESPONSE-A !
    R@ ATBVT.EXCHANGE !
    R> DROP ;

: _atbv-allocate-feed  ( -- )
    AT-AUTHOR-FEED-CONNECTOR-SIZE _atbv-feed-owner _atxr-allocate
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN
        _atbv-feed-request _atxr-allocate
    _atbv-document-u @ _atbv-feed-body _atxr-allocate
    _atbv-document-u @ _ATBV-RESPONSE-RESERVE +
        DUP _atbv-feed-response-cap !
        _atbv-feed-response _atxr-allocate
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 2 *
        _atbv-feed-capture _atxr-allocate
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN
        _atbv-feed-expected _atxr-allocate ;

: _atbv-init-feed-owner  ( -- )
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-SIZE 0 FILL
    _atbv-feed-request @
        AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 0 FILL
    _atbv-feed-body @ _atbv-document-u @ 0 FILL
    _atbv-feed-response @ _atbv-feed-response-cap @ 0 FILL
    _atbv-feed-capture @
        AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 2 * 0 FILL

    _atbv-feed-id _atbv-feed-endpoint 1
    _atbv-feed-request @ AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN
    _atbv-feed-body @ _atbv-document-u @
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-INIT
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    _atxr-active-vault @
    _atoct-config
    _atopt-profile
    _atxr-active-session @
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-BIND
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status

    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-EXCHANGE@
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    DUP
    _atbv-feed-response @ _atbv-feed-response-cap @
    _atbv-feed-capture @
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 2 *
    _atbv-feed-context _atbv-init-context
    _atbv-feed-context _atbv-install-port

    _ATXR-IAT
    S" did:plc:abcdefghijklmnopqrstuvwx"
    _ATBV-PAGE-ITEMS
    0 0
    AT-GET-AUTHOR-FEED-FILTER-POSTS-WITH-REPLIES
    0
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-PREPARE
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    _atbv-build-feed-responses
    _atbv-build-feed-expected
    _atbv-feed-op XIO-OP-INIT ;



\ ---------------------------------------------------------------------
\ The destination: Streams' store on a RAM volume, the account service,
\ the clock and the recorder
\ ---------------------------------------------------------------------

\ The fixture's volume reports more free bytes than any store asks.
: _atbv-statfs  ( buffer bytes vfs -- ior )
    2DROP
    DUP VFS-STATFS-SIZE 0 FILL
    1 OVER VSF.BSIZE !
    1 OVER VSF.FRSIZE !
    1073741824 OVER VSF.BLOCKS !
    1073741824 OVER VSF.BFREE !
    1073741824 OVER VSF.BAVAIL !
    VFS-NAME-MAX SWAP VSF.NAMEMAX !
    0 ;

: _atbv-setup-vfs  ( -- )
    VFS-RAM-OPS _atbv-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _atbv-binding VFS-BINDING-DESC-SIZE MOVE
    _atbv-ops _atbv-binding VB.OPS !
    ['] _atbv-statfs _atbv-ops VFS-OP-STATFS CELLS + !
    _atbv-binding VB.CAPS @ VFS-CAP-STATFS OR _atbv-binding VB.CAPS !
    16777216 A-XMEM ARENA-NEW
    DUP 0= _atxr-assert DROP _atbv-arena !
    _atbv-arena @ _atbv-binding 0 VFS-NEW
    0= _atxr-assert _atbv-vfs !
    _atbv-vfs @ 0<> _atxr-assert ;

\ The account service lends the authenticated session to the exchange a
\ post's block holds, over the peer the post is scripted for.
: _atbv-open-sheet  ( context -- ) DROP ;
: _atbv-lend  ( exchange context -- status )
    DROP 1 _atbv-lends +!
    DUP _atbv-bind-exchange
    _atbv-peer @ _atbv-install-port
    ATACCT-S-OK ;
: _atbv-return  ( exchange context -- status )
    DROP 1 _atbv-returns +!
    AT-XRPC-EXCHANGE-UNBIND AT-XRPC-EXCHANGE-S-OK _atxr-status
    ATACCT-S-OK ;
: _atbv-handle  ( context -- a u ) DROP S" alice.example.com" ;
: _atbv-did  ( context -- a u )
    DROP _atopt-profile AT-OAUTH-PROFILE-DID@
    AT-OAUTH-PROFILE-S-OK _atxr-status ;

: _atbv-clock  ( clock-context -- epoch-ms status )
    1 OVER ATBVC.CALLS +!
    ATBVC.EPOCH @ 0 ;

\ What the recorder heard of the last finished post.
: _atbv-record  ( owner context -- )
    DROP
    1 _atbv-heard +!
    DUP SPDEST-F-OUTCOME _atbv-heard-outcome !
    DUP SPDEST-F-REVISION _atbv-heard-revision !
    DUP SPDEST-F-URI$ DUP _atbv-heard-uri-u !
        _atbv-heard-uri SWAP MOVE
    DUP SPDEST-F-CID$ DUP _atbv-heard-cid-u !
        _atbv-heard-cid SWAP MOVE
    SPDEST-F-DIGEST _atbv-heard-digest RID-COPY ;

: _atbv-init-context-for  ( response capture context -- )
    >R >R >R
    0 R> @ _ATBV-WIRE-RESPONSE-CAPACITY
    R> @ _ATBV-CAPTURE-CAPACITY R> _atbv-init-context ;

: _atbv-allocate-posts  ( -- )
    _ATBV-WIRE-RESPONSE-CAPACITY _atbv-response-a _atxr-allocate
    _ATBV-WIRE-RESPONSE-CAPACITY _atbv-response-b _atxr-allocate
    _ATBV-WIRE-RESPONSE-CAPACITY _atbv-response-c _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-capture-a _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-capture-b _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-capture-c _atxr-allocate
    _ATBV-EXPECTED-CAPACITY _atbv-expected-a _atxr-allocate
    _ATBV-EXPECTED-CAPACITY _atbv-expected-b _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-first-b _atxr-allocate
    _ATBV-WIRE-RESPONSE-CAPACITY _atbv-response-d _atxr-allocate
    _ATBV-WIRE-RESPONSE-CAPACITY _atbv-response-e _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-capture-d _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-capture-e _atxr-allocate
    _ATBV-CAPTURE-CAPACITY _atbv-first-m _atxr-allocate
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN _atbv-expected-l _atxr-allocate
    _atbv-response-a _atbv-capture-a _atbv-context-a _atbv-init-context-for
    _atbv-response-b _atbv-capture-b _atbv-context-b _atbv-init-context-for
    _atbv-response-c _atbv-capture-c _atbv-context-c _atbv-init-context-for
    _atbv-response-d _atbv-capture-d _atbv-context-d _atbv-init-context-for
    _atbv-response-e _atbv-capture-e _atbv-context-e _atbv-init-context-for ;

: _atbv-init-ids  ( -- )
    _atbv-feed-id RID-SIZE 0x61 FILL
    _atbv-feed-endpoint RID-SIZE 0x62 FILL
    _atbv-resource-a RID-SIZE 0x71 FILL
    _atbv-resource-b RID-SIZE 0x72 FILL
    _atbv-resource-c RID-SIZE 0x73 FILL
    _atbv-resource-d RID-SIZE 0x74 FILL
    _atbv-resource-e RID-SIZE 0x75 FILL
    _atbv-resource-f RID-SIZE 0x76 FILL
    _atbv-resource-g RID-SIZE 0x77 FILL ;

\ ---------------------------------------------------------------------
\ Runtime stages
\ ---------------------------------------------------------------------

: _ATBV-SETUP  ( -- )
    _atbv-allocate-feed
    _atbv-allocate-posts
    _atbv-init-ids
    _atbv-init-feed-owner
    _ATBV-EPOCH-A _atbv-clock-context ATBVC.EPOCH !
    0 _atbv-clock-context ATBVC.CALLS !
    0 _atbv-lends ! 0 _atbv-returns ! 0 _atbv-heard !
    1000 _atbv-now !
    _atxr-stack ;

\ The destination, opened on the store's outbox.
: _atbv-open-dest  ( -- )
    _atbv-dest SPDEST-INIT
    _atbv-feeds FEEDSRC-STORE@ FEEDSRC-S-OK _atxr-status
    _atbv-account ['] _atbv-clock _atbv-clock-context ['] _atbv-record 0
        _atbv-dest SPDEST-OPEN SPDEST-S-OK _atxr-status
    _atbv-dest SPDEST-OPEN? _atxr-assert ;

\ Streams' store, opened as Streams opens it, and the destination on it.
: _ATBV-STORE  ( -- )
    _atbv-setup-vfs
    _atbv-feeds FEEDSRC-INIT
    S" /" _atbv-vfs @ 0 _atbv-feeds FEEDSRC-OPEN FEEDSRC-S-OK _atxr-status
    ['] _atbv-open-sheet 0 _atbv-account ATAS-INIT
    ['] _atbv-lend ['] _atbv-return ['] _atbv-handle ['] _atbv-did
        _atbv-account ATAS-LENDER!
    _atbv-open-dest
    _atxr-stack ;

: _atbv-drive-feed  ( -- )
    _atbv-feed-op _atbv-feed-owner @
    AT-AUTHOR-FEED-CONNECTOR-XIO-START
    XIO-STEP-PENDING = _atxr-assert
    0 _atbv-feed-polls !
    BEGIN
        _atbv-feed-op _atbv-feed-owner @
        AT-AUTHOR-FEED-CONNECTOR-XIO-POLL
        DUP _atbv-feed-step !
        XIO-STEP-PENDING =
    WHILE
        1 _atbv-feed-polls +!
        _atbv-feed-polls @ _ATBV-POLL-LIMIT U< 0= IF
            0 _atxr-assert EXIT
        THEN
    REPEAT
    _atbv-feed-step @ XIO-STEP-SUCCEEDED = _atxr-assert ;

: _atbv-check-feed  ( -- )
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-FEED@
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    DUP BFM.FEED.COUNT @ 2 = _atxr-assert
    0 SWAP BFM.FEED.ITEM
    DUP 0<> _atxr-assert
    BFM.ITEM.TEXT _atbv-text-a$ COMPARE 0= _atxr-assert
    _atbv-check-feed-wire ;


: _ATBV-INGRESS  ( -- )
    _atbv-drive-feed
    _atbv-check-feed
    _atxr-stack ;

\ ---------------------------------------------------------------------
\ Posts through the outbox
\ ---------------------------------------------------------------------

\ The first item's text, as the feed decoded it.
: _atbv-item$  ( -- a u )
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-FEED@
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    0 SWAP BFM.FEED.ITEM BFM.ITEM.TEXT ;

\ Post TEXT as the version REVISION of RESOURCE; its attempt into ID.
: _atbv-post  ( text-a text-u resource revision id -- status )
    >R >R >R
    2DUP _atbv-digest SHA3-256-HASH
    R> R> _atbv-digest _atbv-now @ _atbv-dest SPDEST-SEND
    _atbv-dest SPDEST-ATTEMPT R> RID-COPY ;

: _atbv-delivery  ( id -- d )
    _atbv-dest SPDEST-DELIVERY@ SPDEST-S-OK _atxr-status ;

: _atbv-env-sink  ( offset payload-a payload-u context -- status )
    DROP
    2 PICK OVER + _ATBV-ENVELOPE-CAPACITY U> IF
        2DROP DROP PERSIST-S-CORRUPT EXIT
    THEN
    2 PICK OVER + _atbv-env-u @ MAX _atbv-env-u !
    ROT _atbv-envelope + SWAP MOVE PERSIST-S-OK ;

\ The envelope attempt ID carries, from the outbox, at _atbv-envelope in
\ _atbv-env-u bytes; its record key into TID.
: _atbv-envelope@  ( id tid -- )
    >R 0 _atbv-env-u !
    ['] _atbv-env-sink 0 _atbv-feeds FEEDSRC-STORE@
    FEEDSRC-S-OK _atxr-status DROP STREAMS-SPOOL-PAYLOAD-STREAM
    STREAMS-SPOOL-S-OK _atxr-status
    _atbv-envelope _atbv-env-u @ AT-TEXT-POST-ENVELOPE-PARTS
    AT-TEXT-POST-CONNECTOR-S-OK _atxr-status
    2DROP 2DROP NIP R> TID-LENGTH MOVE ;

\ The mention list of the envelope _atbv-envelope@ read last.
: _atbv-envelope-dids  ( -- dids-a dids-u )
    _atbv-envelope _atbv-env-u @ AT-TEXT-POST-ENVELOPE-PARTS
    AT-TEXT-POST-CONNECTOR-S-OK _atxr-status
    2DROP 2SWAP 2DROP ;

\ One tick starts the oldest queued post.
: _atbv-start  ( -- )
    1 _atbv-now +!
    _atbv-now @ _atbv-dest SPDEST-TICK _atxr-assert
    _atbv-dest SPDEST-IDLE? 0= _atxr-assert ;

\ Tick the destination until the post under way is terminal.
: _atbv-drive  ( -- )
    0 _atbv-ticks !
    BEGIN
        1 _atbv-now +!
        _atbv-now @ _atbv-dest SPDEST-TICK DROP
        1 _atbv-ticks +!
        _atbv-dest SPDEST-IDLE?
        _atbv-ticks @ _ATBV-POLL-LIMIT U< 0= OR
    UNTIL
    _atbv-ticks @ _ATBV-POLL-LIMIT U< _atxr-assert ;

\ Three versions go into the outbox; nothing is sent yet.
: _ATBV-POST-ADMIT  ( -- )
    _atbv-item$ _atbv-text-a$ COMPARE 0= _atxr-assert
    _atbv-item$ _atbv-resource-a 1 _atbv-attempt-a _atbv-post
        SPDEST-S-OK _atxr-status
    _atbv-text-b$ _atbv-resource-b 2 _atbv-attempt-b _atbv-post
        SPDEST-S-OK _atxr-status
    _atbv-attempt-a _atbv-delivery SPDEST-D-QUEUED _atxr-status
    _atbv-attempt-b _atbv-delivery SPDEST-D-QUEUED _atxr-status
    _atbv-attempt-a _atbv-attempt-b RID= 0= _atxr-assert
    _atbv-lends @ 0= _atxr-assert
    \ The record keys each envelope fixed, and the bytes each will send.
    _atbv-attempt-a _atbv-tid-a _atbv-envelope@
    _atbv-attempt-b _atbv-tid-b _atbv-envelope@
    _atbv-tid-a TID-LENGTH TID-VALID? _atxr-assert
    _atbv-tid-a TID-LENGTH _atbv-tid-b TID-LENGTH COMPARE 0<> _atxr-assert
    _atbv-text-a$ _atbv-tid-a _atbv-expected-a @ _atbv-build-expected
        _atbv-expected-u-a !
    _atbv-text-b$ _atbv-tid-b _atbv-expected-b @ _atbv-build-expected
        _atbv-expected-u-b !
    _atbv-tid-a _atbv-context-a _atbv-build-post-response
    _ATBV-PEER-LOSS _atbv-context-b _atbv-peer-reset
    \ The ingress response may disappear: the outbox holds its own copy.
    _atbv-feed-op _atbv-feed-owner @
        AT-AUTHOR-FEED-CONNECTOR-XIO-WIPE
    _atbv-feed-body @ _atbv-document-u @ _atxr-zero? _atxr-assert
    _atbv-feed-request @ AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN
        _atxr-zero? _atxr-assert
    _atxr-stack ;

\ The oldest post goes out over the lent session and is delivered; the
\ outbox keeps its receipt and the recorder hears of it.
: _ATBV-POST-A-START  ( -- )
    _atbv-context-a _atbv-peer !
    _atbv-start
    _atbv-attempt-a _atbv-delivery SPDEST-D-SENDING _atxr-status
    _atbv-lends @ 1 = _atxr-assert
    _atxr-stack ;

: _ATBV-POST-A  ( -- )
    _atbv-drive
    _atbv-attempt-a _atbv-delivery SPDEST-D-DELIVERED _atxr-status
    _atbv-attempt-b _atbv-delivery SPDEST-D-QUEUED _atxr-status
    _atbv-lends @ 1 = _atxr-assert
    _atbv-returns @ 1 = _atxr-assert
    _atbv-heard @ 1 = _atxr-assert
    _atbv-heard-outcome @ SPDEST-D-DELIVERED = _atxr-assert
    _atbv-heard-revision @ 1 = _atxr-assert
    _atbv-text-a$ _atbv-digest SHA3-256-HASH
    _atbv-heard-digest _atbv-digest RID= _atxr-assert
    _atbv-heard-cid _atbv-heard-cid-u @ _atbv-cid$ COMPARE 0= _atxr-assert
    _atbv-heard-uri _atbv-heard-uri-u @ _atbv-tid-a TID-LENGTH
        _atxr-contains? _atxr-assert
    _atbv-context-a _atbv-expected-a @ _atbv-expected-u-a @
        _atbv-check-post-wire
    _atxr-stack ;

\ The next post's response is lost: whether it arrived is not known.
: _ATBV-POST-B-START  ( -- )
    _atbv-context-b _atbv-peer !
    _atbv-start
    _atxr-stack ;

: _ATBV-POST-B-LOST  ( -- )
    _atbv-drive
    _atbv-attempt-b _atbv-delivery SPDEST-D-UNCERTAIN _atxr-status
    _atbv-context-b ATBVT.LOSS-RECV-COUNT @ 1 = _atxr-assert
    _atbv-heard @ 2 = _atxr-assert
    _atbv-heard-outcome @ SPDEST-D-UNCERTAIN = _atxr-assert
    _atbv-heard-revision @ 2 = _atxr-assert
    _atbv-heard-uri-u @ 0= _atxr-assert
    _atbv-context-b _atbv-expected-b @ _atbv-expected-u-b @
        _atbv-check-post-wire
    \ Keep the request it sent.
    _atbv-context-b ATBVT.CAPTURE-A @ _atbv-first-b @
        _atbv-context-b ATBVT.CAPTURE-U @ DUP _atbv-first-b-u ! MOVE
    _atxr-stack ;

\ The same version sent again: the same attempt goes out once more, with
\ the same bytes, and is delivered.
: _ATBV-POST-B-RETRY  ( -- )
    _atbv-tid-b _atbv-context-b _atbv-build-post-response
    _atbv-text-b$ _atbv-resource-b 2 _atbv-envelope _atbv-post
        SPDEST-S-OK _atxr-status
    _atbv-envelope _atbv-attempt-b RID= _atxr-assert
    _atbv-attempt-b _atbv-delivery SPDEST-D-QUEUED _atxr-status
    _atbv-start
    _atxr-stack ;

: _ATBV-POST-B-RETRIED  ( -- )
    _atbv-drive
    _atbv-attempt-b _atbv-delivery SPDEST-D-DELIVERED _atxr-status
    _atbv-heard @ 3 = _atxr-assert
    _atbv-heard-outcome @ SPDEST-D-DELIVERED = _atxr-assert
    _atbv-context-b ATBVT.CAPTURE-U @ _atbv-first-b-u @ = _atxr-assert
    _atbv-context-b ATBVT.CAPTURE-A @ _atbv-first-b-u @
        _atbv-first-b @ _atbv-first-b-u @ COMPARE 0= _atxr-assert
    _atbv-lends @ 3 = _atxr-assert
    _atbv-returns @ 3 = _atxr-assert
    _atxr-stack ;

\ A post whose transport refuses before it sends fails with no effect,
\ and the recorder hears of its failed terminal outcome with no receipt
\ (so Streams' delivery change feed records the failure while Library's
\ delivery recorder filters for delivered/uncertain).
: _ATBV-NO-EFFECT  ( -- )
    _ATBV-PEER-NO-SEND _atbv-context-c _atbv-peer-reset
    _atbv-context-c _atbv-peer !
    _atbv-no-effect-text$ _atbv-resource-c 1 _atbv-attempt-c _atbv-post
        SPDEST-S-OK _atxr-status
    _atbv-start
    _atxr-stack ;

: _ATBV-NO-EFFECT-DONE  ( -- )
    _atbv-drive
    _atbv-attempt-c _atbv-delivery SPDEST-D-FAILED _atxr-status
    _atbv-heard @ 4 = _atxr-assert
    _atbv-heard-outcome @ SPDEST-D-FAILED = _atxr-assert
    _atbv-heard-uri-u @ 0= _atxr-assert
    _atbv-context-c ATBVT.CAPTURE-U @ 0= _atxr-assert
    _atxr-stack ;

\ ---------------------------------------------------------------------
\ Posts with mentions: each handle looked up before the outbox
\ ---------------------------------------------------------------------

: _atbv-did-b$  ( -- address length ) S" did:plc:bbbbbbbbbbbbbbbbbbbbbbbb" ;
\ A mention beside a link and a tag.
: _atbv-text-m$  ( -- address length )
    S" Thanks @bob.example.com for https://example.test/a #fixtures" ;
: _atbv-text-u$  ( -- address length ) S" Hello @nobody.example.com" ;
: _atbv-text-s$  ( -- address length ) S" Hello @carol.example.com" ;
: _atbv-text-c$  ( -- address length ) S" Hello @dave.example.com" ;

VARIABLE _atbv-lends-0

\ Post TEXT as the version REVISION of RESOURCE; the post's key into KEY.
: _atbv-post-key  ( text-a text-u resource revision key -- status )
    >R >R >R
    2DUP _atbv-digest SHA3-256-HASH
    R> R> _atbv-digest _atbv-now @ _atbv-dest SPDEST-SEND
    _atbv-dest SPDEST-KEY R> RID-COPY ;

\ How the post under KEY goes.
: _atbv-post@  ( key -- d )
    _atbv-dest SPDEST-POST@ SPDEST-S-OK _atxr-status ;

\ Tick the destination N times.
: _atbv-tick-n  ( n -- )
    BEGIN DUP WHILE
        1 _atbv-now +! _atbv-now @ _atbv-dest SPDEST-TICK DROP 1-
    REPEAT DROP ;

\ Tick the destination until the post under KEY is no longer looked up.
: _atbv-look  ( key -- d )
    0 _atbv-ticks !
    BEGIN
        1 _atbv-now +!
        _atbv-now @ _atbv-dest SPDEST-TICK DROP
        1 _atbv-ticks +!
        DUP _atbv-post@ DUP _atbv-d !
        SPDEST-D-LOOKING <>
        _atbv-ticks @ _ATBV-POLL-LIMIT U< 0= OR
    UNTIL
    DROP
    _atbv-ticks @ _ATBV-POLL-LIMIT U< _atxr-assert
    _atbv-d @ ;

\ The lookups' peer answers BODY with STATUS.
: _atbv-lookup-answer  ( status-a status-u body-a body-u -- )
    _atbv-context-d _atbv-build-context !
    _ATBV-PEER-SCRIPTED _atbv-context-d _atbv-peer-reset
    2>R S" pds-lookup" 2R> _atbv-append-http ;

\ The PDS's answers, in the receipt buffer: bob's DID, and the error for a
\ handle that names no account.
: _atbv-did-body  ( -- address length )
    _atbv-receipt 512 0 FILL 0 _atbv-receipt-u !
    123 _atbv-receipt-c!
    S" did" _atbv-receipt-key _atbv-did-b$ _atbv-receipt-string
    125 _atbv-receipt-c!
    _atbv-receipt _atbv-receipt-u @ ;

: _atbv-unknown-body  ( -- address length )
    _atbv-receipt 512 0 FILL 0 _atbv-receipt-u !
    123 _atbv-receipt-c!
    S" error" _atbv-receipt-key S" InvalidRequest" _atbv-receipt-string
    44 _atbv-receipt-c!
    S" message" _atbv-receipt-key
    S" Unable to resolve handle" _atbv-receipt-string
    125 _atbv-receipt-c!
    _atbv-receipt _atbv-receipt-u @ ;

\ The request the lookup of bob.example.com sends.
: _atbv-build-lookup-expected  ( -- )
    _atbv-expected-l @ _atbv-expected-target !
    AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN _atbv-expected-cap !
    _atbv-expected-target @ _atbv-expected-cap @ 0 FILL
    0 _atbv-expected-u !
    S" GET /xrpc/com.atproto.identity.resolveHandle?handle=bob.example.com"
        _atbv-expected+
    S"  HTTP/1.1" _atbv-expected+ _atbv-crlf 2 _atbv-expected+
    S" Host: pds.example" _atbv-expected+ _atbv-crlf 2 _atbv-expected+
    S" Accept: application/json" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Authorization: DPoP access-vertical" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" DPoP: deterministic-dpop-proof" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Accept-Encoding: gzip" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" User-Agent: akashic-atproto/1" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+
    S" Connection: close" _atbv-expected+
    _atbv-crlf 2 _atbv-expected+ _atbv-crlf 2 _atbv-expected+
    _atbv-expected-u @ _atbv-expected-l-u ! ;

\ What a record must hold, built in the needle buffer.
: _atbv-needle-begin  ( -- )
    _atbv-needle _atbv-expected-target ! 256 _atbv-expected-cap !
    _atbv-needle 256 0 FILL 0 _atbv-expected-u ! ;
: _atbv-needle$  ( -- address length ) _atbv-needle _atbv-expected-u @ ;

\ The facet of the mention of bob, at bytes 7 to 23, naming his DID.
: _atbv-mention-needle  ( -- address length )
    _atbv-needle-begin
    123 _atbv-expected-c! S" index" _atbv-expected-key 123 _atbv-expected-c!
    S" byteStart" _atbv-expected-key S" 7" _atbv-expected+
    44 _atbv-expected-c!
    S" byteEnd" _atbv-expected-key S" 23" _atbv-expected+
    125 _atbv-expected-c! 44 _atbv-expected-c!
    S" features" _atbv-expected-key 91 _atbv-expected-c! 123 _atbv-expected-c!
    S" $type" _atbv-expected-key
    S" app.bsky.richtext.facet#mention" _atbv-expected-string
    44 _atbv-expected-c! S" did" _atbv-expected-key
    _atbv-did-b$ _atbv-expected-string
    125 _atbv-expected-c! 93 _atbv-expected-c! 125 _atbv-expected-c!
    _atbv-needle$ ;

: _atbv-link-needle  ( -- address length )
    _atbv-needle-begin
    S" $type" _atbv-expected-key
    S" app.bsky.richtext.facet#link" _atbv-expected-string
    44 _atbv-expected-c! S" uri" _atbv-expected-key
    S" https://example.test/a" _atbv-expected-string
    _atbv-needle$ ;

: _atbv-tag-needle  ( -- address length )
    _atbv-needle-begin
    S" $type" _atbv-expected-key
    S" app.bsky.richtext.facet#tag" _atbv-expected-string
    44 _atbv-expected-c! S" tag" _atbv-expected-key
    S" fixtures" _atbv-expected-string
    _atbv-needle$ ;

\ A post with a mention waits while its handle is looked up, on a session
\ the account lends, at the PDS that session names, and nothing is sent;
\ once the lookup answers, the outbox admits its envelope, with the DID.
: _ATBV-MENTION  ( -- )
    _atbv-lends @ _atbv-lends-0 !
    S" HTTP/1.1 200 OK" _atbv-did-body _atbv-lookup-answer
    _atbv-context-d _atbv-peer !
    _atbv-text-m$ _atbv-resource-d 1 _atbv-key-m _atbv-post-key
        SPDEST-S-OK _atxr-status
    _atbv-key-m _atbv-post@ SPDEST-D-LOOKING _atxr-status
    _atbv-lends @ _atbv-lends-0 @ = _atxr-assert
    _atbv-key-m _atbv-look SPDEST-D-QUEUED _atxr-status
    \ One lookup, over a session lent and given back.
    _atbv-lends @ _atbv-lends-0 @ 1+ = _atxr-assert
    _atbv-lends @ _atbv-returns @ = _atxr-assert
    _atbv-context-d ATBVT.CLOSE-COUNT @ 1 = _atxr-assert
    _atbv-build-lookup-expected
    _atbv-context-d ATBVT.REQUEST1-U @ _atbv-expected-l-u @ = _atxr-assert
    _atbv-context-d ATBVT.CAPTURE-A @ _atbv-context-d ATBVT.REQUEST1-U @
        _atbv-expected-l @ _atbv-expected-l-u @ COMPARE 0= _atxr-assert
    \ The envelope names the DID, two little-endian bytes of its length
    \ first.
    _atbv-dest SPDEST-FOUND _atbv-attempt-m RID-COPY
    _atbv-attempt-m _atbv-tid-m _atbv-envelope@
    _atbv-tid-m TID-LENGTH TID-VALID? _atxr-assert
    _atbv-envelope-dids
    DUP _atbv-did-b$ NIP 2 + = _atxr-assert
    OVER C@ _atbv-did-b$ NIP = _atxr-assert
    OVER 1+ C@ 0= _atxr-assert
    DROP 2 + _atbv-did-b$ NIP _atbv-did-b$ COMPARE 0= _atxr-assert
    _atbv-dest SPDEST-IDLE? _atxr-assert
    _atxr-stack ;

\ Its first attempt goes out and loses its response.
: _ATBV-MENTION-START  ( -- )
    _ATBV-PEER-LOSS _atbv-context-e _atbv-peer-reset
    _atbv-context-e _atbv-peer !
    _atbv-start
    _atbv-key-m _atbv-post@ SPDEST-D-SENDING _atxr-status
    _atxr-stack ;

\ Whether it arrived is not known.  The record it sent has the mention's
\ facet, naming the DID, beside the link's and the tag's.
: _ATBV-MENTION-LOST  ( -- )
    _atbv-drive
    _atbv-key-m _atbv-post@ SPDEST-D-UNCERTAIN _atxr-status
    _atbv-context-e ATBVT.LOSS-RECV-COUNT @ 1 = _atxr-assert
    _atbv-context-e ATBVT.CAPTURE-A @ _atbv-request-a !
    _atbv-context-e ATBVT.CAPTURE-U @ _atbv-request-u !
    S" POST /xrpc/com.atproto.repo.createRecord HTTP/1.1"
        _atbv-request-contains? _atxr-assert
    _atbv-text-m$ _atbv-request-contains? _atxr-assert
    _atbv-tid-m TID-LENGTH _atbv-request-contains? _atxr-assert
    _atbv-mention-needle _atbv-request-contains? _atxr-assert
    _atbv-link-needle _atbv-request-contains? _atxr-assert
    _atbv-tag-needle _atbv-request-contains? _atxr-assert
    _atbv-context-e ATBVT.CAPTURE-A @ _atbv-first-m @
        _atbv-context-e ATBVT.CAPTURE-U @ DUP _atbv-first-m-u ! MOVE
    _atxr-stack ;

\ The same version sent again goes out once more, its DIDs from the
\ outbox, with no second lookup.
: _ATBV-MENTION-RETRY  ( -- )
    _atbv-tid-m _atbv-context-e _atbv-build-post-response
    _atbv-text-m$ _atbv-resource-d 1 _atbv-key-x _atbv-post-key
        SPDEST-S-OK _atxr-status
    _atbv-key-x _atbv-key-m RID= _atxr-assert
    _atbv-key-m _atbv-post@ SPDEST-D-QUEUED _atxr-status
    _atbv-dest SPDEST-FOUND _atbv-attempt-m RID= _atxr-assert
    _atbv-start
    _atxr-stack ;

: _ATBV-MENTION-RETRIED  ( -- )
    _atbv-drive
    _atbv-key-m _atbv-post@ SPDEST-D-DELIVERED _atxr-status
    _atbv-heard-outcome @ SPDEST-D-DELIVERED = _atxr-assert
    _atbv-context-e ATBVT.CAPTURE-U @ _atbv-first-m-u @ = _atxr-assert
    _atbv-context-e ATBVT.CAPTURE-A @ _atbv-first-m-u @
        _atbv-first-m @ _atbv-first-m-u @ COMPARE 0= _atxr-assert
    _atbv-context-d ATBVT.OPEN-COUNT @ 1 = _atxr-assert
    _atbv-lends @ _atbv-returns @ = _atxr-assert
    _atxr-stack ;

\ A handle the PDS says names no account fails its post before the outbox,
\ naming the handle; nothing is admitted, nothing posted.
: _ATBV-MENTION-UNKNOWN  ( -- )
    S" HTTP/1.1 400 Bad Request" _atbv-unknown-body _atbv-lookup-answer
    _atbv-context-d _atbv-peer !
    _atbv-text-u$ _atbv-resource-e 1 _atbv-key-u _atbv-post-key
        SPDEST-S-OK _atxr-status
    _atbv-key-u _atbv-look SPDEST-D-FAILED _atxr-status
    _atbv-dest SPDEST-WHY SPDEST-WHY-UNKNOWN = _atxr-assert
    _atbv-dest SPDEST-UNRESOLVED$ S" @nobody.example.com" COMPARE 0= _atxr-assert
    _atbv-context-d ATBVT.CAPTURE-A @ _atbv-context-d ATBVT.CAPTURE-U @
        S" handle=nobody.example.com HTTP" _atxr-contains? _atxr-assert
    _atbv-lends @ _atbv-returns @ = _atxr-assert
    _atbv-dest SPDEST-IDLE? _atxr-assert
    _atxr-stack ;

\ A lookup with no answer in the time a post's exchange has is cancelled,
\ its session given back, and its post fails naming the handle.
: _ATBV-MENTION-SILENT  ( -- )
    _ATBV-PEER-SILENT _atbv-context-d _atbv-peer-reset
    _atbv-context-d _atbv-peer !
    _atbv-text-s$ _atbv-resource-f 1 _atbv-key-s _atbv-post-key
        SPDEST-S-OK _atxr-status
    4 _atbv-tick-n
    _atbv-key-s _atbv-post@ SPDEST-D-LOOKING _atxr-status
    _atbv-context-d ATBVT.CAPTURE-U @ 0> _atxr-assert
    _atbv-lends @ _atbv-returns @ 1+ = _atxr-assert
    _atbv-now @ _SPD-OPERATION-MS + _atbv-now !
    _atbv-key-s _atbv-look SPDEST-D-FAILED _atxr-status
    _atbv-dest SPDEST-WHY SPDEST-WHY-NO-ANSWER = _atxr-assert
    _atbv-dest SPDEST-UNRESOLVED$ S" @carol.example.com" COMPARE 0= _atxr-assert
    _atbv-lends @ _atbv-returns @ = _atxr-assert
    _atxr-stack ;

\ Streams closing while a lookup is under way: the lookup is cancelled,
\ its session given back, and its post dropped.  Opened again, the
\ destination holds none of the posts that never reached the outbox, and
\ the outbox still holds the one it delivered.
: _ATBV-MENTION-CLOSE  ( -- )
    _ATBV-PEER-SILENT _atbv-context-d _atbv-peer-reset
    _atbv-context-d _atbv-peer !
    _atbv-text-c$ _atbv-resource-g 1 _atbv-key-c _atbv-post-key
        SPDEST-S-OK _atxr-status
    2 _atbv-tick-n
    _atbv-key-c _atbv-post@ SPDEST-D-LOOKING _atxr-status
    _atbv-lends @ _atbv-returns @ 1+ = _atxr-assert
    _atbv-now @ _atbv-dest SPDEST-CLOSE SPDEST-S-OK _atxr-status
    _atbv-lends @ _atbv-returns @ = _atxr-assert
    _atbv-open-dest
    _atbv-key-c _atbv-dest SPDEST-POST@ SPDEST-S-NOT-FOUND _atxr-status DROP
    _atbv-key-u _atbv-dest SPDEST-POST@ SPDEST-S-NOT-FOUND _atxr-status DROP
    _atbv-key-s _atbv-dest SPDEST-POST@ SPDEST-S-NOT-FOUND _atxr-status DROP
    _atbv-key-m _atbv-post@ SPDEST-D-DELIVERED _atxr-status
    _atxr-stack ;

\ A delivered version sent again answers its attempt and sends nothing.
: _ATBV-REPLAY  ( -- )
    _atbv-lends @
    _atbv-text-a$ _atbv-resource-a 1 _atbv-envelope _atbv-post
        SPDEST-S-OK _atxr-status
    _atbv-envelope _atbv-attempt-a RID= _atxr-assert
    _atbv-attempt-a _atbv-delivery SPDEST-D-DELIVERED _atxr-status
    _atbv-now @ _atbv-dest SPDEST-TICK 0= _atxr-assert
    _atbv-lends @ = _atxr-assert
    \ The recorder hears of a finished post again on asking.
    _atbv-attempt-a _atbv-dest SPDEST-RECORD SPDEST-S-OK _atxr-status
    _atbv-heard @ 7 = _atxr-assert
    _atbv-heard-outcome @ SPDEST-D-DELIVERED = _atxr-assert
    \ A text that is not the version's is refused.
    _atbv-text-a$ _atbv-resource-a 3 _atbv-digest _atbv-now @ _atbv-dest
        SPDEST-SEND SPDEST-S-OK _atxr-status
    _atbv-text-b$ _atbv-resource-a 4 _atbv-digest _atbv-now @ _atbv-dest
        SPDEST-SEND SPDEST-S-VERSION _atxr-status
    _atxr-stack ;

: _ATBV-RELEASE  ( -- )
    _atbv-now @ _atbv-dest SPDEST-CLOSE SPDEST-S-OK _atxr-status
    _atbv-feeds FEEDSRC-CLOSE FEEDSRC-S-OK _atxr-status
    _atbv-vfs @ VFS-DESTROY
    _atxr-stack ;

\ ---------------------------------------------------------------------
\ Teardown
\ ---------------------------------------------------------------------

: _atbv-release-feed  ( -- )
    _atbv-feed-owner @ AT-AUTHOR-FEED-CONNECTOR-UNBIND
    AT-AUTHOR-FEED-CONNECTOR-S-OK _atxr-status
    _atbv-feed-owner @ ?DUP IF
        AT-AUTHOR-FEED-CONNECTOR-SIZE 0 FILL
    THEN
    _atbv-feed-request @ ?DUP IF
        AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 0 FILL
    THEN
    _atbv-feed-body @ ?DUP IF _atbv-document-u @ 0 FILL THEN
    _atbv-feed-response @ ?DUP IF _atbv-feed-response-cap @ 0 FILL THEN
    _atbv-feed-capture @ ?DUP IF
        AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 2 * 0 FILL
    THEN
    _atbv-feed-expected @ ?DUP IF
        AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 0 FILL
    THEN
    _atbv-feed-expected _atxr-free
    _atbv-feed-capture _atxr-free
    _atbv-feed-response _atxr-free
    _atbv-feed-body _atxr-free
    _atbv-feed-request _atxr-free
    _atbv-feed-owner _atxr-free ;

: _atbv-release-posts  ( -- )
    _atbv-response-a @ ?DUP IF _ATBV-WIRE-RESPONSE-CAPACITY 0 FILL THEN
    _atbv-response-b @ ?DUP IF _ATBV-WIRE-RESPONSE-CAPACITY 0 FILL THEN
    _atbv-response-c @ ?DUP IF _ATBV-WIRE-RESPONSE-CAPACITY 0 FILL THEN
    _atbv-capture-a @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-capture-b @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-capture-c @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-first-b @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-response-d @ ?DUP IF _ATBV-WIRE-RESPONSE-CAPACITY 0 FILL THEN
    _atbv-response-e @ ?DUP IF _ATBV-WIRE-RESPONSE-CAPACITY 0 FILL THEN
    _atbv-capture-d @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-capture-e @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-first-m @ ?DUP IF _ATBV-CAPTURE-CAPACITY 0 FILL THEN
    _atbv-expected-l @ ?DUP IF AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 0 FILL THEN
    _atbv-expected-l _atxr-free
    _atbv-first-m _atxr-free
    _atbv-capture-e _atxr-free
    _atbv-capture-d _atxr-free
    _atbv-response-e _atxr-free
    _atbv-response-d _atxr-free
    _atbv-first-b _atxr-free
    _atbv-expected-b _atxr-free
    _atbv-expected-a _atxr-free
    _atbv-capture-c _atxr-free
    _atbv-capture-b _atxr-free
    _atbv-capture-a _atxr-free
    _atbv-response-c _atxr-free
    _atbv-response-b _atxr-free
    _atbv-response-a _atxr-free
    _atbv-feed-context _ATBVT-SIZE 0 FILL
    _atbv-context-a _ATBVT-SIZE 0 FILL
    _atbv-context-b _ATBVT-SIZE 0 FILL
    _atbv-context-c _ATBVT-SIZE 0 FILL
    _atbv-context-d _ATBVT-SIZE 0 FILL
    _atbv-context-e _ATBVT-SIZE 0 FILL ;

: _ATBV-RELEASE-GRAPHS  ( -- )
    _atbv-release-feed
    _atbv-release-posts
    _atxr-stack ;

: _atbv-clear-static  ( -- )
    _atbv-feed-op XIO-OP-SIZE 0 FILL
    _atbv-feed-id RID-CLEAR
    _atbv-feed-endpoint RID-CLEAR
    _atbv-envelope _ATBV-ENVELOPE-CAPACITY 0 FILL
    _atbv-needle 256 0 FILL
    _atbv-receipt 512 0 FILL
    0 _atbv-receipt-u ! ;

: _ATBV-FINISH  ( -- )
    _ATXR-FINISH
    _atbv-document-a @ ?DUP IF _atbv-document-u @ 0 FILL THEN
    _atbv-document-a _atxr-free
    0 _atbv-document-u !
    _atbv-clear-static
    _atxr-stack
    _atxr-fails @ IF
        ." AT BIDIRECTIONAL FAIL checks/fails "
        _atxr-checks @ . _atxr-fails @ . CR
    ELSE
        ." AT BIDIRECTIONAL VERTICAL PASS checks "
        _atxr-checks @ . CR
    THEN
    TX-FLUSH ;
