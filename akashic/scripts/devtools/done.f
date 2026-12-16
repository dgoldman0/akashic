\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  done.f - A Practice script that is done at once
\ =====================================================================
\  A native Practice script (runtime/practice-script.f) with no use of
\  its own, for checks of the script mechanism: whatever started its run,
\  its first step answers that the run is over and asks for no call.  Its
\  answer is a map of one key, done, true, which the module builds once
\  as it loads; every step answers that same value, which the module
\  keeps and the runner copies.
\ =====================================================================

PROVIDED akashic-script-devtools-done

REQUIRE ../../runtime/practice-script.f
REQUIRE ../../interop/value.f

CREATE _SDONE-OUTPUT CV-SIZE ALLOT  _SDONE-OUTPUT CV-INIT

\ The step: whatever its input, the answer below and the status 0.
: SCRIPT-DONE-STEP  ( input -- output status ) DROP _SDONE-OUTPUT 0 ;

\ Builds the step's answer, { done: true }.
: _SDONE-BUILD  ( -- )
    1 _SDONE-OUTPUT CV-MAP! ABORT" script done: no memory for its answer"
    S" done" 0 _SDONE-OUTPUT CV-MAP-SLOT! ABORT" script done: no memory for its answer"
    -1 SWAP CV-BOOL! ;
_SDONE-BUILD

: _SDONE-CODE$  ( -- a u ) S" org.akashic.script.devtools.done" ;
_SDONE-CODE$ 1 ' SCRIPT-DONE-STEP PSCRIPT-REGISTER
