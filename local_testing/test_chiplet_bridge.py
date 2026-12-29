# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Tests for runtime/chiplet-bridge.f (Part 9b).

Verifies:
  1. Standalone load without MegaPad's chiplet.f: capability probes return
     FALSE, managed-data and task wrappers degrade cleanly to CHIPLET-E-ABSENT,
     and local tile scorers register, run with canonical group framing, enforce
     owner tokens, honor caller-bounded storage limits, and clean up via
     CHIPLET-OWNER-RELEASE.
  2. Composed load with MegaPad's real chiplet.f system module: CHIPLET-BIND!
     dynamically binds the live CHIP-* and OBJ-* ABI without Akashic ever
     REQUIRING or copying MegaPad source.
  3. Full Leviathan ABI dispatch via dynamic CHIPLET-BIND! over mock LTASK-*
     and TILE-SVC-* words.
  4. Zero findings, zero mismatches, and 100% inference under Akashic's
     language checker (toolchain/language).
"""

from __future__ import annotations

from pathlib import Path
import re

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402
from native_forth import NativeForth  # noqa: E402
from toolchain.language.measure import _module_run  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)

STANDALONE_SUITE = NativeForth(("runtime/chiplet-bridge.f",))
COMPOSED_SUITE = NativeForth(
    ("runtime/chiplet-bridge.f",),
    system_modules=("chiplet.f",),
)


@pytest.fixture(scope="module")
def standalone():
    return STANDALONE_SUITE.shared()


@pytest.fixture(scope="module")
def composed():
    return COMPOSED_SUITE.shared()


def _run_ints(machine, lines: list[str], steps: int = 100_000_000) -> list[int]:
    raw = machine.run(lines, steps)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
        f"Forth execution failed:\n{text[-1500:]}"
    )
    return [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]


def test_language_checker_zero_findings():
    mod = "akashic/runtime/chiplet-bridge.f"
    checker, missing, undef = _module_run(AKASHIC_ROOT, MEGAPAD_ROOT, mod, strict=False)
    assert missing == []
    assert undef == {}
    records = [r for r in checker.records if r.word.module == mod]
    assert len(records) > 0
    failed = [(r.word.name, r.failure) for r in records if r.status != "inferred"]
    mismatches = [
        (r.word.name, r.comparison)
        for r in records
        if r.comparison not in ("match", "match with pass-through")
    ]
    findings = [f for f in checker.findings if f.module == mod]
    assert failed == []
    assert mismatches == []
    assert findings == []


def test_standalone_degrades_cleanly_without_chiplet(standalone):
    ints = _run_ints(standalone, [
        "CHIPLET-BIND!",
        "CHIPLET-LOADED? .",
        "CHIPLET-PORTS .",
        "0 CHIPLET-PRESENT? .",
        "CHIPLET-AVAILABLE? .",
        "CHIPLET-MANAGED? .",
        "CHIPLET-MANAGED-ENGINE . .",
        "CHIPLET-TASKS? .",
        "CHIPLET-TILES? .",
        "CHIPLET-OBJ-OPEN .",
        "CHIPLET-OBJ-CLOSE",
        "CHIPLET-OBJ-POLL .",
        "1 2 3 CHIPLET-OBJ-HANDLE . .",
        "1 CHIPLET-OBJ-GET . .",
        "1 2 CHIPLET-OBJ-SET .",
        "1 CHIPLET-OBJ-DROP .",
        "1 2 CHIPLET-OBJ-OWNER-MARK .",
        "0 1 2 CHIPLET-OBJ-OWNER-RELEASE-TO .",
        "0 CHIPLET-OBJ-COLLECT .",
        "0 0 0 0 CHIPLET-TASK-EVAL-LISP . .",
        "0 0 0 0 CHIPLET-TASK-SUBMIT-LISP . .",
        "1 CHIPLET-TASK-POLL . . .",
        "1 CHIPLET-TASK-AWAIT . .",
        "1 CHIPLET-TASK-CANCEL .",
    ])
    absent = -1201
    assert ints == [
        0,                  # LOADED?
        0,                  # PORTS
        0,                  # PRESENT?
        0,                  # AVAILABLE?
        0,                  # MANAGED?
        0, 0,               # MANAGED-ENGINE (cause, engine printed top-first)
        0,                  # TASKS?
        0,                  # TILES?
        absent,             # OBJ-OPEN
        0,                  # OBJ-POLL
        absent, 0,          # OBJ-HANDLE (ior, h)
        absent, 0,          # OBJ-GET (ior, r)
        absent,             # OBJ-SET
        absent,             # OBJ-DROP
        0,                  # OBJ-OWNER-MARK
        absent,             # OBJ-OWNER-RELEASE-TO
        absent,             # OBJ-COLLECT
        absent, 0,          # TASK-EVAL-LISP (ior, res)
        absent, 0,          # TASK-SUBMIT-LISP (ior, tag)
        0, absent, 0,       # TASK-POLL (done?, status, res)
        absent, 0,          # TASK-AWAIT (status, res)
        absent,             # TASK-CANCEL
    ]


def test_standalone_local_scorer_framing_and_owner_lifecycle(standalone):
    ints = _run_ints(standalone, [
        "CHIPLET-SCORER-RESET",
        "VARIABLE _TCB-CALLS  VARIABLE _TCB-FAIL-AT",
        "0 _TCB-CALLS !  -1 _TCB-FAIL-AT !",
        # Test kernel: ( in-addr count param out-addr -- status )
        # writes (first_byte_of_row + param) as INT32 into each active lane,
        # zeros tail lanes, and fails on call index == _TCB-FAIL-AT.
        ": _TCB-KERN  ( in-addr count param out-addr -- status )",
        "    _TCB-CALLS @ _TCB-FAIL-AT @ = IF 2DROP 2DROP -77 EXIT THEN",
        "    1 _TCB-CALLS +!",
        "    2 PICK 0 ?DO",
        "        3 PICK I 64 * + C@ 2 PICK +",
        "        OVER I 4 * + L!",
        "    LOOP",
        "    2 PICK 64 < IF",
        "        DUP 3 PICK 4 * + 64 4 PICK - 4 * 0 FILL",
        "    THEN",
        "    2DROP 2DROP 0 ;",
        "CREATE _TCB-IN 130 64 * ALLOT",
        "CREATE _TCB-OUT 3 256 * ALLOT",
        ": _TCB-FILL-IN  130 0 DO I 1+ _TCB-IN I 64 * + C! LOOP ;",
        "_TCB-FILL-IN",
        # Invalid owner rejected
        "' _TCB-KERN 10 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 0 1 CHIPLET-SCORER-REGISTER . .",
        "' _TCB-KERN 10 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 1 0 CHIPLET-SCORER-REGISTER . .",
        # Register two scorers under owner (10, 1) and one under owner (20, 1)
        "VARIABLE _K1  VARIABLE _K2  VARIABLE _K3",
        "' _TCB-KERN 100 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 10 1 CHIPLET-SCORER-REGISTER . _K1 !",
        "' _TCB-KERN 200 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 10 1 CHIPLET-SCORER-REGISTER . _K2 !",
        "' _TCB-KERN 300 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 20 1 CHIPLET-SCORER-REGISTER . _K3 !",
        "CHIPLET-SCORER-COUNT@ .",
        # Run 130 candidates -> 3 images (64, 64, 2)
        "_TCB-IN 130 _TCB-OUT _K1 @ CHIPLET-SCORER-RUN . .",
        "_TCB-CALLS @ .",
        # Spot-check candidate 0 (=1+100), 63 (=64+100), 64 (=65+100), 129 (=130+100), tail 130 (=0)
        "_TCB-OUT 0 4 * + L@ .",
        "_TCB-OUT 63 4 * + L@ .",
        "_TCB-OUT 64 4 * + L@ .",
        "_TCB-OUT 129 4 * + L@ .",
        "_TCB-OUT 130 4 * + L@ .",
        # Mid-batch failure on 2nd group returns images=1, status=-77
        "0 _TCB-CALLS !  1 _TCB-FAIL-AT !",
        "_TCB-IN 130 _TCB-OUT _K1 @ CHIPLET-SCORER-RUN . .",
        "-1 _TCB-FAIL-AT !",
        # Wrong owner cannot unregister _K1
        "_K1 @ 20 1 CHIPLET-SCORER-UNREGISTER .",
        "_K1 @ 10 2 CHIPLET-SCORER-UNREGISTER .",
        "CHIPLET-SCORER-COUNT@ .",
        # Owner release for (10, 1) removes _K1 and _K2, leaving _K3 intact
        "10 1 CHIPLET-OWNER-RELEASE .",
        "CHIPLET-SCORER-COUNT@ .",
        # Running released _K1 fails with CHIPLET-E-NOT-FOUND (-1205)
        "_TCB-IN 1 _TCB-OUT _K1 @ CHIPLET-SCORER-RUN . .",
        # _K3 still works!
        "_TCB-IN 2 _TCB-OUT _K3 @ CHIPLET-SCORER-RUN . .",
        "_TCB-OUT 0 4 * + L@ .",
        "_TCB-OUT 1 4 * + L@ .",
        # Explicit unregister of _K3
        "_K3 @ 20 1 CHIPLET-SCORER-UNREGISTER .",
        "CHIPLET-SCORER-COUNT@ .",
    ])
    assert ints == [
        -1204, 0,          # invalid id=0
        -1204, 0,          # invalid gen=0
        0, 0, 0,           # 3 registrations OK
        3,                 # count = 3
        0, 3,              # RUN: status=0, images=3
        3,                 # 3 kernel calls
        101, 164, 165, 230, 0,
        -77, 1,            # mid-batch failure: status=-77, images=1
        -1204, -1204,      # wrong owner id / gen refused
        3,                 # still 3 registered
        0,                 # OWNER-RELEASE (10, 1) OK
        1,                 # only _K3 left
        -1205, 0,          # _K1 not found
        0, 1,              # _K3 ran 1 image OK
        301, 302,          # _K3 scores
        0,                 # unregister _K3 OK
        0,                 # count = 0
    ]


def test_caller_bounded_scorer_storage_capacity(standalone):
    ints = _run_ints(standalone, [
        "CREATE _SMALL-TAB-RAW 2 CHIPLET-SCORER-ENTRY-SIZE * 8 + ALLOT",
        ": _SMALL-TAB  _SMALL-TAB-RAW 7 + 7 INVERT AND ;",
        "_SMALL-TAB 2 CHIPLET-SCORER-STORAGE! .",
        "CHIPLET-SCORER-CAP@ .",
        ": _NOOP-K  ( in cnt out param -- st ) 2DROP 2DROP 0 ;",
        "' _NOOP-K 0 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 5 1 CHIPLET-SCORER-REGISTER . DROP",
        "' _NOOP-K 0 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 5 1 CHIPLET-SCORER-REGISTER . DROP",
        # 3rd registration hits CHIPLET-E-FULL (-1202)
        "' _NOOP-K 0 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 5 1 CHIPLET-SCORER-REGISTER . .",
        "5 1 CHIPLET-OWNER-RELEASE .",
        "CHIPLET-SCORER-COUNT@ .",
        # Restore default storage for any subsequent tests
        "_CB-SCORERS-INIT-DEFAULT",
    ])
    assert ints == [
        0,         # STORAGE! OK
        2,         # cap = 2
        0, 0,      # first 2 OK
        -1202, 0,  # 3rd -> CHIPLET-E-FULL, kid=0
        0,         # OWNER-RELEASE OK
        0,         # count = 0
    ]


def test_composed_with_megapad_chiplet_module(composed):
    """When MegaPad's chiplet.f is loaded before chiplet-bridge.f,
    CHIPLET-BIND! resolves CHIP-* and OBJ-* live from the dictionary."""
    ints = _run_ints(composed, [
        "CHIPLET-LOADED? .",
        "CHIPLET-PORTS CHIP-PORTS = .",
        "CHIPLET-AVAILABLE? .",
        "CHIPLET-MANAGED? .",
        "CHIPLET-MANAGED-ENGINE . .",
        # OBJ-OPEN is bound to real chiplet.f's OBJ-OPEN (returns OBJ-E-ABSENT = -1101,
        # NOT bridge's CHIPLET-E-ABSENT = -1201)!
        "CHIPLET-OBJ-OPEN OBJ-E-ABSENT = .",
        # Local scorer registers through real chiplet.f TILE-SVC-REGISTER and runs via TILE-SVC-RUN-LOCAL!
        ": _CMP-K  ( in cnt param out -- st )",
        "    NIP SWAP 0 ?DO OVER I 64 * + C@ 10 + OVER I 4 * + L! LOOP 2DROP 0 ;",
        "VARIABLE _CKID",
        "' _CMP-K 0 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 7 1 CHIPLET-SCORER-REGISTER . _CKID !",
        "CREATE _CBUF-IN 256 ALLOT  CREATE _CBUF-OUT 256 ALLOT",
        "5 _CBUF-IN C!  9 _CBUF-IN 64 + C!",
        "_CBUF-IN 2 _CBUF-OUT _CKID @ CHIPLET-SCORER-RUN . .",
        "_CBUF-OUT L@ .  _CBUF-OUT 4 + L@ .",
        "7 1 CHIPLET-OWNER-RELEASE .",
        "CHIPLET-SCORER-COUNT@ .",
    ])
    assert ints == [
        -1,    # LOADED?
        -1,    # CHIPLET-PORTS == CHIP-PORTS
        0,     # AVAILABLE? (no chiplet attached on default die)
        0,     # MANAGED?
        0, 0,  # MANAGED-ENGINE
        -1,    # CHIPLET-OBJ-OPEN returned real OBJ-E-ABSENT (-1101)
        0,     # scorer register OK (via real TILE-SVC-REGISTER!)
        0, 1,  # scorer run OK, 1 image (via real TILE-SVC-RUN-LOCAL!)
        15, 19,  # scores computed through real TILE-SVC-RUN-LOCAL!
        0,     # owner release OK (via real TILE-SVC-UNREGISTER!)
        0,     # count = 0
    ]


def test_dynamic_rebind_full_leviathan_abi():
    """Simulate a full chiplet.f exposing CHIP-*, OBJ-*, LTASK-*, and TILE-SVC-*
    and verify CHIPLET-BIND! dynamically routes every bridge wrapper."""
    machine = STANDALONE_SUITE.machine()
    from native_forth import _evaluate_program
    lines = [
        "VARIABLE _M-OBJ-REL-ID  VARIABLE _M-OBJ-REL-GEN",
        "VARIABLE _M-TREG-CALLS  VARIABLE _M-TUNREG-CALLS  VARIABLE _M-TRUN-CALLS",
        "0 _M-OBJ-REL-ID !  0 _M-OBJ-REL-GEN !",
        "0 _M-TREG-CALLS !  0 _M-TUNREG-CALLS !  0 _M-TRUN-CALLS !",
        ": CHIP-PORTS  ( -- n ) 1 ;",
        ": CHIP-PRESENT?  ( port -- flag ) 0= ;",
        ": OBJ-READY?  ( -- flag ) TRUE ;",
        ": OBJ-ENGINE  ( -- engine cause ) 1 0 ;",
        ": OBJ-OWNER-RELEASE  ( id gen -- ior ) _M-OBJ-REL-GEN ! _M-OBJ-REL-ID ! 0 ;",
        ": LTASK-READY?  ( -- flag ) TRUE ;",
        ": LTASK-EVAL-LISP  ( src len arg n-args -- res ior ) DROP + + 42 + 0 ;",
        ": LTASK-SUBMIT-LISP  ( src len arg n-args -- tag ior ) 2DROP 2DROP 99 0 ;",
        ": LTASK-POLL  ( tag -- res status done? ) 100 + 0 TRUE ;",
        ": LTASK-AWAIT  ( tag -- res status ) 200 + 0 ;",
        ": LTASK-CANCEL  ( tag -- ior ) DROP 0 ;",
        ": TILE-SVC-READY?  ( -- flag ) TRUE ;",
        ": TILE-SVC-REGISTER  ( xt param flags -- kid ior ) 2DROP DROP 1 _M-TREG-CALLS +! 500 _M-TREG-CALLS @ + 0 ;",
        ": TILE-SVC-UNREGISTER  ( kid -- ) DROP 1 _M-TUNREG-CALLS +! ;",
        ": TILE-SVC-RUN-LOCAL  ( in cnt out kid -- images status ) DROP DROP NIP 1 _M-TRUN-CALLS +! 63 + 64 / 0 ;",
        "CHIPLET-BIND!",
        "CHIPLET-AVAILABLE? .",
        "CHIPLET-MANAGED? .",
        "CHIPLET-MANAGED-ENGINE . .",
        "CHIPLET-TASKS? .",
        "CHIPLET-TILES? .",
        "1 2 3 4 CHIPLET-TASK-EVAL-LISP . .",
        "1 2 3 4 CHIPLET-TASK-SUBMIT-LISP . .",
        "99 CHIPLET-TASK-POLL . . .",
        "99 CHIPLET-TASK-AWAIT . .",
        "99 CHIPLET-TASK-CANCEL .",
        ": _MK  ( in cnt out param -- st ) 2DROP 2DROP 0 ;",
        "VARIABLE _MKID",
        "' _MK 0 1 FALSE CHIPLET-FMT-I8 CHIPLET-SCORER-FLAGS 44 7 CHIPLET-SCORER-REGISTER . DUP _MKID ! .",
        "CREATE _MB 16 ALLOT",
        "_MB 129 _MB _MKID @ CHIPLET-SCORER-RUN . .",
        "44 7 CHIPLET-OWNER-RELEASE .",
        "_M-TREG-CALLS @ . _M-TRUN-CALLS @ . _M-TUNREG-CALLS @ .",
        "_M-OBJ-REL-ID @ . _M-OBJ-REL-GEN @ .",
    ]
    raw = _evaluate_program(machine, lines, 100_000_000)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text, text[-1500:]
    ints = [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]
    assert ints == [
        -1,            # AVAILABLE?
        -1,            # MANAGED?
        0, 1,          # MANAGED-ENGINE: cause=0, engine=1
        -1,            # TASKS?
        -1,            # TILES?
        0, 48,         # EVAL-LISP: ior=0, res=1+2+3+42=48
        0, 99,         # SUBMIT-LISP: ior=0, tag=99
        -1, 0, 199,    # POLL: done=-1, status=0, res=199
        0, 299,        # AWAIT: status=0, res=299
        0,             # CANCEL: ior=0
        0, 501,        # SCORER-REGISTER: ior=0, kid=501
        0, 3,          # SCORER-RUN: status=0, images=3
        0,             # OWNER-RELEASE: ior=0
        1, 1, 1,       # TREG, TRUN, TUNREG calls
        44, 7,         # OBJ-OWNER-RELEASE received (44, 7)
    ]
