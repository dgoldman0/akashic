\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  delegated-call.f - One delegated request at a time, under a run
\ =====================================================================
\  A call (DCALL) carries one request its caller makes on the request
\  bus under the bus's agent principal, as each tool call of an Agent
\  run is made: through the facet and budgets of the run bound to it
\  (mandate-run.f), or with no run, when the bus's policy decides.
\  DCALL-CALL takes the target instance and capability the caller found,
\  the caller's arguments, the caller's number for its run and the
\  invocation id the caller derived.  It reserves a call of the run's
\  tool budget and the most result the facet lets the call disclose,
\  copies the arguments and fills the operands the entry's scope
\  determines (capability-facet.f), seals them, names the run's Context,
\  epoch, Practice and Mandate, has the run issue a one-use grant
\  (run-grant.f) for an observation the facet lets it make on its own or
\  for a change it may commit within an approved permission, and posts
\  the request.  A change that needs review waits in DCALL-S-APPROVAL
\  until DCALL-RESOLVE approves it, under a reviewed-commit grant, or
\  denies it.  Completion measures the result as compact JSON against
\  the reservation, suppresses one over its bound to null, and refunds
\  the rest; once a change of the run's commits, the exact state of a
\  bound resource its result gives moves the run's view of that resource
\  (MRUN-STATE-ADVANCE).  DCALL-CANCEL, DCALL-CLEAR and DCALL-FREE end it,
\  and DCALL-ABANDON gives up a request still out as its holder closes.
\
\  A call record is DCALL-SIZE bytes its holder owns, alone or inside a
\  record of its own, as the Agent's tool gateway holds one.  Every call
\  record shares one recursive guard, DCALL-GUARD, which completion takes
\  from inside the bus; a holder that keeps state with its call changes it
\  under the same guard, and no word holds the guard while it enters the
\  bus.  docs/interop/delegated-call.md describes the call,
\  the run record and the grant.
\ =====================================================================

PROVIDED akashic-interop-dcall

REQUIRE ../runtime/registry.f
REQUIRE capability.f
REQUIRE request-bus.f
REQUIRE codecs/json-value.f
REQUIRE mandate-run.f
REQUIRE run-grant.f
REQUIRE ../concurrency/guard.f

0 CONSTANT DCALL-S-IDLE
1 CONSTANT DCALL-S-QUEUED
2 CONSTANT DCALL-S-APPROVAL
3 CONSTANT DCALL-S-COMPLETE

  0 CONSTANT _DCL-BUS
  8 CONSTANT _DCL-CALLER
 16 CONSTANT _DCL-REQUEST
 24 CONSTANT _DCL-STATE
 32 CONSTANT _DCL-RUN-ID
 40 CONSTANT _DCL-REVISION
 48 CONSTANT _DCL-NAME
_DCL-NAME CV-SIZE + CONSTANT _DCL-MANDATE-RUN
_DCL-MANDATE-RUN 8 + CONSTANT _DCL-ARGS-LEN
_DCL-ARGS-LEN 8 + CONSTANT _DCL-ARGS-DIGEST
_DCL-ARGS-DIGEST SHA3-256-LEN + CONSTANT _DCL-AUDIT-FLAGS
_DCL-AUDIT-FLAGS 8 + CONSTANT _DCL-RESULT-RESERVED
_DCL-RESULT-RESERVED 8 + CONSTANT _DCL-ERR-A
_DCL-ERR-A 8 + CONSTANT _DCL-ERR-U
_DCL-ERR-U 8 + CONSTANT DCALL-SIZE

1 CONSTANT DCALL-AF-FINGERPRINT
2 CONSTANT DCALL-AF-SUPPRESSED
CBR-ARGS-CANONICAL-MAX CONSTANT DCALL-ARGS-MAX
DCALL-ARGS-MAX CONSTANT DCALL-ARGS-REVIEW-MAX
4 CONSTANT DCALL-FALLBACK-BYTES       \ compact JSON `null`

\ Call state and the module scratch used to mutate it share one recursive
\ boundary.  No word may hold this guard while entering CBUS: completion runs
\ from inside CBUS dispatch and acquires the guard in the opposite direction.
\ A holder that keeps state with its call, as the Agent's gateway keeps its
\ catalog, changes it under the same guard (xt DCALL-GUARD WITH-GUARD), so
\ completion never finds it half made.
GUARD DCALL-GUARD

\ The bus the call posts on; the component instance its requests name as
\ their caller, or 0; the request it owns, or 0; its state (DCALL-S-); the
\ caller's number for the run the call serves; the count of its changes,
\ and its holder's; the operation's id, a value; the run bound to it, or 0;
\ its arguments' sealed length and digest; its audit flags (DCALL-AF-);
\ and the result bytes it has reserved of the run's disclosure budget.
: DCALL.BUS          ( call -- a ) _DCL-BUS + ;
: DCALL.CALLER       ( call -- a ) _DCL-CALLER + ;
: DCALL.REQUEST      ( call -- a ) _DCL-REQUEST + ;
: DCALL.STATE        ( call -- a ) _DCL-STATE + ;
: DCALL.RUN-ID       ( call -- a ) _DCL-RUN-ID + ;
: DCALL.REVISION     ( call -- a ) _DCL-REVISION + ;
: DCALL.NAME         ( call -- value ) _DCL-NAME + ;
: DCALL.MANDATE-RUN  ( call -- a ) _DCL-MANDATE-RUN + ;
: DCALL.ARGS-LEN     ( call -- a ) _DCL-ARGS-LEN + ;
: DCALL.ARGS-DIGEST  ( call -- a ) _DCL-ARGS-DIGEST + ;
: DCALL.AUDIT-FLAGS  ( call -- a ) _DCL-AUDIT-FLAGS + ;
: DCALL.RESULT-RESERVED ( call -- a ) _DCL-RESULT-RESERVED + ;
: DCALL.ERR-A        ( call -- a ) _DCL-ERR-A + ;
: DCALL.ERR-U        ( call -- a ) _DCL-ERR-U + ;

: DCALL-ERROR$  ( call -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP DCALL.ERR-A @ SWAP DCALL.ERR-U @ ;

: DCALL-ERROR-CLEAR  ( call -- )
    DUP 0= IF DROP EXIT THEN
    0 OVER DCALL.ERR-A ! 0 SWAP DCALL.ERR-U ! ;

: _DCALL-ERR!  ( a u call -- )
    TUCK DCALL.ERR-U ! DCALL.ERR-A ! ;

\ DCALL-INIT ( bus caller call -- )
\   Makes CALL an idle call on BUS whose requests name CALLER, a component
\   instance, as their caller, or no caller when CALLER is 0.
: DCALL-INIT  ( bus caller call -- )
    DUP DCALL-SIZE 0 FILL
    TUCK DCALL.CALLER ! TUCK DCALL.BUS !
    1 SWAP DCALL.REVISION ! ;

\ Refund some or all of a call's pre-dispatch result reservation.  The call
\ owns at most one request, so its cell is also the exact outstanding
\ reservation for cancellation and setup-failure cleanup.
: _DCALL-REFUND  ( bytes call -- )
    >R
    DUP 0< IF DROP R> DROP EXIT THEN
    R@ DCALL.RESULT-RESERVED @ MIN
    DUP R@ DCALL.MANDATE-RUN @ ?DUP IF
        MRUN-DISCLOSE-REFUND
    ELSE
        DROP
    THEN
    NEGATE R@ DCALL.RESULT-RESERVED +!
    R> DROP ;

: _DCALL-REFUND-ALL  ( call -- )
    DUP DCALL.RESULT-RESERVED @ SWAP _DCALL-REFUND ;

VARIABLE _DCF-C
VARIABLE _DCF-BUF
VARIABLE _DCF-CAP
GUARD _dcall-canonical-guard

\ The request owns a recursive CV-COPY of the caller's arguments.  Review,
\ audit, and dispatch all address this one immutable request.
: DCALL-ARGS-VALUE  ( call -- value | 0 )
    DCALL.REQUEST @ DUP IF CBR.ARGS THEN ;

\ Canonical form is type-tagged IVJSON over the owned CV.  CV map insertion
\ order is preserved, so the same exact request has one byte encoding.
: _DCALL-ARGS-CANONICAL  ( buffer capacity call -- length status )
    _DCF-C ! _DCF-CAP ! _DCF-BUF !
    _DCF-C @ DCALL-ARGS-VALUE DUP 0= IF
        DROP 0 IVJSON-E-INVALID EXIT
    THEN
    _DCF-BUF @ _DCF-CAP @ IVJSON-TYPED-ENCODE ;

: DCALL-ARGS-CANONICAL  ( buffer capacity call -- length status )
    ['] _DCALL-ARGS-CANONICAL _dcall-canonical-guard WITH-GUARD ;

\ Return caller-owned canonical bytes.  This avoids a borrowed module-global
\ review buffer whose contents another call could change after return.
: DCALL-ARGS-BYTES  ( call -- addr length status )
    >R DCALL-ARGS-MAX ALLOCATE DUP IF
        NIP R> DROP 0 0 ROT EXIT
    THEN
    DROP DUP DCALL-ARGS-MAX R> DCALL-ARGS-CANONICAL
    DUP IF
        >R DROP FREE 0 0 R>
    THEN ;

: _DCALL-SEAL-CLEAR  ( call -- )
    DUP 0 SWAP DCALL.ARGS-LEN !
    DUP DCALL.ARGS-DIGEST SHA3-256-LEN 0 FILL
    0 SWAP DCALL.AUDIT-FLAGS ! ;

: _DCALL-SEAL-LOCKED!  ( call -- status )
    DUP _DCF-C ! _DCALL-SEAL-CLEAR
    _DCF-C @ DCALL.REQUEST @ DUP 0= IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CBR-ARGS-SEAL! ?DUP IF 2DROP CBUS-S-INVALID EXIT THEN
    DUP CBR.ARGS-LEN @ _DCF-C @ DCALL.ARGS-LEN !
    CBR.ARGS-DIGEST _DCF-C @ DCALL.ARGS-DIGEST
        SHA3-256-LEN MOVE
    DCALL-AF-FINGERPRINT _DCF-C @ DCALL.AUDIT-FLAGS !
    CBUS-S-OK ;

: _DCALL-SEAL!  ( call -- status )
    ['] _DCALL-SEAL-LOCKED!
        _dcall-canonical-guard WITH-GUARD ;

: DCALL-ARGS-FINGERPRINT  ( call -- digest-a digest-u canonical-u | 0 0 0 )
    DUP DCALL.AUDIT-FLAGS @ DCALL-AF-FINGERPRINT AND 0= IF
        DROP 0 0 0 EXIT
    THEN
    DUP DCALL.ARGS-DIGEST SHA3-256-LEN ROT DCALL.ARGS-LEN @ ;

: _DCALL-ARGS-MATCH?  ( call -- flag )
    DUP _DCF-C ! DCALL.AUDIT-FLAGS @
        DCALL-AF-FINGERPRINT AND 0= IF 0 EXIT THEN
    _DCF-C @ DCALL.REQUEST @ DUP 0= IF DROP 0 EXIT THEN
    DUP CBR-ARGS-SEAL-MATCH? 0= IF DROP 0 EXIT THEN
    DUP CBR.ARGS-LEN @ _DCF-C @ DCALL.ARGS-LEN @ <> IF
        DROP 0 EXIT
    THEN
    CBR.ARGS-DIGEST _DCF-C @ DCALL.ARGS-DIGEST
        SHA3-256-COMPARE ;

: DCALL-ARGS-MATCH?  ( call -- flag )
    ['] _DCALL-ARGS-MATCH?
        _dcall-canonical-guard WITH-GUARD ;

\ Approval is meaningful only when the complete immutable operand can be
\ presented to the reviewer.  This check lives below every caller's screen,
\ so every caller shares the same boundary.
: DCALL-ARGS-REVIEWABLE?  ( call -- flag )
    DUP DCALL.AUDIT-FLAGS @ DCALL-AF-FINGERPRINT AND 0= IF
        DROP 0 EXIT
    THEN
    DUP DCALL.ARGS-LEN @ DCALL-ARGS-REVIEW-MAX > IF DROP 0 EXIT THEN
    DCALL-ARGS-MATCH? ;

VARIABLE _DCM-RUN
VARIABLE _DCM-C

\ Binds RUN, an active Mandate run, to the idle CALL, which retains it, so
\ the call's requests go under it from now on.
: _DCALL-MANDATE!  ( run call -- status )
    _DCM-C ! _DCM-RUN !
    _DCM-C @ 0= _DCM-RUN @ MRUN-ACTIVE? 0= OR IF
        CBUS-S-INVALID EXIT
    THEN
    _DCM-C @ DCALL.STATE @ DCALL-S-IDLE <> IF
        CBUS-S-BUSY EXIT
    THEN
    _DCM-C @ DCALL.MANDATE-RUN @ _DCM-RUN @ = IF CBUS-S-OK EXIT THEN
    _DCM-RUN @ MRUN-RETAIN ?DUP IF
        DROP CBUS-S-INVALID EXIT
    THEN
    _DCM-C @ _DCALL-REFUND-ALL
    _DCM-C @ DCALL.MANDATE-RUN @ ?DUP IF MRUN-RELEASE THEN
    _DCM-RUN @ _DCM-C @ DCALL.MANDATE-RUN !
    CBUS-S-OK ;

\ Releases the run bound to the idle CALL; its requests then go with none.
: _DCALL-MANDATE-CLEAR  ( call -- status )
    DUP 0= IF DROP CBUS-S-INVALID EXIT THEN
    DUP DCALL.STATE @ DCALL-S-IDLE <> IF DROP CBUS-S-BUSY EXIT THEN
    DUP _DCALL-REFUND-ALL
    DUP DCALL.MANDATE-RUN @ >R
    0 SWAP DCALL.MANDATE-RUN !
    R> ?DUP IF MRUN-RELEASE THEN
    CBUS-S-OK ;

' _DCALL-MANDATE! CONSTANT _dcall-mandate-store-xt
' _DCALL-MANDATE-CLEAR CONSTANT _dcall-mandate-clear-xt

\ DCALL-MANDATE! ( run call -- status )
\   Binds RUN to the idle CALL, as _DCALL-MANDATE! says: CBUS-S-OK, also
\   when RUN is bound already; CBUS-S-INVALID for a run that is not active;
\   CBUS-S-BUSY while the call has a request.
: DCALL-MANDATE!  ( run call -- status )
    _dcall-mandate-store-xt DCALL-GUARD WITH-GUARD ;

\ DCALL-MANDATE-CLEAR ( call -- status )
\   Releases the run bound to the idle CALL: CBUS-S-OK, or CBUS-S-BUSY
\   while the call has a request.
: DCALL-MANDATE-CLEAR  ( call -- status )
    _dcall-mandate-clear-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-ISSUE-GRANT  ( grant-flags required-facet-flags call -- status )
    >R R@ DCALL.REQUEST @ R@ DCALL.MANDATE-RUN @ R> DCALL.BUS @
    RGRANT-ISSUE ;

0x7FFFFFFFFFFFFFFF CONSTANT _DCALL-DISCLOSURE-MAX
\ The measuring scratch: its address and its room.  It grows to the result
\ being measured, so only memory bounds a result, and goes back to memory,
\ wiped, once each measurement ends.
CREATE _DCJ-JSON 0 , 0 ,
: _DCJ-JSON-FREE  ( -- )
    _DCJ-JSON @ ?DUP IF DUP _DCJ-JSON CELL+ @ 0 FILL FREE THEN
    0 _DCJ-JSON ! 0 _DCJ-JSON CELL+ ! ;

\ Measure the exact compact JSON representation a result is disclosed in.
\ The scalar compatibility helper below saturates on a codec failure; the
\ completion gate instead substitutes a bounded null while preserving a
\ handler success that may already include committed owner-side effects.
: _DCALL-SIZE-RAW  ( value -- bytes ior )
    _DCJ-JSON IVJSON-ENCODE-GROWN ;

GUARD _dcall-result-guard

\ Encoding is used only for measurement.  The scratch can contain exact
\ operation output, including credentials or private document text, so
\ erase its whole room and free it before releasing the guard on both
\ ordinary and exceptional exits.
: _DCALL-SIZE-AROUND  ( value xt -- bytes ior )
    \ Keeping the cleanup frame independent of the encoder also makes the
    \ exceptional path directly testable instead of relying on a codec bug to
    \ throw after writing sensitive bytes.
    CATCH
    _DCJ-JSON-FREE
    ?DUP IF THROW THEN ;

: _DCALL-SIZE-CLEAN  ( value -- bytes ior )
    ['] _DCALL-SIZE-RAW _DCALL-SIZE-AROUND ;

' _DCALL-SIZE-CLEAN CONSTANT _dcall-size-xt
: _DCALL-RESULT-SIZE  ( value -- bytes ior )
    _dcall-size-xt _dcall-result-guard WITH-GUARD ;

: _DCALL-RESULT-BYTES  ( value -- bytes )
    _DCALL-RESULT-SIZE
    DUP IF 2DROP _DCALL-DISCLOSURE-MAX ELSE DROP THEN ;

VARIABLE _DCD-REQ
VARIABLE _DCD-C
VARIABLE _DCD-BYTES

: _DCALL-RESULT-SUPPRESS  ( error-a error-u error-code -- )
    _DCD-REQ @ CBR.RESULT CV-FREE
    _DCD-REQ @ CBR.RESULT CV-NULL!
    _DCD-REQ @ CBR-ERROR!
    _DCD-C @ DCALL.AUDIT-FLAGS DUP @
        DCALL-AF-SUPPRESSED OR SWAP !
    DCALL-FALLBACK-BYTES _DCD-BYTES ! ;

: _DCALL-DISCLOSURE-GATE  ( request call -- status )
    _DCD-C ! _DCD-REQ !
    _DCD-REQ @ CBR.STATUS @ CBUS-RESULT-BEARING? 0= IF
        \ Approval is an intermediate dispatch result; keep its reservation
        \ across review and requeue.  Every terminal non-result refunds it.
        _DCD-REQ @ CBR.STATUS @ CBUS-S-NEEDS-APPROVAL <> IF
            _DCD-C @ _DCALL-REFUND-ALL
        THEN
        MRUN-S-OK EXIT
    THEN
    _DCD-REQ @ CBR.RESULT _DCALL-RESULT-SIZE DUP IF
        >R DROP
        \ A handler may already have committed owner-side effects.  Preserve
        \ success and substitute a bounded JSON null even on an unscoped
        \ call, so a caller cannot interpret a projection defect as a
        \ retryable operation failure and duplicate the effect.
        S" Tool result was suppressed after an encoding contract breach"
            R> _DCALL-RESULT-SUPPRESS
    ELSE
        DROP _DCD-BYTES !
    THEN
    _DCD-C @ DCALL.MANDATE-RUN @ ?DUP 0= IF
        MRUN-S-OK EXIT
    THEN
    DROP
    _DCD-C @ DCALL.RESULT-RESERVED @ DUP
        DCALL-FALLBACK-BYTES < IF
        DROP MRUN-S-DENIED EXIT
    THEN
    _DCD-BYTES @ < IF
        S" Tool result was suppressed after exceeding its declared bound"
            MRUN-S-BUDGET _DCALL-RESULT-SUPPRESS
    THEN
    _DCD-C @ DCALL.RESULT-RESERVED @ _DCD-BYTES @ -
        _DCD-C @ _DCALL-REFUND
    \ The bytes left in MRUN.DISCLOSURE-USED are now delivered usage, not
    \ an outstanding reservation.  Clearing this ownership cell without a
    \ second refund keeps CLEAR and the next call from erasing that charge.
    0 _DCD-C @ DCALL.RESULT-RESERVED !
    MRUN-S-OK ;

\ A change the call's run made has committed: the owner's result may give
\ the new exact state of the bound resource the change named, and the
\ run's view of it moves there (MRUN-STATE-ADVANCE), so the run's next
\ call fills the state its own change produced.
: _DCALL-OWN-WRITES  ( call -- )
    DUP DCALL.MANDATE-RUN @ ?DUP 0= IF DROP EXIT THEN        ( call run )
    SWAP DCALL.REQUEST @ >R
    R@ CBR.TARGET-ID @ R@ CBR.TARGET-GEN @ R@ CBR.CAP @
        CFENTRY-F-REVIEW-COMMIT 4 PICK MRUN-OP?               ( run entry|0 )
    ?DUP 0= IF DROP R> DROP EXIT THEN
    R@ CBR.ARGS R> CBR.RESULT ROT 3 ROLL MRUN-STATE-ADVANCE DROP ;

: _DCALL-COMPLETE-BODY  ( request -- )
    DUP _DCD-REQ ! CBR.COMPLETE-DATA @ DUP _DCD-C ! >R
    _DCD-REQ @ _DCD-C @ _DCALL-DISCLOSURE-GATE ?DUP IF
        _DCD-REQ @ CBR.RESULT CV-FREE
        _DCD-REQ @ CBR.ERROR-U @ 0= IF
            S" Mandate disclosure denied the tool result" ROT
                _DCD-REQ @ CBR-ERROR!
            CBUS-S-DENIED
        ELSE
            DROP CBUS-S-FAILED
        THEN
        _DCD-REQ @ CBR.STATUS !
    THEN
    _DCD-REQ @ CBR.STATUS @ CBUS-S-OK = IF R@ _DCALL-OWN-WRITES THEN
    _DCD-REQ @
    CBR.STATUS @ CBUS-S-NEEDS-APPROVAL = IF
        DCALL-S-APPROVAL
    ELSE
        DCALL-S-COMPLETE
    THEN
    R@ DCALL.STATE !
    1 R> DCALL.REVISION +! ;

\ Pump callbacks run under the request-bus guard.  They enter only the call
\ state guard; every public POST/DISPATCH path releases it before entering
\ the bus, preventing an AB/BA lock cycle across cores.
' _DCALL-COMPLETE-BODY CONSTANT _dcall-complete-body-xt
: _DCALL-COMPLETE  ( request -- )
    _dcall-complete-body-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-REVOKE  ( call -- )
    DUP DCALL.REQUEST @ ?DUP IF
        DUP CBR.HANDLE IH-VALID? IF
            CBR.HANDLE SWAP DCALL.BUS @ CBUS.AUTHORITY @ ?DUP IF
                AHT-REVOKE DROP
            ELSE
                DROP
            THEN
        ELSE
            2DROP
        THEN
    ELSE
        DROP
    THEN ;

: _DCALL-FREE  ( call -- )
    DUP 0= IF DROP EXIT THEN
    DUP DCALL.STATE @ DUP DCALL-S-QUEUED =
    SWAP DCALL-S-APPROVAL = OR IF
        DROP CBUS-E-DISPATCH-ACTIVE THROW
    THEN
    DUP _DCALL-REFUND-ALL
    DUP _DCALL-REVOKE
    DUP DCALL.REQUEST @ ?DUP IF CBR-FREE THEN
    0 OVER DCALL.REQUEST !
    DUP DCALL.MANDATE-RUN @ >R
    0 OVER DCALL.MANDATE-RUN !
    R> ?DUP IF MRUN-RELEASE THEN
    DCALL.NAME CV-FREE ;

VARIABLE _DCP-ARGS
VARIABLE _DCP-RUN-ID
VARIABLE _DCP-ID
VARIABLE _DCP-C
VARIABLE _DCP-INST
VARIABLE _DCP-CAP
VARIABLE _DCP-REQ
VARIABLE _DCP-MRUN
VARIABLE _DCP-RESERVED
VARIABLE _DCP-ENTRY
VARIABLE _DCP-MAX-RESULT

: _DCALL-CLEANUP  ( status -- status )
    _DCP-C @ _DCALL-REFUND-ALL
    _DCP-C @ _DCALL-REVOKE
    _DCP-REQ @ ?DUP IF CBR-FREE THEN
    0 _DCP-C @ DCALL.REQUEST !
    _DCP-C @ DCALL.NAME CV-FREE
    _DCP-C @ _DCALL-SEAL-CLEAR
    DCALL-S-IDLE _DCP-C @ DCALL.STATE !
    _DCP-RESERVED @ IF
        _DCP-C @ DCALL.MANDATE-RUN @ ?DUP IF MRUN-TOOL-REFUND THEN
        0 _DCP-RESERVED !
    THEN ;

: _DCALL-ERROR  ( status -- 0 0 0 0 status )
    >R 0 0 0 0 R> ;

: _DCALL-CLEANUP-ERROR  ( status -- 0 0 0 0 status )
    _DCALL-CLEANUP _DCALL-ERROR ;

\ The grant a call is issued at once, under the run: an observation the
\ facet lets the run make on its own, or a change it may commit within an
\ approved permission.  A change that needs review gets its grant when
\ DCALL-RESOLVE approves it.  _DCP-ENTRY is the call's facet entry.
: _DCALL-GRANT  ( -- status )
    _DCP-INST @ CINST.ID @ _DCP-INST @ CINST.GENERATION @
    _DCP-CAP @ CFENTRY-F-AUTO-OBSERVE _DCP-MRUN @ MRUN-OP? IF
        AGR-F-MANDATE-AUTO
        CFENTRY-F-INVOKE CFENTRY-F-AUTO-OBSERVE OR
        _DCP-C @ _DCALL-ISSUE-GRANT EXIT
    THEN
    _DCP-ENTRY @ CFENTRY.FLAGS @ CFENTRY-F-APPROVED AND IF
        AGR-F-REVIEWED-COMMIT
        CFENTRY-F-INVOKE CFENTRY-F-REVIEW-COMMIT OR
        CFENTRY-F-APPROVED OR
        _DCP-C @ _DCALL-ISSUE-GRANT EXIT
    THEN
    CBUS-S-OK ;

: _DCALL-PREP
  ( instance cap args run-id invocation call -- call mandate-run request bus status )
    _DCP-C ! _DCP-ID ! _DCP-RUN-ID ! _DCP-ARGS ! _DCP-CAP ! _DCP-INST !
    _DCP-C @ DCALL-ERROR-CLEAR
    0 _DCP-REQ ! 0 _DCP-MRUN ! 0 _DCP-RESERVED !
    0 _DCP-ENTRY ! 0 _DCP-MAX-RESULT !
    _DCP-ID @ 0= IF
        S" Invalid tool invocation id" _DCP-C @ _DCALL-ERR!
        CBUS-S-INVALID _DCALL-ERROR EXIT
    THEN
    _DCP-C @ DCALL.STATE @ DCALL-S-IDLE <> IF
        S" Another tool call is already active" _DCP-C @ _DCALL-ERR!
        CBUS-S-BUSY _DCALL-ERROR EXIT
    THEN
    _DCP-C @ _DCALL-REFUND-ALL
    _DCP-CAP @ 0= _DCP-INST @ 0= OR IF
        S" Tool capability is not available" _DCP-C @ _DCALL-ERR!
        CBUS-S-NO-HANDLER _DCALL-ERROR EXIT
    THEN
    _DCP-C @ DCALL.MANDATE-RUN @ ?DUP IF
        DUP _DCP-MRUN ! MRUN-TOOL-RESERVE ?DUP IF
            S" Tool call budget exceeded for this turn" _DCP-C @ _DCALL-ERR!
            _DCALL-ERROR EXIT
        THEN
        -1 _DCP-RESERVED !
        \ Reserve the facet's complete declared result allowance before any
        \ handler or reviewed effect can run.  Completion charges the actual
        \ compact JSON size and refunds the unused remainder.
        _DCP-INST @ CINST.ID @ _DCP-INST @ CINST.GENERATION @
        _DCP-CAP @ CFENTRY-F-DISCLOSE-RESULT _DCP-MRUN @ MRUN-OP?
        DUP 0= IF
            DROP S" Operation is not allowed by the active access profile"
                _DCP-C @ _DCALL-ERR!
            CBUS-S-DENIED _DCALL-CLEANUP-ERROR EXIT
        THEN _DCP-ENTRY !
        _DCP-ENTRY @ CFENTRY.MAX-RESULT @ DUP
        DCALL-FALLBACK-BYTES < IF
            DROP
            S" Operation result allowance is below the minimum"
                _DCP-C @ _DCALL-ERR!
            CBUS-S-INVALID _DCALL-CLEANUP-ERROR EXIT
        THEN
        \ The run cannot disclose more than its budget has left.  A broader
        \ facet remains callable: reserve what is left and suppress any
        \ larger handler result to null.
        _DCP-MRUN @ MRUN-DISCLOSE-LEFT MIN
        DUP DCALL-FALLBACK-BYTES < IF
            DROP S" Disclosure budget exceeded for this turn"
                _DCP-C @ _DCALL-ERR!
            MRUN-S-BUDGET _DCALL-CLEANUP-ERROR EXIT
        THEN
        _DCP-MAX-RESULT !
        _DCP-MAX-RESULT @ _DCP-ENTRY @ _DCP-MRUN @
            MRUN-DISCLOSE-RESERVE ?DUP IF
            S" Disclosure budget exceeded for this turn"
                _DCP-C @ _DCALL-ERR!
            _DCALL-CLEANUP-ERROR EXIT
        THEN
        _DCP-MAX-RESULT @ _DCP-C @ DCALL.RESULT-RESERVED !
    THEN
    CBR-NEW DUP IF
        S" Out of memory creating tool request" _DCP-C @ _DCALL-ERR!
        NIP _DCALL-CLEANUP-ERROR EXIT
    THEN DROP
    DUP _DCP-REQ ! _DCP-C @ DCALL.REQUEST !
    _DCP-CAP @ CAP-ID _DCP-C @ DCALL.NAME CV-STRING! ?DUP IF
        S" Out of memory recording tool name" _DCP-C @ _DCALL-ERR!
        _DCALL-CLEANUP-ERROR EXIT
    THEN
    _DCP-ARGS @ _DCP-REQ @ CBR.ARGS CV-COPY ?DUP IF
        DROP S" Invalid tool arguments" _DCP-C @ _DCALL-ERR!
        CBUS-S-INVALID _DCALL-CLEANUP-ERROR EXIT
    THEN
    \ The operands the run's scope determines, written before the seal so
    \ review shows them and the grant checks them.
    _DCP-ENTRY @ IF
        _DCP-REQ @ CBR.ARGS _DCP-CAP @ CAP.IN-SCHEMA @ _DCP-ENTRY @
        _DCP-MRUN @ MRUN.FACET CFENTRY-SCOPE-FILL IF
            S" Out of memory filling scoped operands" _DCP-C @ _DCALL-ERR!
            CBUS-S-NOMEM _DCALL-CLEANUP-ERROR EXIT
        THEN
    THEN
    \ Seal the canonical deep copy before the request can enter the bus.
    _DCP-C @ _DCALL-SEAL! ?DUP IF
        S" Invalid or oversized tool arguments" _DCP-C @ _DCALL-ERR!
        _DCALL-CLEANUP-ERROR EXIT
    THEN
    CPRINC-AGENT _DCP-REQ @ CBR.PRINCIPAL !
    _DCP-C @ DCALL.CALLER @ ?DUP IF
        DUP CINST.ID @ _DCP-REQ @ CBR.CALLER-ID !
        CINST.GENERATION @ _DCP-REQ @ CBR.CALLER-GEN !
    THEN
    _DCP-INST @ CINST.ID @ _DCP-REQ @ CBR.TARGET-ID !
    _DCP-INST @ CINST.GENERATION @ _DCP-REQ @ CBR.TARGET-GEN !
    _DCP-INST @ CINST.REVISION @ _DCP-REQ @ CBR.EXPECT-REV !
    _DCP-CAP @ _DCP-REQ @ CBR.CAP !
    _DCP-MRUN @ IF
        _DCP-MRUN @ MRUN.CONTEXT @ DUP CTX.ID @
            _DCP-REQ @ CBR.CONTEXT-ID !
        CTX.GENERATION @ _DCP-REQ @ CBR.CONTEXT-GEN !
        _DCP-MRUN @ MRUN.MANDATE MAND.ACTIVATION-EPOCH @
            _DCP-REQ @ CBR.EPOCH !
        _DCP-MRUN @ MRUN.MANDATE MAND.PRACTICE-ID
            _DCP-REQ @ CBR.PRACTICE-ID RID-COPY
        _DCP-MRUN @ MRUN.MANDATE MAND.ID
            _DCP-REQ @ CBR.MANDATE-ID RID-COPY
    ELSE
        _DCP-C @ DCALL.CALLER @ ?DUP IF
            DUP CINST.ID @ _DCP-REQ @ CBR.CONTEXT-ID !
            CINST.GENERATION @ _DCP-REQ @ CBR.CONTEXT-GEN !
        THEN
        _DCP-C @ DCALL.BUS @ CBUS.AUTHORITY @ ?DUP IF
            AHT.EPOCH @ _DCP-REQ @ CBR.EPOCH !
        THEN
    THEN
    _DCP-ID @ _DCP-REQ @ CBR.INVOCATION-ID RID-COPY
    ['] _DCALL-COMPLETE _DCP-REQ @ CBR.COMPLETE-XT !
    _DCP-C @ _DCP-REQ @ CBR.COMPLETE-DATA !
    _DCP-RUN-ID @ _DCP-C @ DCALL.RUN-ID !
    _DCP-MRUN @ IF
        _DCALL-GRANT ?DUP IF
            S" Denied by access scope or policy" _DCP-C @ _DCALL-ERR!
            _DCALL-CLEANUP-ERROR EXIT
        THEN
    THEN
    DCALL-S-QUEUED _DCP-C @ DCALL.STATE !
    1 _DCP-C @ DCALL.REVISION +!
    _DCP-C @ _DCP-MRUN @ _DCP-REQ @
        _DCP-C @ DCALL.BUS @ CBUS-S-OK ;

' _DCALL-PREP CONSTANT _dcall-prep-xt

: _DCALL-PREP-GUARDED
  ( instance cap args run-id invocation call -- call mandate-run request bus status )
    _dcall-prep-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-ROLLBACK-BODY  ( call mandate-run status -- status )
    >R _DCP-MRUN ! DUP _DCP-C !
    DCALL.REQUEST @ _DCP-REQ !
    _DCP-MRUN @ 0<> _DCP-RESERVED !
    R> _DCALL-CLEANUP ;

' _DCALL-ROLLBACK-BODY CONSTANT _dcall-rollback-xt
: _DCALL-ROLLBACK  ( call mandate-run status -- status )
    _dcall-rollback-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-POST-CATCH  ( request bus -- status throw-code )
    ['] CBUS-POST CATCH DUP IF
        >R 2DROP CBUS-S-FAILED R>
    THEN ;

: _DCALL-POST
  ( call mandate-run request bus status -- status )
    DUP IF >R 2DROP 2DROP R> EXIT THEN DROP
    2SWAP 2>R
    _DCALL-POST-CATCH
    2R> 2SWAP >R
    DUP IF
        _DCALL-ROLLBACK
    ELSE
        >R 2DROP R>
    THEN
    R> ?DUP IF NIP THROW THEN ;

\ DCALL-CALL ( instance cap args run-id invocation call -- status )
\   Calls capability CAP of INSTANCE with ARGS, a value the request copies,
\   for the caller's run RUN-ID, under INVOCATION, the request's 32-byte
\   invocation id; CALL must be idle.  The request is built and sealed
\   under the call guard, then published only after releasing it; the
\   call/request pair returned on the data stack is this call's owned
\   continuation state, so no module scratch is consulted by POST.  A
\   CBUS- or MRUN- status; once it is CBUS-S-OK the call is
\   DCALL-S-QUEUED, and completion moves it on.
: DCALL-CALL  ( instance cap args run-id invocation call -- status )
    \ Request construction owns KDOS heap storage and therefore remains on
    \ the owner core.  Reject before guarded preparation can reach CBR-NEW
    \ or any other allocator-backed path.
    COREID IF 2DROP 2DROP 2DROP CBUS-S-INVALID EXIT THEN
    _DCALL-PREP-GUARDED _DCALL-POST ;

VARIABLE _DCR-APPROVED
VARIABLE _DCR-C
VARIABLE _DCR-STATUS

0 CONSTANT _DCR-ACTION-NONE
1 CONSTANT _DCR-ACTION-POST
2 CONSTANT _DCR-ACTION-DISPATCH

: _DCALL-ISSUE-APPROVAL  ( call -- status )
    AGR-F-REVIEWED-COMMIT
    CFENTRY-F-INVOKE CFENTRY-F-REVIEW-COMMIT OR ROT
    _DCALL-ISSUE-GRANT ;

: _DCALL-RESOLVE-ERROR  ( status -- 0 0 0 0 status )
    >R 0 0 0 0 R> ;

: _DCALL-RESOLVE-PREP
  ( approved call -- call action request bus status )
    _DCR-C ! _DCR-APPROVED !
    _DCR-C @ DCALL.STATE @ DCALL-S-APPROVAL <> IF
        CBUS-S-INVALID _DCALL-RESOLVE-ERROR EXIT
    THEN
    _DCR-APPROVED @ IF
        \ Review must authorize the exact owned arguments that were shown
        \ when the call was created.  Any mutation, codec drift, or operand
        \ too large for complete review denies, regardless of caller.
        _DCR-C @ DCALL-ARGS-REVIEWABLE? 0= IF
            CBUS-S-DENIED _DCALL-RESOLVE-ERROR EXIT
        THEN
        _DCR-C @ DCALL.BUS @ CBUS.AUTHORITY @ IF
            _DCR-C @ _DCALL-ISSUE-APPROVAL DUP _DCR-STATUS !
            IF _DCR-STATUS @ _DCALL-RESOLVE-ERROR EXIT THEN
            DCALL-S-QUEUED _DCR-C @ DCALL.STATE !
            1 _DCR-C @ DCALL.REVISION +!
            _DCR-C @ _DCR-ACTION-POST
                _DCR-C @ DCALL.REQUEST @
                _DCR-C @ DCALL.BUS @ CBUS-S-OK EXIT
        ELSE
            _DCR-C @ DCALL.REQUEST @ CBR-APPROVE
            DCALL-S-QUEUED _DCR-C @ DCALL.STATE !
            1 _DCR-C @ DCALL.REVISION +!
            _DCR-C @ _DCR-ACTION-DISPATCH
                _DCR-C @ DCALL.REQUEST @
                _DCR-C @ DCALL.BUS @ CBUS-S-OK EXIT
        THEN
    ELSE
        S" Denied by user review" CBUS-S-DENIED _DCR-C @ DCALL.REQUEST @ CBR-ERROR!
        CBUS-S-DENIED _DCR-C @ DCALL.REQUEST @ CBR.STATUS !
        MS@ _DCR-C @ DCALL.REQUEST @ CBR.END-MS !
        _DCR-C @ _DCALL-REFUND-ALL
        DCALL-S-COMPLETE _DCR-C @ DCALL.STATE !
        1 _DCR-C @ DCALL.REVISION +!
        _DCR-C @ _DCR-ACTION-NONE 0 0 CBUS-S-OK EXIT
    THEN
    CBUS-S-FAILED _DCALL-RESOLVE-ERROR ;

' _DCALL-RESOLVE-PREP CONSTANT _dcall-resolve-prep-xt
: _DCALL-RESOLVE-GUARDED
  ( approved call -- call action request bus status )
    _dcall-resolve-prep-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-UNDO-BODY  ( call status -- status )
    >R
    DUP DCALL.STATE @ DCALL-S-QUEUED = IF
        DUP _DCALL-REVOKE
        DCALL-S-APPROVAL OVER DCALL.STATE !
        1 SWAP DCALL.REVISION +!
    ELSE
        DROP
    THEN
    R> ;

' _DCALL-UNDO-BODY CONSTANT _dcall-undo-xt
: _DCALL-RESOLVE-UNDO  ( call status -- status )
    _dcall-undo-xt DCALL-GUARD WITH-GUARD ;

: _DCALL-DISPATCH-CATCH  ( request bus -- status throw-code )
    ['] CBUS-DISPATCH CATCH DUP IF
        >R 2DROP CBUS-S-FAILED R>
    THEN ;

: _DCALL-RESOLVE-POST  ( call action request bus -- status )
    _DCALL-POST-CATCH
    >R SWAP DROP
    DUP IF _DCALL-RESOLVE-UNDO ELSE NIP THEN
    R> ?DUP IF NIP THROW THEN ;

: _DCALL-RESOLVE-DISPATCH  ( call action request bus -- status )
    _DCALL-DISPATCH-CATCH
    >R >R DROP
    R> DROP CBUS-S-OK
    R> ?DUP IF
        >R DROP CBUS-S-FAILED _DCALL-RESOLVE-UNDO DROP
        R> THROW
    THEN
    NIP ;

: _DCALL-RESOLVE-PUBLISH
  ( call action request bus status -- status )
    DUP IF >R 2DROP 2DROP R> EXIT THEN DROP
    2 PICK CASE
        _DCR-ACTION-NONE OF 2DROP 2DROP CBUS-S-OK ENDOF
        _DCR-ACTION-POST OF _DCALL-RESOLVE-POST ENDOF
        _DCR-ACTION-DISPATCH OF _DCALL-RESOLVE-DISPATCH ENDOF
        2DROP 2DROP CBUS-S-FAILED SWAP
    ENDCASE ;

\ DCALL-RESOLVE ( approved call -- status )
\   Answers the review CALL waits for: approved, the call's request goes
\   on under a reviewed-commit grant from its run, or approved by the
\   request itself on a bus with no authority; denied, it completes as
\   CBUS-S-DENIED.  Approval holds only for the exact sealed arguments
\   that were shown (DCALL-ARGS-REVIEWABLE?).
: DCALL-RESOLVE  ( approved call -- status )
    _DCALL-RESOLVE-GUARDED _DCALL-RESOLVE-PUBLISH ;

: _DCALL-CANCEL  ( call -- status )
    DUP DCALL.STATE @ CASE
        DCALL-S-IDLE OF DROP CBUS-S-OK ENDOF
        DCALL-S-QUEUED OF
            DUP _DCALL-REVOKE
            DUP DCALL.REQUEST @ CBR-CANCEL DROP CBUS-S-OK
        ENDOF
        DCALL-S-APPROVAL OF
            DUP DCALL.REQUEST @ DUP CBR-CANCEL
            CBUS-S-CANCELLED SWAP CBR.STATUS !
            DUP _DCALL-REFUND-ALL
            DCALL-S-COMPLETE OVER DCALL.STATE !
            1 SWAP DCALL.REVISION +! CBUS-S-OK
        ENDOF
        2DROP CBUS-S-OK 0
    ENDCASE ;

: _DCALL-CLEAR  ( call -- status )
    DUP DCALL.STATE @ DUP DCALL-S-QUEUED =
    SWAP DCALL-S-APPROVAL = OR IF DROP CBUS-S-BUSY EXIT THEN
    DUP _DCALL-REVOKE
    DUP _DCALL-REFUND-ALL
    DUP DCALL.REQUEST @ ?DUP IF CBR-FREE THEN
    0 OVER DCALL.REQUEST !
    DUP DCALL.NAME CV-FREE
    DUP _DCALL-SEAL-CLEAR
    DCALL-S-IDLE OVER DCALL.STATE !
    0 OVER DCALL.RUN-ID !
    1 SWAP DCALL.REVISION +! CBUS-S-OK ;

\ The completion word of a request whose caller gave it up: the request
\ frees itself once its owner has completed it, the last the bus does
\ with it.
: _DCALL-ORPHANED  ( request -- ) CBR-FREE ;

\ Gives CALL up as its holder closes.  A request waiting for review
\ completes as cancelled now; one still queued, or held by its owner,
\ is cancelled, its grant revoked and what it reserves refunded, and it
\ no longer names the call: it frees itself once its owner completes it.
\ Then the call is freed as DCALL-FREE frees it.
: _DCALL-ABANDON  ( call -- )
    DUP 0= IF DROP EXIT THEN
    DUP DCALL.STATE @ DCALL-S-APPROVAL = IF DUP _DCALL-CANCEL DROP THEN
    DUP DCALL.STATE @ DCALL-S-QUEUED = IF
        DUP _DCALL-REVOKE
        DUP _DCALL-REFUND-ALL
        DUP DCALL.REQUEST @ DUP CBR-CANCEL
        ['] _DCALL-ORPHANED OVER CBR.COMPLETE-XT ! 0 SWAP CBR.COMPLETE-DATA !
        0 OVER DCALL.REQUEST !
        DCALL-S-IDLE OVER DCALL.STATE !
    THEN
    _DCALL-FREE ;

\ Lifecycle cleanup owns the same state/refund domain as preparation and
\ completion.  FREE may release the last retained MRUN, but the guard itself
\ is module-owned, so WITH-GUARD never dereferences a freed record.
' _DCALL-FREE CONSTANT _dcall-free-xt
' _DCALL-CANCEL CONSTANT _dcall-cancel-xt
' _DCALL-CLEAR CONSTANT _dcall-clear-xt
' _DCALL-ABANDON CONSTANT _dcall-abandon-xt

\ DCALL-FREE ( call -- )
\   Frees what CALL owns: its request, its operation's name and its hold on
\   the bound run, refunding what the request still reserves.  The record's
\   own memory stays its holder's.  A call whose request is queued or waits
\   for review throws CBUS-E-DISPATCH-ACTIVE.
: DCALL-FREE  ( call -- )
    _dcall-free-xt DCALL-GUARD WITH-GUARD ;

\ DCALL-CANCEL ( call -- status )
\   Cancels the call's request: a queued one completes as cancelled through
\   the bus, and one waiting for review completes as CBUS-S-CANCELLED now.
: DCALL-CANCEL  ( call -- status )
    _dcall-cancel-xt DCALL-GUARD WITH-GUARD ;

\ DCALL-CLEAR ( call -- status )
\   Frees the finished request and makes the call idle again: CBUS-S-OK,
\   or CBUS-S-BUSY while the request is queued or waits for review.
: DCALL-CLEAR  ( call -- status )
    _dcall-clear-xt DCALL-GUARD WITH-GUARD ;

\ DCALL-ABANDON ( call -- )
\   Gives the call up as its holder closes, whatever its state: a request
\   still queued, held by its owner or waiting for review is cancelled,
\   its grant revoked and its reservation refunded, and it frees itself
\   once its owner completes it, so nothing the holder frees stays named
\   by the bus.  Then the call is freed as DCALL-FREE frees it.
: DCALL-ABANDON  ( call -- )
    _dcall-abandon-xt DCALL-GUARD WITH-GUARD ;
