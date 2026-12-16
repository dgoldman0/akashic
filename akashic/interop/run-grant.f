\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  run-grant.f - One-use grants for a delegated run's requests
\ =====================================================================
\  The request bus lets a delegated request, one made under its agent
\  principal, through only with a one-use grant bound to that exact
\  request (authority.f).  RGRANT-ISSUE issues one into the request's
\  handle from the run that makes it (mandate-run.f): the run's Mandate
\  must be active, its facet must allow the request's operation on its
\  target with the flags asked for, and the request's sealed operands
\  must lie within that facet entry's scope (CFENTRY-SCOPE-ALLOWS?),
\  else the grant is refused with a scope error the caller records.  The
\  bus consumes the grant only for the operands it was issued for, so
\  nothing changes them after the check.  A grant issued on the
\  Mandate's say alone is only for observing; a reviewed commit must fall
\  in the Mandate's commit window.  A grant lasts a minute, and never
\  past the run's deadline.  A request made with no run gets its grant
\  without those checks.
\
\  Public API:
\    RGRANT-ISSUE  ( grant-flags facet-flags request run bus -- status )
\ =====================================================================

PROVIDED akashic-interop-rgrant

REQUIRE mandate-run.f
REQUIRE request-bus.f
REQUIRE ../concurrency/guard.f

60000 CONSTANT RGRANT-LIFE-MS

CREATE _RGR-BIND AUTH-BINDING-SIZE ALLOT
CREATE _RGR-GRANT AUTH-GRANT-SIZE ALLOT
VARIABLE _RGR-GRANT-FLAGS
VARIABLE _RGR-FACET-FLAGS
VARIABLE _RGR-AUTH
VARIABLE _RGR-REQ
VARIABLE _RGR-RUN
VARIABLE _RGR-EXPIRES
VARIABLE _RGR-ENTRY

\ What a refused request says when an operand lies outside its scope.
: RGRANT-SCOPE-ERROR$  ( -- a u )
    S" An operand lies outside what the Practice binds for this operation." ;

GUARD _rgrant-guard

: _RGRANT-ISSUE  ( grant-flags facet-flags request run bus -- status )
    DUP IF CBUS.AUTHORITY @ THEN _RGR-AUTH !
    _RGR-RUN ! _RGR-REQ ! _RGR-FACET-FLAGS ! _RGR-GRANT-FLAGS !
    _RGR-AUTH @ 0= _RGR-REQ @ 0= OR IF CBUS-S-INVALID EXIT THEN
    _RGR-RUN @ ?DUP IF
        MRUN-ACTIVE? 0= IF CBUS-S-DENIED EXIT THEN
        _RGR-REQ @ CBR.TARGET-ID @ _RGR-REQ @ CBR.TARGET-GEN @
        _RGR-REQ @ CBR.CAP @ _RGR-FACET-FLAGS @ _RGR-RUN @
        MRUN-OP? DUP 0= IF DROP CBUS-S-DENIED EXIT THEN _RGR-ENTRY !
        _RGR-REQ @ CBR.ARGS _RGR-REQ @ CBR.CAP @ CAP.IN-SCHEMA @
        _RGR-ENTRY @ _RGR-RUN @ MRUN.FACET CFENTRY-SCOPE-ALLOWS? 0= IF
            RGRANT-SCOPE-ERROR$ CBUS-S-DENIED _RGR-REQ @ CBR-ERROR!
            CBUS-S-DENIED EXIT
        THEN
        _RGR-GRANT-FLAGS @ AGR-F-MANDATE-AUTO = IF
            _RGR-REQ @ CBR.CAP @ CAP.EFFECTS @ CAP-E-OBSERVE <>
            IF CBUS-S-DENIED EXIT THEN
        THEN
        _RGR-GRANT-FLAGS @ AGR-F-REVIEWED-COMMIT = IF
            _RGR-REQ @ CBR.CAP @ CAP.EFFECTS @
            _RGR-RUN @ MRUN.MANDATE MAND.ACTIVATION-EPOCH @
            MS@ _RGR-RUN @ MRUN.MANDATE MAND-COMMIT-VALID? 0= IF
                CBUS-S-DENIED EXIT
            THEN
        THEN
    THEN
    _RGR-REQ @ _RGR-BIND CBR-AUTH-BIND! ?DUP IF EXIT THEN
    _RGR-GRANT AGR-INIT
    _RGR-BIND _RGR-GRANT AGR-BIND! ?DUP IF EXIT THEN
    _RGR-GRANT-FLAGS @ _RGR-GRANT AGR.FLAGS !
    MS@ RGRANT-LIFE-MS + _RGR-EXPIRES !
    _RGR-RUN @ ?DUP IF
        MRUN.DEADLINE-MS @ ?DUP IF
            _RGR-EXPIRES @ MIN _RGR-EXPIRES !
        THEN
    THEN
    _RGR-EXPIRES @ _RGR-GRANT AGR.EXPIRES !
    _RGR-GRANT _RGR-REQ @ CBR.HANDLE _RGR-AUTH @ AHT-ISSUE ;

' _RGRANT-ISSUE CONSTANT _rgrant-issue-xt

\ Issues REQUEST a one-use grant of GRANT-FLAGS (AGR-F-) into its handle,
\ from RUN, whose facet must allow the request with FACET-FLAGS
\ (CFENTRY-F-), or from no run when RUN is 0.  BUS holds the authority
\ that seals it.  A CBUS-S- status.
: RGRANT-ISSUE  ( grant-flags facet-flags request run bus -- status )
    _rgrant-issue-xt _rgrant-guard WITH-GUARD ;
