\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ streams-feedc.f - Streams feed connector contracts
\
\ One deterministic one-core fixture refreshes feeds through the feed
\ connector, over a scripted port standing in for HTTPS, into an SR3
\ store: the recorded RSS, Atom and JSON Feed documents with new, changed,
\ unchanged, departing and returning items; a 304 to the conditional
\ request; a damaged feed; a generated 1,000-item feed whose departures
\ take several transactions; a refresh refused for room; the items'
\ ingress events; and a cold reopen that sees nothing new.

PROVIDED akashic-streams-feedc-gate

VARIABLE _fcc-fails
VARIABLE _fcc-checks
VARIABLE _fcc-depth
VARIABLE _fcc-arena
VARIABLE _fcc-vfs
VARIABLE _fcc-ior
VARIABLE _fcc-spool
VARIABLE _fcc-work
VARIABLE _fcc-volume-free
VARIABLE _fcc-feed
VARIABLE _fcc-audit-u
VARIABLE _fcc-audit-a
VARIABLE _fcc-audit-b
VARIABLE _fcc-rss
VARIABLE _fcc-atom
VARIABLE _fcc-json
VARIABLE _fcc-big
VARIABLE _fcc-cold

CREATE _fcc-ops VFS-OPS-SIZE ALLOT
CREATE _fcc-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _fcc-identity PERSIST-IDENTITY-SIZE ALLOT

CREATE _fcc-store-a PSTORE-SIZE ALLOT
CREATE _fcc-store-b PSTORE-SIZE ALLOT
CREATE _fcc-pwork-a PSTORE-WORK-SIZE ALLOT
CREATE _fcc-pwork-b PSTORE-WORK-SIZE ALLOT
CREATE _fcc-record-buffer-a STREAMS-SPOOL-RECORD-BUFFER-MIN ALLOT
CREATE _fcc-record-buffer-b STREAMS-SPOOL-RECORD-BUFFER-MIN ALLOT
GUARD _fcc-guard-a
GUARD _fcc-guard-b

CREATE _fcc-spool-a STREAMS-SPOOL-SIZE ALLOT
CREATE _fcc-spool-b STREAMS-SPOOL-SIZE ALLOT
CREATE _fcc-work-a STREAMS-SPOOL-WORK-SIZE ALLOT
CREATE _fcc-work-b STREAMS-SPOOL-WORK-SIZE ALLOT

STREAMS-OPATT-SIZE PBLOB-CHUNK-SIZE MAX
    CONSTANT _fcc-segment-payload-max

CREATE _fcc-authority RID-SIZE ALLOT
CREATE _fcc-rss-id RID-SIZE ALLOT
CREATE _fcc-atom-id RID-SIZE ALLOT
CREATE _fcc-json-id RID-SIZE ALLOT
CREATE _fcc-big-id RID-SIZE ALLOT
CREATE _fcc-endpoint-id RID-SIZE ALLOT
CREATE _fcc-endpoint-seal RID-SIZE ALLOT

CREATE _fcc-connector STREAMS-OPCONN-SIZE ALLOT
CREATE _fcc-head STREAMS-OPCHECKPOINT-SIZE ALLOT
CREATE _fcc-value STREAMS-OI-SEEN-VALUE-SIZE ALLOT
CREATE _fcc-capacity STREAMS-SPOOL-CAPACITY-SIZE ALLOT
CREATE _fcc-event STREAMS-EVENT-SIZE ALLOT
CREATE _fcc-digest 32 ALLOT
CREATE _fcc-event-id 32 ALLOT
CREATE _fcc-new-id 32 ALLOT
VARIABLE _fcc-was

: _fcc-assert  ( flag -- )
    1 _fcc-checks +!
    0= IF
        1 _fcc-fails +!
        ." STREAMS FEEDC ASSERT " _fcc-checks @ . CR
    THEN ;

: _fcc-stack  ( -- )
    DEPTH DUP _fcc-depth @ <> IF
        ." STREAMS FEEDC STACK "
        _fcc-depth @ . ." -> " DUP . CR .S CR
    THEN
    _fcc-depth @ = _fcc-assert ;

: _fcc-status  ( actual expected -- )
    2DUP <> IF
        ." STREAMS FEEDC STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _fcc-assert _fcc-stack ;

: _fcc-rid-fill  ( byte rid -- ) RID-SIZE ROT FILL ;

\ ---------------------------------------------------------------------
\ Store fixture
\ ---------------------------------------------------------------------

: _fcc-statfs  ( buffer bytes vfs -- ior )
    2DROP
    DUP VFS-STATFS-SIZE 0 FILL
    1 OVER VSF.BSIZE !
    1 OVER VSF.FRSIZE !
    _fcc-volume-free @ OVER VSF.BLOCKS !
    _fcc-volume-free @ OVER VSF.BFREE !
    _fcc-volume-free @ OVER VSF.BAVAIL !
    VFS-NAME-MAX SWAP VSF.NAMEMAX !
    0 ;

\ Four connectors, no flows, no attempts.
: _fcc-setup-vfs  ( -- )
    VFS-RAM-OPS _fcc-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _fcc-binding VFS-BINDING-DESC-SIZE MOVE
    _fcc-ops _fcc-binding VB.OPS !
    ['] _fcc-statfs _fcc-ops VFS-OP-STATFS CELLS + !
    _fcc-binding VB.CAPS @ VFS-CAP-STATFS OR _fcc-binding VB.CAPS !
    _SSP-MAX-SIGNED _fcc-volume-free !
    16777216 A-XMEM ARENA-NEW
    DUP 0= _fcc-assert DROP _fcc-arena !
    _fcc-arena @ _fcc-binding 0 VFS-NEW
    _fcc-ior ! _fcc-vfs !
    _fcc-ior @ 0= _fcc-assert
    _fcc-vfs @ 0<> _fcc-assert
    _fcc-identity PERSIST-IDENTITY-SIZE 0x2B FILL
    _fcc-identity _fcc-authority RID-COPY
    0x51 _fcc-rss-id _fcc-rid-fill
    0x52 _fcc-atom-id _fcc-rid-fill
    0x53 _fcc-json-id _fcc-rid-fill
    0x54 _fcc-big-id _fcc-rid-fill
    0x55 _fcc-endpoint-id _fcc-rid-fill
    0x56 _fcc-endpoint-seal _fcc-rid-fill
    16777216 PERSIST-PAGE-FILE-SIZE / 4 0 0
        STREAMS-SPOOL-COLD-AUDIT-BYTES?
    STREAMS-SPOOL-S-OK = _fcc-assert _fcc-audit-u !
    _fcc-audit-u @ 8 + ALLOCATE 0= _fcc-assert 7 + -8 AND _fcc-audit-a !
    _fcc-audit-u @ 8 + ALLOCATE 0= _fcc-assert 7 + -8 AND _fcc-audit-b ! ;

: _fcc-open-a  ( -- status )
    S" /fcc-p" S" /fcc-s" S" /fcc-ra" S" /fcc-rb"
    _fcc-identity _fcc-segment-payload-max _fcc-vfs @ 0 0
    _fcc-guard-a 0 0 _fcc-store-a PSTORE-INIT DUP IF EXIT THEN DROP
    _fcc-record-buffer-a STREAMS-SPOOL-RECORD-BUFFER-MIN
        _fcc-pwork-a PSTORE-WORK-INIT DUP IF EXIT THEN DROP
    _fcc-store-a _fcc-pwork-a PSTORE-PROVISION DUP IF EXIT THEN DROP
    _fcc-store-a _fcc-spool-a STREAMS-SPOOL-INIT DUP IF EXIT THEN DROP
    _fcc-audit-a @ _fcc-audit-u @
        _fcc-pwork-a _fcc-spool-a _fcc-work-a
        STREAMS-SPOOL-WORK-INIT DUP IF EXIT THEN DROP
    _fcc-spool-a _fcc-spool ! _fcc-work-a _fcc-work !
    _fcc-spool-a _fcc-work-a STREAMS-SPOOL-OPEN ;

: _fcc-open-b  ( -- status )
    S" /fcc-p" S" /fcc-s" S" /fcc-ra" S" /fcc-rb"
    _fcc-identity _fcc-segment-payload-max _fcc-vfs @ 0 0
    _fcc-guard-b 0 0 _fcc-store-b PSTORE-INIT DUP IF EXIT THEN DROP
    _fcc-record-buffer-b STREAMS-SPOOL-RECORD-BUFFER-MIN
        _fcc-pwork-b PSTORE-WORK-INIT DUP IF EXIT THEN DROP
    _fcc-store-b _fcc-pwork-b PSTORE-PROVISION DUP IF EXIT THEN DROP
    _fcc-store-b _fcc-spool-b STREAMS-SPOOL-INIT DUP IF EXIT THEN DROP
    _fcc-audit-b @ _fcc-audit-u @
        _fcc-pwork-b _fcc-spool-b _fcc-work-b
        STREAMS-SPOOL-WORK-INIT DUP IF EXIT THEN DROP
    _fcc-spool-b _fcc-spool ! _fcc-work-b _fcc-work !
    _fcc-spool-b _fcc-work-b STREAMS-SPOOL-OPEN ;

\ An active, enabled ingress connector of revision 1.
: _fcc-connector!  ( rid -- )
    _fcc-connector STREAMS-OPCONN-INIT STREAMS-OPREC-S-OK = _fcc-assert
    1 _fcc-connector SOPCONN.REVISION !
    STREAMS-OPCONN-DIRECTION-INGRESS _fcc-connector SOPCONN.DIRECTION !
    _fcc-connector SOPCONN.CONNECTOR-ID RID-COPY
    _fcc-endpoint-id _fcc-connector SOPCONN.ENDPOINT-ID RID-COPY
    _fcc-endpoint-seal _fcc-connector SOPCONN.ENDPOINT-SEAL RID-COPY
    STREAMS-PROTOCOL-SYNDICATION _fcc-connector SOPCONN.PROTOCOL !
    401 _fcc-connector SOPCONN.PROFILE !
    STREAMS-OPCONN-ENDPOINT-PINNED
        _fcc-connector SOPCONN.ENDPOINT-POLICY !
    100 _fcc-connector SOPCONN.CONNECT-TIMEOUT-MS !
    500 _fcc-connector SOPCONN.OPERATION-TIMEOUT-MS !
    100 _fcc-connector SOPCONN.IDLE-TIMEOUT-MS !
    STREAMS-OPCONN-LIFECYCLE-ACTIVE _fcc-connector SOPCONN.LIFECYCLE !
    1 _fcc-connector SOPCONN.ENABLED !
    STREAMS-OPCONN-HEALTH-HEALTHY _fcc-connector SOPCONN.HEALTH !
    _fcc-connector STREAMS-OPCONN-SEAL STREAMS-OPREC-S-OK = _fcc-assert
    _fcc-connector 0 0 _fcc-spool @ _fcc-work @
        STREAMS-SPOOL-CONNECTOR-PUT STREAMS-SPOOL-S-OK _fcc-status ;

: _fcc-head@  ( rid -- status )
    _fcc-head _fcc-spool @ _fcc-work @ STREAMS-SPOOL-SUBSCRIPTION@ ;

: _fcc-seen-count  ( -- n )
    _fcc-capacity _fcc-spool @ _fcc-work @ STREAMS-SPOOL-CAPACITY
        STREAMS-SPOOL-S-OK _fcc-status
    _fcc-work @ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT @ ;

\ ---------------------------------------------------------------------
\ The scripted port: it answers each hop with the prepared response and
\ keeps the request it was sent.
\ ---------------------------------------------------------------------

CREATE _fcc-port NET-IO-PORT-SIZE ALLOT
4096 CONSTANT _FCC-SENT-CAP
CREATE _fcc-sent _FCC-SENT-CAP ALLOT
VARIABLE _fcc-sent-u
VARIABLE _fcc-resp-a
VARIABLE _fcc-resp-u
VARIABLE _fcc-resp-pos
VARIABLE _fcc-binds
VARIABLE _fcc-open-polls
262144 CONSTANT _FCC-RESPONSE-CAP

: _fcc-open-start  ( context -- io-status )
    DROP 0 _fcc-open-polls ! NIO-S-PENDING ;

: _fcc-open-poll  ( context -- io-status )
    DROP 1 _fcc-open-polls +!
    _fcc-open-polls @ 2 >= IF NIO-S-OK ELSE NIO-S-PENDING THEN ;

: _fcc-send  ( buffer length context -- count io-status )
    DROP
    DUP _fcc-sent-u @ + _FCC-SENT-CAP > IF 2DROP 0 NIO-S-FAILED EXIT THEN
    TUCK _fcc-sent _fcc-sent-u @ + SWAP CMOVE
    DUP _fcc-sent-u +! NIO-S-OK ;

: _fcc-recv  ( buffer capacity context -- count io-status )
    DROP _fcc-resp-u @ _fcc-resp-pos @ - MIN
    DUP 0= IF 2DROP 0 NIO-S-EOF EXIT THEN
    _fcc-resp-a @ _fcc-resp-pos @ + ROT 2 PICK CMOVE
    DUP _fcc-resp-pos +! NIO-S-OK ;

: _fcc-poll  ( context -- ) DROP ;
: _fcc-cancel  ( context -- ) DROP ;

: _fcc-close-start  ( context -- io-status ) DROP NIO-S-PENDING ;
: _fcc-close-poll  ( context -- io-status ) DROP NIO-S-OK ;

: _fcc-port-install  ( -- )
    _fcc-port NIO-INIT
    _fcc-port _fcc-port NIO.CONTEXT !
    ['] _fcc-open-start _fcc-port NIO.OPEN-START-XT !
    ['] _fcc-open-poll _fcc-port NIO.OPEN-POLL-XT !
    ['] _fcc-send _fcc-port NIO.SEND-XT !
    ['] _fcc-recv _fcc-port NIO.RECV-XT !
    ['] _fcc-poll _fcc-port NIO.POLL-XT !
    ['] _fcc-cancel _fcc-port NIO.CANCEL-XT !
    ['] _fcc-close-start _fcc-port NIO.CLOSE-START-XT !
    ['] _fcc-close-poll _fcc-port NIO.CLOSE-POLL-XT ! ;

: _fcc-bind  ( target context -- port provider-status )
    2DROP 1 _fcc-binds +! 0 _fcc-resp-pos !
    _fcc-port-install _fcc-port 0 ;

: _fcc-release  ( port context -- provider-status ) 2DROP 0 ;

CREATE _fcc-crlf 13 C, 10 C,
VARIABLE _fcc-type-a
VARIABLE _fcc-type-u
CREATE _fcc-etag 8 ALLOT
VARIABLE _fcc-etag-u

: _fcc-resp,  ( a u -- )
    _fcc-resp-u @ OVER + _FCC-RESPONSE-CAP > IF
        2DROP ." STREAMS FEEDC RESPONSE CAPACITY" CR EXIT
    THEN
    _fcc-resp-a @ _fcc-resp-u @ + SWAP DUP _fcc-resp-u +! CMOVE ;
: _fcc-crlf,  ( -- ) _fcc-crlf 2 _fcc-resp, ;
: _fcc-line,  ( a u -- ) _fcc-resp, _fcc-crlf, ;

: _fcc-type!  ( a u -- ) _fcc-type-u ! _fcc-type-a ! ;

\ The entity tag "vN", or none for N of 0.
: _fcc-etag!  ( n -- )
    DUP 0= IF DROP 0 _fcc-etag-u ! EXIT THEN
    34 _fcc-etag C! [CHAR] v _fcc-etag 1+ C!
    [CHAR] 0 + _fcc-etag 2 + C! 34 _fcc-etag 3 + C!
    4 _fcc-etag-u ! ;

: _fcc-etag-line,  ( -- )
    _fcc-etag-u @ IF
        S" ETag: " _fcc-resp, _fcc-etag _fcc-etag-u @ _fcc-line,
    THEN ;

\ A 200 response with BODY, of the current type and entity tag.
: _fcc-respond  ( body-a body-u -- )
    0 _fcc-resp-u ! 0 _fcc-resp-pos !
    S" HTTP/1.1 200 OK" _fcc-line,
    S" Content-Type: " _fcc-resp, _fcc-type-a @ _fcc-type-u @ _fcc-line,
    _fcc-etag-line,
    S" Content-Length: " _fcc-resp, DUP NUM>STR _fcc-line,
    S" Connection: close" _fcc-line,
    _fcc-crlf,
    _fcc-resp, ;

\ A 304 with the current entity tag.
: _fcc-respond-304  ( -- )
    0 _fcc-resp-u ! 0 _fcc-resp-pos !
    S" HTTP/1.1 304 Not Modified" _fcc-line,
    _fcc-etag-line,
    S" Connection: close" _fcc-line,
    _fcc-crlf, ;

: _fcc-asked?  ( a u -- flag ) _fcc-sent _fcc-sent-u @ 2SWAP STR-STR-CONTAINS ;

\ ---------------------------------------------------------------------
\ Documents
\ ---------------------------------------------------------------------

VARIABLE _fcc-fd
VARIABLE _fcc-load-a
VARIABLE _fcc-load-u
VARIABLE _fcc-rss-base-a  VARIABLE _fcc-rss-base-u
VARIABLE _fcc-rss-update-a  VARIABLE _fcc-rss-update-u
VARIABLE _fcc-atom-base-a  VARIABLE _fcc-atom-base-u
VARIABLE _fcc-atom-update-a  VARIABLE _fcc-atom-update-u
VARIABLE _fcc-json-base-a  VARIABLE _fcc-json-base-u
VARIABLE _fcc-json-update-a  VARIABLE _fcc-json-update-u
VARIABLE _fcc-bad-a  VARIABLE _fcc-bad-u

\ The bytes of the volume's file NAME, in new memory.
: _fcc-load  ( name-a name-u -- a u )
    DUP 0= OVER 23 > OR IF 2DROP 0 0 EXIT THEN
    NAMEBUF 24 0 FILL NAMEBUF SWAP CMOVE
    FIND-BY-NAME DUP -1 = IF DROP 0 0 EXIT THEN
    OPEN-BY-SLOT DUP 0= IF DROP 0 0 EXIT THEN
    _fcc-fd !
    _fcc-fd @ FSIZE _fcc-load-u !
    _fcc-load-u @ ALLOCATE IF DROP _fcc-fd @ FCLOSE 0 0 EXIT THEN
    _fcc-load-a !
    _fcc-load-a @ _fcc-load-u @ _fcc-fd @ FREAD _fcc-load-u @ <> IF
        _fcc-fd @ FCLOSE _fcc-load-a @ FREE 0 0 EXIT
    THEN
    _fcc-fd @ FCLOSE
    _fcc-load-a @ _fcc-load-u @ ;

: _fcc-load-documents  ( -- )
    S" rss-base.xml" _fcc-load _fcc-rss-base-u ! _fcc-rss-base-a !
    S" rss-update.xml" _fcc-load _fcc-rss-update-u ! _fcc-rss-update-a !
    S" atom-base.xml" _fcc-load _fcc-atom-base-u ! _fcc-atom-base-a !
    S" atom-update.xml" _fcc-load _fcc-atom-update-u ! _fcc-atom-update-a !
    S" jsonfeed-base.json" _fcc-load _fcc-json-base-u ! _fcc-json-base-a !
    S" jsonfeed-update.json" _fcc-load
        _fcc-json-update-u ! _fcc-json-update-a !
    S" malformed.xml" _fcc-load _fcc-bad-u ! _fcc-bad-a !
    _fcc-rss-base-u @ 0> _fcc-assert
    _fcc-rss-update-u @ 0> _fcc-assert
    _fcc-atom-base-u @ 0> _fcc-assert
    _fcc-atom-update-u @ 0> _fcc-assert
    _fcc-json-base-u @ 0> _fcc-assert
    _fcc-json-update-u @ 0> _fcc-assert
    _fcc-bad-u @ 0> _fcc-assert
    _FCC-RESPONSE-CAP ALLOCATE 0= _fcc-assert _fcc-resp-a ! ;

\ A generated RSS feed of COUNT items from FIRST: guid gNNNN, title and
\ description naming the item.
VARIABLE _fcc-big-a
VARIABLE _fcc-big-u
196608 CONSTANT _FCC-BIG-CAP

: _fcc-big,  ( a u -- )
    _fcc-big-u @ OVER + _FCC-BIG-CAP > IF 2DROP EXIT THEN
    _fcc-big-a @ _fcc-big-u @ + SWAP DUP _fcc-big-u +! CMOVE ;

: _fcc-big-c,  ( c -- )
    _fcc-big-a @ _fcc-big-u @ + C! 1 _fcc-big-u +! ;

: _fcc-4digits,  ( n -- )
    DUP 1000 / 10 MOD [CHAR] 0 + _fcc-big-c,
    DUP 100 / 10 MOD [CHAR] 0 + _fcc-big-c,
    DUP 10 / 10 MOD [CHAR] 0 + _fcc-big-c,
    10 MOD [CHAR] 0 + _fcc-big-c, ;

: _fcc-big-doc  ( first count -- )
    0 _fcc-big-u !
    S" <rss version='2.0'><channel><title>Generated feed</title>" _fcc-big,
    S" <link>https://example.test/big</link>" _fcc-big,
    S" <description>One thousand items</description>" _fcc-big,
    OVER + SWAP ?DO
        S" <item><guid isPermaLink='false'>g" _fcc-big, I _fcc-4digits,
        S" </guid><title>Item " _fcc-big, I _fcc-4digits,
        S" </title><description>Body " _fcc-big, I _fcc-4digits,
        S" </description></item>" _fcc-big,
    LOOP
    S" </channel></rss>" _fcc-big, ;

\ ---------------------------------------------------------------------
\ Connectors and refreshes
\ ---------------------------------------------------------------------

VARIABLE _fcc-new-a

\ A feed connector for RID at the scripted target.
: _fcc-new  ( rid -- feed )
    FEED-CONNECTOR-SIZE ALLOCATE 0= _fcc-assert _fcc-new-a !
    _fcc-endpoint-id 1 _fcc-new-a @ FEEDC-INIT FEEDC-S-OK = _fcc-assert
    S" https://example.test/feed" 0 _fcc-new-a @ FEEDC-TARGET!
        FEEDC-S-OK = _fcc-assert
    _fcc-new-a @ ['] _fcc-bind ['] _fcc-release _fcc-new-a @
        FEEDC-BINDING! FEEDC-S-OK = _fcc-assert
    _fcc-new-a @ ;

VARIABLE _fcc-polls

: _fcc-fetch  ( -- )
    _fcc-feed @ FEEDC-RESOURCE@ HRES-START
    0 _fcc-polls !
    BEGIN DUP HRES-S-PENDING = _fcc-polls @ 100000 < AND WHILE
        DROP 1 _fcc-polls +! _fcc-feed @ FEEDC-RESOURCE@ HRES-POLL
    REPEAT
    DROP ;

\ One refresh at NOW: prepare, fetch the prepared response, commit, and
\ the owner's taking of the result, which wipes the resource.
: _fcc-refresh  ( now -- status )
    0 _fcc-sent-u ! _fcc-sent _FCC-SENT-CAP 0 FILL
    _fcc-spool @ _fcc-work @ _fcc-feed @ FEEDC-PREPARE
    DUP FEEDC-S-OK <> IF EXIT THEN DROP
    _fcc-fetch
    _fcc-feed @ FEEDC-COMMIT
    _fcc-feed @ FEEDC-RESOURCE@ HRES-WIPE HRES-S-OK = _fcc-assert ;

: _fcc-outcome  ( -- outcome ) _fcc-feed @ FEEDC-OUTCOME@ DROP ;

\ The item of the last content refresh whose native identity is A U.
: _fcc-item  ( a u -- item | 0 )
    _fcc-digest SHA3-256-HASH
    _fcc-feed @ FEEDC-ITEM-COUNT@ 0 ?DO
        I _fcc-feed @ FEEDC-ITEM FEEDC-ITEM.IDENTITY 32
            _fcc-digest 32 COMPARE 0= IF
            I _fcc-feed @ FEEDC-ITEM UNLOOP EXIT
        THEN
    LOOP
    0 ;

: _fcc-mark  ( a u -- mark | -1 )
    _fcc-item DUP IF FEEDC-ITEM.MARK @ ELSE DROP -1 THEN ;

: _fcc-first-ms  ( a u -- ms | -1 )
    _fcc-item DUP IF FEEDC-ITEM.FIRST-MS @ ELSE DROP -1 THEN ;

\ How many items carry MARK.
: _fcc-marked  ( mark -- n )
    0 _fcc-feed @ FEEDC-ITEM-COUNT@ 0 ?DO
        OVER I _fcc-feed @ FEEDC-ITEM FEEDC-ITEM.MARK @ = IF 1+ THEN
    LOOP
    NIP ;

\ ---------------------------------------------------------------------
\ Cases
\ ---------------------------------------------------------------------

: _fcc-test-setup  ( -- )
    _fcc-open-a STREAMS-SPOOL-S-ABSENT _fcc-status
    _fcc-authority 0 0 0 _fcc-spool @ _fcc-work @
        STREAMS-SPOOL-PROVISION STREAMS-SPOOL-S-OK _fcc-status
    _fcc-rss-id _fcc-connector!
    _fcc-atom-id _fcc-connector!
    _fcc-json-id _fcc-connector!
    _fcc-big-id _fcc-connector!
    _fcc-rss-id _fcc-new _fcc-rss !
    _fcc-atom-id _fcc-new _fcc-atom !
    _fcc-json-id _fcc-new _fcc-json !
    _fcc-big-id _fcc-new _fcc-big !
    _fcc-stack ;

\ RSS: the base lists two new items; the request is unconditional.
: _fcc-test-rss-first  ( -- )
    _fcc-rss @ _fcc-feed !
    S" application/rss+xml" _fcc-type! 1 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    1000 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-outcome FEEDC-O-CONTENT = _fcc-assert
    S" If-None-Match" _fcc-asked? 0= _fcc-assert
    S" GET /feed HTTP/1.1" _fcc-asked? _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 2 = _fcc-assert
    S" rss:item:stable" _fcc-mark FEEDC-MARK-NEW = _fcc-assert
    S" rss:item:changed" _fcc-mark FEEDC-MARK-NEW = _fcc-assert
    S" rss:item:stable" _fcc-first-ms 1000 = _fcc-assert
    S" rss:item:stable" _fcc-item DUP 0<> _fcc-assert
    DUP FEEDC-ITEM.ORDER @ 0= _fcc-assert
    DUP FEEDC-ITEM.LINK$ S" https://example.test/items/rss-stable" STR-STR=
        _fcc-assert
    FEEDC-ITEM.BODY$ S" The stable item" STR-STR-CONTAINS _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 1 = _fcc-assert
    _fcc-head SOPCHECKPOINT.ITEM-COUNT @ 2 = _fcc-assert
    _fcc-head SOPCHECKPOINT.CONTENT-MS @ 1000 = _fcc-assert
    _fcc-stack ;

\ The update: one unchanged, one changed, one new; the request carries
\ the base's entity tag.
: _fcc-test-rss-update  ( -- )
    2 _fcc-etag!
    _fcc-rss-update-a @ _fcc-rss-update-u @ _fcc-respond
    2000 _fcc-refresh FEEDC-S-OK _fcc-status
    S" If-None-Match: " _fcc-asked? _fcc-assert
    1 _fcc-etag! _fcc-etag _fcc-etag-u @ _fcc-asked? _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 3 = _fcc-assert
    S" rss:item:stable" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    S" rss:item:changed" _fcc-mark FEEDC-MARK-CHANGED = _fcc-assert
    S" rss:item:new" _fcc-mark FEEDC-MARK-NEW = _fcc-assert
    S" rss:item:changed" _fcc-first-ms 1000 = _fcc-assert
    S" rss:item:new" _fcc-first-ms 2000 = _fcc-assert
    S" rss:item:new" _fcc-item FEEDC-ITEM.IDENTITY _fcc-new-id 32 MOVE
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 2 = _fcc-assert
    _fcc-head SOPCHECKPOINT.ITEM-COUNT @ 3 = _fcc-assert
    _fcc-stack ;

\ An item's ingress event: its version's identity, the feed's media, its
\ place, its refresh's time and its body.
: _fcc-test-events  ( -- )
    S" rss:item:new" _fcc-item FEEDC-ITEM.ORDER @
        _fcc-event _fcc-feed @ FEEDC-ITEM-EVENT FEEDC-S-OK _fcc-status
    _fcc-event SEVT.MEDIA @ STREAMS-MEDIA-FEED-ITEM = _fcc-assert
    _fcc-event SEVT.SEQUENCE @
        S" rss:item:new" _fcc-item FEEDC-ITEM.ORDER @ = _fcc-assert
    _fcc-event SEVT.RECEIVED-MS @ 2000 = _fcc-assert
    _fcc-event SEVT.PAYLOAD-A @ _fcc-event SEVT.PAYLOAD-U @
        S" rss:item:new" _fcc-item FEEDC-ITEM.BODY$ STR-STR= _fcc-assert
    _fcc-event SEVT.EVENT-ID _fcc-event-id 32 MOVE
    _fcc-event STREAMS-EVENT-CLOSE STREAMS-FLOW-S-OK _fcc-status
    S" rss:item:new" _fcc-item FEEDC-ITEM.ORDER @
        _fcc-event _fcc-feed @ FEEDC-ITEM-EVENT FEEDC-S-OK _fcc-status
    _fcc-event SEVT.EVENT-ID 32 _fcc-event-id 32 COMPARE 0= _fcc-assert
    _fcc-event STREAMS-EVENT-CLOSE STREAMS-FLOW-S-OK _fcc-status
    S" rss:item:stable" _fcc-item FEEDC-ITEM.ORDER @
        _fcc-event _fcc-feed @ FEEDC-ITEM-EVENT FEEDC-S-OK _fcc-status
    _fcc-event SEVT.EVENT-ID 32 _fcc-event-id 32 COMPARE 0<> _fcc-assert
    _fcc-event STREAMS-EVENT-CLOSE STREAMS-FLOW-S-OK _fcc-status
    3 _fcc-event _fcc-feed @ FEEDC-ITEM-EVENT FEEDC-S-INVALID _fcc-status
    _fcc-stack ;

\ A 304 to the conditional request keeps the items and the content.
: _fcc-test-not-modified  ( -- )
    2 _fcc-etag! _fcc-respond-304
    3000 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-outcome FEEDC-O-NOT-MODIFIED = _fcc-assert
    _fcc-etag _fcc-etag-u @ _fcc-asked? _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 3 = _fcc-assert
    S" rss:item:new" _fcc-mark FEEDC-MARK-NEW = _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 2 = _fcc-assert
    _fcc-head SOPCHECKPOINT.COMMITTED-MS @ 3000 = _fcc-assert
    _fcc-head SOPCHECKPOINT.CONTENT-MS @ 2000 = _fcc-assert
    _fcc-head SOPCHECKPOINT.OUTCOME @
        STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED = _fcc-assert
    _fcc-stack ;

\ The base again, served as generic XML: the new item departs, and the
\ changed item changes back.
: _fcc-test-departure  ( -- )
    S" text/xml" _fcc-type! 3 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    4000 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-outcome FEEDC-O-CONTENT = _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 2 = _fcc-assert
    S" rss:item:stable" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    S" rss:item:changed" _fcc-mark FEEDC-MARK-CHANGED = _fcc-assert
    _fcc-rss-id _fcc-new-id _fcc-value _fcc-spool @ _fcc-work @
        STREAMS-SPOOL-DEPARTED@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-value STREAMS-OI-SEEN-VALUE-FIRST-MS@ 2000 = _fcc-assert
    _fcc-value STREAMS-OI-SEEN-VALUE-LAST-MS@ 2000 = _fcc-assert
    _fcc-seen-count 1 = _fcc-assert
    _fcc-stack ;

\ The update again: the departed item returns, seen and first listed when
\ it first was, and its row goes.
: _fcc-test-return  ( -- )
    S" application/rss+xml" _fcc-type! 4 _fcc-etag!
    _fcc-rss-update-a @ _fcc-rss-update-u @ _fcc-respond
    5000 _fcc-refresh FEEDC-S-OK _fcc-status
    S" rss:item:new" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    S" rss:item:new" _fcc-first-ms 2000 = _fcc-assert
    S" rss:item:changed" _fcc-mark FEEDC-MARK-CHANGED = _fcc-assert
    _fcc-rss-id _fcc-new-id _fcc-value _fcc-spool @ _fcc-work @
        STREAMS-SPOOL-DEPARTED@ STREAMS-SPOOL-S-NOT-FOUND _fcc-status
    _fcc-seen-count 0= _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 4 = _fcc-assert
    _fcc-stack ;

\ A damaged feed fails to decode and leaves the subscription and the
\ items as they were.
: _fcc-test-damaged  ( -- )
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.RECORD-REVISION @ _fcc-was !
    5 _fcc-etag!
    _fcc-bad-a @ _fcc-bad-u @ _fcc-respond
    6000 _fcc-refresh FEEDC-S-FAILED _fcc-status
    _fcc-outcome FEEDC-O-DECODE = _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 3 = _fcc-assert
    S" rss:item:new" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.RECORD-REVISION @ _fcc-was @ = _fcc-assert
    _fcc-head SOPCHECKPOINT.ORDER @ 4 = _fcc-assert
    _fcc-head SOPCHECKPOINT.COMMITTED-MS @ 5000 = _fcc-assert
    _fcc-stack ;

\ Atom, as generic XML, and JSON Feed: base, then update.
: _fcc-test-atom-json  ( -- )
    _fcc-atom @ _fcc-feed !
    S" application/xml" _fcc-type! 1 _fcc-etag!
    _fcc-atom-base-a @ _fcc-atom-base-u @ _fcc-respond
    1500 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-feed @ FEEDC-ITEM-COUNT@ 2 = _fcc-assert
    FEEDC-MARK-NEW _fcc-marked 2 = _fcc-assert
    2 _fcc-etag!
    _fcc-atom-update-a @ _fcc-atom-update-u @ _fcc-respond
    2500 _fcc-refresh FEEDC-S-OK _fcc-status
    S" urn:example:atom:item:stable" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    S" urn:example:atom:item:changed" _fcc-mark
        FEEDC-MARK-CHANGED = _fcc-assert
    S" urn:example:atom:item:new" _fcc-mark FEEDC-MARK-NEW = _fcc-assert

    _fcc-json @ _fcc-feed !
    S" application/feed+json" _fcc-type! 1 _fcc-etag!
    _fcc-json-base-a @ _fcc-json-base-u @ _fcc-respond
    1500 _fcc-refresh FEEDC-S-OK _fcc-status
    FEEDC-MARK-NEW _fcc-marked 2 = _fcc-assert
    2 _fcc-etag!
    _fcc-json-update-a @ _fcc-json-update-u @ _fcc-respond
    2500 _fcc-refresh FEEDC-S-OK _fcc-status
    S" jsonfeed:item:stable" _fcc-mark FEEDC-MARK-SEEN = _fcc-assert
    S" jsonfeed:item:changed" _fcc-mark FEEDC-MARK-CHANGED = _fcc-assert
    S" jsonfeed:item:new" _fcc-mark FEEDC-MARK-NEW = _fcc-assert
    \ A type no syndication format names is refused before its body.
    S" text/html" _fcc-type! 3 _fcc-etag!
    _fcc-json-base-a @ _fcc-json-base-u @ _fcc-respond
    3500 _fcc-refresh FEEDC-S-FAILED _fcc-status
    _fcc-outcome FEEDC-O-MEDIA = _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 3 = _fcc-assert
    _fcc-stack ;

\ A thousand items, all new; the same again, all seen; then the window
\ moves by a hundred: a hundred departures, which take several
\ transactions, a hundred new items and nine hundred seen.
: _fcc-test-thousand  ( -- )
    _fcc-big @ _fcc-feed !
    _FCC-BIG-CAP ALLOCATE 0= _fcc-assert _fcc-big-a !
    S" application/rss+xml" _fcc-type! 1 _fcc-etag!
    0 1000 _fcc-big-doc
    _fcc-big-a @ _fcc-big-u @ _fcc-respond
    10000 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-feed @ FEEDC-ITEM-COUNT@ 1000 = _fcc-assert
    FEEDC-MARK-NEW _fcc-marked 1000 = _fcc-assert
    _fcc-big-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ITEM-COUNT @ 1000 = _fcc-assert
    _fcc-head SOPCHECKPOINT.LATEST-U @ 1000 STREAMS-OPLATEST-ENTRY-SIZE *
        = _fcc-assert

    2 _fcc-etag!
    _fcc-big-a @ _fcc-big-u @ _fcc-respond
    11000 _fcc-refresh FEEDC-S-OK _fcc-status
    FEEDC-MARK-SEEN _fcc-marked 1000 = _fcc-assert

    3 _fcc-etag!
    100 1000 _fcc-big-doc
    _fcc-big-a @ _fcc-big-u @ _fcc-respond
    12000 _fcc-refresh FEEDC-S-OK _fcc-status
    FEEDC-MARK-NEW _fcc-marked 100 = _fcc-assert
    FEEDC-MARK-SEEN _fcc-marked 900 = _fcc-assert
    _fcc-seen-count 100 = _fcc-assert
    S" g0000" _fcc-digest SHA3-256-HASH
    _fcc-big-id _fcc-digest _fcc-value _fcc-spool @ _fcc-work @
        STREAMS-SPOOL-DEPARTED@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-value STREAMS-OI-SEEN-VALUE-LAST-MS@ 11000 = _fcc-assert
    _fcc-big-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 3 = _fcc-assert
    _fcc-stack ;

\ With the volume short of room, a refresh is refused with the bytes it
\ needed and changes nothing; departed rows are then due and go.
: _fcc-test-room  ( -- )
    _fcc-rss @ _fcc-feed !
    _fcc-work @ _SSPW-STORE-BYTES 16 + _fcc-volume-free !
    S" application/rss+xml" _fcc-type! 6 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    7000 _fcc-refresh FEEDC-S-FAILED _fcc-status
    _fcc-feed @ FEEDC-OUTCOME@
        0> _fcc-assert FEEDC-O-CAPACITY = _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 3 = _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 4 = _fcc-assert
    _fcc-seen-count _fcc-was !
    _fcc-spool @ _fcc-work @ STREAMS-SPOOL-DEPARTED-CLEANUP
        STREAMS-SPOOL-S-OK _fcc-status
    _fcc-seen-count _fcc-was @ < _fcc-assert
    _SSP-MAX-SIGNED _fcc-volume-free !
    7500 _fcc-refresh FEEDC-S-OK _fcc-status
    _fcc-outcome FEEDC-O-CONTENT = _fcc-assert
    _fcc-feed @ FEEDC-ITEM-COUNT@ 2 = _fcc-assert
    _fcc-stack ;

\ A fresh process opens the store and refreshes the RSS feed with a new
\ instance: the request is unconditional, and nothing is new.
: _fcc-test-cold-reopen  ( -- )
    _fcc-open-b STREAMS-SPOOL-S-OK _fcc-status
    _fcc-rss-id _fcc-new _fcc-cold !
    _fcc-cold @ _fcc-feed !
    7 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    8000 _fcc-refresh FEEDC-S-OK _fcc-status
    S" If-None-Match" _fcc-asked? 0= _fcc-assert
    FEEDC-MARK-SEEN _fcc-marked 2 = _fcc-assert
    _fcc-rss-id _fcc-head@ STREAMS-SPOOL-S-OK _fcc-status
    _fcc-head SOPCHECKPOINT.ORDER @ 6 = _fcc-assert
    _fcc-stack ;

: _fcc-release-all  ( -- )
    _fcc-rss @ FEEDC-RELEASE FEEDC-S-OK _fcc-status
    _fcc-atom @ FEEDC-RELEASE FEEDC-S-OK _fcc-status
    _fcc-json @ FEEDC-RELEASE FEEDC-S-OK _fcc-status
    _fcc-big @ FEEDC-RELEASE FEEDC-S-OK _fcc-status
    _fcc-cold @ FEEDC-RELEASE FEEDC-S-OK _fcc-status ;

: _FCC-RUN  ( -- )
    0 _fcc-fails ! 0 _fcc-checks !
    DEPTH _fcc-depth !
    _fcc-setup-vfs
    _fcc-load-documents
    _fcc-test-setup
    _fcc-test-rss-first
    _fcc-test-rss-update
    _fcc-test-events
    _fcc-test-not-modified
    _fcc-test-departure
    _fcc-test-return
    _fcc-test-damaged
    _fcc-test-atom-json
    _fcc-test-thousand
    _fcc-test-room
    _fcc-test-cold-reopen
    _fcc-release-all
    _fcc-vfs @ VFS-DESTROY
    _fcc-stack
    _fcc-fails @ 0= IF
        ." STREAMS FEEDC PASS " _fcc-checks @ . CR
    ELSE
        ." STREAMS FEEDC FAIL " _fcc-fails @ . ." /" _fcc-checks @ . CR
    THEN ;
