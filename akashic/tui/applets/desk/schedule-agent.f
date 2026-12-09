\ =====================================================================
\  schedule-agent.f - The Agent as the handler of Agent runs
\ =====================================================================
\  Desk's broker (schedule-broker.f) starts each approved scheduled run
\  through the handler registered for its action (interop/scheduled-
\  dispatch.f).  DSAG-HANDLER-INIT fills the handler of Agent runs, whose
\  context is the Agent's dispatcher (../agent/dispatch.f): it starts
\  each run under the authority the broker compiled, wrapped in the
\  Agent's own run record, follows and cancels the runs, says whether it
\  could start one now, lists the models it can run, and says why it
\  could not run a schedule its user is asked to approve.  Each of the
\  dispatcher's words has the stack the broker gives the handler's word.
\
\  Public API:
\    DSAG-HANDLER-INIT  ( dispatch handler -- )
\ =====================================================================

PROVIDED akashic-desk-schedule-agent

REQUIRE ../../../interop/scheduled-dispatch.f
REQUIRE ../agent/service.f

: DSAG-HANDLER-INIT  ( dispatch handler -- )
    TUCK SDSP-HANDLER-INIT
    ['] ADISP-START-UNDER OVER SDSP-H.START-XT !
    ['] ADISP-STATUS OVER SDSP-H.STATUS-XT !
    ['] ADISP-CANCEL OVER SDSP-H.CANCEL-XT !
    ['] ADISP-MODELS OVER SDSP-H.MODELS-XT !
    ['] ADISP-IDLE? OVER SDSP-H.IDLE-XT !
    ['] ADISP-VET SWAP SDSP-H.VET-XT ! ;
