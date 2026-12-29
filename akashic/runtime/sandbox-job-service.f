\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  sandbox-job-service.f - Bounded sandbox job service
\ =====================================================================
\  The service runs verified sandbox plans as jobs for any host.  The
\  caller selects a positive capacity; MEASURE gives the exact storage
\  span for it, and INIT accepts only that span.  The service borrows one
\  active parent Context and copies the host's limit policy, the length
\  of one run slice, and the time each TICK may spend running jobs.
\
\  SUBMIT binds a job to an opaque owner token (id, generation), checks
\  the plan and its typed entry, narrows the policy by the request's
\  limits and the plan's profile, and copies the input into a fresh
\  capability-empty host.  The public handle is the service activation
\  ID and a positive job generation.  Only the job's owner may query,
\  cancel, take or discard it, and OWNER-DRAIN discards all of an
\  owner's jobs when that owner closes.
\
\  TICK runs runnable jobs in turn, one slice at a time, until no job is
\  runnable or the allowance is spent, and always runs at least one
\  slice.  It cancels a job past its deadline.  A finished job keeps its
\  result until TAKE writes the self-contained VM result into a caller
\  buffer or DISCARD drops it.
\
\  A host may instead name a set of worker cores.  The service then never
\  runs a VM on its own core: it lends each runnable job's VM to an idle
\  worker, which runs slices until the VM stops, the job's deadline
\  passes, or the owner takes the job back, and then wakes the owner core
\  with an IPI.  POLL takes back finished jobs and lends waiting ones; TICK
\  does the same.  Every operation that touches a job's host takes the job
\  back first, which waits at most for the worker's current slice.
\
\  The caller keeps a submitted plan, its profile and the parent Context
\  alive until the job is taken or discarded.  CLOSE cancels runnable
\  jobs and refuses new ones; DRAIN also discards every job and ends the
\  service's borrows.  The service is caller-serialized and stays on the
\  core that initialized it.  Operations check the service header and
\  the job they touch; AUDIT checks every job against its host.
\
\  No module table, schema, digest, persistence, capability or effect
\  behavior lives here.  The owner token scopes access and cleanup only;
\  it grants the guest nothing.
\ =====================================================================

PROVIDED akashic-sbox-job-service

REQUIRE sandbox-host.f
REQUIRE sandbox-limits.f
REQUIRE sandbox-chiplet.f
REQUIRE ../concurrency/worker-job.f
REQUIRE ../utils/caller-span.f
REQUIRE ../utils/memory-span.f

\ =====================================================================
\  Status, job state, and service state
\ =====================================================================

0  CONSTANT SBOX-JOB-S-OK
1  CONSTANT SBOX-JOB-S-INVALID
2  CONSTANT SBOX-JOB-S-STATE
3  CONSTANT SBOX-JOB-S-NOT-FOUND
4  CONSTANT SBOX-JOB-S-STALE
5  CONSTANT SBOX-JOB-S-NOT-OWNER
6  CONSTANT SBOX-JOB-S-WRONG-CORE
7  CONSTANT SBOX-JOB-S-FULL
8  CONSTANT SBOX-JOB-S-CAPACITY
9  CONSTANT SBOX-JOB-S-PROFILE
10 CONSTANT SBOX-JOB-S-ENTRY
11 CONSTANT SBOX-JOB-S-INPUT
12 CONSTANT SBOX-JOB-S-LIMITS
13 CONSTANT SBOX-JOB-S-HOST
14 CONSTANT SBOX-JOB-S-RESULT
15 CONSTANT SBOX-JOB-S-ALIAS
16 CONSTANT SBOX-JOB-S-NOMEM

: SBOX-JOB-STATUS-VALID?  ( status -- flag )
    DUP SBOX-JOB-S-OK >= SWAP SBOX-JOB-S-NOMEM <= AND ;

0 CONSTANT SBOX-JOB-STATE-FREE
1 CONSTANT SBOX-JOB-STATE-RUNNABLE
2 CONSTANT SBOX-JOB-STATE-READY
3 CONSTANT SBOX-JOB-STATE-FAILED

1 CONSTANT SBOX-JOB-SERVICE-STATE-OPEN
2 CONSTANT SBOX-JOB-SERVICE-STATE-CLOSING
3 CONSTANT SBOX-JOB-SERVICE-STATE-DRAINED

0x7FFFFFFFFFFFFFFF CONSTANT _SBXJ-SIGNED-MAX
0x5342584A4F425356 CONSTANT _SBXJ-MAGIC  \ "SBXJOBSV"

\ =====================================================================
\  Measured service and inline jobs
\ =====================================================================

  0 CONSTANT _SBXJ-MAGIC-OFF
  8 CONSTANT _SBXJ-SELF
 16 CONSTANT _SBXJ-SIZE
 24 CONSTANT _SBXJ-STATE
 32 CONSTANT _SBXJ-CAPACITY
 40 CONSTANT _SBXJ-OWNER-CORE
 48 CONSTANT _SBXJ-PARENT
 56 CONSTANT _SBXJ-ACTIVATION-ID
 64 CONSTANT _SBXJ-NEXT-GENERATION
 72 CONSTANT _SBXJ-CURSOR
 80 CONSTANT _SBXJ-LIVE-N
 88 CONSTANT _SBXJ-RUNNABLE-N
 96 CONSTANT _SBXJ-SLICE-STEPS
104 CONSTANT _SBXJ-ALLOWANCE-MS
112 CONSTANT _SBXJ-WORKERS          \ mask of cores that run lent jobs
120 CONSTANT _SBXJ-CHIP-RUNS        \ jobs offloaded to Class 2 chiplet
128 CONSTANT _SBXJ-POLICY
\ SUBMIT's scratch: the effective limits, and the value limits and
\ activation limits they materialize.  All are zero outside SUBMIT.
_SBXJ-POLICY SBOX-LIMITS-SIZE + CONSTANT _SBXJ-EFFECTIVE
_SBXJ-EFFECTIVE SBOX-LIMITS-SIZE + CONSTANT _SBXJ-VALUE-LIMITS
_SBXJ-VALUE-LIMITS SBOX-VALUE-LIMITS-SIZE + CONSTANT _SBXJ-VM-LIMITS
_SBXJ-VM-LIMITS SBOX-VM-LIMITS-SIZE +
    CONSTANT SBOX-JOB-SERVICE-HEADER-SIZE
SBOX-JOB-SERVICE-HEADER-SIZE _SBXJ-EFFECTIVE - CONSTANT _SBXJ-SCRATCH-SIZE

 0 CONSTANT _SBXJS-STATE
 8 CONSTANT _SBXJS-GENERATION
16 CONSTANT _SBXJS-OWNER-ID
24 CONSTANT _SBXJS-OWNER-GENERATION
32 CONSTANT _SBXJS-RUN-STATE
40 CONSTANT _SBXJS-STATUS
48 CONSTANT _SBXJS-DEADLINE
56 CONSTANT _SBXJS-WORKER          \ the borrowing core + 1, or 0
64 CONSTANT _SBXJS-SLICE           \ the borrower's slice length
72 CONSTANT _SBXJS-WJOB
_SBXJS-WJOB WJOB-SIZE + CONSTANT _SBXJS-CHIP-TAG
_SBXJS-CHIP-TAG 8 + CONSTANT _SBXJS-CHIP-CAP
_SBXJS-CHIP-CAP 8 + CONSTANT _SBXJS-CHIP-RES-RAW
_SBXJS-CHIP-RES-RAW 8 + CONSTANT _SBXJS-CHIP-RES
_SBXJS-CHIP-RES 8 + CONSTANT _SBXJS-CHIP-RES-U
_SBXJS-CHIP-RES-U 8 + CONSTANT _SBXJS-HOST
_SBXJS-HOST SBOX-HOST-INVOCATION-SIZE + CONSTANT _SBXJS-SIZE

: _SBXJ.MAGIC            ( service -- address ) _SBXJ-MAGIC-OFF + ;
: _SBXJ.SELF             ( service -- address ) _SBXJ-SELF + ;
: _SBXJ.SIZE             ( service -- address ) _SBXJ-SIZE + ;
: _SBXJ.STATE            ( service -- address ) _SBXJ-STATE + ;
: _SBXJ.CAPACITY         ( service -- address ) _SBXJ-CAPACITY + ;
: _SBXJ.OWNER-CORE       ( service -- address ) _SBXJ-OWNER-CORE + ;
: _SBXJ.PARENT           ( service -- address ) _SBXJ-PARENT + ;
: _SBXJ.ACTIVATION-ID    ( service -- address ) _SBXJ-ACTIVATION-ID + ;
: _SBXJ.NEXT-GENERATION  ( service -- address )
    _SBXJ-NEXT-GENERATION + ;
: _SBXJ.CURSOR           ( service -- address ) _SBXJ-CURSOR + ;
: _SBXJ.LIVE-N           ( service -- address ) _SBXJ-LIVE-N + ;
: _SBXJ.RUNNABLE-N       ( service -- address ) _SBXJ-RUNNABLE-N + ;
: _SBXJ.SLICE-STEPS      ( service -- address ) _SBXJ-SLICE-STEPS + ;
: _SBXJ.ALLOWANCE-MS     ( service -- address ) _SBXJ-ALLOWANCE-MS + ;
: _SBXJ.WORKERS          ( service -- address ) _SBXJ-WORKERS + ;
: _SBXJ.CHIP-RUNS        ( service -- address ) _SBXJ-CHIP-RUNS + ;
: _SBXJ.POLICY           ( service -- limits ) _SBXJ-POLICY + ;
: _SBXJ.EFFECTIVE        ( service -- limits ) _SBXJ-EFFECTIVE + ;
: _SBXJ.VALUE-LIMITS     ( service -- limits ) _SBXJ-VALUE-LIMITS + ;
: _SBXJ.VM-LIMITS        ( service -- limits ) _SBXJ-VM-LIMITS + ;

: _SBXJS.STATE             ( job -- address ) _SBXJS-STATE + ;
: _SBXJS.GENERATION        ( job -- address ) _SBXJS-GENERATION + ;
: _SBXJS.OWNER-ID          ( job -- address ) _SBXJS-OWNER-ID + ;
: _SBXJS.OWNER-GENERATION  ( job -- address )
    _SBXJS-OWNER-GENERATION + ;
: _SBXJS.RUN-STATE         ( job -- address ) _SBXJS-RUN-STATE + ;
: _SBXJS.STATUS            ( job -- address ) _SBXJS-STATUS + ;
: _SBXJS.DEADLINE          ( job -- address ) _SBXJS-DEADLINE + ;
: _SBXJS.WORKER            ( job -- address ) _SBXJS-WORKER + ;
: _SBXJS.SLICE             ( job -- address ) _SBXJS-SLICE + ;
: _SBXJS.WJOB              ( job -- wjob ) _SBXJS-WJOB + ;
: _SBXJS.CHIP-TAG          ( job -- address ) _SBXJS-CHIP-TAG + ;
: _SBXJS.CHIP-CAP          ( job -- address ) _SBXJS-CHIP-CAP + ;
: _SBXJS.CHIP-RES-RAW      ( job -- address ) _SBXJS-CHIP-RES-RAW + ;
: _SBXJS.CHIP-RES          ( job -- address ) _SBXJS-CHIP-RES + ;
: _SBXJS.CHIP-RES-U        ( job -- address ) _SBXJS-CHIP-RES-U + ;
: _SBXJS.HOST              ( job -- host ) _SBXJS-HOST + ;

: _SBXJ-JOB  ( index service -- job )
    SBOX-JOB-SERVICE-HEADER-SIZE + SWAP _SBXJS-SIZE * + ;

\ Capacity has no policy ceiling here.  It is limited only by the
\ positive signed byte span that can hold the header and inline jobs.
: SBOX-JOB-SERVICE-MEASURE  ( capacity -- service-u|0 status )
    DUP 1 < IF DROP 0 SBOX-JOB-S-INVALID EXIT THEN
    DUP _SBXJ-SIGNED-MAX SBOX-JOB-SERVICE-HEADER-SIZE -
        _SBXJS-SIZE / > IF
        DROP 0 SBOX-JOB-S-CAPACITY EXIT
    THEN
    _SBXJS-SIZE * SBOX-JOB-SERVICE-HEADER-SIZE +
    SBOX-JOB-S-OK ;

: _SBXJ-SPAN?  ( address length -- flag )
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    CALLER-SPAN-STATUS CALLER-SPAN-S-OK = ;

: _SBXJ-ZERO?  ( address length -- flag )
    2DUP OR 7 AND IF 2DROP 0 EXIT THEN
    8 / 0 ?DO
        DUP I 8 * + @ IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ Records the first failure of a sweep in CELL.
: _SBXJ-FIRST!  ( status cell -- )
    OVER 0= IF 2DROP EXIT THEN
    DUP @ IF 2DROP EXIT THEN
    ! ;

: _SBXJ-TERMINAL?  ( run-state -- flag )
    DUP SBOX-VM-RUN-COMPLETE >= SWAP SBOX-VM-RUN-CANCELLED <= AND ;

\ The mask of full cores at or above N-FULL-CORES.
: _SBXJ-ABSENT-CORES  ( -- mask )
    N-FULL-CORES 64 < IF -1 N-FULL-CORES LSHIFT ELSE 0 THEN ;

\ A worker set names only full cores, and never the owner core.
: _SBXJ-WORKERS-VALID?  ( mask core -- flag )
    1 SWAP LSHIFT OVER AND IF DROP 0 EXIT THEN
    _SBXJ-ABSENT-CORES AND 0= ;

\ Whether a host on this core may name MASK as its worker set.
: SBOX-JOB-WORKERS-VALID?  ( mask -- flag )
    COREID _SBXJ-WORKERS-VALID? ;

\ Every full core but this one: the usual worker set for a host that
\ leaves the machine's other cores to its sandbox jobs.
: SBOX-JOB-OTHER-CORES  ( -- mask )
    _SBXJ-ABSENT-CORES INVERT 1 COREID LSHIFT INVERT AND ;

\ =====================================================================
\  Service and job shape
\ =====================================================================

: _SBXJ-HEADER?  ( service -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP SBOX-JOB-SERVICE-HEADER-SIZE _SBXJ-SPAN? 0= IF DROP 0 EXIT THEN
    DUP _SBXJ.MAGIC @ _SBXJ-MAGIC <> IF DROP 0 EXIT THEN
    DUP _SBXJ.SELF @ OVER <> IF DROP 0 EXIT THEN
    DUP _SBXJ.CAPACITY @ SBOX-JOB-SERVICE-MEASURE IF 2DROP 0 EXIT THEN
    OVER _SBXJ.SIZE @ <> IF DROP 0 EXIT THEN
    DUP DUP _SBXJ.SIZE @ _SBXJ-SPAN? 0= IF DROP 0 EXIT THEN
    _SBXJ.STATE @ DUP SBOX-JOB-SERVICE-STATE-OPEN >=
    SWAP SBOX-JOB-SERVICE-STATE-DRAINED <= AND ;

: _SBXJ-DRAINED?  ( service -- flag )
    _SBXJ.STATE @ SBOX-JOB-SERVICE-STATE-DRAINED = ;

\ An open or closing service whose counters and policy are consistent.
: _SBXJ-LIVE?  ( service -- flag )
    DUP _SBXJ-HEADER? 0= IF DROP 0 EXIT THEN
    DUP _SBXJ-DRAINED? IF DROP 0 EXIT THEN
    DUP _SBXJ.ACTIVATION-ID @ 0> 0= IF DROP 0 EXIT THEN
    DUP _SBXJ.NEXT-GENERATION @ 0< IF DROP 0 EXIT THEN
    DUP _SBXJ.CURSOR @ OVER _SBXJ.CAPACITY @ U< 0= IF DROP 0 EXIT THEN
    DUP _SBXJ.LIVE-N @ OVER _SBXJ.CAPACITY @ U> IF DROP 0 EXIT THEN
    DUP _SBXJ.RUNNABLE-N @ OVER _SBXJ.LIVE-N @ U> IF DROP 0 EXIT THEN
    DUP _SBXJ.SLICE-STEPS @ 0> 0= IF DROP 0 EXIT THEN
    DUP _SBXJ.ALLOWANCE-MS @ 0> 0= IF DROP 0 EXIT THEN
    DUP _SBXJ.WORKERS @ OVER _SBXJ.OWNER-CORE @
        _SBXJ-WORKERS-VALID? 0= IF DROP 0 EXIT THEN
    _SBXJ.POLICY SBOX-LIMITS-BOUNDED? ;

: SBOX-JOB-SERVICE-VALID?  ( service -- flag )
    DUP _SBXJ-HEADER? 0= IF DROP 0 EXIT THEN
    DUP _SBXJ-DRAINED? IF
        DUP _SBXJ.OWNER-CORE
        SWAP _SBXJ.SIZE @ _SBXJ-OWNER-CORE - _SBXJ-ZERO? EXIT
    THEN
    _SBXJ-LIVE? ;

\ The common prologue of every operation on a live service.
: _SBXJ-ENTER  ( service -- status )
    DUP _SBXJ-HEADER? 0= IF DROP SBOX-JOB-S-INVALID EXIT THEN
    DUP _SBXJ-DRAINED? IF DROP SBOX-JOB-S-STATE EXIT THEN
    DUP _SBXJ-LIVE? 0= IF DROP SBOX-JOB-S-INVALID EXIT THEN
    _SBXJ.OWNER-CORE @ COREID =
    IF SBOX-JOB-S-OK ELSE SBOX-JOB-S-WRONG-CORE THEN ;

: SBOX-JOB-SERVICE-OWNER?  ( service -- flag )
    DUP _SBXJ-LIVE? IF _SBXJ.OWNER-CORE @ COREID = ELSE DROP 0 THEN ;

: _SBXJ-JOB-SHAPE?  ( job -- flag )
    DUP _SBXJS.STATE @ DUP SBOX-JOB-STATE-RUNNABLE >=
        SWAP SBOX-JOB-STATE-FAILED <= AND 0= IF DROP 0 EXIT THEN
    DUP _SBXJS.WORKER @ DUP 0< SWAP N-FULL-CORES > OR IF
        DROP 0 EXIT
    THEN
    DUP _SBXJS.WORKER @ IF
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE <> IF DROP 0 EXIT THEN
    THEN
    DUP _SBXJS.GENERATION @ 0> 0= IF DROP 0 EXIT THEN
    DUP _SBXJS.OWNER-ID @ 0> 0= IF DROP 0 EXIT THEN
    DUP _SBXJS.OWNER-GENERATION @ 0> 0= IF DROP 0 EXIT THEN
    _SBXJS.STATUS @ SBOX-JOB-STATUS-VALID? ;

: _SBXJ-HOST>STATUS  ( host-status -- status )
    DUP SBOX-HOST-S-INPUT = IF DROP SBOX-JOB-S-INPUT EXIT THEN
    DUP SBOX-HOST-S-NOMEM = IF DROP SBOX-JOB-S-NOMEM EXIT THEN
    DUP SBOX-HOST-S-ENTRY = IF DROP SBOX-JOB-S-ENTRY EXIT THEN
    DUP SBOX-HOST-S-BUDGET = IF DROP SBOX-JOB-S-LIMITS EXIT THEN
    DUP SBOX-HOST-S-ALIAS = IF DROP SBOX-JOB-S-ALIAS EXIT THEN
    DUP SBOX-HOST-S-RESULT = IF DROP SBOX-JOB-S-RESULT EXIT THEN
    DUP SBOX-HOST-S-STATE = IF DROP SBOX-JOB-S-STATE EXIT THEN
    DUP SBOX-HOST-S-CONTEXT = IF DROP SBOX-JOB-S-STATE EXIT THEN
    DROP SBOX-JOB-S-HOST ;

\ =====================================================================
\  Job transitions
\ =====================================================================

\ Records the host's run state for a job that was runnable.
: _SBXJ-SETTLE  ( run-state job service -- status )
    >R
    OVER SBOX-VM-RUN-RUNNABLE = IF
        _SBXJS.RUN-STATE ! R> DROP SBOX-JOB-S-OK EXIT
    THEN
    -1 R> _SBXJ.RUNNABLE-N +!
    OVER _SBXJ-TERMINAL? IF
        TUCK _SBXJS.RUN-STATE !
        SBOX-JOB-STATE-READY SWAP _SBXJS.STATE !
        SBOX-JOB-S-OK EXIT
    THEN
    TUCK _SBXJS.RUN-STATE !
    SBOX-JOB-S-HOST OVER _SBXJS.STATUS !
    SBOX-JOB-STATE-FAILED SWAP _SBXJS.STATE !
    SBOX-JOB-S-HOST ;

\ =====================================================================
\  Class 2 chiplet offload helpers (LM-1 sandbox via sandbox-chiplet.f)
\ =====================================================================

: _SBXJ-CHIP-FREE-RES  ( job -- )
    DUP _SBXJS.CHIP-RES-RAW @ ?DUP IF FREE THEN
    0 OVER _SBXJS.CHIP-RES-RAW !
    0 OVER _SBXJS.CHIP-RES !
    0 SWAP _SBXJS.CHIP-RES-U ! ;

: _SBXJ-CHIP-CLASS>RUN  ( class -- run-state )
    DUP SBOX-VM-CLASS-OK = IF DROP SBOX-VM-RUN-COMPLETE EXIT THEN
    DUP SBOX-VM-CLASS-GUEST-TRAP = IF DROP SBOX-VM-RUN-TRAPPED EXIT THEN
    DUP SBOX-VM-CLASS-RESOURCE-EXHAUSTED = IF
        DROP SBOX-VM-RUN-EXHAUSTED EXIT
    THEN
    SBOX-VM-CLASS-CANCELLED = IF SBOX-VM-RUN-CANCELLED EXIT THEN
    SBOX-VM-RUN-INVALID ;

: _SBXJ-CHIP-SEAL-CANCEL  ( detail job -- ok? )
    SBOX-VM-RESULT-HEADER-SIZE 8 + ALLOCATE IF DROP 2DROP 0 EXIT THEN
    DUP 7 + -8 AND >R
    R@ SBOX-VM-RESULT-HEADER-SIZE 0 FILL
    R@ R@ _SVT.SELF !
    SBOX-VM-RESULT-HEADER-SIZE R@ _SVT.TOTAL !
    SBOX-VM-CLASS-CANCELLED R@ _SVT.CLASS !
    ROT R@ _SVT.DETAIL !
    _SVM-RESULT-MAGIC R@ _SVT.MAGIC !
    OVER _SBXJS.CHIP-RES-RAW !
    R> OVER _SBXJS.CHIP-RES !
    SBOX-VM-RESULT-HEADER-SIZE OVER _SBXJS.CHIP-RES-U !
    -1 SWAP _SBXJS.CHIP-TAG !
    -1 ;

: _SBXJ-CHIP-CANCEL-JOB  ( detail job service -- status )
    >R
    DUP _SBXJS.CHIP-TAG @ CHIPLET-SBOX-CANCEL DROP
    0 OVER _SBXJS.CHIP-TAG !
    TUCK _SBXJ-CHIP-SEAL-CANCEL IF
        SBOX-VM-RUN-CANCELLED SWAP R> _SBXJ-SETTLE EXIT
    THEN
    SBOX-VM-RUN-INVALID SWAP R> _SBXJ-SETTLE ;

\ Cancels a runnable job; it becomes ready with a cancelled result.
: _SBXJ-CANCEL-JOB  ( detail job service -- status )
    OVER _SBXJS.CHIP-TAG @ 0> IF _SBXJ-CHIP-CANCEL-JOB EXIT THEN
    >R
    TUCK _SBXJS.HOST SBOX-HOST-CANCEL IF
        SBOX-VM-RUN-INVALID SWAP R> _SBXJ-SETTLE EXIT
    THEN
    DUP _SBXJS.HOST SBOX-HOST-RUN-STATE@ SWAP R> _SBXJ-SETTLE ;

\ A finished job whose host no longer proves its own graph.
: _SBXJ-HOST-LOST  ( job -- )
    SBOX-JOB-S-HOST OVER _SBXJS.STATUS !
    SBOX-JOB-STATE-FAILED SWAP _SBXJS.STATE ! ;

\ Releases a job's host (or chiplet resources) and frees the job.  A host
\ that cannot prove it owns its graph is an invariant failure, so the job
\ is kept and nothing it points at is freed.
: _SBXJ-DISCARD  ( job service -- status )
    >R
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE = IF
        DROP R> DROP SBOX-JOB-S-OK EXIT
    THEN
    DUP _SBXJS.CHIP-TAG @ 0<> IF
        DUP _SBXJS.CHIP-TAG @ 0> IF
            DUP _SBXJS.CHIP-TAG @ CHIPLET-SBOX-CANCEL DROP
        THEN
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE = IF
            -1 R@ _SBXJ.RUNNABLE-N +!
        THEN
        DUP _SBXJ-CHIP-FREE-RES
        _SBXJS-SIZE 0 FILL
        -1 R> _SBXJ.LIVE-N +!
        SBOX-JOB-S-OK EXIT
    THEN
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE =
    OVER _SBXJS.HOST SBOX-HOST-RELEASE IF
        IF -1 R@ _SBXJ.RUNNABLE-N +! THEN
        _SBXJ-HOST-LOST R> DROP SBOX-JOB-S-HOST EXIT
    THEN
    IF -1 R@ _SBXJ.RUNNABLE-N +! THEN
    _SBXJS-SIZE 0 FILL
    -1 R> _SBXJ.LIVE-N +!
    SBOX-JOB-S-OK ;

\ =====================================================================
\  Initialization
\ =====================================================================

\ INIT is caller-serialized.  These cells stage its arguments while they
\ are validated, before the service is written.
VARIABLE _SBXJI-PARENT
VARIABLE _SBXJI-POLICY
VARIABLE _SBXJI-SLICE
VARIABLE _SBXJI-ALLOWANCE
VARIABLE _SBXJI-WORKERS
VARIABLE _SBXJI-ACTIVATION
VARIABLE _SBXJI-CAPACITY
VARIABLE _SBXJI-SERVICE
VARIABLE _SBXJI-SERVICE-U

: _SBXJI-OVERLAP?  ( address length -- flag )
    _SBXJI-SERVICE @ _SBXJI-SERVICE-U @ MSPAN-OVERLAP? ;

: _SBXJI-BOUNDARY  ( -- status )
    _SBXJI-CAPACITY @ SBOX-JOB-SERVICE-MEASURE ?DUP IF NIP EXIT THEN
    _SBXJI-SERVICE-U @ <> IF SBOX-JOB-S-CAPACITY EXIT THEN
    _SBXJI-SERVICE @ DUP 0= SWAP 7 AND OR IF
        SBOX-JOB-S-INVALID EXIT
    THEN
    _SBXJI-SERVICE @ _SBXJI-SERVICE-U @ _SBXJ-SPAN? 0= IF
        SBOX-JOB-S-INVALID EXIT
    THEN
    _SBXJI-SERVICE @ _SBXJI-SERVICE-U @ _SBXJ-ZERO? 0= IF
        SBOX-JOB-S-STATE EXIT
    THEN
    _SBXJI-PARENT @ DUP CTX-VALID? 0= IF DROP SBOX-JOB-S-INVALID EXIT THEN
    DUP CTX.FLAGS @ CTX-F-ACTIVE AND 0= IF
        DROP SBOX-JOB-S-INVALID EXIT
    THEN
    CTX.FLAGS @ CTX-F-RECOVERY AND IF SBOX-JOB-S-INVALID EXIT THEN
    _SBXJI-PARENT @ CTX-SIZE _SBXJI-OVERLAP? IF SBOX-JOB-S-ALIAS EXIT THEN
    _SBXJI-POLICY @ SBOX-LIMITS-BOUNDED? 0= IF SBOX-JOB-S-LIMITS EXIT THEN
    _SBXJI-POLICY @ SBOX-LIMITS-SIZE _SBXJI-OVERLAP? IF
        SBOX-JOB-S-ALIAS EXIT
    THEN
    _SBXJI-SLICE @ 0> 0= IF SBOX-JOB-S-INVALID EXIT THEN
    _SBXJI-ALLOWANCE @ 0> 0= IF SBOX-JOB-S-INVALID EXIT THEN
    _SBXJI-WORKERS @ COREID _SBXJ-WORKERS-VALID? 0= IF
        SBOX-JOB-S-INVALID EXIT
    THEN
    _SBXJI-ACTIVATION @ 0> 0= IF SBOX-JOB-S-INVALID EXIT THEN
    SBOX-JOB-S-OK ;

: SBOX-JOB-SERVICE-INIT
  ( parent policy slice-steps allowance-ms workers activation-id capacity service service-u -- status )
    _SBXJI-SERVICE-U ! _SBXJI-SERVICE ! _SBXJI-CAPACITY !
    _SBXJI-ACTIVATION ! _SBXJI-WORKERS ! _SBXJI-ALLOWANCE ! _SBXJI-SLICE !
    _SBXJI-POLICY ! _SBXJI-PARENT !
    _SBXJI-BOUNDARY ?DUP IF EXIT THEN

    _SBXJI-SERVICE @ >R
    R@ R@ _SBXJ.SELF !
    _SBXJI-SERVICE-U @ R@ _SBXJ.SIZE !
    SBOX-JOB-SERVICE-STATE-OPEN R@ _SBXJ.STATE !
    _SBXJI-CAPACITY @ R@ _SBXJ.CAPACITY !
    COREID R@ _SBXJ.OWNER-CORE !
    _SBXJI-PARENT @ R@ _SBXJ.PARENT !
    _SBXJI-ACTIVATION @ R@ _SBXJ.ACTIVATION-ID !
    _SBXJI-SLICE @ R@ _SBXJ.SLICE-STEPS !
    _SBXJI-ALLOWANCE @ R@ _SBXJ.ALLOWANCE-MS !
    _SBXJI-WORKERS @ R@ _SBXJ.WORKERS !
    _SBXJI-POLICY @ R@ _SBXJ.POLICY SBOX-LIMITS-COPY IF
        R@ _SBXJI-SERVICE-U @ 0 FILL
        R> DROP SBOX-JOB-S-LIMITS EXIT
    THEN
    _SBXJ-MAGIC R@ _SBXJ.MAGIC !
    R> DROP SBOX-JOB-S-OK ;

\ =====================================================================
\  Owner-scoped job lookup
\ =====================================================================

VARIABLE _SBXJL-SERVICE
VARIABLE _SBXJL-GENERATION
VARIABLE _SBXJL-OWNER-ID
VARIABLE _SBXJL-OWNER-GENERATION

\ On success _SBXJL-SERVICE holds the service for the caller's next step.
: _SBXJ-FIND
  ( activation-id job-generation owner-id owner-generation service -- job|0 status )
    DUP _SBXJ-ENTER ?DUP IF
        >R 2DROP 2DROP DROP 0 R> EXIT
    THEN
    _SBXJL-SERVICE !
    _SBXJL-OWNER-GENERATION ! _SBXJL-OWNER-ID ! _SBXJL-GENERATION !
    _SBXJL-SERVICE @ _SBXJ.ACTIVATION-ID @ <> IF
        0 SBOX-JOB-S-STALE EXIT
    THEN
    _SBXJL-GENERATION @ 0> 0= IF 0 SBOX-JOB-S-STALE EXIT THEN
    _SBXJL-OWNER-ID @ 0> _SBXJL-OWNER-GENERATION @ 0> AND 0= IF
        0 SBOX-JOB-S-NOT-OWNER EXIT
    THEN
    _SBXJL-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJL-SERVICE @ _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE <>
        OVER _SBXJS.GENERATION @ _SBXJL-GENERATION @ = AND IF
            DUP _SBXJ-JOB-SHAPE? 0= IF
                DROP 0 SBOX-JOB-S-INVALID UNLOOP EXIT
            THEN
            DUP _SBXJS.OWNER-ID @ _SBXJL-OWNER-ID @ =
            OVER _SBXJS.OWNER-GENERATION @
                _SBXJL-OWNER-GENERATION @ = AND IF
                SBOX-JOB-S-OK UNLOOP EXIT
            THEN
            DROP 0 SBOX-JOB-S-NOT-OWNER UNLOOP EXIT
        THEN
        DROP
    LOOP
    0 SBOX-JOB-S-NOT-FOUND ;

\ =====================================================================
\  Transactional submission
\ =====================================================================

VARIABLE _SBXJSUB-PLAN
VARIABLE _SBXJSUB-ENTRY
VARIABLE _SBXJSUB-ENTRY-U
VARIABLE _SBXJSUB-INPUT
VARIABLE _SBXJSUB-INPUT-U
VARIABLE _SBXJSUB-REQUEST
VARIABLE _SBXJSUB-OWNER-ID
VARIABLE _SBXJSUB-OWNER-GENERATION
VARIABLE _SBXJSUB-SERVICE
VARIABLE _SBXJSUB-JOB
VARIABLE _SBXJSUB-INDEX

: _SBXJSUB-OVERLAP?  ( address length -- flag )
    _SBXJSUB-SERVICE @ DUP _SBXJ.SIZE @ MSPAN-OVERLAP? ;

\ A plan the service can run: verified for a pure-computation profile and
\ without imports.
: _SBXJ-PURE-PLAN?  ( plan -- flag )
    DUP SBOX-PLAN-VALID? 0= IF DROP 0 EXIT THEN
    DUP SBOX-PLAN-IMPORT-N@ IF DROP 0 EXIT THEN
    SBOX-PLAN-PROFILE@ SBOX-PROFILE-SEMANTICS@
    0= SWAP SBOX-PROFILE-SEMANTICS-PURE = AND ;

: _SBXJSUB-FREE  ( -- job|0 )
    _SBXJSUB-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJSUB-SERVICE @ _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE = IF UNLOOP EXIT THEN
        DROP
    LOOP
    0 ;

: _SBXJSUB-ENTRY-STATUS  ( -- status )
    _SBXJSUB-ENTRY @ _SBXJSUB-ENTRY-U @ _SBXJSUB-PLAN @
        SBOX-HOST-ENTRY-RESOLVE-EXACT IF
        DROP SBOX-JOB-S-ENTRY EXIT
    THEN
    DUP _SBXJSUB-INDEX !
    _SBXJSUB-PLAN @ SBOX-PLAN-ENTRY-SIGNATURE@ 0= IF
        DROP SBOX-JOB-S-ENTRY EXIT
    THEN
    SBOX-ABI-SIGNATURE-VALUE-TO-VALUE =
    IF SBOX-JOB-S-OK ELSE SBOX-JOB-S-ENTRY THEN ;

: _SBXJSUB-BOUNDARY  ( -- status )
    _SBXJSUB-SERVICE @ _SBXJ-ENTER ?DUP IF EXIT THEN
    _SBXJSUB-SERVICE @ _SBXJ.STATE @
        SBOX-JOB-SERVICE-STATE-OPEN <> IF SBOX-JOB-S-STATE EXIT THEN
    _SBXJSUB-OWNER-ID @ 0> _SBXJSUB-OWNER-GENERATION @ 0> AND 0= IF
        SBOX-JOB-S-NOT-OWNER EXIT
    THEN
    _SBXJSUB-SERVICE @ _SBXJ.NEXT-GENERATION @
        _SBXJ-SIGNED-MAX >= IF SBOX-JOB-S-STATE EXIT THEN
    _SBXJSUB-PLAN @ _SBXJ-PURE-PLAN? 0= IF SBOX-JOB-S-PROFILE EXIT THEN
    _SBXJSUB-PLAN @ DUP SBOX-PLAN-TOTAL@ _SBXJSUB-OVERLAP? IF
        SBOX-JOB-S-ALIAS EXIT
    THEN
    _SBXJSUB-ENTRY-STATUS ?DUP IF EXIT THEN
    _SBXJSUB-INPUT-U @ 0> 0= IF SBOX-JOB-S-INPUT EXIT THEN
    _SBXJSUB-INPUT @ _SBXJSUB-INPUT-U @ _SBXJ-SPAN? 0= IF
        SBOX-JOB-S-INPUT EXIT
    THEN
    _SBXJSUB-INPUT @ _SBXJSUB-INPUT-U @ _SBXJSUB-OVERLAP? IF
        SBOX-JOB-S-ALIAS EXIT
    THEN
    _SBXJSUB-REQUEST @ ?DUP IF
        DUP SBOX-LIMITS-VALID? 0= IF DROP SBOX-JOB-S-LIMITS EXIT THEN
        SBOX-LIMITS-SIZE _SBXJSUB-OVERLAP? IF SBOX-JOB-S-ALIAS EXIT THEN
    THEN
    _SBXJSUB-FREE ?DUP 0= IF SBOX-JOB-S-FULL EXIT THEN
    _SBXJSUB-JOB !
    SBOX-JOB-S-OK ;

: _SBXJSUB-SCRUB  ( -- )
    _SBXJSUB-SERVICE @ _SBXJ.EFFECTIVE _SBXJ-SCRATCH-SIZE 0 FILL ;

\ The effective limits: the policy, narrowed by the request.
: _SBXJSUB-LIMITS  ( -- wall-ms status )
    _SBXJSUB-SERVICE @ >R
    R@ _SBXJ.POLICY R@ _SBXJ.EFFECTIVE SBOX-LIMITS-COPY IF
        R> DROP 0 SBOX-JOB-S-LIMITS EXIT
    THEN
    _SBXJSUB-REQUEST @ ?DUP IF
        R@ _SBXJ.EFFECTIVE SBOX-LIMITS-MEET IF
            R> DROP 0 SBOX-JOB-S-LIMITS EXIT
        THEN
    THEN
    R@ _SBXJ.EFFECTIVE R@ _SBXJ.VALUE-LIMITS R@ _SBXJ.VM-LIMITS
        SBOX-LIMITS-MATERIALIZE IF
        R> DROP 0 SBOX-JOB-S-LIMITS EXIT
    THEN
    SBOX-LIMIT-WALL-MS R@ _SBXJ.EFFECTIVE SBOX-LIMIT@ DROP
    R> DROP SBOX-JOB-S-OK ;

: _SBXJ-DEADLINE  ( wall-ms -- deadline )
    MS@ 2DUP _SBXJ-SIGNED-MAX SWAP - > IF
        2DROP _SBXJ-SIGNED-MAX EXIT
    THEN
    + ;

: _SBXJSUB-HOST  ( -- status )
    _SBXJSUB-SERVICE @ _SBXJ.PARENT @
    _SBXJSUB-PLAN @
    _SBXJSUB-INDEX @
    _SBXJSUB-INPUT @ _SBXJSUB-INPUT-U @
    _SBXJSUB-SERVICE @ _SBXJ.VALUE-LIMITS
    _SBXJSUB-SERVICE @ _SBXJ.VM-LIMITS
    _SBXJSUB-JOB @ _SBXJS.HOST
    SBOX-HOST-INIT ;

: _SBXJSUB-PUBLISH  ( deadline -- activation-id job-generation )
    _SBXJSUB-JOB @ >R
    R@ _SBXJS.DEADLINE !
    R@ _SBXJS.WJOB WJOB-INIT
    _SBXJSUB-SERVICE @ _SBXJ.SLICE-STEPS @ R@ _SBXJS.SLICE !
    _SBXJSUB-SERVICE @ _SBXJ.NEXT-GENERATION DUP 1 SWAP +! @
        R@ _SBXJS.GENERATION !
    _SBXJSUB-OWNER-ID @ R@ _SBXJS.OWNER-ID !
    _SBXJSUB-OWNER-GENERATION @ R@ _SBXJS.OWNER-GENERATION !
    SBOX-VM-RUN-RUNNABLE R@ _SBXJS.RUN-STATE !
    SBOX-JOB-S-OK R@ _SBXJS.STATUS !
    SBOX-JOB-STATE-RUNNABLE R@ _SBXJS.STATE !
    1 _SBXJSUB-SERVICE @ _SBXJ.LIVE-N +!
    1 _SBXJSUB-SERVICE @ _SBXJ.RUNNABLE-N +!
    _SBXJSUB-SERVICE @ _SBXJ.ACTIVATION-ID @
    R> _SBXJS.GENERATION @ ;

VARIABLE _SBXJCS-RLEN
VARIABLE _SBXJCS-OCAP
VARIABLE _SBXJCS-RAW
VARIABLE _SBXJCS-BUF

\ Try offloading the validated submission asynchronously to Class 2 LM-1.
\ Returns TRUE when accepted on LM-1, FALSE to fall back seamlessly to the
\ local sandbox host (worker core or local slices).
: _SBXJSUB-TRY-CHIPLET  ( -- offloaded? )
    CHIPLET-SANDBOX? 0= IF 0 EXIT THEN
    _SBXJSUB-PLAN @ SBOX-PLAN-MEMORY-U@ 65536 > IF 0 EXIT THEN
    _SBXJSUB-PLAN @ _SBXJSUB-INPUT-U @ SBOX-CHIP-MEASURE-REQ
    IF DROP 0 EXIT THEN
    DUP _SBXJCS-RLEN !
    63 + -64 AND DUP 57344 >= IF DROP 0 EXIT THEN
    65536 SWAP - -64 AND >R
    SBOX-VALUE-LIMIT-OUTPUT-ARENA-BYTES
        _SBXJSUB-SERVICE @ _SBXJ.VALUE-LIMITS SBOX-VALUE-LIMIT@ DROP
    SBOX-VALUE-LIMIT-OUTPUT-RESULT-BYTES
        _SBXJSUB-SERVICE @ _SBXJ.VALUE-LIMITS SBOX-VALUE-LIMIT@ DROP
    MIN SBOX-CHIP-RES-HEADER-SIZE +
    R> MIN SBOX-CHIP-RES-HEADER-SIZE MAX _SBXJCS-OCAP !
    _SBXJCS-RLEN @ 8 + ALLOCATE IF DROP 0 EXIT THEN
    DUP _SBXJCS-RAW !
    7 + -8 AND _SBXJCS-BUF !
    _SBXJSUB-PLAN @ _SBXJSUB-INDEX @
    _SBXJSUB-SERVICE @ _SBXJ.VM-LIMITS
    _SBXJSUB-SERVICE @ _SBXJ.VALUE-LIMITS
    _SBXJSUB-INPUT @ _SBXJSUB-INPUT-U @
    _SBXJCS-BUF @ _SBXJCS-RLEN @
    SBOX-CHIP-PACK-TYPED IF
        DROP _SBXJCS-RAW @ FREE 0 EXIT
    THEN
    _SBXJCS-BUF @ SWAP _SBXJCS-OCAP @ CHIPLET-SBOX-SUBMIT
    _SBXJCS-RAW @ FREE
    0<> OVER 0> 0= OR IF DROP 0 EXIT THEN
    _SBXJSUB-JOB @ _SBXJS.CHIP-TAG !
    _SBXJCS-OCAP @ _SBXJSUB-JOB @ _SBXJS.CHIP-CAP !
    1 _SBXJSUB-SERVICE @ _SBXJ.CHIP-RUNS +!
    -1 ;

: SBOX-JOB-SUBMIT
  ( plan entry entry-u input input-u request|0 owner-id owner-generation service -- activation-id|0 job-generation|0 status )
    _SBXJSUB-SERVICE !
    _SBXJSUB-OWNER-GENERATION ! _SBXJSUB-OWNER-ID !
    _SBXJSUB-REQUEST !
    _SBXJSUB-INPUT-U ! _SBXJSUB-INPUT !
    _SBXJSUB-ENTRY-U ! _SBXJSUB-ENTRY !
    _SBXJSUB-PLAN !
    _SBXJSUB-BOUNDARY ?DUP IF 0 0 ROT EXIT THEN
    _SBXJSUB-LIMITS ?DUP IF
        >R DROP _SBXJSUB-SCRUB 0 0 R> EXIT
    THEN
    _SBXJ-DEADLINE >R
    _SBXJSUB-TRY-CHIPLET 0= IF
        _SBXJSUB-HOST ?DUP IF
            R> DROP
            _SBXJSUB-JOB @ _SBXJS-SIZE 0 FILL
            _SBXJSUB-SCRUB
            _SBXJ-HOST>STATUS 0 0 ROT EXIT
        THEN
    THEN
    _SBXJSUB-SCRUB
    R> _SBXJSUB-PUBLISH SBOX-JOB-S-OK ;

\ =====================================================================
\  Lending jobs to worker cores
\ =====================================================================

\ Runs on the borrowing core.  It touches only the lent VM and what that
\ instance writes, and never throws: the VM reports every outcome as a
\ run state.
: _SBXJW-RUN  ( wjob -- result )
    SBOX-VM-RUN-RUNNABLE
    BEGIN
        SBOX-VM-RUN-RUNNABLE =
        OVER WJOB-CANCELLED? 0= AND
        OVER WJOB-DUE? 0= AND
    WHILE
        DUP WJOB.IN-A @ @ OVER WJOB.SCRATCH-A @ SBOX-VM-RUN-SLICE
    REPEAT
    DROP WJOB-OK ;

VARIABLE _SBXJW-JOB
VARIABLE _SBXJW-CORE

\ The lowest idle core of the service's worker set, or -1.
: _SBXJ-IDLE-WORKER  ( service -- core|-1 )
    _SBXJ.WORKERS @
    N-FULL-CORES 1 ?DO
        DUP 1 I LSHIFT AND IF
            I CORE-STATUS 0= IF DROP I UNLOOP EXIT THEN
        THEN
    LOOP
    DROP -1 ;

\ Lends a runnable job's VM to an idle worker.  True when one took it.
: _SBXJ-LEND  ( job service -- flag )
    _SBXJ-IDLE-WORKER DUP 0< IF 2DROP 0 EXIT THEN
    _SBXJW-CORE ! _SBXJW-JOB !
    ['] _SBXJW-RUN
    _SBXJW-JOB @ _SBXJS.SLICE 8
    0 0
    _SBXJW-JOB @ _SBXJS.HOST SBOX-HOST-VM-SPAN@
    OVER 0= IF 2DROP 2DROP 2DROP DROP 0 EXIT THEN
    CCLASS-EXCLUSIVE-BUFFER
    _SBXJW-JOB @ _SBXJS.GENERATION @ 0
    _SBXJW-JOB @ _SBXJS.WJOB WJOB-PREPARE IF 0 EXIT THEN
    _SBXJW-JOB @ _SBXJS.DEADLINE @
        _SBXJW-JOB @ _SBXJS.WJOB WJOB-DEADLINE! DROP
    COREID _SBXJW-JOB @ _SBXJS.WJOB WJOB-NOTIFY! DROP
    _SBXJW-CORE @ _SBXJW-JOB @ _SBXJS.WJOB WJOB-SUBMIT IF
        \ Another user took the core first: return the descriptor to idle.
        _SBXJW-JOB @ _SBXJS.WJOB DUP WJOB-CANCEL DROP WJOB-REAP DROP
        0 EXIT
    THEN
    _SBXJW-CORE @ 1+ _SBXJW-JOB @ _SBXJS.WORKER !
    -1 ;

\ Takes back a job whose worker has stopped and settles what its VM did.
\ A job its worker stopped at the deadline is cancelled here.
: _SBXJ-TAKE-BACK  ( job service -- status )
    >R
    DUP _SBXJS.WJOB WJOB-REAP DROP
    0 OVER _SBXJS.WORKER !
    DUP _SBXJS.HOST SBOX-HOST-RUN-STATE@
    OVER R@ _SBXJ-SETTLE ?DUP IF NIP R> DROP EXIT THEN
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE =
    MS@ 2 PICK _SBXJS.DEADLINE @ >= AND IF
        SBOX-VM-CANCEL-DEADLINE SWAP R> _SBXJ-CANCEL-JOB EXIT
    THEN
    DROP R> DROP SBOX-JOB-S-OK ;

\ Takes a job back before this core touches its host.  A cancelled worker
\ stops after its current slice, so the wait is short.
: _SBXJ-RECLAIM  ( job service -- status )
    OVER _SBXJS.WORKER @ 0= IF 2DROP SBOX-JOB-S-OK EXIT THEN
    OVER _SBXJS.WJOB WJOB-CANCEL DROP
    BEGIN OVER _SBXJS.WJOB WJOB-PHYSICALLY-DONE? UNTIL
    _SBXJ-TAKE-BACK ;

VARIABLE _SBXJP-SERVICE
VARIABLE _SBXJP-FIRST
VARIABLE _SBXJP-WORKED

VARIABLE _SBXJCP-JOB
VARIABLE _SBXJCP-SVC
VARIABLE _SBXJCP-RAW
VARIABLE _SBXJCP-BUF
VARIABLE _SBXJCP-OUTL
VARIABLE _SBXJCP-RRAW
VARIABLE _SBXJCP-RBUF
VARIABLE _SBXJCP-RCAP

\ Poll one in-flight Class 2 LM-1 sandbox job.  Returns ( worked? status ).
: _SBXJ-CHIP-POLL-JOB  ( job service -- worked? status )
    _SBXJCP-SVC ! _SBXJCP-JOB !
    _SBXJCP-JOB @ _SBXJS.CHIP-CAP @ DUP SBOX-CHIP-RES-HEADER-SIZE < IF
        DROP 0 _SBXJCP-JOB @ _SBXJS.CHIP-TAG !
        -1 SBOX-VM-RUN-INVALID _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-SETTLE EXIT
    THEN
    8 + ALLOCATE IF DROP 0 SBOX-JOB-S-OK EXIT THEN
    DUP _SBXJCP-RAW !
    7 + -8 AND _SBXJCP-BUF !
    _SBXJCP-JOB @ _SBXJS.CHIP-TAG @
    _SBXJCP-BUF @ _SBXJCP-JOB @ _SBXJS.CHIP-CAP @
    CHIPLET-SBOX-POLL
    0= IF
        2DROP 2DROP _SBXJCP-RAW @ FREE
        MS@ _SBXJCP-JOB @ _SBXJS.DEADLINE @ >= IF
            -1 SBOX-VM-CANCEL-DEADLINE
            _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-CHIP-CANCEL-JOB EXIT
        THEN
        0 SBOX-JOB-S-OK EXIT
    THEN
    \ Stack: ( out-len class detail ior )
    >R 2DROP R>
    0<> OVER SBOX-CHIP-RES-HEADER-SIZE < OR IF
        DROP _SBXJCP-RAW @ FREE
        0 _SBXJCP-JOB @ _SBXJS.CHIP-TAG !
        -1 SBOX-VM-RUN-INVALID _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-SETTLE EXIT
    THEN
    _SBXJCP-OUTL !
    _SBXJCP-OUTL @ SBOX-CHIP-RES-HEADER-SIZE -
    SBOX-VM-RESULT-HEADER-SIZE + _SBXJCP-RCAP !
    _SBXJCP-RCAP @ 8 + ALLOCATE IF
        DROP _SBXJCP-RAW @ FREE
        0 _SBXJCP-JOB @ _SBXJS.CHIP-TAG !
        -1 SBOX-VM-RUN-INVALID _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-SETTLE EXIT
    THEN
    DUP _SBXJCP-RRAW !
    7 + -8 AND _SBXJCP-RBUF !
    _SBXJCP-BUF @ _SBXJCP-OUTL @ _SBXJCP-RBUF @ _SBXJCP-RCAP @
    SBOX-CHIP-UNPACK-RESULT
    _SBXJCP-RAW @ FREE
    IF
        _SBXJCP-RRAW @ FREE
        0 _SBXJCP-JOB @ _SBXJS.CHIP-TAG !
        -1 SBOX-VM-RUN-INVALID _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-SETTLE EXIT
    THEN
    _SBXJCP-RRAW @ _SBXJCP-JOB @ _SBXJS.CHIP-RES-RAW !
    _SBXJCP-RBUF @ _SBXJCP-JOB @ _SBXJS.CHIP-RES !
    _SBXJCP-RCAP @ _SBXJCP-JOB @ _SBXJS.CHIP-RES-U !
    -1 _SBXJCP-JOB @ _SBXJS.CHIP-TAG !
    -1
    _SBXJCP-RBUF @ SBOX-VM-RESULT-CLASS@ _SBXJ-CHIP-CLASS>RUN
    _SBXJCP-JOB @ _SBXJCP-SVC @ _SBXJ-SETTLE ;

: _SBXJ-HAS-CHIP-RUNNABLE?  ( service -- flag )
    DUP _SBXJ.CAPACITY @ 0 ?DO
        I OVER _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE =
        SWAP _SBXJS.CHIP-TAG @ 0> AND IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

: _SBXJ-POLL-CHIP-ONLY  ( service -- status )
    _SBXJP-SERVICE !
    0 _SBXJP-FIRST ! 0 _SBXJP-WORKED !
    _SBXJP-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJP-SERVICE @ _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE =
        OVER _SBXJS.CHIP-TAG @ 0> AND IF
            _SBXJP-SERVICE @ _SBXJ-CHIP-POLL-JOB
            _SBXJP-FIRST _SBXJ-FIRST!
            IF -1 _SBXJP-WORKED ! THEN
        ELSE
            DROP
        THEN
    LOOP
    _SBXJP-FIRST @ ;

: _SBXJP-JOB  ( job -- )
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE <> IF DROP EXIT THEN
    DUP _SBXJS.CHIP-TAG @ 0> IF
        _SBXJP-SERVICE @ _SBXJ-CHIP-POLL-JOB
        _SBXJP-FIRST _SBXJ-FIRST!
        IF -1 _SBXJP-WORKED ! THEN
        EXIT
    THEN
    DUP _SBXJS.WORKER @ IF
        DUP _SBXJS.WJOB WJOB-PHYSICALLY-DONE? 0= IF DROP EXIT THEN
        _SBXJP-SERVICE @ _SBXJ-TAKE-BACK _SBXJP-FIRST _SBXJ-FIRST!
        -1 _SBXJP-WORKED ! EXIT
    THEN
    MS@ OVER _SBXJS.DEADLINE @ >= IF
        SBOX-VM-CANCEL-DEADLINE SWAP _SBXJP-SERVICE @ _SBXJ-CANCEL-JOB
        _SBXJP-FIRST _SBXJ-FIRST!
        -1 _SBXJP-WORKED ! EXIT
    THEN
    _SBXJP-SERVICE @ _SBXJ-LEND IF -1 _SBXJP-WORKED ! THEN ;

\ Takes back every job a worker has finished, cancels waiting jobs past
\ their deadline, and lends the rest to idle workers.  Returns the first
\ job failure.
: _SBXJ-POLL-ALL  ( service -- status )
    _SBXJP-SERVICE !
    0 _SBXJP-FIRST ! 0 _SBXJP-WORKED !
    _SBXJP-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJP-SERVICE @ _SBXJ-JOB _SBXJP-JOB
    LOOP
    _SBXJP-FIRST @ ;

\ =====================================================================
\  Running jobs within an allowance
\ =====================================================================

VARIABLE _SBXJT-SERVICE
VARIABLE _SBXJT-START
VARIABLE _SBXJT-FIRST
VARIABLE _SBXJT-IDLE

\ The next runnable job from the cursor; the cursor moves past it.
: _SBXJT-NEXT  ( -- job|0 )
    _SBXJT-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        _SBXJT-SERVICE @ _SBXJ.CURSOR @ I +
        _SBXJT-SERVICE @ _SBXJ.CAPACITY @ MOD
        DUP _SBXJT-SERVICE @ _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE = IF
            SWAP 1+ _SBXJT-SERVICE @ _SBXJ.CAPACITY @ MOD
            _SBXJT-SERVICE @ _SBXJ.CURSOR !
            UNLOOP EXIT
        THEN
        2DROP
    LOOP
    0 ;

\ One slice of a runnable job, or its cancellation once its deadline
\ has passed.
: _SBXJT-STEP  ( job -- status )
    DUP _SBXJS.CHIP-TAG @ 0> IF
        _SBXJT-SERVICE @ _SBXJ-CHIP-POLL-JOB
        SWAP IF 0 _SBXJT-IDLE ! ELSE 1 _SBXJT-IDLE +! THEN
        EXIT
    THEN
    0 _SBXJT-IDLE !
    MS@ OVER _SBXJS.DEADLINE @ >= IF
        SBOX-VM-CANCEL-DEADLINE SWAP _SBXJT-SERVICE @ _SBXJ-CANCEL-JOB EXIT
    THEN
    _SBXJT-SERVICE @ _SBXJ.SLICE-STEPS @
    OVER _SBXJS.HOST SBOX-HOST-RUN-SLICE
    SWAP _SBXJT-SERVICE @ _SBXJ-SETTLE ;

: _SBXJT-SPENT?  ( -- flag )
    _SBXJT-IDLE @ 256 >= IF -1 EXIT THEN
    MS@ _SBXJT-START @ -
    _SBXJT-SERVICE @ _SBXJ.ALLOWANCE-MS @ >= ;

\ Returns the first job failure of the tick, after running the rest.  A
\ service with workers polls them instead of running jobs here.
: SBOX-JOB-SERVICE-TICK  ( service -- status )
    DUP _SBXJ-ENTER ?DUP IF NIP EXIT THEN
    DUP _SBXJ.STATE @ SBOX-JOB-SERVICE-STATE-OPEN <> IF
        DROP SBOX-JOB-S-STATE EXIT
    THEN
    DUP _SBXJ.WORKERS @ IF _SBXJ-POLL-ALL EXIT THEN
    _SBXJT-SERVICE !
    0 _SBXJT-FIRST ! 0 _SBXJT-IDLE !
    MS@ _SBXJT-START !
    BEGIN
        _SBXJT-SERVICE @ _SBXJ.RUNNABLE-N @ 0>
    WHILE
        _SBXJT-NEXT ?DUP 0= IF SBOX-JOB-S-INVALID EXIT THEN
        _SBXJT-STEP _SBXJT-FIRST _SBXJ-FIRST!
        _SBXJT-SPENT? IF _SBXJT-FIRST @ EXIT THEN
    REPEAT
    _SBXJT-FIRST @ ;

\ Between ticks, takes back what workers or LM-1 finished and lends
\ waiting jobs.  It runs no VM on this core, so a host may call it on
\ every pass of its loop.  True when it changed a job.
: SBOX-JOB-SERVICE-POLL  ( service -- worked? )
    DUP _SBXJ-ENTER IF DROP 0 EXIT THEN
    DUP _SBXJ.STATE @ SBOX-JOB-SERVICE-STATE-OPEN <> IF DROP 0 EXIT THEN
    DUP _SBXJ.WORKERS @ 0= IF
        DUP _SBXJ-HAS-CHIP-RUNNABLE? IF
            _SBXJ-POLL-CHIP-ONLY DROP _SBXJP-WORKED @ EXIT
        THEN
        DROP 0 EXIT
    THEN
    _SBXJ-POLL-ALL DROP _SBXJP-WORKED @ ;

\ =====================================================================
\  Owner-scoped query, cancellation, result, and discard
\ =====================================================================

: SBOX-JOB-QUERY
  ( activation-id job-generation owner-id owner-generation service -- job-state run-state last-status status )
    _SBXJ-FIND ?DUP IF
        NIP >R SBOX-JOB-STATE-FREE SBOX-VM-RUN-INVALID SBOX-JOB-S-OK R> EXIT
    THEN
    DUP _SBXJS.STATE @
    OVER _SBXJS.RUN-STATE @
    ROT _SBXJS.STATUS @
    SBOX-JOB-S-OK ;

\ A ready job is already settled, and a failed job reports its failure.
: SBOX-JOB-CANCEL
  ( activation-id job-generation owner-id owner-generation service -- status )
    _SBXJ-FIND ?DUP IF NIP EXIT THEN
    DUP _SBXJL-SERVICE @ _SBXJ-RECLAIM DROP
    DUP _SBXJS.STATE @
    DUP SBOX-JOB-STATE-READY = IF 2DROP SBOX-JOB-S-OK EXIT THEN
    SBOX-JOB-STATE-FAILED = IF _SBXJS.STATUS @ EXIT THEN
    SBOX-VM-CANCEL-CALLER SWAP _SBXJL-SERVICE @ _SBXJ-CANCEL-JOB ;

\ Measuring settles the result: the VM may still turn a malformed
\ returned value into a terminal guest failure.
: SBOX-JOB-RESULT-MEASURE
  ( activation-id job-generation owner-id owner-generation service -- result-u|0 status )
    _SBXJ-FIND ?DUP IF EXIT THEN
    DUP _SBXJS.STATE @
    DUP SBOX-JOB-STATE-RUNNABLE = IF 2DROP 0 SBOX-JOB-S-STATE EXIT THEN
    SBOX-JOB-STATE-FAILED = IF _SBXJS.STATUS @ 0 SWAP EXIT THEN
    DUP _SBXJS.CHIP-TAG @ -1 = IF
        DUP _SBXJS.CHIP-RES @ DUP 0= IF
            DROP _SBXJ-HOST-LOST 0 SBOX-JOB-S-HOST EXIT
        THEN
        SBOX-VM-RESULT-TOTAL@ DUP 0= IF
            DROP _SBXJ-HOST-LOST 0 SBOX-JOB-S-HOST EXIT
        THEN
        NIP SBOX-JOB-S-OK EXIT
    THEN
    DUP _SBXJS.HOST SBOX-HOST-RESULT-MEASURE IF
        DROP _SBXJ-HOST-LOST 0 SBOX-JOB-S-HOST EXIT
    THEN
    SWAP DUP _SBXJS.HOST SBOX-HOST-RUN-STATE@ SWAP _SBXJS.RUN-STATE !
    SBOX-JOB-S-OK ;

\ Copy a settled Class 2 LM-1 result envelope into the caller's aligned
\ buffer, rebinding its self pointer to the destination address.
: _SBXJ-CHIP-FINISH  ( result result-capacity job -- status )
    >R
    OVER 0= 2 PICK 7 AND 0<> OR IF 2DROP R> DROP SBOX-JOB-S-RESULT EXIT THEN
    R@ _SBXJS.CHIP-RES @ DUP 0= IF
        DROP 2DROP R> _SBXJ-HOST-LOST SBOX-JOB-S-HOST EXIT
    THEN
    DUP SBOX-VM-RESULT-TOTAL@ DUP 0= IF
        2DROP 2DROP R> _SBXJ-HOST-LOST SBOX-JOB-S-HOST EXIT
    THEN
    DUP 3 PICK U> IF 2DROP 2DROP R> DROP SBOX-JOB-S-RESULT EXIT THEN
    >R NIP OVER R> MOVE
    DUP _SVT.SELF !
    R> DROP SBOX-JOB-S-OK ;

\ Writes the self-contained VM result into the caller's buffer and frees
\ the job.  A buffer that is too small leaves the job ready.
: SBOX-JOB-RESULT-TAKE
  ( result result-capacity activation-id job-generation owner-id owner-generation service -- status )
    _SBXJ-FIND ?DUP IF NIP NIP NIP EXIT THEN
    DUP _SBXJS.STATE @
    DUP SBOX-JOB-STATE-RUNNABLE = IF
        2DROP 2DROP SBOX-JOB-S-STATE EXIT
    THEN
    SBOX-JOB-STATE-FAILED = IF _SBXJS.STATUS @ NIP NIP EXIT THEN
    2 PICK 2 PICK _SBXJ-SPAN? 0= IF DROP 2DROP SBOX-JOB-S-RESULT EXIT THEN
    2 PICK 2 PICK _SBXJL-SERVICE @ DUP _SBXJ.SIZE @
        MSPAN-OVERLAP? IF DROP 2DROP SBOX-JOB-S-ALIAS EXIT THEN
    >R
    R@ _SBXJS.CHIP-TAG @ -1 = IF
        R@ _SBXJ-CHIP-FINISH ?DUP IF R> DROP EXIT THEN
    ELSE
        R@ _SBXJS.HOST SBOX-HOST-FINISH ?DUP IF
            DUP SBOX-HOST-S-INVALID = IF R@ _SBXJ-HOST-LOST THEN
            R> DROP _SBXJ-HOST>STATUS EXIT
        THEN
    THEN
    R> _SBXJL-SERVICE @ _SBXJ-DISCARD ;

: SBOX-JOB-DISCARD
  ( activation-id job-generation owner-id owner-generation service -- status )
    _SBXJ-FIND ?DUP IF NIP EXIT THEN
    DUP _SBXJL-SERVICE @ _SBXJ-RECLAIM DROP
    _SBXJL-SERVICE @ _SBXJ-DISCARD ;

VARIABLE _SBXJOD-SERVICE
VARIABLE _SBXJOD-ID
VARIABLE _SBXJOD-GENERATION
VARIABLE _SBXJOD-FIRST

: _SBXJOD-OWNED?  ( job -- flag )
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE <>
    OVER _SBXJS.OWNER-ID @ _SBXJOD-ID @ = AND
    SWAP _SBXJS.OWNER-GENERATION @ _SBXJOD-GENERATION @ = AND ;

\ The host calls this while it can still name a closing owner, before
\ that owner's identity may be reused.
: SBOX-JOB-OWNER-DRAIN  ( owner-id owner-generation service -- status )
    DUP _SBXJ-ENTER ?DUP IF NIP NIP NIP EXIT THEN
    _SBXJOD-SERVICE ! _SBXJOD-GENERATION ! _SBXJOD-ID !
    _SBXJOD-ID @ 0> _SBXJOD-GENERATION @ 0> AND 0= IF
        SBOX-JOB-S-NOT-OWNER EXIT
    THEN
    0 _SBXJOD-FIRST !
    _SBXJOD-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJOD-SERVICE @ _SBXJ-JOB
        DUP _SBXJOD-OWNED? IF
            DUP _SBXJOD-SERVICE @ _SBXJ-RECLAIM DROP
            _SBXJOD-SERVICE @ _SBXJ-DISCARD _SBXJOD-FIRST _SBXJ-FIRST!
        ELSE
            DROP
        THEN
    LOOP
    _SBXJOD-FIRST @ ;

\ =====================================================================
\  Whole-service close, drain, and release
\ =====================================================================

VARIABLE _SBXJCL-SERVICE
VARIABLE _SBXJCL-FIRST

\ Refuses new jobs and cancels runnable ones; finished results stay.
: SBOX-JOB-SERVICE-CLOSE  ( service -- status )
    DUP _SBXJ-HEADER? 0= IF DROP SBOX-JOB-S-INVALID EXIT THEN
    DUP _SBXJ-DRAINED? IF DROP SBOX-JOB-S-OK EXIT THEN
    DUP _SBXJ-ENTER ?DUP IF NIP EXIT THEN
    _SBXJCL-SERVICE !
    SBOX-JOB-SERVICE-STATE-CLOSING _SBXJCL-SERVICE @ _SBXJ.STATE !
    0 _SBXJCL-FIRST !
    _SBXJCL-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJCL-SERVICE @ _SBXJ-JOB
        DUP _SBXJCL-SERVICE @ _SBXJ-RECLAIM _SBXJCL-FIRST _SBXJ-FIRST!
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE = IF
            SBOX-VM-CANCEL-HOST-SHUTDOWN SWAP
            _SBXJCL-SERVICE @ _SBXJ-CANCEL-JOB _SBXJCL-FIRST _SBXJ-FIRST!
        ELSE
            DROP
        THEN
    LOOP
    _SBXJCL-FIRST @ ;

VARIABLE _SBXJDR-SERVICE
VARIABLE _SBXJDR-FIRST

: _SBXJ-DRAIN-CLEAR  ( service -- )
    DUP _SBXJ.OWNER-CORE
    OVER _SBXJ.SIZE @ _SBXJ-OWNER-CORE - 0 FILL
    SBOX-JOB-SERVICE-STATE-DRAINED SWAP _SBXJ.STATE ! ;

\ Discards every job.  The service ends its borrows only once no job
\ is left.
: SBOX-JOB-SERVICE-DRAIN  ( service -- status )
    DUP _SBXJ-HEADER? 0= IF DROP SBOX-JOB-S-INVALID EXIT THEN
    DUP _SBXJ-DRAINED? IF DROP SBOX-JOB-S-OK EXIT THEN
    DUP _SBXJ-ENTER ?DUP IF NIP EXIT THEN
    DUP _SBXJDR-SERVICE !
    SBOX-JOB-SERVICE-CLOSE _SBXJDR-FIRST !
    _SBXJDR-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJDR-SERVICE @ _SBXJ-JOB
        DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE <> IF
            _SBXJDR-SERVICE @ _SBXJ-DISCARD _SBXJDR-FIRST _SBXJ-FIRST!
        ELSE
            DROP
        THEN
    LOOP
    _SBXJDR-SERVICE @ _SBXJ.LIVE-N @ 0= IF
        _SBXJDR-SERVICE @ _SBXJ-DRAIN-CLEAR
    THEN
    _SBXJDR-FIRST @ ;

VARIABLE _SBXJR-SERVICE
VARIABLE _SBXJR-SERVICE-U

: _SBXJR-GEOMETRY  ( -- status )
    _SBXJR-SERVICE-U @ SBOX-JOB-SERVICE-HEADER-SIZE <= IF
        SBOX-JOB-S-CAPACITY EXIT
    THEN
    _SBXJR-SERVICE-U @ SBOX-JOB-SERVICE-HEADER-SIZE -
    DUP _SBXJS-SIZE MOD IF DROP SBOX-JOB-S-CAPACITY EXIT THEN
    _SBXJS-SIZE / SBOX-JOB-SERVICE-MEASURE ?DUP IF NIP EXIT THEN
    _SBXJR-SERVICE-U @ <> IF SBOX-JOB-S-CAPACITY EXIT THEN
    _SBXJR-SERVICE @ DUP 0= SWAP 7 AND OR IF
        SBOX-JOB-S-INVALID EXIT
    THEN
    _SBXJR-SERVICE @ _SBXJR-SERVICE-U @ _SBXJ-SPAN? 0= IF
        SBOX-JOB-S-INVALID EXIT
    THEN
    SBOX-JOB-S-OK ;

\ Drains if needed and zeros the storage once nothing is left.
: SBOX-JOB-SERVICE-RELEASE  ( service service-u -- status )
    _SBXJR-SERVICE-U ! _SBXJR-SERVICE !
    _SBXJR-GEOMETRY ?DUP IF EXIT THEN
    _SBXJR-SERVICE @ _SBXJR-SERVICE-U @ _SBXJ-ZERO? IF
        SBOX-JOB-S-OK EXIT
    THEN
    _SBXJR-SERVICE @ _SBXJ-HEADER? 0= IF SBOX-JOB-S-INVALID EXIT THEN
    _SBXJR-SERVICE @ _SBXJ.SIZE @ _SBXJR-SERVICE-U @ <> IF
        SBOX-JOB-S-CAPACITY EXIT
    THEN
    _SBXJR-SERVICE @ SBOX-JOB-SERVICE-DRAIN
    _SBXJR-SERVICE @ _SBXJ-DRAINED? IF
        _SBXJR-SERVICE @ _SBXJR-SERVICE-U @ 0 FILL
    THEN ;

\ =====================================================================
\  Queries and audit
\ =====================================================================

: SBOX-JOB-SERVICE-STATE@  ( service -- state|0 )
    DUP SBOX-JOB-SERVICE-VALID? IF _SBXJ.STATE @ ELSE DROP 0 THEN ;

: SBOX-JOB-SERVICE-ACTIVATION@  ( service -- activation-id|0 )
    DUP _SBXJ-LIVE? IF _SBXJ.ACTIVATION-ID @ ELSE DROP 0 THEN ;

: SBOX-JOB-SERVICE-COUNT  ( service -- count )
    DUP _SBXJ-LIVE? IF _SBXJ.LIVE-N @ ELSE DROP 0 THEN ;

: SBOX-JOB-SERVICE-RUNNABLE  ( service -- count )
    DUP _SBXJ-LIVE? IF _SBXJ.RUNNABLE-N @ ELSE DROP 0 THEN ;

: SBOX-JOB-SERVICE-CAPACITY@  ( service -- capacity|0 )
    DUP _SBXJ-HEADER? IF _SBXJ.CAPACITY @ ELSE DROP 0 THEN ;

: SBOX-JOB-SERVICE-CHIPLET-RUNS@  ( service -- count )
    DUP _SBXJ-LIVE? IF _SBXJ.CHIP-RUNS @ ELSE DROP 0 THEN ;

VARIABLE _SBXJA-SERVICE
VARIABLE _SBXJA-LIVE
VARIABLE _SBXJA-RUNNABLE

\ A free job is zero.  A runnable job's host runs, a ready job's host
\ is terminal, and a failed job records why it failed.
: _SBXJA-JOB?  ( job -- flag )
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-FREE = IF
        _SBXJS-SIZE _SBXJ-ZERO? EXIT
    THEN
    DUP _SBXJ-JOB-SHAPE? 0= IF DROP 0 EXIT THEN
    DUP _SBXJS.GENERATION @
        _SBXJA-SERVICE @ _SBXJ.NEXT-GENERATION @ > IF DROP 0 EXIT THEN
    1 _SBXJA-LIVE +!
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-FAILED = IF
        _SBXJS.STATUS @ 0<> EXIT
    THEN
    \ A lent host belongs to its worker; the descriptor stands for it.
    DUP _SBXJS.WORKER @ IF
        1 _SBXJA-RUNNABLE +!
        DUP _SBXJS.STATUS @ 0=
        OVER _SBXJS.RUN-STATE @ SBOX-VM-RUN-RUNNABLE = AND
        SWAP _SBXJS.WJOB WJOB-VALID? AND EXIT
    THEN
    DUP _SBXJS.CHIP-TAG @ 0> IF
        1 _SBXJA-RUNNABLE +!
        DUP _SBXJS.STATUS @ 0=
        OVER _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE = AND
        OVER _SBXJS.RUN-STATE @ SBOX-VM-RUN-RUNNABLE = AND
        SWAP _SBXJS.CHIP-CAP @ SBOX-CHIP-RES-HEADER-SIZE >= AND EXIT
    THEN
    DUP _SBXJS.CHIP-TAG @ -1 = IF
        DUP _SBXJS.STATUS @ 0=
        OVER _SBXJS.STATE @ SBOX-JOB-STATE-READY = AND
        OVER _SBXJS.RUN-STATE @ _SBXJ-TERMINAL? AND
        SWAP _SBXJS.CHIP-RES @ DUP 0<> IF SBOX-VM-RESULT-VALID? THEN
        AND EXIT
    THEN
    DUP _SBXJS.STATUS @ IF DROP 0 EXIT THEN
    DUP _SBXJS.HOST SBOX-HOST-VALID? 0= IF DROP 0 EXIT THEN
    DUP _SBXJS.HOST SBOX-HOST-RUN-STATE@
        OVER _SBXJS.RUN-STATE @ <> IF DROP 0 EXIT THEN
    DUP _SBXJS.STATE @ SBOX-JOB-STATE-RUNNABLE = IF
        1 _SBXJA-RUNNABLE +!
        _SBXJS.RUN-STATE @ SBOX-VM-RUN-RUNNABLE = EXIT
    THEN
    _SBXJS.RUN-STATE @ _SBXJ-TERMINAL? ;

\ A complete walk for tests and diagnostics; operations never need it.
: SBOX-JOB-SERVICE-AUDIT  ( service -- flag )
    DUP SBOX-JOB-SERVICE-VALID? 0= IF DROP 0 EXIT THEN
    DUP _SBXJ-DRAINED? IF DROP -1 EXIT THEN
    _SBXJA-SERVICE !
    0 _SBXJA-LIVE ! 0 _SBXJA-RUNNABLE !
    _SBXJA-SERVICE @ _SBXJ.EFFECTIVE
        _SBXJ-SCRATCH-SIZE _SBXJ-ZERO? 0= IF
        0 EXIT
    THEN
    _SBXJA-SERVICE @ _SBXJ.CAPACITY @ 0 ?DO
        I _SBXJA-SERVICE @ _SBXJ-JOB _SBXJA-JOB? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    _SBXJA-LIVE @ _SBXJA-SERVICE @ _SBXJ.LIVE-N @ =
    _SBXJA-RUNNABLE @ _SBXJA-SERVICE @ _SBXJ.RUNNABLE-N @ = AND ;
