\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ kdos-tls-lease.f - one HTTPS port at a time over KDOS TLS
\ =====================================================================
\ The HTTP resource exchange (net/http-resource.f) leases a connected port
\ for each hop through its owner's bind and release callbacks.  A lease is
\ those callbacks over one KDOS TLS adapter: KTLEASE-BIND configures the
\ adapter for the hop's host and port and lends its port, and
\ KTLEASE-RELEASE takes the port back once the resource has closed it.
\ One lease serves one hop at a time, so the resources that share it fetch
\ in turn, as an owner that runs one external I/O operation at a time
\ does.  The adapter keeps KDOS TLS's default address policy, which admits
\ public IPv4 destinations.
\
\ A release that finds the port or the adapter not cleanly closed records
\ the failure, and the lease binds nothing more: its owner frees it and
\ makes another.  Calls are serialized on core 0, the network owner.
\ =====================================================================

PROVIDED akashic-net-kdostls-lease

REQUIRE ../http-target.f
REQUIRE ../io-port.f
REQUIRE kdos-tls.f

0 CONSTANT KTLEASE-S-OK
1 CONSTANT KTLEASE-S-INVALID
2 CONSTANT KTLEASE-S-BUSY
3 CONSTANT KTLEASE-S-TRANSPORT
4 CONSTANT KTLEASE-S-NOMEM

0x45534145454C544B CONSTANT _KTLEASE-MAGIC  \ "KTLEASE" in memory

 0 CONSTANT _KTL-MAGIC
 8 CONSTANT _KTL-LEASED
16 CONSTANT _KTL-CLEANUP
24 CONSTANT _KTL-ADAPTER
32 CONSTANT KTLEASE-SIZE

: KTL.MAGIC  ( lease -- a ) _KTL-MAGIC + ;
: KTL.LEASED  ( lease -- a ) _KTL-LEASED + ;
\ The first cleanup failure a release found, or 0.
: KTL.CLEANUP  ( lease -- a ) _KTL-CLEANUP + ;
: KTL.ADAPTER  ( lease -- a ) _KTL-ADAPTER + ;

: KTLEASE-VALID?  ( lease -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP KTLEASE-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP KTL.MAGIC @ _KTLEASE-MAGIC =
    SWAP KTL.ADAPTER @ 0<> AND ;

\ Set up LEASE in KTLEASE-SIZE bytes of the caller's, with an adapter of
\ its own from the heap.
: KTLEASE-INIT  ( lease -- status )
    DUP 0= IF DROP KTLEASE-S-INVALID EXIT THEN
    DUP KTLEASE-SIZE 0 FILL
    KDOSTLS-SIZE ALLOCATE IF 2DROP KTLEASE-S-NOMEM EXIT THEN
    DUP KDOSTLS-INIT
    OVER KTL.ADAPTER !
    _KTLEASE-MAGIC SWAP KTL.MAGIC !
    KTLEASE-S-OK ;

VARIABLE _KTB-TARGET
VARIABLE _KTB-L

\ The HTTP resource's bind callback: LEASE's port, connected to the hop's
\ TARGET.
: KTLEASE-BIND  ( target lease -- port status )
    _KTB-L ! _KTB-TARGET !
    _KTB-L @ KTLEASE-VALID? 0= IF 0 KTLEASE-S-INVALID EXIT THEN
    _KTB-TARGET @ HTARGET-VALID? 0= IF 0 KTLEASE-S-INVALID EXIT THEN
    _KTB-L @ KTL.CLEANUP @ IF 0 KTLEASE-S-TRANSPORT EXIT THEN
    _KTB-L @ KTL.LEASED @ IF 0 KTLEASE-S-BUSY EXIT THEN
    _KTB-L @ KTL.ADAPTER @ KDOSTLS-CLOSED? 0= IF 0 KTLEASE-S-BUSY EXIT THEN
    _KTB-TARGET @ HTARGET-HOST$ _KTB-TARGET @ HTARGET-PORT@
    _KTB-L @ KTL.ADAPTER @ KDOSTLS-CONFIGURE
    KDOSTLS-E-OK <> IF 0 KTLEASE-S-TRANSPORT EXIT THEN
    1 _KTB-L @ KTL.LEASED !
    _KTB-L @ KTL.ADAPTER @ KDOSTLS.PORT KTLEASE-S-OK ;

: _KTLEASE-DETACHED?  ( port -- flag )
    DUP NIO.OPEN-STATE @ DUP NIO-OPEN-STATE-CLOSED =
        SWAP NIO-OPEN-STATE-CANCELLED = OR
    OVER NIO.CLOSE-STATE @ DUP NIO-CLOSE-STATE-IDLE =
        OVER NIO-CLOSE-STATE-CLOSED = OR
        SWAP NIO-CLOSE-STATE-CANCELLED = OR AND
    OVER NIO.CANCEL-ERROR @ 0= AND
    SWAP NIO.CLOSE-ERROR @ 0= AND ;

VARIABLE _KTR-PORT
VARIABLE _KTR-L

\ The HTTP resource's release callback: LEASE takes its PORT back.
: KTLEASE-RELEASE  ( port lease -- status )
    _KTR-L ! _KTR-PORT !
    _KTR-L @ KTLEASE-VALID? 0= IF KTLEASE-S-INVALID EXIT THEN
    _KTR-L @ KTL.LEASED @ 0= IF KTLEASE-S-INVALID EXIT THEN
    _KTR-L @ KTL.ADAPTER @ KDOSTLS.PORT _KTR-PORT @ <> IF
        KTLEASE-S-INVALID EXIT
    THEN
    _KTR-PORT @ _KTLEASE-DETACHED? 0=
    _KTR-L @ KTL.ADAPTER @ KDOSTLS-CLOSED? 0= OR IF
        KTLEASE-S-TRANSPORT _KTR-L @ KTL.CLEANUP !
        KTLEASE-S-TRANSPORT EXIT
    THEN
    _KTR-L @ KTL.ADAPTER @ KDOSTLS.CLEANUP-ERROR @ ?DUP IF
        _KTR-L @ KTL.CLEANUP ! KTLEASE-S-TRANSPORT EXIT
    THEN
    0 _KTR-L @ KTL.LEASED !
    KTLEASE-S-OK ;

\ Give back LEASE's adapter.  BUSY while a hop holds its port.
: KTLEASE-FREE  ( lease -- status )
    DUP KTLEASE-VALID? 0= IF DROP KTLEASE-S-INVALID EXIT THEN
    DUP KTL.LEASED @ IF DROP KTLEASE-S-BUSY EXIT THEN
    DUP KTL.ADAPTER @ ['] KDOSTLS-FREE CATCH IF
        DROP KTLEASE-S-TRANSPORT SWAP KTL.CLEANUP ! KTLEASE-S-TRANSPORT EXIT
    THEN
    KTLEASE-SIZE 0 FILL KTLEASE-S-OK ;
