\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  mandate-run.f - A delegated run's frozen Mandate, facet and budgets
\ =====================================================================
\  A Mandate run (MRUN) owns copies of one Mandate and its exact
\  input/disclosure facet for a run that makes delegated requests, such
\  as an Agent run.  Neither changes, but for the facet's view of a bound
\  resource, which moves only to the exact state the run's own committed
\  change produced (MRUN-STATE-ADVANCE).  It owns the run's budget
\  counters, but no capability authority: each operation still needs a
\  sealed one-use grant that the target owner consumes (run-grant.f).
\  The facet comes last and the record is allocated for it, so a run
\  takes the room its own facet needs.  MRUN-FROM-AUTHORITY makes a run
\  from what an authority service (run-authority.f) compiles.
\
\  A run owns its child Context and frees it with the record, unless the
\  Context is lent (MRUN-LENT!): then the record gives it back through
\  its owner's release word when it goes, as a scheduled run gives Desk's
\  broker the Context it compiled once the run has ended.
\ =====================================================================

PROVIDED akashic-interop-mrun

REQUIRE ../runtime/context.f
REQUIRE ../runtime/practice-head.f
REQUIRE mandate.f
REQUIRE capability-facet.f
REQUIRE run-authority.f
REQUIRE ../concurrency/guard.f

0 CONSTANT MRUN-S-OK
1 CONSTANT MRUN-S-INVALID
2 CONSTANT MRUN-S-NOMEM
3 CONSTANT MRUN-S-INACTIVE
4 CONSTANT MRUN-S-BUDGET
5 CONSTANT MRUN-S-DENIED

1 CONSTANT MRUN-STATE-FROZEN
2 CONSTANT MRUN-STATE-CLOSED

1314214477 CONSTANT MRUN-MAGIC       \ "MRUN"
4          CONSTANT MRUN-ABI-VERSION

  0 CONSTANT _MRR-MAGIC
  8 CONSTANT _MRR-ABI
 16 CONSTANT _MRR-SIZE
 24 CONSTANT _MRR-STATE
 32 CONSTANT _MRR-START-MS
 40 CONSTANT _MRR-DEADLINE-MS
 48 CONSTANT _MRR-TOOLS-USED
 56 CONSTANT _MRR-DISCLOSURE-USED
 64 CONSTANT _MRR-CONTEXT
 72 CONSTANT _MRR-FLAGS
 80 CONSTANT _MRR-MANDATE
_MRR-MANDATE MAND-SIZE + CONSTANT _MRR-REFS
_MRR-REFS 8 + CONSTANT _MRR-FREE-PENDING
\ The word that takes back a lent child Context, and its context; 0 when
\ the run owns its Context.
_MRR-FREE-PENDING 8 + CONSTANT _MRR-RELEASE-XT  ( holds: xt( context release-context -- ) )
_MRR-RELEASE-XT 8 + CONSTANT _MRR-RELEASE-CX
_MRR-RELEASE-CX 8 + CONSTANT _MRR-FACET

\ A run is its fixed fields and then its facet, whose size follows the
\ entries the run may use.
: MRUN-BYTES  ( facet -- u ) CFACET-SIZE@ _MRR-FACET + ;
_MRR-FACET CFACET-HEADER-SIZE + CONSTANT _MRR-MIN-SIZE

: MRUN.MAGIC            ( run -- a ) _MRR-MAGIC + ;
: MRUN.ABI              ( run -- a ) _MRR-ABI + ;
: MRUN.SIZE             ( run -- a ) _MRR-SIZE + ;
: MRUN.STATE            ( run -- a ) _MRR-STATE + ;
: MRUN.START-MS         ( run -- a ) _MRR-START-MS + ;
: MRUN.DEADLINE-MS      ( run -- a ) _MRR-DEADLINE-MS + ;
: MRUN.TOOLS-USED       ( run -- a ) _MRR-TOOLS-USED + ;
: MRUN.DISCLOSURE-USED  ( run -- a ) _MRR-DISCLOSURE-USED + ;
: MRUN.CONTEXT          ( run -- a ) _MRR-CONTEXT + ;
: MRUN.FLAGS            ( run -- a ) _MRR-FLAGS + ;
: MRUN.MANDATE          ( run -- mandate ) _MRR-MANDATE + ;
: MRUN.FACET            ( run -- facet ) _MRR-FACET + ;
: MRUN.REFS             ( run -- a ) _MRR-REFS + ;
: MRUN.FREE-PENDING     ( run -- a ) _MRR-FREE-PENDING + ;
: MRUN.RELEASE-XT       ( run -- a ) _MRR-RELEASE-XT + ;
: MRUN.RELEASE-CX       ( run -- a ) _MRR-RELEASE-CX + ;

\ All mutable lifecycle and accounting fields share this domain.  Calls
\ retain a bound run (delegated-call.f), so MRUN-FREE can close the owner
\ reference immediately while deferring physical reclamation until the
\ final call releases it.
GUARD _mrun-accounting-guard

: MRUN-STRUCTURAL-VALID?  ( run -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP MRUN.MAGIC @ MRUN-MAGIC =
    OVER MRUN.ABI @ MRUN-ABI-VERSION = AND
    OVER MRUN.SIZE @ _MRR-MIN-SIZE >= AND
    OVER MRUN.STATE @ MRUN-STATE-FROZEN = AND
    OVER MRUN.CONTEXT @ CTX-VALID? AND
    OVER MRUN.MANDATE MAND-STRUCTURAL-VALID? AND
    OVER MRUN.FACET CFACET-VALID? AND
    OVER MRUN.SIZE @ ROT MRUN.FACET MRUN-BYTES = AND ;

VARIABLE _MRN-HEAD
VARIABLE _MRN-CONTEXT
VARIABLE _MRN-MANDATE
VARIABLE _MRN-FACET
VARIABLE _MRN-RUN
VARIABLE _MRN-DEADLINE

: _MRUN-SCOPE-VALID?  ( -- flag )
    _MRN-HEAD @ PHEAD-VALID? 0= IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX-VALID? 0= IF 0 EXIT THEN
    _MRN-MANDATE @ MAND-STRUCTURAL-VALID? 0= IF 0 EXIT THEN
    _MRN-FACET @ CFACET-VALID? 0= IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX.PRACTICE @ _MRN-HEAD @ <> IF 0 EXIT THEN
    _MRN-HEAD @ PHEAD.ID _MRN-MANDATE @ MAND.PRACTICE-ID RID= 0= IF
        0 EXIT
    THEN
    _MRN-HEAD @ PHEAD.ID _MRN-FACET @ CFACET.PRACTICE-ID RID= 0= IF
        0 EXIT
    THEN
    _MRN-CONTEXT @ CTX.ID @ _MRN-CONTEXT @ CTX.GENERATION @
        _MRN-MANDATE @ MAND-CONTEXT-MATCH? 0= IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX.EPOCH @ _MRN-MANDATE @ MAND.ACTIVATION-EPOCH @ <>
        IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX.ID @ _MRN-FACET @ CFACET.CONTEXT-ID @ <>
        IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX.GENERATION @ _MRN-FACET @ CFACET.CONTEXT-GEN @ <>
        IF 0 EXIT THEN
    _MRN-CONTEXT @ CTX.EPOCH @ _MRN-FACET @ CFACET.EPOCH @ <>
        IF 0 EXIT THEN
    _MRN-FACET @ CFACET.ID _MRN-MANDATE @ MAND.INPUT-FACET-ID RID= 0= IF
        0 EXIT
    THEN
    _MRN-FACET @ CFACET.ID
        _MRN-MANDATE @ MAND.DISCLOSURE-FACET-ID RID= 0= IF 0 EXIT THEN
    _MRN-FACET @ CFACET.COUNT @ 0 ?DO
        I _MRN-FACET @ CFACET-NTH CFENTRY.EFFECTS @
        _MRN-MANDATE @ MAND-EFFECTS-VALID? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

: MRUN-NEW  ( practice-head child-context mandate facet -- run status )
    _MRN-FACET ! _MRN-MANDATE ! _MRN-CONTEXT ! _MRN-HEAD !
    _MRUN-SCOPE-VALID? 0= IF 0 MRUN-S-INVALID EXIT THEN
    _MRN-FACET @ MRUN-BYTES ALLOCATE DUP IF
        SWAP DROP 0 MRUN-S-NOMEM EXIT
    THEN
    DROP DUP _MRN-RUN ! _MRN-FACET @ MRUN-BYTES 0 FILL
    MRUN-MAGIC _MRN-RUN @ MRUN.MAGIC !
    MRUN-ABI-VERSION _MRN-RUN @ MRUN.ABI !
    _MRN-FACET @ MRUN-BYTES _MRN-RUN @ MRUN.SIZE !
    MRUN-STATE-FROZEN _MRN-RUN @ MRUN.STATE !
    1 _MRN-RUN @ MRUN.REFS !
    _MRN-CONTEXT @ _MRN-RUN @ MRUN.CONTEXT !
    _MRN-MANDATE @ _MRN-RUN @ MRUN.MANDATE MAND-SIZE MOVE
    _MRN-FACET @ _MRN-RUN @ MRUN.FACET _MRN-FACET @ CFACET-SIZE@ MOVE
    MS@ _MRN-RUN @ MRUN.START-MS !
    0 _MRN-DEADLINE !
    _MRN-RUN @ MRUN.MANDATE MAND.EXPIRES-MS @ _MRN-DEADLINE !
    _MRN-RUN @ MRUN.MANDATE MAND.TIME-BUDGET-MS @ ?DUP IF
        MS@ + DUP 0> IF
            _MRN-DEADLINE @ DUP 0= IF
                DROP _MRN-DEADLINE !
            ELSE
                MIN _MRN-DEADLINE !
            THEN
        ELSE
            DROP
        THEN
    THEN
    _MRN-DEADLINE @ _MRN-RUN @ MRUN.DEADLINE-MS !
    _MRN-RUN @ MRUN.MANDATE MAND.ACTIVATION-EPOCH @ MS@
        _MRN-RUN @ MRUN.MANDATE MAND-ACTIVE? 0= IF
        _MRN-RUN @ DUP MRUN.SIZE @ 0 FILL _MRN-RUN @ FREE
        0 MRUN-S-INACTIVE EXIT
    THEN
    _MRN-RUN @ MRUN-S-OK ;

' MRUN-NEW CONSTANT _mrun-new-xt
: MRUN-NEW  ( practice-head child-context mandate facet -- run status )
    \ KDOS heap construction is core-0-only.  Fail before ALLOCATE on a
    \ worker, and serialize all core-0 task construction scratch.
    COREID IF 2DROP 2DROP 0 MRUN-S-INVALID EXIT THEN
    _mrun-new-xt _mrun-accounting-guard WITH-GUARD ;

\ A runtime's Mandate factory over an authority service (run-authority.f),
\ the one the Practice lends its agent principal: the service compiles the
\ run's authority under PROFILE and the record wraps it as its own frozen
\ run, which owns the child Context.  The facet is copied, then freed.
: _MRUN-AUTH-STATUS  ( authority-status -- status )
    CASE
        AUTHSVC-S-NOMEM OF MRUN-S-NOMEM ENDOF
        AUTHSVC-S-DENIED OF MRUN-S-DENIED ENDOF
        MRUN-S-INVALID SWAP
    ENDCASE ;

VARIABLE _MRA-CHILD
VARIABLE _MRA-FACET

: MRUN-FROM-AUTHORITY  ( run-id profile service -- run status )
    AUTHSVC-COMPILE ?DUP IF >R 2DROP DROP 0 R> _MRUN-AUTH-STATUS EXIT THEN
    _MRA-FACET ! SWAP _MRA-CHILD !
    _MRA-CHILD @ CTX.PRACTICE @ _MRA-CHILD @ ROT _MRA-FACET @ MRUN-NEW
    _MRA-FACET @ FREE
    DUP IF _MRA-CHILD @ CTX-FREE THEN ;

\ RUN's child Context is lent by the owner that compiled it: the record
\ gives it back through RELEASE-XT ( context release-context -- ) when it
\ goes, instead of freeing it.
: MRUN-LENT!  ( release-xt release-context run -- )
    TUCK MRUN.RELEASE-CX ! MRUN.RELEASE-XT ! ;

: MRUN-ACTIVE?  ( run -- flag )
    DUP MRUN-STRUCTURAL-VALID? 0= IF DROP 0 EXIT THEN
    DUP MRUN.DEADLINE-MS @ ?DUP IF
        MS@ SWAP < 0= IF DROP 0 EXIT THEN
    THEN
    DUP MRUN.MANDATE MAND.ACTIVATION-EPOCH @ MS@
        ROT MRUN.MANDATE MAND-ACTIVE? ;

: _MRUN-CLOSE  ( run -- )
    DUP 0= IF DROP EXIT THEN
    MRUN-STATE-CLOSED SWAP MRUN.STATE ! ;

\ A lent child Context goes back to its owner, which frees it; one the
\ run owns is freed here.
: _MRUN-DESTROY  ( run -- )
    DUP 0= IF DROP EXIT THEN
    DUP MRUN.CONTEXT @ ?DUP IF
        OVER MRUN.RELEASE-XT @ ?DUP IF
            >R OVER MRUN.RELEASE-CX @ R> EXECUTE
        ELSE
            CTX-FREE
        THEN
    THEN
    DUP DUP MRUN.SIZE @ 0 FILL FREE ;

: _MRUN-RECORD-VALID?  ( run -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP MRUN.MAGIC @ MRUN-MAGIC =
    OVER MRUN.ABI @ MRUN-ABI-VERSION = AND
    SWAP MRUN.SIZE @ _MRR-MIN-SIZE >= AND ;

: _MRUN-RETAIN  ( run -- status )
    DUP _MRUN-RECORD-VALID? 0= IF DROP MRUN-S-INVALID EXIT THEN
    DUP MRUN.FREE-PENDING @ IF DROP MRUN-S-INACTIVE EXIT THEN
    DUP MRUN-ACTIVE? 0= IF DROP MRUN-S-INACTIVE EXIT THEN
    DUP MRUN.REFS @ DUP 1 < OVER 0x7FFFFFFFFFFFFFFF >= OR IF
        2DROP MRUN-S-INVALID EXIT
    THEN
    DROP 1 SWAP MRUN.REFS +! MRUN-S-OK ;

: _MRUN-RELEASE  ( run -- )
    DUP _MRUN-RECORD-VALID? 0= IF DROP EXIT THEN
    DUP MRUN.REFS @ 0> IF -1 OVER MRUN.REFS +! THEN
    DUP MRUN.FREE-PENDING @ OVER MRUN.REFS @ 0= AND IF
        _MRUN-DESTROY
    ELSE
        DROP
    THEN ;

: _MRUN-FREE  ( run -- )
    DUP _MRUN-RECORD-VALID? 0= IF DROP EXIT THEN
    DUP MRUN.FREE-PENDING @ IF DROP EXIT THEN
    MRUN-STATE-CLOSED OVER MRUN.STATE !
    -1 OVER MRUN.FREE-PENDING !
    _MRUN-RELEASE ;

VARIABLE _MRO-ID
VARIABLE _MRO-GEN
VARIABLE _MRO-CAP
VARIABLE _MRO-FLAGS
VARIABLE _MRO-RUN

: MRUN-OP?  ( target-id target-generation cap required-flags run -- entry | 0 )
    _MRO-RUN ! _MRO-FLAGS ! _MRO-CAP ! _MRO-GEN ! _MRO-ID !
    _MRO-RUN @ MRUN-ACTIVE? 0= IF 0 EXIT THEN
    _MRO-ID @ _MRO-GEN @ _MRO-CAP @ _MRO-RUN @ MRUN.FACET
        CFACET-CAP-FIND DUP 0= IF EXIT THEN
    _MRO-CAP @ CAP.EFFECTS @ _MRO-FLAGS @ ROT CFENTRY-ALLOWS?
        IF
            _MRO-ID @ _MRO-GEN @ _MRO-CAP @ CAP-ID
                _MRO-RUN @ MRUN.FACET CFACET-FIND
        ELSE
            0
        THEN ;

\ Moves the run's view of the bound resource its committed change ENTRY,
\ made with ARGS, named to the state RESULT gives (CFACET-STATE-ADVANCE).
: _MRUN-STATE-ADVANCE  ( args result entry run -- n )
    DUP MRUN-ACTIVE? 0= IF 2DROP 2DROP 0 EXIT THEN
    MRUN.FACET CFACET-STATE-ADVANCE ;

' MRUN-ACTIVE? CONSTANT _mrun-active-xt
' MRUN-OP? CONSTANT _mrun-op-xt
' _MRUN-STATE-ADVANCE CONSTANT _mrun-state-advance-xt

: MRUN-ACTIVE?  ( run -- flag )
    _mrun-active-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-OP?  ( target-id target-generation cap required-flags run -- entry | 0 )
    _mrun-op-xt _mrun-accounting-guard WITH-GUARD ;

\ MRUN-STATE-ADVANCE ( args result entry run -- n )
\   After the run's own change ENTRY, made with ARGS, committed with
\   RESULT, moves the run's view of the bound resource the change named to
\   the exact state RESULT gives, under the run's accounting boundary.
\   How many values of its facet moved.
: MRUN-STATE-ADVANCE  ( args result entry run -- n )
    _mrun-state-advance-xt _mrun-accounting-guard WITH-GUARD ;

\ Tool-count and disclosure-count changes share one transaction boundary.
\ A run may be referenced by more than one call, so per-call locking is not
\ sufficient here.  WITH-GUARD also releases this boundary if validation
\ or a future accounting backend throws.
: _MRUN-TOOL-RESERVE  ( run -- status )
    DUP MRUN-ACTIVE? 0= IF DROP MRUN-S-INACTIVE EXIT THEN
    DUP MRUN.MANDATE MAND.TOOL-BUDGET @ DUP 1 < IF
        2DROP MRUN-S-BUDGET EXIT
    THEN
    OVER MRUN.TOOLS-USED @ <= IF DROP MRUN-S-BUDGET EXIT THEN
    1 SWAP MRUN.TOOLS-USED +! MRUN-S-OK ;

: _MRUN-TOOL-REFUND  ( run -- )
    DUP MRUN.TOOLS-USED @ 0> IF -1 SWAP MRUN.TOOLS-USED +! ELSE DROP THEN ;

VARIABLE _MRV-N
VARIABLE _MRV-ENTRY
VARIABLE _MRV-RUN
VARIABLE _MRV-LIMIT
VARIABLE _MRW-N
VARIABLE _MRW-RUN
VARIABLE _MRW-LIMIT

: _MRUN-DISCLOSE-BYTES  ( bytes run -- status )
    _MRW-RUN ! _MRW-N !
    _MRW-N @ 0< IF MRUN-S-INVALID EXIT THEN
    _MRW-RUN @ MRUN-ACTIVE? 0= IF MRUN-S-INACTIVE EXIT THEN
    _MRW-RUN @ MRUN.MANDATE MAND.DISCLOSURE-BUDGET @
        DUP _MRW-LIMIT ! 1 < IF MRUN-S-BUDGET EXIT THEN
    _MRW-N @ _MRW-LIMIT @ > IF MRUN-S-BUDGET EXIT THEN
    _MRW-RUN @ MRUN.DISCLOSURE-USED @
        _MRW-LIMIT @ _MRW-N @ - > IF MRUN-S-BUDGET EXIT THEN
    _MRW-N @ _MRW-RUN @ MRUN.DISCLOSURE-USED +!
    MRUN-S-OK ;

\ Release a prior disclosure reservation.  Cleanup is deliberately allowed
\ after a run has closed, provided its record is still alive; this is budget
\ accounting, not fresh authority.  Clamp defensively so a repeated cleanup
\ cannot drive the counter negative.
: _MRUN-DISCLOSE-REFUND  ( bytes run -- )
    DUP 0= IF 2DROP EXIT THEN >R
    DUP 0< IF DROP R> DROP EXIT THEN
    R@ MRUN.DISCLOSURE-USED @ MIN NEGATE
    R> MRUN.DISCLOSURE-USED +! ;

\ The bytes the run may still disclose: its budget less what it has used
\ or reserved, 0 at the least.
: MRUN-DISCLOSE-LEFT  ( run -- bytes )
    DUP MRUN.MANDATE MAND.DISCLOSURE-BUDGET @
    SWAP MRUN.DISCLOSURE-USED @ - 0 MAX ;

: _MRUN-DISCLOSE-RESERVE  ( bytes entry run -- status )
    _MRV-RUN ! _MRV-ENTRY ! _MRV-N !
    _MRV-N @ 0< IF MRUN-S-INVALID EXIT THEN
    _MRV-RUN @ MRUN-ACTIVE? 0= IF MRUN-S-INACTIVE EXIT THEN
    _MRV-ENTRY @ CFENTRY-VALID? 0= IF MRUN-S-INVALID EXIT THEN
    _MRV-ENTRY @ CFENTRY.FLAGS @ CFENTRY-F-DISCLOSE-RESULT AND 0= IF
        MRUN-S-DENIED EXIT
    THEN
    _MRV-ENTRY @ CFENTRY.MAX-RESULT @ DUP _MRV-LIMIT !
    _MRV-N @ < IF MRUN-S-BUDGET EXIT THEN
    _MRV-N @ _MRV-RUN @ _MRUN-DISCLOSE-BYTES ;

' _MRUN-TOOL-RESERVE CONSTANT _mrun-tool-reserve-xt
' _MRUN-TOOL-REFUND CONSTANT _mrun-tool-refund-xt
' _MRUN-DISCLOSE-BYTES CONSTANT _mrun-disclose-bytes-xt
' _MRUN-DISCLOSE-REFUND CONSTANT _mrun-refund-xt
' _MRUN-DISCLOSE-RESERVE CONSTANT _mrun-reserve-xt
' _MRUN-CLOSE CONSTANT _mrun-close-xt
' _MRUN-FREE CONSTANT _mrun-free-xt
' _MRUN-RETAIN CONSTANT _mrun-retain-xt
' _MRUN-RELEASE CONSTANT _mrun-release-xt

: MRUN-CLOSE  ( run -- )
    _mrun-close-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-FREE  ( run -- )
    _mrun-free-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-RETAIN  ( run -- status )
    _mrun-retain-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-RELEASE  ( run -- )
    _mrun-release-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-TOOL-RESERVE  ( run -- status )
    _mrun-tool-reserve-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-TOOL-REFUND  ( run -- )
    _mrun-tool-refund-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-DISCLOSE-BYTES  ( bytes run -- status )
    _mrun-disclose-bytes-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-DISCLOSE-REFUND  ( bytes run -- )
    _mrun-refund-xt _mrun-accounting-guard WITH-GUARD ;

: MRUN-DISCLOSE-RESERVE  ( bytes entry run -- status )
    _mrun-reserve-xt _mrun-accounting-guard WITH-GUARD ;
