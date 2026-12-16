#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A replacement pointed at a place reports memory as memory (place-replace.f).

PLACE-VREPL! once answered VFS-E-INVALID whenever the replacement refused,
so an editor told "Invalid or unsupported path" when memory ran out for the
paths the replacement derives.  Here that refusal is VFS-E-NOMEM, and the
same call goes through once memory returns.
"""

from __future__ import annotations

from native_forth import NativeForth


PRELUDE = (
    ': N.  ( n -- ) . ;',
    'VARIABLE HOGS',
    ': HOG  ( -- )',
    '    0 HOGS !',
    '    65536 BEGIN DUP 16 >= WHILE',
    '        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN',
    '    REPEAT DROP ;',
    ': UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;',
    'VARIABLE VA  VARIABLE PVA  VARIABLE D-HOME  VARIABLE SET',
    'VARIABLE P-HOME  VARIABLE REPL',
    ': T-SETUP  ( -- )',
    '    1048576 A-XMEM ARENA-NEW IF -1 THROW THEN',
    '    VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !',
    '    S" home" VA @ VFS-MKDIR THROW',
    '    S" va" PLACES-VOLUME THROW PVA !  VA @ PVA @ PVOL-ATTACH THROW',
    '    S" home" S" /home" PLACE-WRITABLE PVA @ PLACES-DECLARE THROW D-HOME !',
    '    PLSET-NEW THROW SET !',
    '    PLACE-WRITABLE D-HOME @ SET @ PLSET-GRANT THROW P-HOME !',
    '    VREPL-SIZE ALLOCATE THROW DUP VREPL-SIZE 0 FILL REPL ! ;',
    'T-SETUP',
    ': POINT  ( -- ior ) S" /notes.txt" P-HOME @ -1 REPL @ PLACE-VREPL! ;',
)

SUITE = NativeForth(
    ("utils/fs/place-replace.f",),
    prelude=PRELUDE,
    external_size=16 << 20,
)


def test_a_replacement_memory_refuses_is_reported_as_memory():
    out = SUITE.run([
        '." RESULT: "',
        "HOG POINT UNHOG DUP VFS-E-NOMEM = N. VFS-E-INVALID = N.",
        "POINT N.",
        "CR",
    ], 400_000_000).decode("latin-1")
    assert "??" not in out, out[-1500:]
    assert out.rsplit("RESULT:", 1)[1].split() == ["-1", "0", "0"]
