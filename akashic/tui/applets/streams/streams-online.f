\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ streams-online.f - explicit online Streams composition
\ =====================================================================
\ The ordinary streams.f entry remains transport-free.  This opt-in edge
\ installs the public Bluesky factory and a feed binding into their
\ instance-state seams, then delegates to the ordinary Streams descriptor
\ construction.  The default binding gives each open instance a lease over
\ KDOS TLS (net/transports/kdos-tls-lease.f), which lends its sources'
\ fetches one HTTPS port at a time; a composition may give its own.
\
\ Dependency direction:
\   streams-online -> bluesky-public -> streams
\                  -> kdos-tls-lease
\ No concrete transport is added to streams.f's offline dependency closure.
\ =====================================================================

\ Keep the module identity within KDOS's 23-byte bound.
PROVIDED akashic-streams-online

REQUIRE bluesky-public.f
REQUIRE ../../../net/transports/kdos-tls-lease.f

\ A lease for one instance, from the heap.
: _STREAMS-ONLINE-LEASE-NEW  ( -- lease status )
    KTLEASE-SIZE ALLOCATE IF DROP 0 KTLEASE-S-NOMEM EXIT THEN
    DUP KTLEASE-INIT ?DUP IF SWAP FREE 0 SWAP EXIT THEN
    KTLEASE-S-OK ;

\ Give a lease back; refused while a fetch holds its port.
: _STREAMS-ONLINE-LEASE-FREE  ( lease -- status )
    DUP KTLEASE-FREE ?DUP IF NIP EXIT THEN
    FREE KTLEASE-S-OK ;

\ The default feed binding: a KDOS TLS lease per instance.
CREATE STREAMS-ONLINE-FEED-BINDING STREAMS-FEED-BINDING-SIZE ALLOT
' _STREAMS-ONLINE-LEASE-NEW
    STREAMS-ONLINE-FEED-BINDING STREAMS-FEED-BINDING-NEW + !
' KTLEASE-BIND STREAMS-ONLINE-FEED-BINDING STREAMS-FEED-BINDING-BIND + !
' KTLEASE-RELEASE
    STREAMS-ONLINE-FEED-BINDING STREAMS-FEED-BINDING-RELEASE + !
' _STREAMS-ONLINE-LEASE-FREE
    STREAMS-ONLINE-FEED-BINDING STREAMS-FEED-BINDING-FREE + !

VARIABLE _STREAMS-ONLINE-BINDING
VARIABLE _STREAMS-ONLINE-SETUP-SEALED

-4805 CONSTANT STREAMS-ONLINE-E-BINDING-CONFLICT

: _STREAMS-ONLINE-STATE-INIT  ( state -- ior )
    DUP ['] STREAMS-BLUESKY-PUBLIC-NEW SWAP
        STREAMS-PUBLIC-FACTORY-STATE!
    ?DUP IF NIP EXIT THEN
    _STREAMS-ONLINE-BINDING @ SWAP STREAMS-FEED-BINDING-STATE! ;

CREATE STREAMS-ONLINE-COMP-DESC COMP-DESC ALLOT

: _STREAMS-ONLINE-COMP-TRY-SETUP  ( binding -- ior )
    DUP 0= IF DROP STREAMS-ONLINE-FEED-BINDING THEN
    _STREAMS-ONLINE-SETUP-SEALED @ IF
        _STREAMS-ONLINE-BINDING @ = IF
            0
        ELSE
            STREAMS-ONLINE-E-BINDING-CONFLICT
        THEN EXIT
    THEN
    _STREAMS-ONLINE-BINDING !
    STREAMS-ONLINE-COMP-DESC STREAMS-COMP-SETUP
    ['] _STREAMS-ONLINE-STATE-INIT
        STREAMS-ONLINE-COMP-DESC COMP.STATE-INIT-XT !
    -1 _STREAMS-ONLINE-SETUP-SEALED ! 0 ;

\ STREAMS-ONLINE-COMP-DESC is a singleton composition descriptor.  Repeating
\ its original setup is harmless; another binding after the first setup is
\ refused before globals or descriptor fields change.  A binding of 0 is
\ the default.
: STREAMS-ONLINE-COMP-SETUP-WITH-BINDING  ( binding -- )
    _STREAMS-ONLINE-COMP-TRY-SETUP ?DUP IF THROW THEN ;

: STREAMS-ONLINE-COMP-SETUP  ( -- )
    0 STREAMS-ONLINE-COMP-SETUP-WITH-BINDING ;

: STREAMS-ONLINE-ENTRY  ( app-desc -- )
    STREAMS-ONLINE-COMP-SETUP
    STREAMS-ONLINE-COMP-DESC SWAP STREAMS-ENTRY-WITH-COMP ;

: STREAMS-ONLINE-ENTRY-WITH-BINDING  ( binding app-desc -- )
    >R STREAMS-ONLINE-COMP-SETUP-WITH-BINDING
    STREAMS-ONLINE-COMP-DESC R> STREAMS-ENTRY-WITH-COMP ;
