#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Agent runtime's device sign-in words return their status alone.

Uroko's checker found ARUNTIME-AUTH-BEGIN and ARUNTIME-AUTH-CANCEL keeping
the provider's status with DUP _ARA-STATUS ! and then fetching it again at
their end, so each returned two cells where its comment promises one.  The
Agent's account panel keeps one of them, so starting or cancelling a
provider's device sign-in left a cell on the stack of the app shell's pass,
which the shell's stack check now reports.  The cases run both words on a
runtime whose provider signs in by device, with a cell of the caller's
beneath them, and require the status alone above that cell.  No provider
is real: the provider's sign-in callbacks answer at once.
"""

from __future__ import annotations

from native_forth import NativeForth


SUITE = NativeForth(
    ("tui/applets/agent/runtime.f",),
    prelude=(
        "CREATE T-AUTH AGENT-PROVIDER-AUTH-SIZE ALLOT  T-AUTH AAUTH-INIT",
        "AAUTH-M-DEVICE T-AUTH AAUTH.METHODS !",
        ": T-BEGIN-CB  ( context -- status )  DROP AAUTH-S-PENDING ;",
        ": T-CANCEL-CB  ( context -- status )  DROP AAUTH-S-CANCELLED ;",
        "' T-BEGIN-CB T-AUTH AAUTH.BEGIN-XT !",
        "' T-CANCEL-CB T-AUTH AAUTH.CANCEL-XT !",
        "CREATE T-PROV AGENT-PROVIDER-SIZE ALLOT  T-PROV APROV-INIT",
        "T-AUTH T-PROV APROV.AUTH !",
        "VARIABLE T-RT  VARIABLE T-IOR",
        "T-PROV ARUNTIME-NEW T-IOR ! T-RT !",
        # The cells a word leaves above a caller's cell: its results.
        ": T-BEGIN  ( -- status cells )  7 DEPTH >R T-RT @ ARUNTIME-AUTH-BEGIN DEPTH R> - ;",
        ": T-CANCEL  ( -- status cells )  7 DEPTH >R T-RT @ ARUNTIME-AUTH-CANCEL DEPTH R> - ;",
    ),
)


def _run(lines: list[str]) -> str:
    return SUITE.run(lines, 20_000_000).decode("latin-1")


def test_device_sign_in_begins_and_cancels_with_its_status_alone():
    output = _run([
        '." made=" T-IOR @ . CR',
        'T-BEGIN ." begin cells=" . ." status=" . ." below=" . CR',
        'T-CANCEL ." cancel cells=" . ." status=" . ." below=" . CR',
    ])
    assert "made=0 " in output, output
    assert "begin cells=1 status=5 below=7 " in output, output
    assert "cancel cells=1 status=9 below=7 " in output, output
