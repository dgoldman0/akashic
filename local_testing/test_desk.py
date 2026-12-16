#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for Desk configuration (desk.f): theme and descriptor.

Desk's closure takes minutes to load natively, so the suite loads one
native machine (native_forth.py) and runs every check in it.  Desk keeps
its theme in per-instance state; each check points Desk at a freshly
zeroed state block and applies the theme defaults, so no check sees
another's state.

Desk's host lifecycle (launch, close, relayout, tiling, focus) runs a real
Desk in test_desk_shell_model.py.  EL-SET-* is tested in test_uidl.py and
the menubar layout in test_uidl_tui.py.
"""
import pytest

from native_forth import NativeForth

HELPERS = (
    'CREATE _TB 4096 ALLOT  VARIABLE _TL',
    ': TR  0 _TL ! ;',
    ': TC  ( c -- ) _TB _TL @ + C!  1 _TL +! ;',
    ': TA  ( -- addr u ) _TB _TL @ ;',
    # A state block of Desk's layout; T-DESK makes it current and fresh.
    '_DESK-STATE-SIZE ALLOCATE THROW CONSTANT _T-DS',
    ': T-DESK  ( -- )',
    '    _T-DS _DESK-STATE-SIZE 0 FILL  _T-DS _DESK-CURRENT-STATE !',
    '    _DESK-THEME-DEFAULTS ;',
)

# Desk's net modules use the constants MegaPad's networking module defines.
SUITE = NativeForth(("tui/applets/desk/desk.f",), system_modules=("networking.f",),
                    prelude=HELPERS, load_steps=1_500_000_000)


@pytest.fixture(scope="module")
def desk():
    return SUITE.shared()


def _text(raw):
    return "".join(
        chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9)) else ""
        for b in raw
    )


def check(machine, name, forth_lines, expected):
    clean = " ".join(_text(machine.run(forth_lines, 50_000_000)).split())
    assert expected in clean, f"{name}: expected {expected!r}, got: {clean[-400:]!r}"


# Helper: build TOML string char-by-char in _TB
def toml_str(s):
    """Build Forth lines that construct string s in _TB."""
    parts = ['TR']
    for ch in s:
        parts.append(f'{ord(ch)} TC')
    # Break into lines of ~70 chars
    full = " ".join(parts)
    lines = []
    while len(full) > 70:
        sp = full.rfind(' ', 0, 70)
        if sp == -1: sp = 70
        lines.append(full[:sp]); full = full[sp:].lstrip()
    if full: lines.append(full)
    return lines


# ═══════════════════════════════════════════════════════════════════
#  §1 — Compilation Smoke Test
# ═══════════════════════════════════════════════════════════════════

def test_compilation(desk):
    """desk.f should compile without errors; key words should exist."""
    check(desk, "words-exist", [
        "' DESK-LAUNCH  0<> .",
        "' DESK-CLOSE-ID  0<> .",
        "' DESK-RELAYOUT  0<> .",
        "' DESK-RUN  0<> .",
        "' DESK-LOAD-CONFIG  0<> .",
    ], '-1 -1 -1 -1 -1')


# ═══════════════════════════════════════════════════════════════════
#  §2 — Theme Defaults
# ═══════════════════════════════════════════════════════════════════

def test_theme_defaults(desk):
    """The theme defaults fill a fresh Desk state."""
    check(desk, "theme-defaults", [
        'T-DESK',
        '_DTH-TBAR-FG @ .  _DTH-TBAR-BG @ .  _DTH-ACT-FG @ .',
        '_DTH-ACT-BG @ .  _DTH-DIV-FG @ .  _DTH-PIN-FG @ .',
    ], '15 17 0 12 240 244')


# ═══════════════════════════════════════════════════════════════════
#  §3 — Theme TOML Loading
# ═══════════════════════════════════════════════════════════════════

def test_theme_loading(desk):
    """_DESK-LOAD-THEME should parse [desk.theme] and update slots."""
    toml_src = '[desk.theme]\ntaskbar-fg = "red"\ntaskbar-bg = "#00ff00"\n'

    check(desk, "theme-load-taskbar-fg", ['T-DESK'] + toml_str(toml_src) + [
        'TA _DESK-LOAD-THEME',
        '_DTH-TBAR-FG @ .',
    ], '196')  # CSS "red" → xterm-256 index 196

    # After loading, other slots should remain at defaults
    check(desk, "theme-load-keeps-defaults", ['T-DESK'] + toml_str(toml_src) + [
        'TA _DESK-LOAD-THEME',
        '_DTH-ACT-FG @ .  _DTH-DIV-FG @ .',
    ], '0 240')

    # Empty config should not crash
    empty_toml = '# nothing here\n'
    check(desk, "theme-load-empty", ['T-DESK'] + toml_str(empty_toml) + [
        'TA _DESK-LOAD-THEME',
        '_DTH-TBAR-FG @ .',
    ], '15')  # should stay at default


# ═══════════════════════════════════════════════════════════════════
#  §4 — DESK-LOAD-CONFIG
# ═══════════════════════════════════════════════════════════════════

def test_load_config(desk):
    """DESK-LOAD-CONFIG should load the theme."""
    toml_src = '[desk.theme]\ndivider-fg = "blue"\n'

    check(desk, "config-theme", ['T-DESK'] + toml_str(toml_src) + [
        'TA DESK-LOAD-CONFIG',
        # Verify divider-fg changed (blue → xterm ~21)
        '_DTH-DIV-FG @ 240 <> .',
    ], '-1')


# ═══════════════════════════════════════════════════════════════════
#  §5 — APP-DESC Descriptor
# ═══════════════════════════════════════════════════════════════════

def test_descriptor(desk):
    """DESK-DESC should be fillable and have correct callbacks."""
    check(desk, "desc-fill", [
        '_DESK-FILL-DESC',
        'DESK-DESC APP.INIT-XT @ 0<> .',
        'DESK-DESC APP.EVENT-XT @ 0<> .',
        'DESK-DESC APP.TICK-XT @ 0<> .',
        'DESK-DESC APP.PAINT-XT @ 0<> .',
        'DESK-DESC APP.SHUTDOWN-XT @ 0<> .',
        'DESK-DESC APP-DESC-VALID? .',
    ], '-1 -1 -1 -1 -1 -1')

    check(desk, "desc-title", [
        '_DESK-FILL-DESC',
        'DESK-DESC APP.TITLE-A @ DESK-DESC APP.TITLE-U @ TYPE',
    ], 'DESK')


# ═══════════════════════════════════════════════════════════════════
#  §6 — The launcher's rows
# ═══════════════════════════════════════════════════════════════════

def test_opening_a_catalog_entry_refreshes_the_launchers_rows(desk):
    """A launcher row shows its entry's state, which an open may change, so
    an open refreshes the rows; with no launcher there are none to refresh."""
    check(desk, "launcher-rows", [
        'T-DESK',
        'CREATE _T-ENTRY ACAT-ENTRY-SIZE ALLOT  _T-ENTRY ACAT-ENTRY-SIZE 0 FILL',
        'VARIABLE _T-RGN  VARIABLE _T-REV',
        '0 0 4 30 RGN-NEW DUP _T-RGN !',
        "' _DESK-LAUNCHER-KEY ' _DESK-LAUNCHER-FIELD LST-NEW _DESK-LAUNCHER-LIST !",
        '_DESK-LAUNCHER-LIST @ WDG-REVISION _T-REV !',
        # A fresh Desk has no catalog to resolve the entry, so the open
        # fails, as a failed launch would, and the rows are refreshed.
        '_T-ENTRY _DESK-OPEN-CATALOG-ENTRY ACAT-S-INVALID = .',
        '_DESK-LAUNCHER-LIST @ WDG-REVISION _T-REV @ <> .',
        '_DESK-LAUNCHER-LIST @ LST-FREE  0 _DESK-LAUNCHER-LIST !  _T-RGN @ RGN-FREE',
        '_T-ENTRY _DESK-OPEN-CATALOG-ENTRY ACAT-S-INVALID = .',
    ], '-1 -1 -1')


# ═══════════════════════════════════════════════════════════════════
#  §7 — Requests reach their handlers before the pass paints
# ═══════════════════════════════════════════════════════════════════

def test_desks_per_pass_service_delivers_the_requests_queued(desk):
    """The shell runs Desk's service after input and before the paint, so a
    request an input queued is delivered before that pass paints: here one
    no capability takes, which the pump completes.  An empty bus is no
    work."""
    check(desk, "service-pumps", [
        'T-DESK',
        'CREATE _T-INST 64 ALLOT  _T-INST 64 0 FILL  _T-DS _T-INST CINST.STATE !',
        'VARIABLE _T-POL  CPOLICY-SIZE ALLOCATE THROW DUP _T-POL ! CPOLICY-INIT',
        'CREG-NEW THROW _T-POL @ CBUS-NEW THROW _DESK-BUS !',
        'VARIABLE _T-DONE  0 _T-DONE !',
        ': _T-COMPLETE  ( request -- ) 1 _T-DONE +! CBR-FREE ;',
        "CBR-NEW THROW ' _T-COMPLETE OVER CBR.COMPLETE-XT !",
        '_DESK-BUS @ CBUS-POST CBUS-S-OK = .  _T-DONE @ 0= .',
        '_T-INST DESK-SERVICE-CB .  _T-DONE @ 1 = .',
        '_T-INST DESK-SERVICE-CB 0= .  _T-DONE @ 1 = .',
    ], '-1 -1 -1 -1 -1 -1')


# ═══════════════════════════════════════════════════════════════════
#  §8 — Installed apps grow with what is installed
# ═══════════════════════════════════════════════════════════════════

INSTALL_HELPERS = [
    '40 CONSTANT _T-APP-N',
    'CREATE _T-COMPS _T-APP-N COMP-DESC * ALLOT',
    'CREATE _T-APPS _T-APP-N APP-DESC * ALLOT',
    'CREATE _T-IDS _T-APP-N 16 * ALLOT  VARIABLE _T-HOGS',
    ': _T-COMP  ( i -- comp ) COMP-DESC * _T-COMPS + ;',
    ': _T-APP  ( i -- app ) APP-DESC * _T-APPS + ;',
    # "org.test.appNN" for app N.
    ': _T-ID  ( i -- a u ) DUP 16 * _T-IDS + >R S" org.test.app00" R@ SWAP CMOVE',
    '    DUP 10 / 48 + R@ 12 + C!  10 MOD 48 + R@ 13 + C!  R> 14 ;',
    ': _T-APP-INIT  ( i -- ) DUP _T-COMP COMP-DESC-INIT',
    '    DUP _T-ID 2 PICK _T-COMP COMP.ID-U ! OVER _T-COMP COMP.ID-A !',
    '    S" 1.0" 2 PICK _T-COMP COMP.VERSION-U ! OVER _T-COMP COMP.VERSION-A !',
    '    DUP _T-APP APP-DESC-INIT  DUP _T-COMP SWAP _T-APP APP.COMP-DESC ! ;',
    ': _T-APPS-INIT  ( -- ) _T-APP-N 0 DO I _T-APP-INIT LOOP ;',
    ': _T-INSTALL  ( n -- ior ) 0 SWAP 0 ?DO I _T-APP DESK-INSTALL OR LOOP ;',
    ': _T-ALL-FOUND?  ( -- flag )',
    '    -1 _T-APP-N 0 DO I _T-COMP _DESK-INSTALLED-FIND I _T-APP = AND LOOP ;',
    ': _T-HOG  ( -- ) 0 _T-HOGS ! 65536 BEGIN DUP 16 >= WHILE',
    '    DUP ALLOCATE IF DROP 2/ ELSE _T-HOGS @ OVER ! _T-HOGS ! THEN REPEAT DROP ;',
    ': _T-UNHOG  ( -- ) BEGIN _T-HOGS @ ?DUP WHILE DUP @ _T-HOGS ! FREE REPEAT ;',
    ': _T-DESK-RUNTIME  ( -- ) T-DESK',
    '    CREG-NEW THROW _DESK-REGISTRY !  CINT-NEW THROW _DESK-INTENTS ! ;',
    ': _T-DESK-RUNTIME-FREE  ( -- ) _DESK-INSTALLED 8 RTAB-FREE',
    '    _DESK-INTENTS @ CINT-FREE  _DESK-REGISTRY @ CREG-FREE ;',
]


def test_desk_installs_apps_past_the_old_32(desk):
    """Desk installs as many apps as memory holds: 40, past the 32 it once
    took, each found again, a repeat install changing nothing."""
    check(desk, "installed-past-32", INSTALL_HELPERS + [
        '_T-DESK-RUNTIME _T-APPS-INIT',
        '_T-APP-N _T-INSTALL .  _DESK-INSTALLED-N @ .  _T-ALL-FOUND? .',
        '0 _T-APP DESK-INSTALL .  _DESK-INSTALLED-N @ .',
        '_DESK-INSTALLED RTAB.ROOM @ .',
        '_T-DESK-RUNTIME-FREE',
    ], '0 40 -1 0 40 64')


def test_an_install_memory_cannot_hold_is_refused(desk):
    """With memory exhausted, an install that needs a larger table answers
    CREG-E-NOMEM and registers nothing; with memory back it succeeds."""
    check(desk, "install-nomem", INSTALL_HELPERS + [
        '_T-DESK-RUNTIME _T-APPS-INIT',
        '8 _T-INSTALL .  _DESK-INSTALLED-N @ .',
        '_T-HOG 8 _T-APP DESK-INSTALL _T-UNHOG CREG-E-NOMEM = .',
        '_DESK-INSTALLED-N @ .  8 _T-ID _DESK-REGISTRY @ CREG-TYPE-FIND 0= .',
        '8 _T-APP DESK-INSTALL .  _DESK-INSTALLED-N @ .',
        '_T-DESK-RUNTIME-FREE',
    ], '0 8 -1 8 -1 0 9')


# ═══════════════════════════════════════════════════════════════════
#  §9 — Reviews of what leaves the machine
# ═══════════════════════════════════════════════════════════════════

REVIEW_HELPERS = [
    'VARIABLE _T-PREVIEWS  VARIABLE _T-HANDLED  VARIABLE _T-REFUSE',
    # The preview says what the send would do, and its text, or refuses.
    ': _T-PREVIEW  ( request instance -- status ) DROP 1 _T-PREVIEWS +!',
    '    _T-REFUSE @ ?DUP IF NIP EXIT THEN',
    '    CBR.RESULT 2 OVER CV-MAP! THROW',
    '    S" action" 0 3 PICK CV-MAP-SLOT! THROW >R S" Post to Test" R> CV-STRING! THROW',
    '    S" content" 1 3 PICK CV-MAP-SLOT! THROW >R S" Hello, world" R> CV-STRING! THROW',
    '    DROP CBUS-S-OK ;',
    ': _T-SEND  ( request instance -- status ) 2DROP 1 _T-HANDLED +! CBUS-S-OK ;',
    'CREATE _T-CAPS CAP-DESC 2 * ALLOT',
    ': _T-CAP!  ( preview-xt cap -- ) DUP CAP-DESC-INIT  CAP-K-COMMAND OVER CAP.KIND !',
    '    S" test.send" 2 PICK CAP.ID-U ! OVER CAP.ID-A !',
    '    S" Send test" 2 PICK CAP.TITLE-U ! OVER CAP.TITLE-A !',
    '    CAP-E-PERSIST CAP-E-EXTERNAL OR OVER CAP.EFFECTS !',
    "    ['] _T-SEND OVER CAP.HANDLER-XT !  CAP.PREVIEW-XT ! ;",
    "' _T-PREVIEW _T-CAPS _T-CAP!  0 _T-CAPS CAP-DESC + _T-CAP!",
    'CREATE _T-CD COMP-DESC ALLOT  _T-CD COMP-DESC-INIT',
    'S" org.test.dest" _T-CD COMP.ID-U ! _T-CD COMP.ID-A !',
    'S" 1.0" _T-CD COMP.VERSION-U ! _T-CD COMP.VERSION-A !',
    '_T-CAPS _T-CD COMP.CAPS-A !  2 _T-CD COMP.CAPS-N !',
    'VARIABLE _T-POL2  CPOLICY-SIZE ALLOCATE THROW DUP _T-POL2 ! CPOLICY-INIT',
    'CREG-NEW THROW CONSTANT _T-REG',
    '_T-CD CINST-NEW THROW CONSTANT _T-DI  _T-DI _T-REG CREG-INST+ THROW',
    'CREATE _T-DINST COMP-INST ALLOT  _T-DINST COMP-INST 0 FILL  _T-DS _T-DINST CINST.STATE !',
    # A request its asker approved itself, whose callback notes its status.
    'VARIABLE _T-REQ  VARIABLE _T-STATUS',
    ': _T-DONE  ( request -- ) CBR.STATUS @ _T-STATUS ! ;',
    ': _T-ASK  ( -- ) CBR-NEW THROW DUP _T-REQ !  CPRINC-USER OVER CBR.PRINCIPAL !',
    "    ['] _T-DONE OVER CBR.COMPLETE-XT !  CBR-F-APPROVED SWAP CBR.FLAGS !  -1 _T-STATUS ! ;",
    ': _T-HOLD  ( cap -- status ) _T-ASK _T-REQ @ SWAP _T-DI _DESK-REVIEW-HOLD ;',
    ': _T-RUNTIME  ( -- ) T-DESK _T-REG _T-POL2 @ CBUS-NEW THROW _DESK-BUS !',
    '    0 _T-PREVIEWS ! 0 _T-HANDLED ! 0 _T-REFUSE ! ;',
    ': _T-HELD.  ( -- ) 0 _DESK-REVIEW DUP _DRV-TITLE-A + @ OVER _DRV-TITLE-U + @ TYPE ." |"',
    '    DUP _DRV-ACTION-A + @ OVER _DRV-ACTION-U + @ TYPE ." |"',
    '    DUP _DRV-TEXT-A + @ SWAP _DRV-TEXT-U + @ TYPE SPACE ;',
]


def test_an_external_operation_waits_for_the_persons_review(desk):
    """A request for an operation that reaches outside is held with copies
    of what its preview says, its asker's own approval cleared, and reaches
    its handler only after the person's Send approves it."""
    check(desk, "review-hold", REVIEW_HELPERS + [
        '_T-RUNTIME',
        '_T-CAPS _T-HOLD .  _DESK-REVIEW-N .  _T-PREVIEWS @ .  _T-HANDLED @ .',
        '_T-REQ @ CBR.FLAGS @ CBR-F-APPROVED AND 0= .  _T-HELD.',
        '_DESK-REVIEW-SEND _DESK-REVIEW-N .  _T-REQ @ CBR.FLAGS @ CBR-F-APPROVED AND 0<> .',
        '_T-DINST DESK-SERVICE-CB DROP _T-HANDLED @ .  _T-STATUS @ CBUS-S-OK = .',
        '_T-REQ @ CBR-FREE _DESK-REVIEWS-FINI _DESK-BUS @ CBUS-FREE',
    ], '0 1 1 0 -1 Send test|Post to Test|Hello, world 0 -1 1 -1')


def test_a_refused_or_withdrawn_send_never_reaches_its_handler(desk):
    """Refuse answers the asker DENIED; a request its asker cancels while it
    waits, and one still held when Desk stops, go back CANCELLED; none of
    them reaches the handler."""
    check(desk, "review-refuse", REVIEW_HELPERS + [
        '_T-RUNTIME',
        '_T-CAPS _T-HOLD DROP CBUS-S-DENIED 0 _DESK-REVIEW-END',
        '_T-STATUS @ CBUS-S-DENIED = .  _DESK-REVIEW-N .  _T-REQ @ CBR-FREE',
        '_T-CAPS _T-HOLD DROP _T-REQ @ CBR-CANCEL 0 _DESK-REVIEWS-SWEEP',
        '_T-STATUS @ CBUS-S-CANCELLED = .  _DESK-REVIEW-N .  _T-REQ @ CBR-FREE',
        '_T-CAPS _T-HOLD DROP _DESK-REVIEWS-FINI _T-STATUS @ CBUS-S-CANCELLED = .',
        '_T-REQ @ CBR-FREE',
        '_T-DINST DESK-SERVICE-CB DROP _T-HANDLED @ .',
        '_DESK-BUS @ CBUS-FREE',
    ], '-1 0 -1 0 -1 0')


def test_a_send_with_no_preview_or_a_refusing_preview_is_not_held(desk):
    """An operation that reaches outside with no preview is refused, and a
    preview's own refusal is the answer; neither is held."""
    check(desk, "review-no-preview", REVIEW_HELPERS + [
        '_T-RUNTIME',
        '_T-CAPS CAP-DESC + _T-HOLD CBUS-S-DENIED = .  _DESK-REVIEW-N .  _T-REQ @ CBR-FREE',
        'CBUS-S-INVALID _T-REFUSE ! _T-CAPS _T-HOLD CBUS-S-INVALID = .  _DESK-REVIEW-N .',
        '_T-STATUS @ .  _T-REQ @ CBR-FREE  _DESK-REVIEWS-FINI _DESK-BUS @ CBUS-FREE',
    ], '-1 0 -1 0 -1')
