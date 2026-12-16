\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripts/resident.f - The script runner's component and its resident
\ =====================================================================
\  The runner of a Practice's scripts (runner.f) is a component of its
\  own, org.akashic.practice.scripts (PSCRIPT-RUNNER$), with a resident
\  and no lens.  An image whose Practice names scripts holds this module
\  and installs the component in Desk (DESK-QUEUE-COMPONENT), which then
\  trusts it as it trusts a built-in applet's component: the Practice's
\  manifest runs its resident, its policy names it as a source of
\  scheduled work and the handler of practice.script.run, and a lending
\  row gives it the view of the policy's scripts.  Desk hosts the
\  resident as it hosts any, and names nothing of it.
\
\  The resident needs a Practice.  OPEN opens the runner over the
\  activation record; TICK moves it on and answers that Desk repaints
\  when what it shows changed; CLOSE closes it.  Its state is the runner
\  followed by the scripts screen's view of it (view.f), which the
\  resident exports under PSCRIPT-SCREEN$ while it runs, so Desk's
\  scripts screen finds it.
\
\  Public API:
\    PSCRIPTS-COMPONENT  ( -- comp-desc )
\    PSCRIPTS-RESIDENT   ( -- resident )
\ =====================================================================

PROVIDED akashic-pscript-resident

REQUIRE runner.f
REQUIRE view.f
REQUIRE ../instance.f

\ The view lies after the runner in the resident's state.
: _PSCR-VIEW  ( state -- view ) PSRN-SIZE + ;

: _PSCR-OPEN   ( activation state -- status )
    DUP DUP _PSCR-VIEW PSRV-INIT PSRN-OPEN ;
: _PSCR-TICK   ( state -- changed? ) PSRN-TICK ;
: _PSCR-CLOSE  ( state -- ) DUP PSRN-CLOSE _PSCR-VIEW PSRV-FINI ;

\ The export's getter: the view's record, whoever asks.
: _PSCR-SCREEN@  ( caller state -- record ) NIP _PSCR-VIEW PSRV-RECORD ;

CREATE _PSCR-EXPORTS RES-EXPORT-SIZE ALLOT
PSCRIPT-SCREEN$ ' _PSCR-SCREEN@ 0 0 _PSCR-EXPORTS RES-EXPORT!

CREATE PSCRIPTS-RESIDENT RES-SIZE ALLOT
PSRN-SIZE PSRV-SIZE + ' _PSCR-OPEN ' _PSCR-TICK ' _PSCR-CLOSE PSCRIPTS-RESIDENT RES-INIT
RES-F-PRACTICE PSCRIPTS-RESIDENT RES.FLAGS !
_PSCR-EXPORTS PSCRIPTS-RESIDENT RES.EXPORTS-A !  1 PSCRIPTS-RESIDENT RES.EXPORTS-N !

\ The runner's component: its id and its resident, and nothing a lens
\ or a request would reach.
CREATE PSCRIPTS-COMPONENT COMP-DESC ALLOT
: _PSCR-COMPONENT!  ( -- )
    PSCRIPTS-COMPONENT COMP-DESC-INIT
    PSCRIPT-RUNNER$ PSCRIPTS-COMPONENT COMP.ID-U ! PSCRIPTS-COMPONENT COMP.ID-A !
    PSCRIPTS-RESIDENT PSCRIPTS-COMPONENT COMP.RESIDENT ! ;
_PSCR-COMPONENT!
