\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ streams-sr3-subs.f - SR3 subscription checkpoint contracts
\
\ One deterministic one-core fixture qualifies an ingress connector's
\ subscription in the SR3 store: content refreshes with new, changed,
\ departed and returning items, a refresh the source answered "not
\ modified", a departure larger than one transaction takes, the refusals,
\ room pressure and the retirement of the longest unseen rows, and a cold
\ reopen that audits all of it.  Connectors carry their descriptions,
\ read back and listed in identity order, and removing a connector takes
\ its subscription with it.

PROVIDED akashic-sr3-subscription-gate

VARIABLE _sr3s-fails
VARIABLE _sr3s-checks
VARIABLE _sr3s-depth
VARIABLE _sr3s-arena
VARIABLE _sr3s-vfs
VARIABLE _sr3s-ior
VARIABLE _sr3s-spool
VARIABLE _sr3s-work
VARIABLE _sr3s-volume-free
VARIABLE _sr3s-target
VARIABLE _sr3s-latest-n
VARIABLE _sr3s-departed-n
VARIABLE _sr3s-returned-n

CREATE _sr3s-ops VFS-OPS-SIZE ALLOT
CREATE _sr3s-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _sr3s-identity PERSIST-IDENTITY-SIZE ALLOT

CREATE _sr3s-store-a PSTORE-SIZE ALLOT
CREATE _sr3s-store-b PSTORE-SIZE ALLOT
CREATE _sr3s-pwork-a PSTORE-WORK-SIZE ALLOT
CREATE _sr3s-pwork-b PSTORE-WORK-SIZE ALLOT
CREATE _sr3s-record-buffer-a STREAMS-SPOOL-RECORD-BUFFER-MIN ALLOT
CREATE _sr3s-record-buffer-b STREAMS-SPOOL-RECORD-BUFFER-MIN ALLOT
GUARD _sr3s-guard-a
GUARD _sr3s-guard-b

CREATE _sr3s-spool-a STREAMS-SPOOL-SIZE ALLOT
CREATE _sr3s-spool-b STREAMS-SPOOL-SIZE ALLOT
CREATE _sr3s-work-a STREAMS-SPOOL-WORK-SIZE ALLOT
CREATE _sr3s-work-b STREAMS-SPOOL-WORK-SIZE ALLOT

\ Four connectors, no flows, no attempts.
4194304 PERSIST-PAGE-FILE-SIZE /
    4 0 0 STREAMS-SPOOL-COLD-AUDIT-BYTES?
STREAMS-SPOOL-S-OK <> [IF]
    ." STREAMS SR3 SUBSCRIPTION AUDIT GEOMETRY" CR ABORT
[THEN]
CONSTANT _sr3s-cold-audit-u

CREATE _sr3s-cold-audit-a-storage _sr3s-cold-audit-u 7 + ALLOT
_sr3s-cold-audit-a-storage 7 + 7 INVERT AND
    CONSTANT _sr3s-cold-audit-a
CREATE _sr3s-cold-audit-b-storage _sr3s-cold-audit-u 7 + ALLOT
_sr3s-cold-audit-b-storage 7 + 7 INVERT AND
    CONSTANT _sr3s-cold-audit-b

STREAMS-OPATT-SIZE PBLOB-CHUNK-SIZE MAX
    CONSTANT _sr3s-segment-payload-max

CREATE _sr3s-authority RID-SIZE ALLOT
CREATE _sr3s-feed-id RID-SIZE ALLOT
CREATE _sr3s-other-id RID-SIZE ALLOT
CREATE _sr3s-outbox-id RID-SIZE ALLOT
CREATE _sr3s-endpoint-id RID-SIZE ALLOT
CREATE _sr3s-endpoint-seal RID-SIZE ALLOT
CREATE _sr3s-described-id RID-SIZE ALLOT
CREATE _sr3s-cursor-id RID-SIZE ALLOT
CREATE _sr3s-stored STREAMS-OPCONN-SIZE ALLOT
CREATE _sr3s-description 128 ALLOT
VARIABLE _sr3s-description-u

CREATE _sr3s-connector STREAMS-OPCONN-SIZE ALLOT
CREATE _sr3s-commit STREAMS-SPOOL-SUBSCRIPTION-SIZE ALLOT
CREATE _sr3s-head STREAMS-OPCHECKPOINT-SIZE ALLOT
CREATE _sr3s-value STREAMS-OI-SEEN-VALUE-SIZE ALLOT
CREATE _sr3s-capacity STREAMS-SPOOL-CAPACITY-SIZE ALLOT

\ The largest refresh the fixture makes: 64 latest items, 64 departures.
64 CONSTANT _SR3S-ITEMS
CREATE _sr3s-latest _SR3S-ITEMS STREAMS-OPLATEST-ENTRY-SIZE * ALLOT
CREATE _sr3s-departed _SR3S-ITEMS STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * ALLOT
CREATE _sr3s-returned _SR3S-ITEMS STREAMS-SPOOL-RETURNED-ENTRY-SIZE * ALLOT
CREATE _sr3s-readback 8192 ALLOT
CREATE _sr3s-item 32 ALLOT

: _sr3s-assert  ( flag -- )
    1 _sr3s-checks +!
    0= IF
        1 _sr3s-fails +!
        ." STREAMS SR3 SUBSCRIPTION ASSERT " _sr3s-checks @ . CR
    THEN ;

: _sr3s-stack  ( -- )
    DEPTH DUP _sr3s-depth @ <> IF
        ." STREAMS SR3 SUBSCRIPTION STACK "
        _sr3s-depth @ . ." -> " DUP . CR .S CR
    THEN
    _sr3s-depth @ = _sr3s-assert ;

: _sr3s-status  ( actual expected -- )
    2DUP <> IF
        ." STREAMS SR3 SUBSCRIPTION STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _sr3s-assert _sr3s-stack ;

: _sr3s-rid-fill  ( byte rid -- ) RID-SIZE ROT FILL ;

\ An item identity: byte N first, so identities sort by N.
: _sr3s-item!  ( n destination -- )
    DUP 32 0x5A FILL C! ;

\ A fingerprint: byte N first, then VERSION.
: _sr3s-fingerprint!  ( n version destination -- )
    DUP 32 0x0F FILL TUCK 1+ C! C! ;

\ ---------------------------------------------------------------------
\ Store fixture
\ ---------------------------------------------------------------------

: _sr3s-statfs  ( buffer bytes vfs -- ior )
    2DROP
    DUP VFS-STATFS-SIZE 0 FILL
    1 OVER VSF.BSIZE !
    1 OVER VSF.FRSIZE !
    _sr3s-volume-free @ OVER VSF.BLOCKS !
    _sr3s-volume-free @ OVER VSF.BFREE !
    _sr3s-volume-free @ OVER VSF.BAVAIL !
    VFS-NAME-MAX SWAP VSF.NAMEMAX !
    0 ;

: _sr3s-setup-vfs  ( -- )
    VFS-RAM-OPS _sr3s-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _sr3s-binding VFS-BINDING-DESC-SIZE MOVE
    _sr3s-ops _sr3s-binding VB.OPS !
    ['] _sr3s-statfs _sr3s-ops VFS-OP-STATFS CELLS + !
    _sr3s-binding VB.CAPS @ VFS-CAP-STATFS OR _sr3s-binding VB.CAPS !
    _SSP-MAX-SIGNED _sr3s-volume-free !
    4194304 A-XMEM ARENA-NEW
    DUP 0= _sr3s-assert DROP _sr3s-arena !
    _sr3s-arena @ _sr3s-binding 0 VFS-NEW
    _sr3s-ior ! _sr3s-vfs !
    _sr3s-ior @ 0= _sr3s-assert
    _sr3s-vfs @ 0<> _sr3s-assert
    _sr3s-identity PERSIST-IDENTITY-SIZE 0x29 FILL
    _sr3s-identity _sr3s-authority RID-COPY
    0x41 _sr3s-feed-id _sr3s-rid-fill
    0x42 _sr3s-other-id _sr3s-rid-fill
    0x43 _sr3s-outbox-id _sr3s-rid-fill
    0x44 _sr3s-endpoint-id _sr3s-rid-fill
    0x45 _sr3s-endpoint-seal _sr3s-rid-fill
    0x46 _sr3s-described-id _sr3s-rid-fill ;

: _sr3s-open-a-with  ( audit-a audit-u -- status )
    S" /s3s-p" S" /s3s-s" S" /s3s-ra" S" /s3s-rb"
    _sr3s-identity _sr3s-segment-payload-max _sr3s-vfs @ 0 0
    _sr3s-guard-a 0 0 _sr3s-store-a PSTORE-INIT
        DUP IF NIP NIP EXIT THEN DROP
    _sr3s-record-buffer-a STREAMS-SPOOL-RECORD-BUFFER-MIN
        _sr3s-pwork-a PSTORE-WORK-INIT DUP IF NIP NIP EXIT THEN DROP
    _sr3s-store-a _sr3s-pwork-a PSTORE-PROVISION
        DUP IF NIP NIP EXIT THEN DROP
    _sr3s-store-a _sr3s-spool-a STREAMS-SPOOL-INIT
        DUP IF NIP NIP EXIT THEN DROP
    _sr3s-pwork-a _sr3s-spool-a _sr3s-work-a
        STREAMS-SPOOL-WORK-INIT DUP IF EXIT THEN DROP
    _sr3s-spool-a _sr3s-spool ! _sr3s-work-a _sr3s-work !
    _sr3s-spool-a _sr3s-work-a STREAMS-SPOOL-OPEN ;

: _sr3s-open-a  ( -- status )
    _sr3s-cold-audit-a _sr3s-cold-audit-u _sr3s-open-a-with ;

: _sr3s-open-b  ( -- status )
    S" /s3s-p" S" /s3s-s" S" /s3s-ra" S" /s3s-rb"
    _sr3s-identity _sr3s-segment-payload-max _sr3s-vfs @ 0 0
    _sr3s-guard-b 0 0 _sr3s-store-b PSTORE-INIT DUP IF EXIT THEN DROP
    _sr3s-record-buffer-b STREAMS-SPOOL-RECORD-BUFFER-MIN
        _sr3s-pwork-b PSTORE-WORK-INIT DUP IF EXIT THEN DROP
    _sr3s-store-b _sr3s-pwork-b PSTORE-PROVISION DUP IF EXIT THEN DROP
    _sr3s-store-b _sr3s-spool-b STREAMS-SPOOL-INIT DUP IF EXIT THEN DROP
    _sr3s-cold-audit-b _sr3s-cold-audit-u
        _sr3s-pwork-b _sr3s-spool-b _sr3s-work-b
        STREAMS-SPOOL-WORK-INIT DUP IF EXIT THEN DROP
    _sr3s-spool-b _sr3s-spool ! _sr3s-work-b _sr3s-work !
    _sr3s-spool-b _sr3s-work-b STREAMS-SPOOL-OPEN ;

\ The record of an active, enabled connector of DIRECTION and REVISION.
: _sr3s-connector-record!  ( rid direction revision -- )
    _sr3s-connector STREAMS-OPCONN-INIT STREAMS-OPREC-S-OK = _sr3s-assert
    _sr3s-connector SOPCONN.REVISION !
    _sr3s-connector SOPCONN.DIRECTION !
    _sr3s-connector SOPCONN.CONNECTOR-ID RID-COPY
    _sr3s-endpoint-id _sr3s-connector SOPCONN.ENDPOINT-ID RID-COPY
    _sr3s-endpoint-seal _sr3s-connector SOPCONN.ENDPOINT-SEAL RID-COPY
    301 _sr3s-connector SOPCONN.PROTOCOL !
    401 _sr3s-connector SOPCONN.PROFILE !
    STREAMS-OPCONN-ENDPOINT-PINNED
        _sr3s-connector SOPCONN.ENDPOINT-POLICY !
    100 _sr3s-connector SOPCONN.CONNECT-TIMEOUT-MS !
    500 _sr3s-connector SOPCONN.OPERATION-TIMEOUT-MS !
    100 _sr3s-connector SOPCONN.IDLE-TIMEOUT-MS !
    STREAMS-OPCONN-LIFECYCLE-ACTIVE _sr3s-connector SOPCONN.LIFECYCLE !
    1 _sr3s-connector SOPCONN.ENABLED !
    STREAMS-OPCONN-HEALTH-HEALTHY _sr3s-connector SOPCONN.HEALTH !
    _sr3s-connector STREAMS-OPCONN-SEAL STREAMS-OPREC-S-OK = _sr3s-assert ;

\ An active, enabled connector of DIRECTION and REVISION, without a
\ description.
: _sr3s-connector!  ( rid direction revision -- )
    _sr3s-connector-record!
    _sr3s-connector 0 0 _sr3s-spool @ _sr3s-work @
        STREAMS-SPOOL-CONNECTOR-PUT STREAMS-SPOOL-S-OK _sr3s-status ;

\ Describe the record as LABEL at URL: its endpoint seal names the URL.
: _sr3s-describe!  ( label-a label-u url-a url-u -- )
    2DUP _sr3s-connector SOPCONN.ENDPOINT-SEAL SHA3-256-HASH
    2 PICK OVER STREAMS-OPCONN-DESCRIPTION-SIZE _sr3s-description-u !
    _sr3s-description STREAMS-OPCONN-DESCRIPTION!
    _sr3s-connector STREAMS-OPCONN-SEAL STREAMS-OPREC-S-OK = _sr3s-assert ;

: _sr3s-put-described  ( -- status )
    _sr3s-connector _sr3s-description _sr3s-description-u @
        _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CONNECTOR-PUT ;

: _sr3s-stored@  ( rid -- status )
    _sr3s-stored _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CONNECTOR@ ;

: _sr3s-next  ( after -- status )
    _sr3s-stored _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CONNECTOR-NEXT ;

: _sr3s-remove  ( rid revision -- status )
    _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CONNECTOR-REMOVE ;

\ ---------------------------------------------------------------------
\ Refresh tables
\ ---------------------------------------------------------------------

: _sr3s-clear  ( -- )
    0 _sr3s-latest-n ! 0 _sr3s-departed-n ! 0 _sr3s-returned-n ! ;

\ Append latest item N with fingerprint version V, first listed at MS.
: _sr3s-latest+  ( n v ms -- )
    _sr3s-latest-n @ STREAMS-OPLATEST-ENTRY-SIZE * _sr3s-latest +
    >R
    R@ STREAMS-OPLATEST-FIRST-MS + !
    OVER SWAP R@ STREAMS-OPLATEST-FINGERPRINT + _sr3s-fingerprint!
    R> STREAMS-OPLATEST-ITEM + _sr3s-item!
    1 _sr3s-latest-n +! ;

\ Append departure N, version V, first and last listed at FIRST and LAST.
: _sr3s-departed+  ( n v first last -- )
    _sr3s-departed-n @ STREAMS-SPOOL-DEPARTED-ENTRY-SIZE *
        _sr3s-departed + >R
    R@ STREAMS-SPOOL-DEPARTED-LAST-MS + !
    R@ STREAMS-SPOOL-DEPARTED-FIRST-MS + !
    OVER SWAP R@ STREAMS-SPOOL-DEPARTED-FINGERPRINT + _sr3s-fingerprint!
    R> STREAMS-SPOOL-DEPARTED-ITEM + _sr3s-item!
    1 _sr3s-departed-n +! ;

: _sr3s-returned+  ( n -- )
    _sr3s-returned-n @ STREAMS-SPOOL-RETURNED-ENTRY-SIZE *
        _sr3s-returned + _sr3s-item!
    1 _sr3s-returned-n +! ;

\ The commit of the tables for CONNECTOR, REVISION, NOW and OUTCOME,
\ with a cursor and title of the fixture's own bytes.
: _sr3s-commit!  ( connector revision now outcome cursor-a cursor-u title-a title-u -- )
    _sr3s-commit STREAMS-SPOOL-SUBSCRIPTION-INIT
        STREAMS-SPOOL-S-OK = _sr3s-assert
    _sr3s-commit SPOOLSUB.TITLE-U ! _sr3s-commit SPOOLSUB.TITLE-A !
    _sr3s-commit SPOOLSUB.CURSOR-U ! _sr3s-commit SPOOLSUB.CURSOR-A !
    _sr3s-commit SPOOLSUB.OUTCOME !
    _sr3s-commit SPOOLSUB.NOW-MS !
    _sr3s-commit SPOOLSUB.REVISION !
    _sr3s-commit SPOOLSUB.CONNECTOR-ID RID-COPY
    _sr3s-latest _sr3s-commit SPOOLSUB.LATEST-A !
    _sr3s-latest-n @ STREAMS-OPLATEST-ENTRY-SIZE *
        _sr3s-commit SPOOLSUB.LATEST-U !
    _sr3s-departed _sr3s-commit SPOOLSUB.DEPARTED-A !
    _sr3s-departed-n @ _sr3s-commit SPOOLSUB.DEPARTED-N !
    _sr3s-returned _sr3s-commit SPOOLSUB.RETURNED-A !
    _sr3s-returned-n @ _sr3s-commit SPOOLSUB.RETURNED-N ! ;

: _sr3s-publish  ( -- status )
    _sr3s-commit _sr3s-spool @ _sr3s-work @
    STREAMS-SPOOL-SUBSCRIPTION-COMMIT ;

: _sr3s-head@  ( connector -- status )
    _sr3s-head _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-SUBSCRIPTION@ ;

\ Whether the head's blob BLOB holds exactly the bytes A U.
: _sr3s-blob=  ( a u blob -- flag )
    OVER 8192 > IF DROP 2DROP 0 EXIT THEN
    DUP PBLOB-TOTAL@ 2 PICK <> IF DROP 2DROP 0 EXIT THEN
    0 2 PICK _sr3s-readback _sr3s-spool @ _sr3s-work @
        STREAMS-SPOOL-BLOB-READ
    STREAMS-SPOOL-S-OK <> IF 2DROP 0 EXIT THEN
    _sr3s-readback OVER COMPARE 0= ;

\ The departed row of item N: its status, and its value in _sr3s-value.
: _sr3s-departed@  ( n -- status )
    _sr3s-item _sr3s-item!
    _sr3s-feed-id _sr3s-item _sr3s-value _sr3s-spool @ _sr3s-work @
        STREAMS-SPOOL-DEPARTED@ ;

: _sr3s-seen-count  ( -- n )
    _sr3s-capacity _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CAPACITY
        STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-work @ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT @ ;

\ ---------------------------------------------------------------------
\ Cases
\ ---------------------------------------------------------------------

: _sr3s-test-first-land  ( -- )
    _sr3s-open-a STREAMS-SPOOL-S-ABSENT _sr3s-status
    _sr3s-authority 0 0 0 _sr3s-spool @ _sr3s-work @
        STREAMS-SPOOL-PROVISION STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-feed-id STREAMS-OPCONN-DIRECTION-INGRESS 1 _sr3s-connector!
    _sr3s-other-id STREAMS-OPCONN-DIRECTION-INGRESS 1 _sr3s-connector!
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status

    \ The first refresh: items 10, 20 and 30.
    _sr3s-clear
    10 1 1000 _sr3s-latest+ 20 1 1000 _sr3s-latest+ 30 1 1000 _sr3s-latest+
    _sr3s-feed-id 1 1000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-one" S" First title" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 1 = _sr3s-assert
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 1 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.ITEM-COUNT @ 3 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.CONTENT-MS @ 1000 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.COMMITTED-MS @ 1000 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.OUTCOME @
        STREAMS-OPCHECKPOINT-OUTCOME-CONTENT = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.FLAGS @ 0= _sr3s-assert
    S" etag-one" _sr3s-head SOPCHECKPOINT.CURSOR-BLOB _sr3s-blob=
        _sr3s-assert
    S" First title" _sr3s-head SOPCHECKPOINT.TITLE-BLOB _sr3s-blob=
        _sr3s-assert
    _sr3s-latest 3 STREAMS-OPLATEST-ENTRY-SIZE *
        _sr3s-head SOPCHECKPOINT.LATEST-BLOB _sr3s-blob= _sr3s-assert
    _sr3s-seen-count 0= _sr3s-assert
    _sr3s-stack ;

: _sr3s-test-change-and-departure  ( -- )
    \ Item 10 departs, 20 changes, 30 stays and 40 is new.
    _sr3s-clear
    20 2 1000 _sr3s-latest+ 30 1 1000 _sr3s-latest+ 40 1 2000 _sr3s-latest+
    10 1 1000 1000 _sr3s-departed+
    _sr3s-feed-id 1 2000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-two" S" Second title" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 2 = _sr3s-assert
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 2 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.FLAGS @
        STREAMS-OPCHECKPOINT-F-HAS-PRIOR = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.RECORD-REVISION @ 2 = _sr3s-assert
    S" Second title" _sr3s-head SOPCHECKPOINT.TITLE-BLOB _sr3s-blob=
        _sr3s-assert
    10 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-value STREAMS-OI-SEEN-VALUE-FIRST-MS@ 1000 = _sr3s-assert
    _sr3s-value STREAMS-OI-SEEN-VALUE-LAST-MS@ 1000 = _sr3s-assert
    _sr3s-value STREAMS-OI-SEEN-VALUE-FINGERPRINT C@ 10 = _sr3s-assert
    20 _sr3s-departed@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-seen-count 1 = _sr3s-assert
    _sr3s-stack ;

: _sr3s-test-not-modified  ( -- )
    _sr3s-clear
    _sr3s-feed-id 1 3000 STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED
        S" etag-three" 0 0 _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 2 = _sr3s-assert
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 2 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.COMMITTED-MS @ 3000 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.CONTENT-MS @ 2000 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.OUTCOME @
        STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.ITEM-COUNT @ 3 = _sr3s-assert
    S" etag-three" _sr3s-head SOPCHECKPOINT.CURSOR-BLOB _sr3s-blob=
        _sr3s-assert
    S" Second title" _sr3s-head SOPCHECKPOINT.TITLE-BLOB _sr3s-blob=
        _sr3s-assert

    \ A subscription with no content yet has nothing to be unchanged.
    _sr3s-other-id 1 3000 STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED
        S" etag" 0 0 _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-INVALID _sr3s-status
    _sr3s-other-id _sr3s-head@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-stack ;

: _sr3s-test-return  ( -- )
    \ Item 10 comes back; 30 departs.
    _sr3s-clear
    10 1 1000 _sr3s-latest+ 20 2 1000 _sr3s-latest+ 40 1 2000 _sr3s-latest+
    30 1 1000 2000 _sr3s-departed+
    10 _sr3s-returned+
    _sr3s-feed-id 1 4000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-four" S" Fourth" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 3 = _sr3s-assert
    10 _sr3s-departed@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    30 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-value STREAMS-OI-SEEN-VALUE-LAST-MS@ 2000 = _sr3s-assert
    _sr3s-seen-count 1 = _sr3s-assert
    _sr3s-stack ;

: _sr3s-test-refusals  ( -- )
    \ Latest items out of order.
    _sr3s-clear
    20 2 1000 _sr3s-latest+ 10 1 1000 _sr3s-latest+
    _sr3s-feed-id 1 5000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" e" S" t" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-INVALID _sr3s-status
    \ A departure the latest items still list.
    _sr3s-clear
    10 1 1000 _sr3s-latest+
    10 1 1000 1000 _sr3s-departed+
    _sr3s-feed-id 1 5000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" e" S" t" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-INVALID _sr3s-status
    \ A return the latest items do not list.
    _sr3s-clear
    10 1 1000 _sr3s-latest+ 20 _sr3s-returned+
    _sr3s-feed-id 1 5000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" e" S" t" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-INVALID _sr3s-status
    \ "Not modified" with items.
    _sr3s-clear
    10 1 1000 _sr3s-latest+
    _sr3s-feed-id 1 5000 STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED
        S" e" 0 0 _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-INVALID _sr3s-status
    \ A stale revision, and an egress connector.
    _sr3s-clear
    _sr3s-feed-id 2 5000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" e" S" t" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-CONFLICT _sr3s-status
    _sr3s-outbox-id STREAMS-OPCONN-DIRECTION-EGRESS 1 _sr3s-connector!
    _sr3s-outbox-id 1 5000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" e" S" t" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-CONFLICT _sr3s-status
    \ None of them changed the subscription.
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 3 = _sr3s-assert
    _sr3s-stack ;

\ A described connector reads back with its description; the endpoint must
\ be the one the seal names, the store alone fills the description's
\ fields, a new revision may name a new endpoint, and connectors list in
\ identity order.
: _sr3s-test-connectors  ( -- )
    _sr3s-described-id STREAMS-OPCONN-DIRECTION-INGRESS 1
        _sr3s-connector-record!
    S" Example" S" https://example.test/a" _sr3s-describe!
    _sr3s-put-described STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-described-id _sr3s-stored@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.DESCRIPTION-U @
        _sr3s-description-u @ = _sr3s-assert
    _sr3s-description _sr3s-description-u @
        _sr3s-stored SOPCONN.DESCRIPTION-BLOB _sr3s-blob= _sr3s-assert

    \ An endpoint the seal does not name.
    _sr3s-described-id STREAMS-OPCONN-DIRECTION-INGRESS 2
        _sr3s-connector-record!
    S" Example" S" https://example.test/b" _sr3s-describe!
    S" https://example.test/a" _sr3s-connector SOPCONN.ENDPOINT-SEAL
        SHA3-256-HASH
    _sr3s-connector STREAMS-OPCONN-SEAL STREAMS-OPREC-S-OK = _sr3s-assert
    _sr3s-put-described STREAMS-SPOOL-S-INVALID _sr3s-status
    \ A record that already names a description.
    _sr3s-stored _sr3s-connector STREAMS-OPCONN-SIZE MOVE
    2 _sr3s-connector SOPCONN.REVISION !
    _sr3s-connector STREAMS-OPCONN-SEAL STREAMS-OPREC-S-OK = _sr3s-assert
    _sr3s-put-described STREAMS-SPOOL-S-INVALID _sr3s-status

    \ A new revision, renamed, at a new endpoint.
    _sr3s-described-id STREAMS-OPCONN-DIRECTION-INGRESS 2
        _sr3s-connector-record!
    S" Renamed" S" https://example.test/b" _sr3s-describe!
    _sr3s-put-described STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-described-id _sr3s-stored@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.REVISION @ 2 = _sr3s-assert
    _sr3s-description _sr3s-description-u @
        _sr3s-stored SOPCONN.DESCRIPTION-BLOB _sr3s-blob= _sr3s-assert

    \ Identity order: 0x41, 0x42, 0x43, 0x46, then the end.
    0 _sr3s-next STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.CONNECTOR-ID C@ 0x41 = _sr3s-assert
    _sr3s-stored SOPCONN.CONNECTOR-ID _sr3s-cursor-id RID-COPY
    _sr3s-cursor-id _sr3s-next STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.CONNECTOR-ID C@ 0x42 = _sr3s-assert
    _sr3s-stored SOPCONN.CONNECTOR-ID _sr3s-cursor-id RID-COPY
    _sr3s-cursor-id _sr3s-next STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.CONNECTOR-ID C@ 0x43 = _sr3s-assert
    _sr3s-stored SOPCONN.CONNECTOR-ID _sr3s-cursor-id RID-COPY
    _sr3s-cursor-id _sr3s-next STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.CONNECTOR-ID C@ 0x46 = _sr3s-assert
    _sr3s-stored SOPCONN.CONNECTOR-ID _sr3s-cursor-id RID-COPY
    _sr3s-cursor-id _sr3s-next STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-stack ;

\ A refresh lists 64 items, the next one none of them: their departures
\ take more than one transaction, and the head commits after them.
: _sr3s-test-large-departure  ( -- )
    _sr3s-clear
    _SR3S-ITEMS 0 DO 100 I + 1 6000 _sr3s-latest+ LOOP
    10 1 1000 4000 _sr3s-departed+
    20 2 1000 4000 _sr3s-departed+
    40 1 2000 4000 _sr3s-departed+
    _sr3s-feed-id 1 6000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-six" S" Sixth" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-seen-count 4 = _sr3s-assert

    _sr3s-clear
    5 1 7000 _sr3s-latest+
    _SR3S-ITEMS 0 DO 100 I + 1 6000 6000 _sr3s-departed+ LOOP
    _sr3s-feed-id 1 7000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-seven" S" Seventh" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 5 = _sr3s-assert
    _sr3s-seen-count _SR3S-ITEMS 4 + = _sr3s-assert
    100 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    163 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-value STREAMS-OI-SEEN-VALUE-LAST-MS@ 6000 = _sr3s-assert
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ITEM-COUNT @ 1 = _sr3s-assert
    _sr3s-stack ;

\ With the volume short of room, a refresh is refused with its bytes and
\ changes nothing; the longest unseen rows are then due and go first.
: _sr3s-test-room-pressure  ( -- )
    _sr3s-work @ _SSPW-STORE-BYTES 16 + _sr3s-volume-free !
    _sr3s-clear
    5 1 7000 _sr3s-latest+ 6 1 8000 _sr3s-latest+
    _sr3s-feed-id 1 8000 STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        S" etag-eight" S" Eighth" _sr3s-commit!
    _sr3s-publish STREAMS-SPOOL-S-FULL-BYTES _sr3s-status
    _sr3s-capacity _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-CAPACITY
        STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-capacity SPOOLCAP.ROOM-NEEDED @ 0> _sr3s-assert
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 5 = _sr3s-assert

    \ The oldest departed rows, last listed at 2000 (item 30) go first.
    _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-DEPARTED-CLEANUP
        STREAMS-SPOOL-S-OK _sr3s-status
    30 _sr3s-departed@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    10 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-seen-count _SR3S-ITEMS 3 + = _sr3s-assert
    _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-DEPARTED-CLEANUP
        STREAMS-SPOOL-S-OK _sr3s-status
    10 _sr3s-departed@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    100 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status

    \ With room again, the refresh commits and the need ends.
    _SSP-MAX-SIGNED _sr3s-volume-free !
    _sr3s-publish STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-commit SPOOLSUB.ORDER @ 6 = _sr3s-assert
    _sr3s-spool @ _sr3s-work @ STREAMS-SPOOL-DEPARTED-CLEANUP
        STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-stack ;

\ A fresh process opens the store, audits it and reads the subscription.
: _sr3s-test-cold-reopen  ( -- )
    _sr3s-open-b STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-head SOPCHECKPOINT.ORDER @ 6 = _sr3s-assert
    _sr3s-head SOPCHECKPOINT.ITEM-COUNT @ 2 = _sr3s-assert
    S" Eighth" _sr3s-head SOPCHECKPOINT.TITLE-BLOB _sr3s-blob=
        _sr3s-assert
    _sr3s-latest 2 STREAMS-OPLATEST-ENTRY-SIZE *
        _sr3s-head SOPCHECKPOINT.LATEST-BLOB _sr3s-blob= _sr3s-assert
    100 _sr3s-departed@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-other-id _sr3s-head@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-stack ;

\ Removing connectors: an egress one and a wrong revision are refused; a
\ connector without a subscription goes alone; the feed's subscription
\ goes with it, its departed rows over several transactions; and a cold
\ reopen audits what is left.
: _sr3s-test-remove  ( -- )
    _sr3s-feed-id 2 _sr3s-remove STREAMS-SPOOL-S-CONFLICT _sr3s-status
    _sr3s-outbox-id 1 _sr3s-remove STREAMS-SPOOL-S-CONFLICT _sr3s-status
    _sr3s-seen-count 64 = _sr3s-assert
    _sr3s-other-id 1 _sr3s-remove STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-other-id _sr3s-stored@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-feed-id 1 _sr3s-remove STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-feed-id _sr3s-stored@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-feed-id _sr3s-head@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    100 _sr3s-departed@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    _sr3s-seen-count 0= _sr3s-assert
    \ A work without an audit span opens the store only once it has the
    \ span the store asks for.
    0 0 _sr3s-open-a-with STREAMS-SPOOL-S-CAPACITY _sr3s-status
    _sr3s-work-a STREAMS-SPOOL-AUDIT-NEED@
        STREAMS-SPOOL-S-OK = _sr3s-assert
    DUP 0> _sr3s-assert _sr3s-cold-audit-u <= _sr3s-assert
    _sr3s-open-a STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-described-id _sr3s-stored@ STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.REVISION @ 2 = _sr3s-assert
    _sr3s-feed-id _sr3s-stored@ STREAMS-SPOOL-S-NOT-FOUND _sr3s-status
    0 _sr3s-next STREAMS-SPOOL-S-OK _sr3s-status
    _sr3s-stored SOPCONN.CONNECTOR-ID C@ 0x43 = _sr3s-assert
    _sr3s-stack ;

: _SR3S-RUN  ( -- )
    0 _sr3s-fails ! 0 _sr3s-checks !
    DEPTH _sr3s-depth !
    _sr3s-setup-vfs
    _sr3s-test-first-land
    _sr3s-test-change-and-departure
    _sr3s-test-not-modified
    _sr3s-test-return
    _sr3s-test-refusals
    _sr3s-test-connectors
    _sr3s-test-large-departure
    _sr3s-test-room-pressure
    _sr3s-test-cold-reopen
    _sr3s-test-remove
    _sr3s-vfs @ VFS-DESTROY
    _sr3s-stack
    _sr3s-fails @ 0= IF
        ." STREAMS SR3 SUBSCRIPTION PASS " _sr3s-checks @ . CR
    ELSE
        ." STREAMS SR3 SUBSCRIPTION FAIL "
        _sr3s-fails @ . ." /" _sr3s-checks @ . CR
    THEN ;
