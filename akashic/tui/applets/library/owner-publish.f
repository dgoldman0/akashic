\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  library/owner-publish.f - Library publishes its documents' owner
\ =====================================================================
\  Inside Desk, whoever holds Library's store publishes its documents'
\  owner, org.akashic.library, in Desk's owner directory, so a locator
\  naming that owner can be read through Library: Library's resident
\  when the Practice runs one, else the live lens.  The publication is a
\  projection root over the store's service, reached through Desk's root
\  Context, registries and request bus, with Library's attach word, and
\  it names Library's describe word (describe.f).  The instance that
\  publishes looks those services up as any child does; outside Desk,
\  or when Desk lends any of them not, nothing is published.
\
\    LIBRARY-OWNER-PUBLISH   ( service instance -- root directory | 0 0 )
\    LIBRARY-OWNER-WITHDRAW  ( root directory instance -- )
\ =====================================================================

PROVIDED akashic-tui-library-publish

REQUIRE projection-adapter.f
REQUIRE describe.f
REQUIRE ../../../interop/resource-owners.f
REQUIRE ../../../interop/service-endpoint.f

: _LOP-FREE  ( root -- )
    DUP LIBRARY-PROJECTION-ROOT-SIZE 0 FILL
    LIBRARY-PROJECTION-ROOT-SIZE XMEM-FREE-BLOCK ;

VARIABLE _LOP-ROOT  VARIABLE _LOP-OWNERS  VARIABLE _LOP-CONTEXT
VARIABLE _LOP-CREG  VARIABLE _LOP-RREG  VARIABLE _LOP-BUS
VARIABLE _LOP-SERVICE

\ LIBRARY-OWNER-PUBLISH ( service instance -- root directory | 0 0 )
\   Publishes the documents' owner over SERVICE from INSTANCE, with its
\   describe word: the projection root and the directory, or 0 0.
: LIBRARY-OWNER-PUBLISH  ( service instance -- root directory | 0 0 )
    >R _LOP-SERVICE !
    S" org.akashic.runtime.resource-owners" R@ CINST-SERVICE _LOP-OWNERS !
    S" org.akashic.runtime.context" R@ CINST-SERVICE _LOP-CONTEXT !
    S" org.akashic.runtime.registry" R@ CINST-SERVICE _LOP-CREG !
    S" org.akashic.runtime.resource-registry" R@ CINST-SERVICE _LOP-RREG !
    S" org.akashic.interop.request-bus" R@ CINST-SERVICE _LOP-BUS !
    _LOP-OWNERS @ 0= _LOP-CONTEXT @ 0= OR _LOP-CREG @ 0= OR
    _LOP-RREG @ 0= OR _LOP-BUS @ 0= OR IF R> DROP 0 0 EXIT THEN
    LIBRARY-PROJECTION-ROOT-SIZE XMEM-ALLOT? IF DROP R> DROP 0 0 EXIT THEN
    DUP _LOP-ROOT ! LIBRARY-PROJECTION-ROOT-SIZE 0 FILL
    _LOP-SERVICE @ _LOP-CONTEXT @ _LOP-CREG @ _LOP-RREG @ _LOP-BUS @ _LOP-ROOT @
        LIBRARY-PROJECTION-ROOT-INIT RACQ-S-OK <> IF
        _LOP-ROOT @ _LOP-FREE R> DROP 0 0 EXIT
    THEN
    LIBRARY-PROJECTION-OWNER$ _LOP-ROOT @ ['] LIBRARY-PROJECTION-ATTACH
        R@ _LOP-OWNERS @ ROWN-PUBLISH ROWN-S-OK <> IF
        _LOP-ROOT @ DUP LIBRARY-PROJECTION-ROOT-FINI DROP _LOP-FREE
        R> DROP 0 0 EXIT
    THEN
    LIBRARY-PROJECTION-OWNER$ ['] LIBRARY-DESCRIBE R> _LOP-OWNERS @
        ROWN-DESCRIBER! DROP
    _LOP-ROOT @ _LOP-OWNERS @ ;

\ LIBRARY-OWNER-WITHDRAW ( root directory instance -- )
\   Withdraws the owner INSTANCE published in DIRECTORY and closes ROOT.
\   A root that still holds a document is kept rather than freed under
\   it.  A ROOT of 0 publishes nothing to withdraw.
: LIBRARY-OWNER-WITHDRAW  ( root directory instance -- )
    2 PICK 0= IF DROP 2DROP EXIT THEN
    >R >R LIBRARY-PROJECTION-OWNER$ R> R> SWAP ROWN-WITHDRAW DROP
    DUP LIBRARY-PROJECTION-ROOT-FINI RACQ-S-OK = IF _LOP-FREE ELSE DROP THEN ;
