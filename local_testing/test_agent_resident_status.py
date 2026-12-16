#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk's Agent resident status pill reports missing credentials cleanly.

Before the user supplies an API key (or completes device sign-in), a remote
provider's initial connect fails with an auth-required status.  The Agent's
own status bar checks missing credentials first; the resident's shell status
field (_AGRS-STATUS) must match instead of lighting up Desk's taskbar with a
red "error".
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth

PRELUDE = r"""
CREATE ST _AGRS-SIZE ALLOT
CREATE CRED CREDENTIAL-SIZE ALLOT
CREATE AUTH APIKEY-AUTH-SIZE ALLOT
CREATE CFG ANTHROPIC-CONFIG-SIZE ALLOT
CREATE DEV-AUTH AGENT-PROVIDER-AUTH-SIZE ALLOT
CREATE DEV-PROV AGENT-PROVIDER-SIZE ALLOT
CREATE PORT NET-IO-PORT-SIZE ALLOT
VARIABLE RT

: DUMMY-CONNECT  ( q ctx -- ior ) 2DROP 1 ;
: DUMMY-DISCONNECT  ( q ctx -- ) 2DROP ;
: DUMMY-START  ( t q ctx -- ior ) DROP 2DROP 1 ;
: DUMMY-CANCEL  ( id q ctx -- ior ) DROP 2DROP 0 ;
: DUMMY-PUMP  ( n q ctx -- ) DROP 2DROP ;
: DUMMY-TOOL  ( id na nu v st q ctx -- ior ) DROP 2DROP 2DROP 2DROP 0 ;
: DUMMY-APPROVAL  ( id f q ctx -- ior ) DROP 2DROP DROP 0 ;
: DUMMY-FREE  ( p -- ) DROP ;

: PORT-OPEN  ( ctx -- st ) DROP NIO-S-OK ;
: PORT-SEND  ( a u ctx -- n st ) DROP 2DROP 0 NIO-S-EOF ;
: PORT-RECV  ( a u ctx -- n st ) DROP 2DROP 0 NIO-S-EOF ;
: PORT-CLOSE  ( ctx -- st ) DROP NIO-S-OK ;
: PORT-CANCEL  ( ctx -- st ) DROP NIO-S-CANCELLED ;

: INIT-PORT  ( -- )
    PORT NIO-INIT
    ['] PORT-OPEN PORT NIO.OPEN-XT !
    ['] PORT-SEND PORT NIO.SEND-XT !
    ['] PORT-RECV PORT NIO.RECV-XT !
    ['] PORT-CLOSE PORT NIO.CLOSE-XT !
    ['] PORT-CANCEL PORT NIO.CANCEL-XT ! ;
INIT-PORT

: PRINT-STATUS  ( -- )
    ST _AGRS-STATUS                     ( la lu va vu sev flags )
    >R >R
    2SWAP TYPE ." |" TYPE ." |"
    R> . R> . CR ;

: TEST-APIKEY-BOOT  ( -- )
    ST _AGRS-SIZE 0 FILL
    CRED CRED-INIT
    CRED AUTH APIKEY-AUTH-INIT THROW
    CFG ANTC-INIT
    CFG AUTH APIKEY-AUTH.PORT PORT ANTHROPIC-PROVIDER-NEW THROW
    ARUNTIME-NEW THROW DUP RT ! ST _AGRS.RUNTIME !
    \ Fresh boot connect failed with auth required -> runtime is in ERROR.
    RT @ ARUNTIME.STATUS @ ARUN-S-ERROR <> IF ." BAD-BOOT-STATUS" CR THEN
    PRINT-STATUS
    S" sk-test-0000" RT @ ARUNTIME-AUTH-SET THROW
    8 RT @ ARUNTIME-PUMP DROP
    PRINT-STATUS
    \ Once authenticated, a runtime error still reports red "error".
    ARUN-S-ERROR RT @ ARUNTIME.STATUS !
    PRINT-STATUS
    RT @ ARUNTIME-AUTH-CLEAR THROW
    PRINT-STATUS
    RT @ ARUNTIME-FREE ;

: TEST-DEVICE-BOOT  ( -- )
    ST _AGRS-SIZE 0 FILL
    DEV-AUTH AGENT-PROVIDER-AUTH-SIZE 0 FILL
    AAUTH-M-DEVICE DEV-AUTH AAUTH.METHODS !
    AAUTH-STATE-SIGNED-OUT DEV-AUTH AAUTH.STATE !
    DEV-PROV APROV-INIT
    S" org.akashic.test.device" DEV-PROV APROV.ID-U ! DEV-PROV APROV.ID-A !
    APROV-F-AUTH DEV-PROV APROV.FEATURES !
    ['] DUMMY-CONNECT DEV-PROV APROV.CONNECT-XT !
    ['] DUMMY-DISCONNECT DEV-PROV APROV.DISCONNECT-XT !
    ['] DUMMY-START DEV-PROV APROV.START-XT !
    ['] DUMMY-CANCEL DEV-PROV APROV.CANCEL-XT !
    ['] DUMMY-PUMP DEV-PROV APROV.POLL-XT !
    ['] DUMMY-TOOL DEV-PROV APROV.TOOL-RESULT-XT !
    ['] DUMMY-APPROVAL DEV-PROV APROV.RESOLVE-XT !
    ['] DUMMY-FREE DEV-PROV APROV.FREE-XT !
    DEV-AUTH DEV-PROV APROV.AUTH !
    DEV-PROV ARUNTIME-NEW THROW DUP RT ! ST _AGRS.RUNTIME !
    PRINT-STATUS
    RT @ ARUNTIME-FREE ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/resident.f",
     "tui/applets/agent/providers/anthropic/messages.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def test_agent_resident_status_reports_credential_and_sign_in_without_error(forth):
    out = forth.run(["TEST-APIKEY-BOOT TEST-DEVICE-BOOT"], 20_000_000).decode(
        "utf-8", errors="replace"
    )
    lines = [
        line.strip()
        for line in out.splitlines()
        if "|" in line
    ]
    assert "BAD-BOOT-STATUS" not in out
    assert len(lines) == 5, repr(out)
    # API-key provider before key: warning "credential", not red "error".
    label, value, nums = lines[0].split("|")
    sev, flags = (int(x) for x in nums.split())
    assert (label, value) == ("Agent", "credential")
    assert sev == 3  # ASHELL-SEVERITY-WARNING
    assert flags == 1  # USF-F-VISIBLE
    # After setting the API key: neutral "ready".
    label, value, nums = lines[1].split("|")
    sev, flags = (int(x) for x in nums.split())
    assert (label, value) == ("Agent", "ready")
    assert sev == 0  # ASHELL-SEVERITY-NEUTRAL
    # Authenticated runtime error still reports red "error".
    label, value, nums = lines[2].split("|")
    sev, flags = (int(x) for x in nums.split())
    assert (label, value) == ("Agent", "error")
    assert sev == 4  # ASHELL-SEVERITY-ERROR
    # After clearing the API key: back to warning "credential".
    label, value, nums = lines[3].split("|")
    sev, flags = (int(x) for x in nums.split())
    assert (label, value) == ("Agent", "credential")
    assert sev == 3
    # Device-auth provider before sign-in: warning "sign in".
    label, value, nums = lines[4].split("|")
    sev, flags = (int(x) for x in nums.split())
    assert (label, value) == ("Agent", "sign in")
    assert sev == 3
