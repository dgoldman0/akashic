\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ streams-fsrc.f - Streams feed sources contracts
\
\ The feed sources owner over the feed connector contract's scripted port,
\ RAM volume and recorded feeds: a store provisioned on first open, sources
\ added with their labels and URLs, refreshes run one at a time through an
\ external I/O service with their items as events newest first, a source
\ changed, disabled and removed, and a reopen whose cards need no fetch and
\ whose refresh-on-open finds nothing new.

PROVIDED akashic-streams-fsrc-gate

REQUIRE streams-feedc.f

VARIABLE _fsc-fails
VARIABLE _fsc-checks
VARIABLE _fsc-depth
VARIABLE _fsc-ticks

CREATE _fsc-owner FEEDSRC-SIZE ALLOT
CREATE _fsc-service XIO-SERVICE-SIZE ALLOT

: _fsc-assert  ( flag -- )
    1 _fsc-checks +!
    0= IF
        1 _fsc-fails +!
        ." STREAMS FSRC ASSERT " _fsc-checks @ . CR
    THEN ;

: _fsc-stack  ( -- )
    DEPTH DUP _fsc-depth @ <> IF
        ." STREAMS FSRC STACK " _fsc-depth @ . ." -> " DUP . CR .S CR
    THEN
    _fsc-depth @ = _fsc-assert ;

: _fsc-status  ( actual expected -- )
    2DUP <> IF
        ." STREAMS FSRC STATUS actual/expected " 2DUP SWAP . . CR
    THEN
    = _fsc-assert _fsc-stack ;

: _fsc-open  ( -- status )
    S" /" _fcc-vfs @ 0 _fsc-owner FEEDSRC-OPEN ;

: _fsc-online  ( -- )
    _fsc-owner ['] _fcc-bind ['] _fcc-release _fsc-owner FEEDSRC-BINDING!
        FEEDSRC-S-OK _fsc-status
    _fsc-service 77 1 _fsc-owner FEEDSRC-SERVICE!
        FEEDSRC-S-OK _fsc-status ;

\ Run the service and the owner at NOW until nothing is fetching or
\ queued.
: _fsc-pump  ( now -- )
    0 _fcc-sent-u ! _fcc-sent _FCC-SENT-CAP 0 FILL
    0 _fsc-ticks !
    BEGIN
        _fsc-service XIO-TICK
        DUP _fsc-owner FEEDSRC-TICK DROP
        1 _fsc-ticks +!
        _fsc-owner FEEDSRC-IDLE? _fsc-ticks @ 100000 >= OR
    UNTIL
    DROP _fsc-owner FEEDSRC-IDLE? _fsc-assert ;

: _fsc-source  ( index -- source ) _fsc-owner FEEDSRC-SOURCE ;

\ How many events carry MARK.
: _fsc-marked  ( mark -- n )
    0 _fsc-owner FEEDSRC-EVENT-COUNT@ 0 ?DO
        I _fsc-owner FEEDSRC-EVENT NIP FEEDC-ITEM.MARK @
        2 PICK = IF 1+ THEN
    LOOP
    NIP ;

: _fsc-test-first-open  ( -- )
    _fsc-service XIO-SERVICE-INIT XIO-S-OK _fsc-status
    _fsc-owner FEEDSRC-INIT
    _fsc-open FEEDSRC-S-OK _fsc-status
    _fsc-owner FEEDSRC-STATE@ FEEDSRC-STATE-OPEN = _fsc-assert
    _fsc-owner FEEDSRC-COUNT@ 0= _fsc-assert
    \ Without a binding and a service, nothing refreshes.
    S" Example RSS" S" https://example.test/rss" -1 500 _fsc-owner
        FEEDSRC-ADD SWAP 0= _fsc-assert FEEDSRC-S-OK _fsc-status
    0 _fsc-owner FEEDSRC-REFRESH FEEDSRC-S-OFFLINE _fsc-status
    _fsc-online
    S" Example Atom" S" https://example.test/atom" 0 600 _fsc-owner
        FEEDSRC-ADD SWAP 1 = _fsc-assert FEEDSRC-S-OK _fsc-status
    \ A URL the HTTP resource does not take is refused.
    S" Plain" S" http://example.test/plain" 0 700 _fsc-owner
        FEEDSRC-ADD SWAP -1 = _fsc-assert FEEDSRC-S-INVALID _fsc-status
    _fsc-owner FEEDSRC-COUNT@ 2 = _fsc-assert
    0 _fsc-source FSRC-LABEL$ S" Example RSS" COMPARE 0= _fsc-assert
    0 _fsc-source FSRC-URL$ S" https://example.test/rss" COMPARE 0=
        _fsc-assert
    0 _fsc-source FSRC-ENABLED? _fsc-assert
    0 _fsc-source FSRC-REFRESH-ON-OPEN? _fsc-assert
    1 _fsc-source FSRC-REFRESH-ON-OPEN? 0= _fsc-assert
    0 _fsc-source FSRC.HEAD-PRESENT @ 0= _fsc-assert
    _fsc-stack ;

\ Two refreshes in turn: the RSS base, then the Atom update; their items
\ are the events, the later refresh's first.
: _fsc-test-refresh  ( -- )
    S" application/rss+xml" _fcc-type! 1 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    0 _fsc-owner FEEDSRC-REFRESH FEEDSRC-S-OK _fsc-status
    0 _fsc-source FSRC-PENDING? _fsc-assert
    1000 _fsc-pump
    0 _fsc-source FSRC.LAST-OUTCOME @ FEEDC-O-CONTENT = _fsc-assert
    0 _fsc-source FSRC.HEAD-PRESENT @ _fsc-assert
    0 _fsc-source FSRC.ORDER @ 1 = _fsc-assert
    0 _fsc-source FSRC-TITLE$ S" Café 東京 status" COMPARE 0= _fsc-assert
    _fsc-owner FEEDSRC-EVENT-COUNT@ 2 = _fsc-assert

    S" application/atom+xml" _fcc-type! 2 _fcc-etag!
    _fcc-atom-update-a @ _fcc-atom-update-u @ _fcc-respond
    1 _fsc-owner FEEDSRC-REFRESH FEEDSRC-S-OK _fsc-status
    2000 _fsc-pump
    1 _fsc-source FSRC.LAST-OUTCOME @ FEEDC-O-CONTENT = _fsc-assert
    _fsc-owner FEEDSRC-EVENT-COUNT@ 5 = _fsc-assert
    FEEDC-MARK-NEW _fsc-marked 5 = _fsc-assert
    0 _fsc-owner FEEDSRC-EVENT FEEDC-ITEM.FIRST-MS @ 2000 = _fsc-assert
        1 = _fsc-assert
    4 _fsc-owner FEEDSRC-EVENT FEEDC-ITEM.FIRST-MS @ 1000 = _fsc-assert
        0= _fsc-assert
    5 _fsc-owner FEEDSRC-EVENT 0= _fsc-assert -1 = _fsc-assert
    _fsc-stack ;

\ A changed label is the source's next revision; a disabled source does
\ not refresh; a removed source takes its items with it.
: _fsc-test-change  ( -- )
    S" Renamed RSS" S" https://example.test/rss" -1 3000 0 _fsc-owner
        FEEDSRC-EDIT FEEDSRC-S-OK _fsc-status
    0 _fsc-source FSRC-REVISION 2 = _fsc-assert
    0 _fsc-source FSRC-LABEL$ S" Renamed RSS" COMPARE 0= _fsc-assert
    0 _fsc-source FSRC.ORDER @ 1 = _fsc-assert
    0 3100 1 _fsc-owner FEEDSRC-ENABLE! FEEDSRC-S-OK _fsc-status
    1 _fsc-source FSRC-ENABLED? 0= _fsc-assert
    1 _fsc-owner FEEDSRC-REFRESH FEEDSRC-S-DISABLED _fsc-status
    -1 3200 1 _fsc-owner FEEDSRC-ENABLE! FEEDSRC-S-OK _fsc-status
    1 _fsc-source FSRC-ENABLED? _fsc-assert
    1 _fsc-source FSRC-REVISION 3 = _fsc-assert
    \ The renamed source refreshes under its new revision.
    S" application/rss+xml" _fcc-type! 3 _fcc-etag!
    _fcc-rss-update-a @ _fcc-rss-update-u @ _fcc-respond
    0 _fsc-owner FEEDSRC-REFRESH FEEDSRC-S-OK _fsc-status
    4000 _fsc-pump
    0 _fsc-source FSRC.LAST-OUTCOME @ FEEDC-O-CONTENT = _fsc-assert
    0 _fsc-source FSRC.ORDER @ 2 = _fsc-assert
    1 _fsc-owner FEEDSRC-REMOVE FEEDSRC-S-OK _fsc-status
    _fsc-owner FEEDSRC-COUNT@ 1 = _fsc-assert
    _fsc-owner FEEDSRC-EVENT-COUNT@ 3 = _fsc-assert
    FEEDC-MARK-NEW _fsc-marked 1 = _fsc-assert
    _fsc-stack ;

\ A reopen lists the source with its card from the store; its refresh on
\ opening finds nothing new.
: _fsc-test-reopen  ( -- )
    _fsc-owner FEEDSRC-CLOSE FEEDSRC-S-OK _fsc-status
    _fsc-owner FEEDSRC-STATE@ FEEDSRC-STATE-CLOSED = _fsc-assert
    _fsc-owner FEEDSRC-INIT
    _fsc-open FEEDSRC-S-OK _fsc-status
    _fsc-owner FEEDSRC-COUNT@ 1 = _fsc-assert
    0 _fsc-source FSRC-LABEL$ S" Renamed RSS" COMPARE 0= _fsc-assert
    0 _fsc-source FSRC.ORDER @ 2 = _fsc-assert
    0 _fsc-source FSRC.COMMITTED-MS @ 4000 = _fsc-assert
    0 _fsc-source FSRC-TITLE$ S" Café 東京 status" COMPARE 0= _fsc-assert
    _fsc-owner FEEDSRC-EVENT-COUNT@ 0= _fsc-assert
    _fsc-online
    _fsc-owner FEEDSRC-REFRESH-ON-OPEN 1 = _fsc-assert
    4 _fcc-etag!
    _fcc-rss-update-a @ _fcc-rss-update-u @ _fcc-respond
    5000 _fsc-pump
    S" If-None-Match" _fcc-asked? 0= _fsc-assert
    _fsc-owner FEEDSRC-EVENT-COUNT@ 3 = _fsc-assert
    FEEDC-MARK-NEW _fsc-marked 0= _fsc-assert
    _fsc-owner FEEDSRC-CLOSE FEEDSRC-S-OK _fsc-status
    \ A read-only folder opens and takes no change.
    _fsc-owner FEEDSRC-INIT
    S" /" _fcc-vfs @ -1 _fsc-owner FEEDSRC-OPEN FEEDSRC-S-OK _fsc-status
    _fsc-owner FEEDSRC-COUNT@ 1 = _fsc-assert
    S" More" S" https://example.test/more" 0 6000 _fsc-owner
        FEEDSRC-ADD SWAP -1 = _fsc-assert FEEDSRC-S-READ-ONLY _fsc-status
    0 _fsc-owner FEEDSRC-REMOVE FEEDSRC-S-READ-ONLY _fsc-status
    _fsc-owner FEEDSRC-CLOSE FEEDSRC-S-OK _fsc-status
    _fsc-service XIO-SERVICE-FINI XIO-S-OK _fsc-status
    _fsc-stack ;

: _FSC-RUN  ( -- )
    0 _fsc-fails ! 0 _fsc-checks !
    0 _fcc-fails ! 0 _fcc-checks !
    DEPTH _fsc-depth ! DEPTH _fcc-depth !
    _fcc-setup-vfs
    _fcc-load-documents
    _fsc-test-first-open
    _fsc-test-refresh
    _fsc-test-change
    _fsc-test-reopen
    _fcc-vfs @ VFS-DESTROY
    _fsc-stack
    _fcc-fails @ _fsc-fails +!
    _fsc-fails @ 0= IF
        ." STREAMS FSRC PASS " _fsc-checks @ . CR
    ELSE
        ." STREAMS FSRC FAIL " _fsc-fails @ . ." /" _fsc-checks @ . CR
    THEN ;
