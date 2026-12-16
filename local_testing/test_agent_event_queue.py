#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Agent's event queue, bounded by memory alone.

A provider posts its events into the queue (agent/event.f) and the runtime
reads them on its pump.  The queue's ring doubles as it fills, so a
thousand events posted unread all wait, and come out in order.  With the
machine's memory taken, a post that needs a bigger ring is refused with
AEQ-S-NOMEM and counted; the poster keeps its event, and once memory is
back the next post goes in.  A post with no queue, as from a provider that
never connected, is refused with AEQ-S-INVALID.  The runtime reads the
count: the run whose events were refused fails, and its conversation says
why.  The runtime here runs the scripted provider
(providers/devtools/scripted.f), whose turn that names "linger" stays open.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE ;
VARIABLE Q  VARIABLE R  CREATE EV AGENT-EVENT-SIZE ALLOT
\ Posts N events, numbered by their run ids, and says how many went in.
: POSTS  ( n -- )
    0 SWAP 0 ?DO
        EV AEV-INIT AEV-TEXT-DELTA EV AEV.KIND ! I 1+ EV AEV.RUN-ID !
        EV Q @ AEQ-POST 0= IF 1+ THEN
    LOOP ." posted " N. CR ;
\ Reads every event, and says how many came, and whether in order.
VARIABLE RN  VARIABLE ROK
: READS  ( -- )
    0 RN ! -1 ROK !
    BEGIN EV Q @ AEQ-POP WHILE
        1 RN +! EV AEV.RUN-ID @ RN @ <> IF 0 ROK ! THEN EV AEV-FREE
    REPEAT
    ." read " RN @ N. ."  in-order " ROK @ N. CR ;
: ROOM.  ( -- ) ." room " Q @ AEQ.CAP @ N. CR ;
\ Takes every block of memory there is, each linked to the one before,
\ and gives them all back.
VARIABLE HOG  0 HOG !
: TAKE  ( size -- )
    BEGIN DUP ALLOCATE 0= WHILE HOG @ OVER ! HOG ! REPEAT 2DROP ;
: TAKE-ALL  ( -- )
    1048576 TAKE 65536 TAKE 4096 TAKE 256 TAKE 16 TAKE ;
: GIVE-BACK  ( -- ) BEGIN HOG @ ?DUP WHILE DUP @ HOG ! FREE REPEAT ;
\ Fills the ring to its room, then posts once more with no memory.
: STARVED  ( -- )
    BEGIN Q @ AEQ.COUNT @ Q @ AEQ.CAP @ < WHILE 1 POSTS REPEAT
    EV AEV-INIT AEV-TEXT-DELTA EV AEV.KIND ! 9999 EV AEV.RUN-ID !
    TAKE-ALL EV Q @ AEQ-POST GIVE-BACK
    ." refused " N. ."  dropped " Q @ AEQ.DROPPED @ N.
    ."  kept " EV AEV.RUN-ID @ N. CR ;
AEQ-NEW THROW Q !

\ The scripted provider on a runtime.
: STEPS  ( n -- ) 0 ?DO 16 R @ ARUNTIME-PUMP DROP LOOP ;
SCRIPTED-SOURCE-NEW THROW APSOURCE-PROVIDER-NEW THROW ARUNTIME-NEW THROW R !
R @ ARUNTIME-RECONNECT DROP 4 STEPS
: LINGER$  ( -- a u ) S" Please linger." ;
: SEND.  ( -- ) LINGER$ R @ ARUNTIME-SEND ." send " N. CR ;
: ACTIVE.  ( -- ) ." active " R @ ARUNTIME.ACTIVE-RUN @ 0<> N. CR ;
: STATUS.  ( -- )
    ." status " R @ ARUNTIME.STATUS @ N.
    ."  dropped " R @ ARUNTIME.EVENTS @ AEQ.DROPPED @ N. CR ;
: LAST.  ( -- )
    R @ ARUNTIME.CONVERSATION @ DUP ACONV.COUNT @ 1- SWAP ACONV-NTH
    ." last <<" AMSG-TEXT TYPE ." >>" CR ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/runtime.f",
     "tui/applets/agent/providers/devtools/scripted.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 2_000_000_000) -> str:
    output = forth.run(lines, max_steps).decode("utf-8", "replace").replace("\r", "")
    assert "??" not in output, output[-2000:]
    return output


def test_a_thousand_events_wait_and_come_out_in_order(forth):
    output = run(forth, ["1000 POSTS", "ROOM.", "READS"])
    assert "posted 1000" in output, output
    room = int(output.split("room ")[1].split()[0])
    assert room >= 1000
    assert "read 1000 in-order -1" in output, output
    # The ring wraps: posts after reads keep their order.
    output = run(forth, ["700 POSTS", "READS", "900 POSTS", "READS"])
    assert output.count("in-order -1") == 2, output


def test_a_post_without_memory_is_refused_and_counted(forth):
    output = run(forth, ["5 POSTS", "STARVED"])
    assert "refused 1 dropped 1 kept 9999" in output, output   # AEQ-S-NOMEM
    # With the memory back, the next post goes in.
    output = run(forth, ["1 POSTS"])
    assert "posted 1" in output, output


def test_a_post_with_no_queue_is_refused(forth):
    # A provider that never connected has no queue, and posts nothing.
    assert "invalid 2" in run(forth, [": NOQ.  ( -- ) EV 0 AEQ-POST .\" invalid \" N. CR ;", "NOQ."])


def test_a_run_whose_events_were_refused_fails_and_says_why(forth):
    output = run(forth, [
        "SEND.", "4 STEPS ACTIVE.",
        "1 R @ ARUNTIME.EVENTS @ AEQ.DROPPED !", "4 STEPS STATUS.", "LAST."])
    assert "send 0" in output and "active -1" in output, output
    assert "status 4 dropped 0" in output, output    # ARUN-S-ERROR
    assert "The provider's events were lost: memory ran out." in output, output
