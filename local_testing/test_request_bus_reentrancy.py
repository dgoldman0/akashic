#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused request-bus completion, deferral, reentrancy and queue contracts."""

from __future__ import annotations

from pathlib import Path
import sys


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

from akashic_tui import Profile, PROFILES, build_image, smoke  # noqa: E402


PROFILE_NAME = "request-bus-reentrancy"

AUTOEXEC = r'''\ autoexec.f - request-bus completion and reentrancy contracts
ENTER-USERLAND
." [akashic] loading request-bus reentrancy contracts" CR
REQUIRE interop/endpoint.f

VARIABLE _rb-fails
VARIABLE _rb-checks
VARIABLE _rb-depth

: _rb-assert  ( flag -- )
    1 _rb-checks +!
    0= IF 1 _rb-fails +! ." ASSERT " _rb-checks @ . CR THEN ;

: _rb-stack  ( -- ) DEPTH _rb-depth @ = _rb-assert ;

VARIABLE _rb-registry
VARIABLE _rb-outer-bus
VARIABLE _rb-inner-bus
VARIABLE _rb-outer-instance
VARIABLE _rb-inner-instance
VARIABLE _rb-nested-request
VARIABLE _rb-nested-status
VARIABLE _rb-inner-ok-calls
VARIABLE _rb-no-effect-calls
VARIABLE _rb-no-effect-bad-output
VARIABLE _rb-handler-request
VARIABLE _rb-handler-nests
VARIABLE _rb-held
VARIABLE _rb-deferred-calls

CREATE _rb-policy CPOLICY-SIZE ALLOT
VARIABLE _rb-policy-enabled
VARIABLE _rb-policy-calls
VARIABLE _rb-policy-nested-status

VARIABLE _rb-outer-ok
VARIABLE _rb-inner-ok
VARIABLE _rb-outer-stale
VARIABLE _rb-inner-stale
VARIABLE _rb-outer-throw
VARIABLE _rb-inner-throw
VARIABLE _rb-outer-policy
VARIABLE _rb-inner-policy
VARIABLE _rb-inner-no-effect
VARIABLE _rb-inner-no-effect-bad
VARIABLE _rb-deferred-a
VARIABLE _rb-deferred-b
VARIABLE _rb-deferred-c
VARIABLE _rb-deferred-mutate

VARIABLE _rb-outer-ok-done
VARIABLE _rb-inner-ok-done
VARIABLE _rb-outer-stale-done
VARIABLE _rb-inner-stale-done
VARIABLE _rb-outer-throw-done
VARIABLE _rb-inner-throw-done
VARIABLE _rb-outer-policy-done
VARIABLE _rb-inner-policy-done
VARIABLE _rb-inner-no-effect-done
VARIABLE _rb-inner-no-effect-bad-done
VARIABLE _rb-deferred-a-done
VARIABLE _rb-deferred-b-done
VARIABLE _rb-deferred-c-done
VARIABLE _rb-deferred-mutate-done

VARIABLE _rb-scope-inst
VARIABLE _rb-scope-context
VARIABLE _rb-scope-depth
VARIABLE _rb-scope-calls
VARIABLE _rb-ok-depth
VARIABLE _rb-scoped-ok
VARIABLE _rb-scoped-throw
VARIABLE _rb-outer-scoped
VARIABLE _rb-scoped-nested
VARIABLE _rb-scoped-ok-done
VARIABLE _rb-scoped-throw-done
VARIABLE _rb-outer-scoped-done
VARIABLE _rb-scoped-nested-done

: _rb-complete  ( request -- )
    CBR.COMPLETE-DATA @ 1 SWAP +! ;

: _rb-outer-handler  ( request instance -- status )
    DROP _rb-handler-request !
    CBUS-DISPATCHING? _rb-assert
    _rb-handler-nests @ IF
        _rb-nested-request @ _rb-inner-bus @ CBUS-DISPATCH
        _rb-nested-status !
    THEN
    \ Whether nesting happened in policy or in this handler, the complete
    \ outer frame must be current before handler execution resumes.
    _rb-handler-request @ _CBD-REQ @ = _rb-assert
    _rb-outer-instance @ _CBD-INST @ = _rb-assert
    _rb-handler-request @ CBR.CAP @ _CBD-CAP @ = _rb-assert
    _rb-outer-bus @ _CBD-BUS @ = _rb-assert
    CBUS-S-OK ;

: _rb-inner-ok-handler  ( request instance -- status )
    2DROP 1 _rb-inner-ok-calls +! _rb-scope-depth @ _rb-ok-depth ! CBUS-S-OK ;

: _rb-inner-throw-handler  ( request instance -- status )
    2DROP -731 THROW ;

: _rb-inner-no-effect-handler  ( request instance -- status )
    DROP 1 _rb-no-effect-calls +!
    DUP CBR.RESULT
    _rb-no-effect-bad-output @ IF
        S" wrong-result" ROT CV-STRING! 0= _rb-assert
    ELSE
        73 SWAP CV-INT!
    THEN
    DROP CBUS-S-NO-EFFECT ;

: _rb-deferring-handler  ( request instance -- status )
    DROP _rb-held ! 1 _rb-deferred-calls +! CBUS-S-ACCEPTED ;

\ A host's scope runs a handler as it runs the instance's own callbacks.
\ This one counts how deep it is and lets a throw unwind through it.
: _rb-scope  ( handler-xt instance context -- )
    _rb-scope-context ! _rb-scope-inst !
    1 _rb-scope-calls +! 1 _rb-scope-depth +!
    CATCH -1 _rb-scope-depth +! THROW ;

: _rb-policy-decide  ( principal effects context -- decision )
    2DROP DROP
    CBUS-DISPATCHING? _rb-assert
    _rb-policy-enabled @ IF
        1 _rb-policy-calls +!
        0 _rb-policy-enabled !
        _rb-inner-policy @ _rb-inner-bus @ CBUS-DISPATCH
            _rb-policy-nested-status !
    THEN
    CPOL-ALLOW ;

CREATE _rb-outer-cap CAP-DESC ALLOT
CREATE _rb-inner-caps CAP-DESC 5 * ALLOT
CREATE _rb-int-schema CS-SIZE ALLOT

: _rb-inner-ok-cap     ( -- cap ) _rb-inner-caps ;
: _rb-inner-throw-cap  ( -- cap ) _rb-inner-caps CAP-DESC + ;
: _rb-inner-no-effect-cap  ( -- cap ) _rb-inner-caps CAP-DESC 2 * + ;
: _rb-inner-deferred-cap  ( -- cap ) _rb-inner-caps CAP-DESC 3 * + ;
: _rb-inner-deferred-mutate-cap  ( -- cap ) _rb-inner-caps CAP-DESC 4 * + ;

CREATE _rb-outer-component COMP-DESC ALLOT
CREATE _rb-inner-component COMP-DESC ALLOT

: _rb-capabilities-init  ( -- )
    _rb-int-schema CS-INIT
    CV-T-INT _rb-int-schema CS-ALLOW!

    _rb-outer-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-outer-cap CAP.KIND !
    S" org.akashic.test/nested-outer"
        _rb-outer-cap CAP.ID-U ! _rb-outer-cap CAP.ID-A !
    CAP-E-OBSERVE _rb-outer-cap CAP.EFFECTS !
    ['] _rb-outer-handler _rb-outer-cap CAP.HANDLER-XT !

    _rb-inner-ok-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-inner-ok-cap CAP.KIND !
    S" org.akashic.test/nested-ok"
        _rb-inner-ok-cap CAP.ID-U ! _rb-inner-ok-cap CAP.ID-A !
    CAP-E-OBSERVE _rb-inner-ok-cap CAP.EFFECTS !
    ['] _rb-inner-ok-handler _rb-inner-ok-cap CAP.HANDLER-XT !

    _rb-inner-throw-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-inner-throw-cap CAP.KIND !
    S" org.akashic.test/nested-throw"
        _rb-inner-throw-cap CAP.ID-U ! _rb-inner-throw-cap CAP.ID-A !
    CAP-E-OBSERVE _rb-inner-throw-cap CAP.EFFECTS !
    ['] _rb-inner-throw-handler _rb-inner-throw-cap CAP.HANDLER-XT !

    _rb-inner-no-effect-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-inner-no-effect-cap CAP.KIND !
    S" org.akashic.test/no-effect"
        _rb-inner-no-effect-cap CAP.ID-U !
        _rb-inner-no-effect-cap CAP.ID-A !
    CAP-E-MUTATE _rb-inner-no-effect-cap CAP.EFFECTS !
    _rb-int-schema _rb-inner-no-effect-cap CAP.OUT-SCHEMA !
    ['] _rb-inner-no-effect-handler
        _rb-inner-no-effect-cap CAP.HANDLER-XT !

    _rb-inner-deferred-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-inner-deferred-cap CAP.KIND !
    S" org.akashic.test/deferred"
        _rb-inner-deferred-cap CAP.ID-U !
        _rb-inner-deferred-cap CAP.ID-A !
    CAP-E-OBSERVE _rb-inner-deferred-cap CAP.EFFECTS !
    _rb-int-schema _rb-inner-deferred-cap CAP.OUT-SCHEMA !
    ['] _rb-deferring-handler _rb-inner-deferred-cap CAP.HANDLER-XT !

    _rb-inner-deferred-mutate-cap CAP-DESC-INIT
    CAP-K-COMMAND _rb-inner-deferred-mutate-cap CAP.KIND !
    S" org.akashic.test/deferred-mutate"
        _rb-inner-deferred-mutate-cap CAP.ID-U !
        _rb-inner-deferred-mutate-cap CAP.ID-A !
    CAP-E-MUTATE _rb-inner-deferred-mutate-cap CAP.EFFECTS !
    ['] _rb-deferring-handler
        _rb-inner-deferred-mutate-cap CAP.HANDLER-XT ! ;

: _rb-components-init  ( -- )
    _rb-outer-component COMP-DESC-INIT
    S" org.akashic.test.request-bus.outer"
        _rb-outer-component COMP.ID-U ! _rb-outer-component COMP.ID-A !
    S" 1.0.0"
        _rb-outer-component COMP.VERSION-U !
        _rb-outer-component COMP.VERSION-A !
    _rb-outer-cap _rb-outer-component COMP.CAPS-A !
    1 _rb-outer-component COMP.CAPS-N !

    _rb-inner-component COMP-DESC-INIT
    S" org.akashic.test.request-bus.inner"
        _rb-inner-component COMP.ID-U ! _rb-inner-component COMP.ID-A !
    S" 1.0.0"
        _rb-inner-component COMP.VERSION-U !
        _rb-inner-component COMP.VERSION-A !
    _rb-inner-caps _rb-inner-component COMP.CAPS-A !
    5 _rb-inner-component COMP.CAPS-N ! ;

VARIABLE _rb-new-cap
VARIABLE _rb-new-instance

: _rb-request-new  ( cap instance -- request )
    _rb-new-instance ! _rb-new-cap !
    CBR-NEW DUP 0= _rb-assert DROP
    CPRINC-USER OVER CBR.PRINCIPAL !
    _rb-new-instance @ OVER CBR-TARGET!
    _rb-new-cap @ OVER CBR.CAP !
    ['] _rb-complete OVER CBR.COMPLETE-XT ! ;

: _rb-frame-restored  ( -- )
    CBUS-DISPATCHING? 0= _rb-assert
    _CBD-REQ @ 101 = _rb-assert
    _CBD-INST @ 102 = _rb-assert
    _CBD-CAP @ 103 = _rb-assert
    _CBD-BUS @ 104 = _rb-assert ;

: _rb-request-completed?  ( request -- flag )
    CBR.FLAGS @ CBR-F-COMPLETE AND 0<> ;

: _rb-setup  ( -- )
    _rb-capabilities-init _rb-components-init
    _rb-outer-component CINST-NEW DUP 0= _rb-assert DROP
        _rb-outer-instance !
    _rb-inner-component CINST-NEW DUP 0= _rb-assert DROP
        _rb-inner-instance !
    CREG-NEW DUP 0= _rb-assert DROP _rb-registry !
    _rb-outer-instance @ _rb-registry @ CREG-INST+ 0= _rb-assert
    _rb-inner-instance @ _rb-registry @ CREG-INST+ 0= _rb-assert
    _rb-registry @ 0 CBUS-NEW DUP 0= _rb-assert DROP _rb-outer-bus !
    _rb-registry @ 0 CBUS-NEW DUP 0= _rb-assert DROP _rb-inner-bus !
    _rb-policy CPOLICY-INIT
    ['] _rb-policy-decide _rb-policy CPOL.DECIDE-XT !
    _rb-policy _rb-outer-bus @ CBUS.POLICY !

    _rb-outer-cap _rb-outer-instance @ _rb-request-new
        DUP _rb-outer-ok ! _rb-outer-ok-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-ok ! _rb-inner-ok-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-outer-cap _rb-outer-instance @ _rb-request-new
        DUP _rb-outer-stale !
        _rb-outer-stale-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-stale !
        _rb-inner-stale-done OVER CBR.COMPLETE-DATA ! DROP
    2 _rb-inner-stale @ CBR.EXPECT-REV !
    _rb-outer-cap _rb-outer-instance @ _rb-request-new
        DUP _rb-outer-throw !
        _rb-outer-throw-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-throw-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-throw !
        _rb-inner-throw-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-outer-cap _rb-outer-instance @ _rb-request-new
        DUP _rb-outer-policy !
        _rb-outer-policy-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-policy !
        _rb-inner-policy-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-no-effect-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-no-effect !
        _rb-inner-no-effect-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-no-effect-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-inner-no-effect-bad !
        _rb-inner-no-effect-bad-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-deferred-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-deferred-a !
        _rb-deferred-a-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-deferred-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-deferred-b !
        _rb-deferred-b-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-deferred-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-deferred-c !
        _rb-deferred-c-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-deferred-mutate-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-deferred-mutate !
        _rb-deferred-mutate-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-scoped-ok !
        _rb-scoped-ok-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-throw-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-scoped-throw !
        _rb-scoped-throw-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-outer-cap _rb-outer-instance @ _rb-request-new
        DUP _rb-outer-scoped !
        _rb-outer-scoped-done OVER CBR.COMPLETE-DATA ! DROP
    _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        DUP _rb-scoped-nested !
        _rb-scoped-nested-done OVER CBR.COMPLETE-DATA ! DROP ;

: _rb-success-case  ( -- )
    -1 _rb-handler-nests !
    _rb-inner-ok @ _rb-nested-request !
    _rb-outer-ok @ _rb-outer-bus @ CBUS-DISPATCH
        CBUS-S-OK = _rb-assert
    _rb-nested-status @ CBUS-S-OK = _rb-assert
    _rb-outer-ok @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-inner-ok @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-outer-ok @ _rb-request-completed? _rb-assert
    _rb-inner-ok @ _rb-request-completed? _rb-assert
    _rb-outer-ok @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-inner-ok @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-outer-ok-done @ 1 = _rb-assert
    _rb-inner-ok-done @ 1 = _rb-assert
    _rb-inner-ok-calls @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

: _rb-stale-case  ( -- )
    -1 _rb-handler-nests !
    _rb-inner-stale @ _rb-nested-request !
    _rb-outer-stale @ _rb-outer-bus @ CBUS-DISPATCH
        CBUS-S-OK = _rb-assert
    _rb-nested-status @ CBUS-S-STALE-REVISION = _rb-assert
    _rb-outer-stale @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-inner-stale @ CBR.STATUS @ CBUS-S-STALE-REVISION = _rb-assert
    _rb-outer-stale @ _rb-request-completed? _rb-assert
    _rb-inner-stale @ _rb-request-completed? _rb-assert
    _rb-outer-stale-done @ 1 = _rb-assert
    _rb-inner-stale-done @ 1 = _rb-assert
    _rb-inner-ok-calls @ 1 = _rb-assert
    _rb-inner-instance @ CINST.REVISION @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

: _rb-throw-case  ( -- )
    -1 _rb-handler-nests !
    _rb-inner-throw @ _rb-nested-request !
    _rb-outer-throw @ _rb-outer-bus @ CBUS-DISPATCH
        CBUS-S-OK = _rb-assert
    _rb-nested-status @ CBUS-S-FAILED = _rb-assert
    _rb-outer-throw @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-inner-throw @ CBR.STATUS @ CBUS-S-FAILED = _rb-assert
    _rb-inner-throw @ CBR.ERROR-CODE @ -731 = _rb-assert
    _rb-inner-throw @ CBR.ERROR-U @ 0> _rb-assert
    _rb-outer-throw @ CBR.ERROR-CODE @ 0= _rb-assert
    _rb-outer-throw @ _rb-request-completed? _rb-assert
    _rb-inner-throw @ _rb-request-completed? _rb-assert
    _rb-outer-throw @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-inner-throw @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-outer-throw-done @ 1 = _rb-assert
    _rb-inner-throw-done @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

: _rb-policy-case  ( -- )
    0 _rb-handler-nests !
    -1 _rb-policy-enabled !
    _rb-outer-policy @ _rb-outer-bus @ CBUS-DISPATCH
        CBUS-S-OK = _rb-assert
    _rb-policy-calls @ 1 = _rb-assert
    _rb-policy-nested-status @ CBUS-S-OK = _rb-assert
    _rb-outer-policy @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-inner-policy @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-outer-policy-done @ 1 = _rb-assert
    _rb-inner-policy-done @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

: _rb-no-effect-case  ( -- )
    CBUS-S-OK CBUS-RESULT-BEARING? _rb-assert
    CBUS-S-NO-EFFECT CBUS-RESULT-BEARING? _rb-assert
    CBUS-S-FAILED CBUS-RESULT-BEARING? 0= _rb-assert
    0 _rb-no-effect-bad-output !
    _rb-inner-no-effect @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-NO-EFFECT = _rb-assert
    _rb-inner-no-effect @ CBR.STATUS @
        CBUS-S-NO-EFFECT = _rb-assert
    _rb-inner-no-effect @ CBR.RESULT CV-TYPE@ CV-T-INT = _rb-assert
    _rb-inner-no-effect @ CBR.RESULT CV-DATA@ 73 = _rb-assert
    _rb-inner-instance @ CINST.REVISION @ 1 = _rb-assert
    _rb-inner-no-effect @ CBR.ACTUAL-REV @ 1 = _rb-assert
    _rb-inner-no-effect @ _rb-request-completed? _rb-assert
    _rb-inner-no-effect @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-inner-no-effect-done @ 1 = _rb-assert
    _rb-no-effect-calls @ 1 = _rb-assert

    \ NO-EFFECT is result-bearing, not a way around the declared output
    \ contract.  A bad receipt becomes FAILED and is released without a
    \ component revision advance.
    -1 _rb-no-effect-bad-output !
    _rb-inner-no-effect-bad @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-FAILED = _rb-assert
    _rb-inner-no-effect-bad @ CBR.STATUS @ CBUS-S-FAILED = _rb-assert
    _rb-inner-no-effect-bad @ CBR.RESULT CV-TYPE@
        CV-T-NULL = _rb-assert
    _rb-inner-no-effect-bad @ CBR.ACTUAL-REV @ 0= _rb-assert
    _rb-inner-instance @ CINST.REVISION @ 1 = _rb-assert
    _rb-inner-no-effect-bad @ _rb-request-completed? _rb-assert
    _rb-inner-no-effect-bad @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-inner-no-effect-bad-done @ 1 = _rb-assert
    _rb-no-effect-calls @ 2 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

\ An observing owner accepts a request and completes it later.  Nothing
\ completes at dispatch, and only the target completes it, once.
: _rb-deferred-case  ( -- )
    _rb-deferred-a @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-ACCEPTED = _rb-assert
    _rb-held @ _rb-deferred-a @ = _rb-assert
    _rb-deferred-a @ CBR.STATUS @ CBUS-S-ACCEPTED = _rb-assert
    _rb-deferred-a @ CBR-DEFERRED? _rb-assert
    _rb-deferred-a @ CBR-LIFECYCLE-BUSY? _rb-assert
    _rb-deferred-a @ _rb-request-completed? 0= _rb-assert
    _rb-deferred-a-done @ 0= _rb-assert
    _rb-deferred-a @ CBR-LIFECYCLE-RESET 0= _rb-assert
    _rb-deferred-a @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-BUSY = _rb-assert
    _rb-frame-restored
    CBUS-S-OK _rb-deferred-a @ _rb-outer-instance @
        CBUS-COMPLETE-DEFERRED CBUS-S-INVALID = _rb-assert
    CBUS-S-ACCEPTED _rb-deferred-a @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED CBUS-S-INVALID = _rb-assert
    _rb-deferred-a @ CBR-DEFERRED? _rb-assert
    \ A result-bearing completion crosses the output schema.
    S" wrong" _rb-deferred-a @ CBR.RESULT CV-STRING! 0= _rb-assert
    CBUS-S-OK _rb-deferred-a @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED 0= _rb-assert
    _rb-deferred-a @ CBR.STATUS @ CBUS-S-FAILED = _rb-assert
    _rb-deferred-a @ CBR.RESULT CV-TYPE@ CV-T-NULL = _rb-assert
    _rb-deferred-a @ _rb-request-completed? _rb-assert
    _rb-deferred-a @ CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-deferred-a-done @ 1 = _rb-assert
    CBUS-S-OK _rb-deferred-a @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED CBUS-S-INVALID = _rb-assert
    _rb-deferred-a-done @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

\ A pumped request defers the same way; its callback waits for the owner.
: _rb-deferred-pump-case  ( -- )
    _rb-deferred-b @ _rb-inner-bus @ CBUS-POST CBUS-S-OK = _rb-assert
    8 _rb-inner-bus @ CBUS-PUMP 1 = _rb-assert
    _rb-held @ _rb-deferred-b @ = _rb-assert
    _rb-deferred-b @ CBR-DEFERRED? _rb-assert
    _rb-deferred-b-done @ 0= _rb-assert
    7 _rb-deferred-b @ CBR.RESULT CV-INT!
    CBUS-S-OK _rb-deferred-b @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED 0= _rb-assert
    _rb-deferred-b @ CBR.STATUS @ CBUS-S-OK = _rb-assert
    _rb-deferred-b @ CBR.RESULT CV-DATA@ 7 = _rb-assert
    _rb-deferred-b @ CBR.ACTUAL-REV @
        _rb-inner-instance @ CINST.REVISION @ = _rb-assert
    _rb-deferred-b @ _rb-request-completed? _rb-assert
    _rb-deferred-b-done @ 1 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

\ The owner sees a cancellation and completes the request as cancelled.
\ A capability with effects may not defer: the bus fails its request.
: _rb-deferred-cancel-case  ( -- )
    _rb-deferred-c @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-ACCEPTED = _rb-assert
    _rb-deferred-c @ CBR-CANCEL-REQUESTED? 0= _rb-assert
    _rb-deferred-c @ CBR-CANCEL
    _rb-deferred-c @ CBR-CANCEL-REQUESTED? _rb-assert
    _rb-deferred-c @ CBR-DEFERRED? _rb-assert
    _rb-deferred-c-done @ 0= _rb-assert
    CBUS-S-CANCELLED _rb-deferred-c @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED 0= _rb-assert
    _rb-deferred-c @ CBR.STATUS @ CBUS-S-CANCELLED = _rb-assert
    _rb-deferred-c @ CBR.ACTUAL-REV @ 0= _rb-assert
    _rb-deferred-c-done @ 1 = _rb-assert
    _rb-deferred-mutate @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-FAILED = _rb-assert
    _rb-deferred-mutate @ CBR.ERROR-CODE @ CBUS-S-ACCEPTED = _rb-assert
    _rb-deferred-mutate @ _rb-request-completed? _rb-assert
    _rb-deferred-mutate @ CBR-DEFERRED? 0= _rb-assert
    _rb-deferred-mutate-done @ 1 = _rb-assert
    _rb-inner-instance @ CINST.REVISION @ 1 = _rb-assert
    CBUS-S-OK _rb-deferred-mutate @ _rb-inner-instance @
        CBUS-COMPLETE-DEFERRED CBUS-S-INVALID = _rb-assert
    _rb-deferred-calls @ 4 = _rb-assert
    _rb-frame-restored
    _rb-stack ;

\ A host may give a bus a scope its handlers run in, such as the target
\ instance's own UIDL context.  The handler runs inside it with its own
\ instance, a throw unwinds through it, a nested dispatch on a scoped bus
\ leaves the outer frame current, and removing it runs handlers as they are.
: _rb-scope-case  ( -- )
    0 _rb-scope-calls ! 0 _rb-scope-depth ! 0 _rb-ok-depth !
    ['] _rb-scope 77 _rb-inner-bus @ CBUS-SCOPE!
    _rb-scoped-ok @ _rb-inner-bus @ CBUS-DISPATCH CBUS-S-OK = _rb-assert
    _rb-scope-calls @ 1 = _rb-assert
    _rb-scope-inst @ _rb-inner-instance @ = _rb-assert
    _rb-scope-context @ 77 = _rb-assert
    _rb-ok-depth @ 1 = _rb-assert
    _rb-scope-depth @ 0= _rb-assert
    _rb-scoped-ok-done @ 1 = _rb-assert
    _rb-frame-restored
    _rb-scoped-throw @ _rb-inner-bus @ CBUS-DISPATCH
        CBUS-S-FAILED = _rb-assert
    _rb-scoped-throw @ CBR.ERROR-CODE @ -731 = _rb-assert
    _rb-scope-calls @ 2 = _rb-assert
    _rb-scope-depth @ 0= _rb-assert
    _rb-scoped-throw-done @ 1 = _rb-assert
    _rb-frame-restored
    -1 _rb-handler-nests !
    _rb-scoped-nested @ _rb-nested-request !
    0 _rb-ok-depth !
    _rb-outer-scoped @ _rb-outer-bus @ CBUS-DISPATCH CBUS-S-OK = _rb-assert
    _rb-nested-status @ CBUS-S-OK = _rb-assert
    _rb-scope-calls @ 3 = _rb-assert
    _rb-ok-depth @ 1 = _rb-assert
    _rb-scope-depth @ 0= _rb-assert
    _rb-outer-scoped-done @ 1 = _rb-assert
    _rb-scoped-nested-done @ 1 = _rb-assert
    _rb-frame-restored
    0 0 _rb-inner-bus @ CBUS-SCOPE!
    _rb-inner-bus @ CBUS.SCOPE @ 0= _rb-assert
    _rb-outer-bus @ CBUS.SCOPE @ 0= _rb-assert
    _rb-stack ;

48 CONSTANT _RB-RING-N
CREATE _rb-ring-reqs _RB-RING-N 8 * ALLOT
CREATE _rb-ring-seen _RB-RING-N 8 * ALLOT
VARIABLE _rb-ring-bus
VARIABLE _rb-seq
VARIABLE _rb-hogs

: _rb-ring-req   ( index -- request ) 8 * _rb-ring-reqs + @ ;
: _rb-ring-seen@ ( index -- n ) 8 * _rb-ring-seen + @ ;

\ Stamps the request's cell with its place in the order of completion.
: _rb-ring-done  ( request -- )
    1 _rb-seq +! _rb-seq @ SWAP CBR.COMPLETE-DATA @ ! ;

\ Posts requests FIRST up to LAST.
: _rb-ring-post  ( first last -- )
    SWAP ?DO
        I _rb-ring-req _rb-ring-bus @ CBUS-POST CBUS-S-OK = _rb-assert
    LOOP ;

\ Takes every block memory has, as a chain through each block's first cell.
: _rb-hog  ( -- )
    0 _rb-hogs !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE _rb-hogs @ OVER ! _rb-hogs ! THEN
    REPEAT DROP ;

: _rb-unhog  ( -- )
    BEGIN _rb-hogs @ ?DUP WHILE DUP @ _rb-hogs ! FREE REPEAT ;

: _rb-ring-new  ( -- )
    _rb-registry @ 0 CBUS-NEW DUP 0= _rb-assert DROP _rb-ring-bus ! ;

\ The queue holds as many requests as memory does, in the order they were
\ posted, while its ring grows around its end.  A ring memory cannot grow
\ refuses the post and leaves the request free to post again.
: _rb-ring-case  ( -- )
    _rb-ring-new 0 _rb-seq !
    _RB-RING-N 0 ?DO
        _rb-inner-ok-cap _rb-inner-instance @ _rb-request-new
        ['] _rb-ring-done OVER CBR.COMPLETE-XT !
        I 8 * _rb-ring-seen + DUP 0 SWAP ! OVER CBR.COMPLETE-DATA !
        I 8 * _rb-ring-reqs + !
    LOOP
    0 5 _rb-ring-post
    3 _rb-ring-bus @ CBUS-PUMP 3 = _rb-assert
    5 40 _rb-ring-post
    _rb-ring-bus @ CBUS.COUNT @ 37 = _rb-assert
    _rb-ring-bus @ CBUS.ROOM @ 64 = _rb-assert
    64 _rb-ring-bus @ CBUS-PUMP 37 = _rb-assert
    _rb-ring-bus @ CBUS.COUNT @ 0= _rb-assert
    40 0 ?DO I _rb-ring-seen@ I 1+ = _rb-assert LOOP
    _rb-ring-bus @ CBUS-FREE

    _rb-ring-new 0 _rb-seq !
    40 48 _rb-ring-post
    _rb-ring-bus @ CBUS.ROOM @ 8 = _rb-assert
    _rb-hog
    0 _rb-ring-req _rb-ring-bus @ CBUS-POST
    _rb-unhog
    CBUS-S-NOMEM = _rb-assert
    0 _rb-ring-req CBR-LIFECYCLE-BUSY? 0= _rb-assert
    _rb-ring-bus @ CBUS.COUNT @ 8 = _rb-assert
    _rb-ring-bus @ CBUS.ROOM @ 8 = _rb-assert
    _rb-ring-bus @ CBUS.DROPPED @ 1 = _rb-assert
    0 _rb-ring-req _rb-ring-bus @ CBUS-POST CBUS-S-OK = _rb-assert
    _rb-ring-bus @ CBUS.ROOM @ 16 = _rb-assert
    16 _rb-ring-bus @ CBUS-PUMP 9 = _rb-assert
    48 40 ?DO I _rb-ring-seen@ I 39 - = _rb-assert LOOP
    0 _rb-ring-seen@ 9 = _rb-assert
    _rb-ring-bus @ CBUS-FREE
    _RB-RING-N 0 ?DO I _rb-ring-req CBR-FREE LOOP
    _rb-stack ;

: _rb-cleanup  ( -- )
    _rb-outer-ok @ CBR-FREE _rb-inner-ok @ CBR-FREE
    _rb-outer-stale @ CBR-FREE _rb-inner-stale @ CBR-FREE
    _rb-outer-throw @ CBR-FREE _rb-inner-throw @ CBR-FREE
    _rb-outer-policy @ CBR-FREE _rb-inner-policy @ CBR-FREE
    _rb-inner-no-effect @ CBR-FREE
    _rb-inner-no-effect-bad @ CBR-FREE
    _rb-deferred-a @ CBR-FREE _rb-deferred-b @ CBR-FREE
    _rb-deferred-c @ CBR-FREE _rb-deferred-mutate @ CBR-FREE
    _rb-scoped-ok @ CBR-FREE _rb-scoped-throw @ CBR-FREE
    _rb-outer-scoped @ CBR-FREE _rb-scoped-nested @ CBR-FREE
    _rb-outer-bus @ CBUS-FREE _rb-inner-bus @ CBUS-FREE
    _rb-outer-instance @ _rb-registry @ CREG-INST- 0= _rb-assert
    _rb-inner-instance @ _rb-registry @ CREG-INST- 0= _rb-assert
    _rb-registry @ CREG-FREE
    _rb-outer-instance @ CINST-FREE
    _rb-inner-instance @ CINST-FREE
    _rb-stack ;

: _rb-run  ( -- )
    0 _rb-fails ! 0 _rb-checks ! 0 _rb-inner-ok-calls !
    0 _rb-no-effect-calls ! 0 _rb-no-effect-bad-output !
    0 _rb-policy-calls ! 0 _rb-policy-enabled !
    0 _rb-held ! 0 _rb-deferred-calls !
    _rb-setup
    101 _CBD-REQ ! 102 _CBD-INST ! 103 _CBD-CAP ! 104 _CBD-BUS !
    DEPTH _rb-depth !
    _rb-success-case
    _rb-stale-case
    _rb-throw-case
    _rb-policy-case
    _rb-no-effect-case
    _rb-deferred-case
    _rb-deferred-pump-case
    _rb-deferred-cancel-case
    _rb-scope-case
    _rb-ring-case
    _rb-cleanup
    _rb-fails @ 0= IF
        ." REQUEST BUS REENTRANCY PASS " _rb-checks @ .
    ELSE
        ." REQUEST BUS REENTRANCY FAIL " _rb-fails @ .
        ." / " _rb-checks @ .
    THEN CR ;

_rb-run
'''


def test_request_bus_reentrancy(tmp_path: Path) -> None:
    PROFILES[PROFILE_NAME] = Profile(
        roots=("interop/endpoint.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("REQUEST BUS REENTRANCY PASS",),
        stable_markers=("REQUEST BUS REENTRANCY PASS",),
        failure_markers=("REQUEST BUS REENTRANCY FAIL",),
    )
    image = build_image(PROFILE_NAME, tmp_path / "request-bus-reentrancy.img")
    assert smoke(
        PROFILE_NAME,
        image,
        cols=100,
        rows=30,
        max_steps=800_000_000,
        timeout=35.0,
    )


if __name__ == "__main__":
    import tempfile

    with tempfile.TemporaryDirectory() as directory:
        test_request_bus_reentrancy(Path(directory))
