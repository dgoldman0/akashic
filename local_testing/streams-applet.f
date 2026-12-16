\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ streams-applet.f - Streams applet contracts over its feed sources
\
\ A Streams instance whose endpoint lends it a home folder on the feed
\ connector contract's RAM volume and an external I/O service, and whose
\ composition lends it the contract's scripted port: its sources are added
\ and changed through the user's actions and the connector capabilities,
\ refreshed through the service one at a time, and read back as events
\ through the event capabilities; a relaunch lists the sources from the
\ store and refreshes the one set to refresh as Streams opens; closing
\ Streams during a fetch cancels it.

PROVIDED akashic-streams-applet-gate

REQUIRE streams-feedc.f

VARIABLE _sac-fails
VARIABLE _sac-checks
VARIABLE _sac-depth
VARIABLE _sac-ticks
VARIABLE _sac-inst
VARIABLE _sac-req
VARIABLE _sac-volume
VARIABLE _sac-records
VARIABLE _sac-set
VARIABLE _sac-place
VARIABLE _sac-value
VARIABLE _sac-k
VARIABLE _sac-rss
VARIABLE _sac-atom

CREATE _sac-service XIO-SERVICE-SIZE ALLOT
CREATE _sac-endpoint IENDPOINT-SIZE ALLOT
CREATE _sac-binding STREAMS-FEED-BINDING-SIZE ALLOT
CREATE _sac-rref RREF-SIZE ALLOT
CREATE _sac-uri IRES-RREF-URI-MAX ALLOT
VARIABLE _sac-uri-u

: _sac-assert  ( flag -- )
    1 _sac-checks +!
    0= IF
        1 _sac-fails +!
        ." STREAMS APPLET ASSERT " _sac-checks @ . CR
    THEN ;

: _sac-stack  ( -- )
    DEPTH DUP _sac-depth @ <> IF
        ." STREAMS APPLET STACK " _sac-depth @ . ." -> " DUP . CR .S CR
    THEN
    _sac-depth @ = _sac-assert ;

: _sac-status  ( actual expected -- )
    2DUP <> IF
        ." STREAMS APPLET STATUS actual/expected " 2DUP SWAP . . CR
    THEN
    = _sac-assert _sac-stack ;

\ ---------------------------------------------------------------------
\ The instance's endpoint, places and binding
\ ---------------------------------------------------------------------

: _sac-service-for  ( id-a id-u caller context -- service | 0 )
    2DROP
    2DUP S" org.akashic.net.external-io" STR-STR= IF
        2DROP _sac-service EXIT
    THEN
    S" org.akashic.fs.places" STR-STR= IF _sac-set @ ELSE 0 THEN ;

\ The home is /records/own on the contract's RAM volume.
: _sac-places  ( -- )
    S" records" _fcc-vfs @ VFS-MKDIR 0= _sac-assert
    S" /records" _fcc-vfs @ VFS-CD? 0= _sac-assert
    S" own" _fcc-vfs @ VFS-MKDIR 0= _sac-assert
    S" /" _fcc-vfs @ VFS-CD? 0= _sac-assert
    S" va" PLACES-VOLUME 0= _sac-assert _sac-volume !
    _fcc-vfs @ _sac-volume @ PVOL-ATTACH 0= _sac-assert
    S" records" S" /records" PLACE-WRITABLE _sac-volume @ PLACES-DECLARE
        0= _sac-assert _sac-records !
    PLSET-NEW 0= _sac-assert _sac-set !
    PLACE-WRITABLE _sac-records @ _sac-set @ PLSET-GRANT
        0= _sac-assert _sac-place !
    PLACE-WRITABLE S" own" _sac-place @ _sac-set @ PLSET-GRANT-IN
        0= _sac-assert
    _sac-set @ PLSET-HOME! ;

\ The scripted port as a feed binding: no lease of its own to make.
: _sac-binding-new  ( -- context status ) 0 0 ;
: _sac-binding-free  ( context -- status ) DROP 0 ;

: _sac-binding-setup  ( -- )
    ['] _sac-binding-new _sac-binding STREAMS-FEED-BINDING-NEW + !
    ['] _fcc-bind _sac-binding STREAMS-FEED-BINDING-BIND + !
    ['] _fcc-release _sac-binding STREAMS-FEED-BINDING-RELEASE + !
    ['] _sac-binding-free _sac-binding STREAMS-FEED-BINDING-FREE + ! ;

\ ---------------------------------------------------------------------
\ An instance's life
\ ---------------------------------------------------------------------

\ A new instance, online when BOUND?, through its init callback.
: _sac-open  ( bound? -- )
    STREAMS-COMP-DESC CINST-NEW 0= _sac-assert _sac-inst !
    _sac-endpoint _sac-inst @ CINST.ENDPOINT !
    IF
        _sac-binding _sac-inst @ CINST-STATE STREAMS-FEED-BINDING-STATE!
            FEEDSRC-S-OK _sac-status
    THEN
    _sac-inst @ STREAMS-INIT-CB
    _sac-inst @ _STM-ACTIVATE
    _sac-stack ;

\ Close the instance as Desk does: ask until a fetch's cleanup has run,
\ shut down, finalize.
: _sac-close  ( -- )
    0 _sac-ticks !
    BEGIN
        0 _sac-inst @ STREAMS-REQUEST-CLOSE-CB APP-CLOSE-D-ALLOW <>
        _sac-ticks @ 1000 < AND
    WHILE
        _sac-service XIO-TICK 1 _sac-ticks +!
    REPEAT
    _sac-ticks @ 1000 < _sac-assert
    _sac-inst @ STREAMS-SHUTDOWN-CB
    _sac-inst @ CINST-STATE _STM-STATE-FINI
    _sac-inst @ CINST-FREE 0 _sac-inst !
    _sac-stack ;

\ Run the service and the instance until no fetch is under way or queued.
: _sac-pump  ( -- )
    0 _fcc-sent-u ! _fcc-sent _FCC-SENT-CAP 0 FILL
    0 _sac-ticks !
    BEGIN
        _sac-service XIO-TICK
        _sac-inst @ STREAMS-TICK-CB
        1 _sac-ticks +!
        _STM-FEEDS FEEDSRC-IDLE? _sac-ticks @ 100000 >= OR
    UNTIL
    _STM-FEEDS FEEDSRC-IDLE? _sac-assert ;

: _sac-source  ( index -- source ) _STM-FEEDS FEEDSRC-SOURCE ;

\ The index of the source labelled LABEL, or -1.  An instance lists its
\ sources in the order of their connectors' identities, so a relaunch
\ finds them by their labels.
: _sac-index-of  ( label-a label-u -- index )
    -1 _sac-k !
    _STM-SOURCE-COUNT 0 ?DO
        2DUP I _sac-source FSRC-LABEL$ COMPARE 0= IF
            _sac-k @ 0< IF I _sac-k ! THEN
        THEN
    LOOP
    2DROP _sac-k @ ;

\ Find the two sources by their labels.
: _sac-find-both  ( -- )
    S" Example RSS" _sac-index-of DUP 0< 0= _sac-assert _sac-rss !
    S" Atom news" _sac-index-of DUP 0< 0= _sac-assert _sac-atom ! ;

\ ---------------------------------------------------------------------
\ Capability calls, made as the request bus makes them
\ ---------------------------------------------------------------------

: _sac-clear  ( -- )
    _sac-req @ CBR.ARGS CV-FREE
    _sac-req @ CBR.RESULT CV-FREE ;

: _sac-call  ( handler-xt -- status )
    >R _sac-req @ _sac-inst @ R> EXECUTE ;

: _sac-field  ( key-a key-u -- value ) _sac-req @ CBR.RESULT CV-MAP-FIND ;

: _sac-string=  ( value expected-a expected-u -- flag )
    2>R DUP CV-TYPE@ CV-T-STRING = IF
        DUP CV-DATA@ SWAP CV-LEN@ 2R> STR-STR=
    ELSE
        DROP 2R> 2DROP 0
    THEN ;

: _sac-int=  ( value n -- flag )
    SWAP DUP CV-TYPE@ CV-T-INT = IF CV-DATA@ = ELSE 2DROP 0 THEN ;

\ The resource of source INDEX at its revision, or at revision 0.
: _sac-rref-of  ( index exact? -- )
    _sac-rref RREF-INIT
    SWAP _sac-source DUP FSRC-ID _sac-rref RREF.ID RID-COPY
    FSRC-REVISION AND _sac-rref RREF.REVISION ! ;

: _sac-arg-rref  ( -- )
    _sac-rref _sac-req @ CBR.ARGS IRES-RREF! 0= _sac-assert ;

\ A map argument's slot KEY at INDEX.
: _sac-slot  ( key-a key-u index -- value )
    _sac-req @ CBR.ARGS CV-MAP-SLOT! 0= _sac-assert ;

: _sac-configure-args  ( label-a label-u url-a url-u on-open? new? -- )
    4 _sac-req @ CBR.ARGS CV-MAP! 0= _sac-assert
    IF
        S" resource" 0 _sac-slot CV-NULL!
    ELSE
        _sac-rref S" resource" 0 _sac-slot IRES-RREF! 0= _sac-assert
    THEN
    S" refresh_on_open" 3 _sac-slot CV-BOOL!
    S" url" 2 _sac-slot CV-STRING! 0= _sac-assert
    S" label" 1 _sac-slot CV-STRING! 0= _sac-assert ;

\ ---------------------------------------------------------------------
\ The cases
\ ---------------------------------------------------------------------

\ The first launch provisions the store in the home; a feed added through
\ the user's action is labelled with its host, and one added through the
\ configure capability with its own label.
: _sac-test-first-launch  ( -- )
    -1 _sac-open
    _STM-FEEDS-OPEN? _sac-assert
    _STM-FEED-ONLINE @ _sac-assert
    _STM-VIEW @ _STM-V-TIMELINE = _sac-assert
    _STM-SOURCE-COUNT 0= _sac-assert
    S" /records/own/streams-ops-p" _fcc-vfs @ VFS-RESOLVE? NIP 0= _sac-assert
    S" /streams-ops-p" _fcc-vfs @ VFS-RESOLVE? NIP 0<> _sac-assert
    S"   https://example.test/rss  " _STM-APPLY-SOURCE-ADD
    _STM-SOURCE-COUNT 1 = _sac-assert
    _STM-SOURCE-SELECTED @ 0= _sac-assert
    0 _sac-source FSRC-LABEL$ S" example.test" COMPARE 0= _sac-assert
    0 _sac-source FSRC-URL$ S" https://example.test/rss" COMPARE 0=
        _sac-assert
    0 _sac-source FSRC-REFRESH-ON-OPEN? 0= _sac-assert
    \ The configure capability adds a source that refreshes as Streams
    \ opens; its result is the new source's view, without its URL.
    _sac-clear
    S" Atom news" S" https://example.test/atom" -1 -1 _sac-configure-args
    ['] _STM-CAP-CONFIGURE-H _sac-call CBUS-S-OK _sac-status
    S" label" _sac-field S" Atom news" _sac-string= _sac-assert
    S" revision" _sac-field 1 _sac-int= _sac-assert
    S" state" _sac-field S" idle" _sac-string= _sac-assert
    S" url" _sac-field 0= _sac-assert
    _STM-SOURCE-COUNT 2 = _sac-assert
    1 _sac-source FSRC-REFRESH-ON-OPEN? _sac-assert
    \ A URL the HTTP resource does not take is refused, and nothing is
    \ added.
    _sac-clear
    S" Plain" S" http://example.test/plain" 0 -1 _sac-configure-args
    ['] _STM-CAP-CONFIGURE-H _sac-call CBUS-S-INVALID _sac-status
    _STM-SOURCE-COUNT 2 = _sac-assert
    _sac-stack ;

\ Refresh every source through the service: the items become the events,
\ newest first, marked New, and the cards show how each refresh went.
: _sac-test-refresh  ( -- )
    S" application/rss+xml" _fcc-type! 1 _fcc-etag!
    _fcc-rss-base-a @ _fcc-rss-base-u @ _fcc-respond
    0 _STM-SOURCE-SELECTED ! _STM-SOURCE-REFRESH-ACTION
    0 _sac-source FSRC-PENDING? _sac-assert
    _sac-pump
    0 _sac-source FSRC.LAST-OUTCOME @ FEEDC-O-CONTENT = _sac-assert
    _STM-EVENT-COUNT 2 = _sac-assert
    0 _STM-SOURCE-LAST-LINE$ S" refreshed  2 items  2 new  0 changed"
        COMPARE 0= _sac-assert
    0 _sac-source _STM-SOURCE-LATEST-LINE$ S" latest Café 東京 status"
        COMPARE 0= _sac-assert
    S" application/atom+xml" _fcc-type! 2 _fcc-etag!
    _fcc-atom-update-a @ _fcc-atom-update-u @ _fcc-respond
    1 _STM-SOURCE-SELECTED ! _STM-SOURCE-REFRESH-ACTION
    _sac-pump
    _STM-EVENT-COUNT 5 = _sac-assert
    0 _sac-k !
    _STM-EVENT-COUNT 0 ?DO
        I _STM-EVENT NIP FEEDC-ITEM.MARK @ FEEDC-MARK-NEW = IF
            1 _sac-k +!
        THEN
    LOOP
    _sac-k @ 5 = _sac-assert
    \ An event's card opens with its mark and its source's label.
    0 _STM-EVENT _STM-EVENT-HEAD$ S" New  " STR-STARTS? _sac-assert
    0 _STM-EVENT _STM-EVENT-HEAD$ 0 _STM-EVENT DROP FSRC-LABEL$
        STR-STR-CONTAINS _sac-assert
    \ The Timeline searches the events' titles, links and bodies.
    _STM-V-TIMELINE _STM-VIEW !
    S" Café" _STM-APPLY-SEARCH
    _STM-SEARCH-MATCH-N @ 0> _sac-assert
    _STM-EVENT-SELECTED @ S" Café" _STM-EVENT-MATCH? _sac-assert
    _sac-stack ;

\ A query's argument: its sources null, which names every source.
: _sac-sources-all  ( -- )
    1 _sac-req @ CBR.ARGS CV-MAP! 0= _sac-assert
    S" sources" 0 _sac-slot CV-NULL! ;

\ A query's argument: its sources the connector resource of source INDEX
\ alone, at revision 0; the list in _sac-value.
: _sac-sources-one  ( index -- )
    1 _sac-req @ CBR.ARGS CV-MAP! 0= _sac-assert
    0 _sac-rref-of
    S" sources" 0 _sac-slot DUP _sac-value !
    1 SWAP CV-LIST! 0= _sac-assert
    _sac-rref 0 _sac-value @ CV-LIST-NTH IRES-RREF! 0= _sac-assert ;

\ The event capabilities list each event's reference, its resource and
\ its source's, newest first, read an event by its reference, and find
\ events by their text; a query names the sources it asks about, or every
\ source.  The connector capabilities read a source's last refresh.
: _sac-test-event-caps  ( -- )
    _sac-clear _sac-sources-all
    ['] _STM-CAP-EVENT-QUERY-H _sac-call CBUS-S-OK _sac-status
    _sac-req @ CBR.RESULT CV-LEN@ 5 = _sac-assert
    0 _sac-req @ CBR.RESULT CV-LIST-NTH _sac-value !
    S" resource" _sac-value @ CV-MAP-FIND _sac-rref IRES-RREF@ IRES-S-OK _sac-status
    _sac-rref RREF.REVISION @ 1 = _sac-assert
    S" source" _sac-value @ CV-MAP-FIND _sac-rref IRES-RREF@ IRES-S-OK _sac-status
    _sac-rref RREF.ID 0 _STM-EVENT DROP FSRC-ID RID= _sac-assert
    \ Read the newest event by its reference.
    _sac-req @ CBR.ARGS CV-FREE
    _sac-value @ _sac-req @ CBR.ARGS CV-COPY 0= _sac-assert
    _sac-req @ CBR.RESULT CV-FREE
    ['] _STM-CAP-EVENT-READ-H _sac-call CBUS-S-OK _sac-status
    S" mark" _sac-field S" new" _sac-string= _sac-assert
    S" source_label" _sac-field 0 _STM-EVENT DROP FSRC-LABEL$ _sac-string=
        _sac-assert
    S" title" _sac-field CV-LEN@ 0> _sac-assert
    \ The same event under the other source is not found.
    0 _STM-FEEDS FEEDSRC-EVENT DROP 1 SWAP - 0 _sac-rref-of
    _sac-rref S" source" _sac-req @ CBR.ARGS CV-MAP-FIND IRES-RREF! 0= _sac-assert
    _sac-req @ CBR.RESULT CV-FREE
    ['] _STM-CAP-EVENT-READ-H _sac-call CBUS-S-NOT-FOUND _sac-status
    \ Search finds events by their text and gives their references.
    _sac-clear
    S" café" _sac-req @ CBR.ARGS CV-STRING! 0= _sac-assert
    ['] _STM-CAP-EVENT-SEARCH-H _sac-call CBUS-S-OK _sac-status
    S" scope" _sac-field S" latest-refresh" _sac-string= _sac-assert
    S" items" _sac-field DUP CV-LEN@ 0> _sac-assert
    0 SWAP CV-LIST-NTH S" source" ROT CV-MAP-FIND 0<> _sac-assert
    \ Every source, then one source: its connector alone, its events alone.
    _sac-clear _sac-sources-all
    ['] _STM-CAP-CONNECTOR-QUERY-H _sac-call CBUS-S-OK _sac-status
    _sac-req @ CBR.RESULT CV-LEN@ 2 = _sac-assert
    _sac-clear 0 _sac-sources-one
    ['] _STM-CAP-CONNECTOR-QUERY-H _sac-call CBUS-S-OK _sac-status
    _sac-req @ CBR.RESULT CV-LEN@ 1 = _sac-assert
    0 _sac-req @ CBR.RESULT CV-LIST-NTH _sac-rref IRES-RREF@ IRES-S-OK _sac-status
    _sac-rref RREF.ID 0 _sac-source FSRC-ID RID= _sac-assert
    _sac-clear 0 _sac-sources-one
    ['] _STM-CAP-EVENT-QUERY-H _sac-call CBUS-S-OK _sac-status
    _sac-req @ CBR.RESULT CV-LEN@ 2 = _sac-assert
    _sac-clear 1 _sac-sources-one
    ['] _STM-CAP-EVENT-QUERY-H _sac-call CBUS-S-OK _sac-status
    _sac-req @ CBR.RESULT CV-LEN@ 3 = _sac-assert
    \ A query naming a source the store does not hold is refused.
    _sac-clear 0 _sac-sources-one
    _sac-rref RREF.ID RID-SIZE 0 FILL 7 _sac-rref RREF.ID C!
    _sac-rref 0 _sac-value @ CV-LIST-NTH IRES-RREF! 0= _sac-assert
    ['] _STM-CAP-CONNECTOR-QUERY-H _sac-call CBUS-S-NOT-FOUND _sac-status
    _sac-clear
    0 0 _sac-rref-of _sac-arg-rref
    ['] _STM-CAP-CONNECTOR-READ-H _sac-call CBUS-S-OK _sac-status
    S" last_outcome" _sac-field S" content" _sac-string= _sac-assert
    S" item_count" _sac-field 2 _sac-int= _sac-assert
    S" latest_title" _sac-field S" Café 東京 status" _sac-string=
        _sac-assert
    _sac-clear
    _sac-stack ;

\ A disabled source refuses a refresh; a stale revision is refused; the
\ user's rename and refresh-on-open setting are new revisions.
: _sac-test-changes  ( -- )
    _sac-clear
    2 _sac-req @ CBR.ARGS CV-MAP! 0= _sac-assert
    0 -1 _sac-rref-of
    _sac-rref S" resource" 0 _sac-slot IRES-RREF! 0= _sac-assert
    0 S" enabled" 1 _sac-slot CV-BOOL!
    ['] _STM-CAP-SET-ENABLED-H _sac-call CBUS-S-OK _sac-status
    S" enabled" _sac-field CV-DATA@ 0= _sac-assert
    S" revision" _sac-field 2 _sac-int= _sac-assert
    0 _sac-source FSRC-ENABLED? 0= _sac-assert
    _sac-clear
    _sac-rref _sac-req @ CBR.ARGS IRES-RREF! 0= _sac-assert
    ['] _STM-CAP-REFRESH-H _sac-call CBUS-S-STALE-REVISION _sac-status
    _sac-clear
    0 -1 _sac-rref-of _sac-arg-rref
    ['] _STM-CAP-REFRESH-H _sac-call CBUS-S-INVALID _sac-status
    _sac-clear
    0 _STM-SOURCE-SELECTED ! _STM-SOURCE-TOGGLE
    0 _sac-source FSRC-ENABLED? _sac-assert
    0 _sac-source FSRC-REVISION 3 = _sac-assert
    S" Example RSS" _STM-APPLY-SOURCE-RENAME
    0 _sac-source FSRC-LABEL$ S" Example RSS" COMPARE 0= _sac-assert
    0 _sac-source FSRC-REVISION 4 = _sac-assert
    1 _STM-SOURCE-SELECTED ! _STM-SOURCE-ON-OPEN-TOGGLE
    1 _sac-source FSRC-REFRESH-ON-OPEN? 0= _sac-assert
    _STM-SOURCE-ON-OPEN-TOGGLE
    1 _sac-source FSRC-REFRESH-ON-OPEN? _sac-assert
    1 _sac-source FSRC-REVISION 3 = _sac-assert
    _sac-stack ;

\ A relaunch lists the sources from the store with their newest titles,
\ and refreshes the one set to refresh as Streams opens.
: _sac-test-relaunch  ( -- )
    _sac-close
    S" application/atom+xml" _fcc-type! 3 _fcc-etag!
    _fcc-atom-update-a @ _fcc-atom-update-u @ _fcc-respond
    -1 _sac-open
    _STM-SOURCE-COUNT 2 = _sac-assert
    _sac-find-both
    _sac-rss @ _sac-source FSRC-TITLE$ S" Café 東京 status" COMPARE 0=
        _sac-assert
    _sac-rss @ _STM-SOURCE-LAST-LINE$ S" last refreshed " STR-STARTS?
        _sac-assert
    _sac-atom @ _sac-source FSRC-PENDING? _sac-assert
    _sac-rss @ _sac-source FSRC-PENDING? 0= _sac-assert
    _sac-pump
    _sac-atom @ _sac-source FSRC.LAST-OUTCOME @ FEEDC-O-CONTENT =
        _sac-assert
    _STM-EVENT-COUNT 3 = _sac-assert
    \ Nothing it lists is new since the last launch.
    0 _sac-k !
    _STM-EVENT-COUNT 0 ?DO
        I _STM-EVENT NIP FEEDC-ITEM.MARK @ FEEDC-MARK-NEW = IF
            1 _sac-k +!
        THEN
    LOOP
    _sac-k @ 0= _sac-assert
    _sac-stack ;

\ Closing Streams during a fetch cancels it; removing a source asks first
\ and takes the source with its items.
: _sac-test-close-and-remove  ( -- )
    S" application/rss+xml" _fcc-type! 4 _fcc-etag!
    _fcc-rss-update-a @ _fcc-rss-update-u @ _fcc-respond
    _sac-rss @ _STM-SOURCE-SELECTED ! _STM-SOURCE-REFRESH-ACTION
    _sac-inst @ STREAMS-TICK-CB
    _STM-FEEDS FEEDSRC-ACTIVE@ _sac-rss @ = _sac-assert
    _sac-close
    0 _sac-open
    _STM-FEED-ONLINE @ 0= _sac-assert
    _STM-SOURCE-COUNT 2 = _sac-assert
    _sac-find-both
    _sac-rss @ _sac-source FSRC.ORDER @ 1 = _sac-assert
    _sac-rss @ _STM-SOURCE-SELECTED ! _STM-SOURCE-REFRESH-ACTION
    _sac-rss @ _sac-source FSRC-PENDING? 0= _sac-assert
    \ The removal the confirmation armed, as the dialog's answer runs it.
    _sac-rss @ _sac-source DUP FSRC-ID _STM-SOURCE-PENDING-RID RID-COPY
    FSRC-REVISION _STM-SOURCE-PENDING-REVISION !
    -1 _STM-SOURCE-PENDING-ARMED !
    -1 0 _STM-SOURCE-REMOVE-CONFIRMED
    _STM-SOURCE-PENDING-ARMED @ 0= _sac-assert
    _STM-SOURCE-COUNT 1 = _sac-assert
    0 _sac-source FSRC-LABEL$ S" Atom news" COMPARE 0= _sac-assert
    _sac-close
    _sac-stack ;

\ The capabilities a Practice may grant the Agent to read its feeds: each
\ input and output schema fits the JSON a provider's tool is shown and
\ answered with, as the Agent's tool gateway requires before it offers
\ the tool, so their lists are bounded.
: _sac-tool-schemas  ( cap -- )
    DUP CAP.IN-SCHEMA @ IVJSON-SCHEMA-COMPATIBLE? _sac-assert
    CAP.OUT-SCHEMA @ IVJSON-SCHEMA-COMPATIBLE? _sac-assert ;
: _sac-test-tool-schemas  ( -- )
    STREAMS-CAP-CONNECTOR-QUERY _sac-tool-schemas
    STREAMS-CAP-CONNECTOR-READ _sac-tool-schemas
    STREAMS-CAP-EVENT-QUERY _sac-tool-schemas
    STREAMS-CAP-EVENT-READ _sac-tool-schemas ;

: _SAC-RUN  ( -- )
    0 _sac-fails ! 0 _sac-checks !
    0 _fcc-fails ! 0 _fcc-checks !
    DEPTH _sac-depth ! DEPTH _fcc-depth !
    _fcc-setup-vfs
    _fcc-load-documents
    _fcc-port-install
    _sac-places
    _sac-binding-setup
    _sac-service XIO-SERVICE-INIT XIO-S-OK _sac-status
    _sac-endpoint IENDPOINT-INIT
    ['] _sac-service-for _sac-endpoint IEND.SERVICE-XT !
    STREAMS-DESC STREAMS-ENTRY
    CBR-NEW 0= _sac-assert _sac-req !
    _sac-test-first-launch
    _sac-test-refresh
    _sac-test-event-caps
    _sac-test-tool-schemas
    _sac-test-changes
    _sac-test-relaunch
    _sac-test-close-and-remove
    _sac-clear _sac-req @ CBR-FREE
    _sac-service XIO-SERVICE-FINI XIO-S-OK _sac-status
    _sac-stack
    _fcc-fails @ _sac-fails +!
    _sac-fails @ 0= IF
        ." STREAMS APPLET PASS " _sac-checks @ . CR
    ELSE
        ." STREAMS APPLET FAIL " _sac-fails @ . CR
    THEN ;
