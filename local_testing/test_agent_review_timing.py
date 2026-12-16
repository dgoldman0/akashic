# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Agent asks for a review only once its runtime holds the request.

A tool request that needs review reaches the tool gateway's approval state
first.  On its next pump the runtime takes it for review, once the
transcript that led to it is durable (runtime.f), and only from then can an
answer resolve it: ARUNTIME-RESOLVE refuses outside the runtime's approval
state.  The Agent therefore finds no review while only the gateway holds the
request, and the request once the runtime holds it too.  These tests run the
Agent's own review words in the native simulator, on a state block of their
own, with a runtime record and a gateway record set to each step of that
hand-over.
"""

from __future__ import annotations

from native_forth import NativeForth

PRELUDE = (
    "VARIABLE _ARV-FAILS VARIABLE _ARV-CHECKS",
    ': _ARV-ASSERT 1 _ARV-CHECKS +! 0= IF 1 _ARV-FAILS +! ." ARV ASSERT " _ARV-CHECKS @ . CR THEN ;',
    ': _ARV-DONE _ARV-FAILS @ 0= IF ." ARV PASS " ELSE ." ARV FAIL " THEN _ARV-CHECKS @ . CR ;',
    "CREATE _ARV-STATE _AG-STATE-SIZE ALLOT _ARV-STATE _AG-STATE-SIZE 0 FILL",
    "_ARV-STATE _AG-CURRENT-STATE !",
    "CREATE _ARV-RT AGENT-RUNTIME-SIZE ALLOT _ARV-RT AGENT-RUNTIME-SIZE 0 FILL",
    "CREATE _ARV-GW AGENT-TOOL-GATEWAY-SIZE ALLOT",
    "_ARV-GW AGENT-TOOL-GATEWAY-SIZE 0 FILL",
    "_ARV-GW _ARV-RT ARUNTIME.TOOL-GATEWAY ! _ARV-RT _AG-RUNTIME !",
    # Stand-ins for the request the gateway holds and the message that asks.
    "CREATE _ARV-REQ 64 ALLOT  CREATE _ARV-MSG 64 ALLOT",
    ": _ARV-RUNTIME! ( status -- ) _ARV-RT ARUNTIME.STATUS ! ;",
    ": _ARV-GATEWAY! ( state request -- ) _ARV-GW ATOOLG.CALL DCALL.REQUEST ! _ARV-GW ATOOLG.CALL DCALL.STATE ! ;",
)

SUITE = NativeForth(("tui/applets/agent/agent.f",), prelude=PRELUDE)


def _run(lines: list[str]) -> str:
    return SUITE.run(lines + ["_ARV-DONE"], 50_000_000).decode(errors="replace")


def _passed(output: str, checks: int) -> None:
    assert "ARV PASS" in output, output[-3000:]
    assert int(output.split("ARV PASS")[1].split()[0]) == checks


def test_a_tool_request_is_reviewed_once_the_runtime_holds_it():
    _passed(_run([
        # The gateway holds the request while the runtime still runs: there
        # is nothing to ask, since an answer would find nothing to resolve.
        "DCALL-S-APPROVAL _ARV-REQ _ARV-GATEWAY! ARUN-S-RUNNING _ARV-RUNTIME!",
        "_AG-REVIEW-REQUEST 0= _ARV-ASSERT",
        "_AG-REVIEW-IDENTITY 0= _ARV-ASSERT",
        # The runtime takes it for review: the review is that request.
        "_ARV-MSG _ARV-RT ARUNTIME.APPROVAL-MSG ! ARUN-S-APPROVAL _ARV-RUNTIME!",
        "_AG-REVIEW-REQUEST _ARV-REQ = _ARV-ASSERT",
        "_AG-REVIEW-IDENTITY _ARV-REQ = _ARV-ASSERT",
        # Resolved, the runtime runs on and the review is gone.
        "DCALL-S-COMPLETE _ARV-REQ _ARV-GATEWAY! ARUN-S-RUNNING _ARV-RUNTIME!",
        "_AG-REVIEW-REQUEST 0= _ARV-ASSERT",
        "_AG-REVIEW-IDENTITY 0= _ARV-ASSERT",
    ]), 6)


def test_a_provider_approval_is_reviewed_by_its_message():
    _passed(_run([
        # A provider's own approval request has no gateway request: the
        # review is the runtime's asking message while it is in review.
        "DCALL-S-IDLE 0 _ARV-GATEWAY! ARUN-S-RUNNING _ARV-RUNTIME!",
        "_ARV-MSG _ARV-RT ARUNTIME.APPROVAL-MSG !",
        "_AG-REVIEW-IDENTITY 0= _ARV-ASSERT",
        "ARUN-S-APPROVAL _ARV-RUNTIME!",
        "_AG-REVIEW-REQUEST 0= _ARV-ASSERT",
        "_AG-REVIEW-IDENTITY _ARV-MSG = _ARV-ASSERT",
    ]), 3)
