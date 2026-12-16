#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""runtime/scripts/store.f, the script runner's store, on a RAM filesystem.

The suite covers a fresh store; scripts and triggers kept through a save,
with names, cursors and ends; a run recorded waiting, its file written at
once, its dispatch key the digest of the store's identity, its script and
its serial; a run moving through its phases, with its log of calls and a
change waiting for its end; a write that refuses what OPEN would refuse;
pruning, which keeps each script's retain count of ended runs and never
lets go of an indeterminate run the person has not run again; damage on
disk, which blocks the store; runs whose state file is gone, which give
the store its identity and serial back; a dropped script, which takes its
triggers; and the newest run of a change.
"""

from __future__ import annotations

import hashlib
import struct

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS


OK, INVALID, NOMEM, IO, BLOCKED, STATE, ENTROPY, NOT_FOUND, READ_ONLY, FULL = range(10)
CLOSED, READY, BLOCKED_STATE = range(3)
R_CORRUPT, R_FUTURE, R_UNCERTAIN, R_IO = 1, 2, 3, 4
WAITING, STARTED, ENDED = 1, 2, 3
ON_TIME, MANUAL = 1, 3
COMPLETED, INDETERMINATE = 1, 7

PRELUDE = RAM_VFS + r"""
CREATE SS-RAW PSST-SIZE 7 + ALLOT  SS-RAW 7 + -8 AND CONSTANT SS
: S-INIT  ( -- status ) SS PSST-SIZE 0 FILL TV-PLACE SS PSST-INIT ;
: S-STATE$  ( -- a u ) S" /script-runner.bin" ;
: S-RM-REPL  ( a u -- )
    2DUP SS _PSST-BIND DROP
    SS _PSST.REPL VREPL-STAGE$ T-RM SS _PSST.REPL VREPL-BACKUP$ T-RM
    SS _PSST.REPL VREPL-MARKER$ T-RM T-RM ;
\ Removes the state file, every run's file up to 200 and the folder.
: S-WIPE  ( -- )
    S-STATE$ S-RM-REPL
    201 1 DO I SS _PSST-RUN-PATH$ S-RM-REPL LOOP
    S" /script-runs" T-RM ;
\ An open store over no files.
: S-FRESH  ( -- )
    SS PSST-VALID? IF SS PSST-CLOSE DROP THEN
    T-OPS-RESET S-INIT DROP S-WIPE SS PSST-CLOSE DROP SS PSST-OPEN DROP ;
\ A cold start over the same disk.
: S-REOPEN  ( -- status ) SS PSST-CLOSE DROP S-INIT DROP SS PSST-OPEN ;
: STATE.  ( -- ) SS PSST-STATE@ . ;
: N.  ( n -- ) . ;
\ RIDs and keys: R1, R2, K9, I1, I2 and P1 are 32 bytes of 1, 2, 9, 11, 12
\ and 21.
CREATE R1 32 ALLOT  R1 32 1 FILL
CREATE R2 32 ALLOT  R2 32 2 FILL
CREATE K9 32 ALLOT  K9 32 9 FILL
CREATE I1 32 ALLOT  I1 32 11 FILL
CREATE I2 32 ALLOT  I2 32 12 FILL
CREATE P1 32 ALLOT  P1 32 21 FILL
CREATE KEY 32 ALLOT
VARIABLE RUN
: SAME?  ( a u b v -- ) STR-STR= IF 1 ELSE 0 THEN . ;
\ A waiting run of script R1, serving I1 from K9, with change "chg".
: NEW-RUN  ( -- status ) R1 ON-TIME# K9 I1 S" chg" 1000 SS PSST-RUN-NEW SWAP RUN ! ;
\ The run's dispatch key, derived again: 1 when it is its own.
: KEY?  ( run -- ) DUP >R SS PSST-IDENTITY R@ PSST-R.SCRIPT R@ PSST-R.SERIAL @ KEY SDSP-KEY
    KEY R> PSST-R.KEY RID= IF 1 ELSE 0 THEN . ;
\ Ends RUN completed, or indeterminate for FLAG true.
: END!  ( flag run -- )
    >R IF SACT-O-INDETERMINATE SACT-R-INTERRUPTED ELSE SACT-O-COMPLETED SACT-R-NONE THEN
    R@ PSST-R.REASON ! R@ PSST-R.OUTCOME ! PSST-ENDED R> PSST-R.PHASE ! ;
\ N ended runs of R1, each serving I2: the last one's status.
: ENDED-RUNS  ( n -- )
    0 ?DO
        R1 SDSP-K-ON-TIME K9 I2 0 0 0 SS PSST-RUN-NEW DROP
        DUP 0 SWAP END! SS PSST-RUN-PUT DROP
    LOOP ;
\ The bytes of a run's file into TBUF, and back.
: R-GET  ( serial -- )
    SS _PSST-RUN-PATH$ VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE ;
: R-PUT  ( serial -- ) SS _PSST-RUN-PATH$ T-PUT-AT ;
: S-GET  ( -- )
    S-STATE$ VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE ;
: S-PUT  ( -- ) S-STATE$ T-PUT-AT ;
: R-THERE?  ( serial -- ) SS _PSST-RUN-PATH$ T-THERE? IF 1 ELSE 0 THEN . ;
\ Recomputes both CRCs of the record in TBUF.
: T-SEAL  ( -- )
    TBUF 64 + TBUF 32 + @ CRC32 TBUF 40 + !
    CRC32-BEGIN TBUF 48 CRC32-ADD TBUF 56 + 8 CRC32-ADD CRC32-END TBUF 48 + ! ;
"""
PRELUDE = PRELUDE.replace("ON-TIME#", "SDSP-K-ON-TIME")

SUITE = NativeForth(("runtime/scripts/store.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 4_000_000_000) -> list[list[int]]:
    # Each line runs as a definition of its own, so it may use the
    # return stack and loops.
    lines = [f": _T {line} ; _T" for line in lines]
    output = forth.run(lines, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [[int(token) for token in line.split()]
            for line in output.replace("\r", "").split("\n") if line.strip()]


def test_a_fresh_store_is_empty_and_ready(forth):
    rows = run(forth, [
        "S-FRESH STATE. SS PSST-SCRIPT-COUNT@ . SS PSST-TRIGGER-COUNT@ . "
        "SS PSST-RUN-COUNT@ . SS PSST-RETAIN@ . SS PSST-IDENTITY RID-ZERO? 1 AND . "
        "S-STATE$ T-THERE? 1 AND . CR",
        "TV-PLACE SS 1+ PSST-INIT . TV-PLACE 0 PSST-INIT . TV-PLACE SS PSST-INIT . "
        "SS PSST-OPEN . SS PSST-CLOSE . SS PSST-STATE@ . R1 SS PSST-SCRIPT-FIND . CR",
    ])
    assert rows == [
        [READY, 0, 0, 0, 32, 1, 0],
        [INVALID, INVALID, STATE, STATE, OK, CLOSED, 0],
    ]


def test_scripts_and_triggers_keep_through_a_save(forth):
    rows = run(forth, [
        "S-FRESH R2 S\" notes\" SS PSST-SCRIPT+ N. DROP "
        "R1 S\" announce\" SS PSST-SCRIPT+ N. DROP "
        "R1 S\" again\" SS PSST-SCRIPT+ N. PSST-NAME$ S\" announce\" SAME? "
        "I1 0 0 SS PSST-SCRIPT+ N. DROP SS PSST-SCRIPT-COUNT@ . CR",
        "R2 SS PSST-SCRIPT-FIND >R 3 R@ PSST-S.REVISION ! P1 R@ PSST-S.PERMISSION RID-COPY "
        "4 R@ PSST-S.PREVISION ! PSST-SF-DISABLED R> PSST-S.FLAGS ! "
        "R1 K9 SS PSST-TRIGGER+ N. >R S\" c-1\" R@ PSST-T.CURSOR BSLOT! N. "
        "S\" e-9\" R@ PSST-T.END BSLOT! N. PSST-TF-PLACED PSST-TF-GAP OR R> PSST-T.FLAGS ! "
        "R1 K9 SS PSST-TRIGGER+ N. DROP SS PSST-TRIGGER-COUNT@ . "
        "R2 K9 SS PSST-TRIGGER-FIND . I1 K9 SS PSST-TRIGGER+ N. N. CR",
        "SS PSST-SAVE . S-STATE$ T-THERE? 1 AND . SS PSST-IDENTITY RID-ZERO? 1 AND . CR",
        "S-REOPEN . SS PSST-SCRIPT-COUNT@ . SS PSST-TRIGGER-COUNT@ . "
        "0 SS PSST-SCRIPT-NTH PSST-NAME$ S\" announce\" SAME? "
        "1 SS PSST-SCRIPT-NTH PSST-NAME$ S\" notes\" SAME? "
        "R2 SS PSST-SCRIPT-FIND DUP PSST-S.REVISION @ . DUP PSST-S.PREVISION @ . "
        "DUP PSST-S.FLAGS @ . PSST-S.PERMISSION P1 RID= 1 AND . "
        "R1 K9 SS PSST-TRIGGER-FIND DUP PSST-T.CURSOR BSLOT$ S\" c-1\" SAME? "
        "DUP PSST-T.END BSLOT$ S\" e-9\" SAME? PSST-T.FLAGS @ . CR",
    ])
    assert rows == [
        [OK, OK, OK, 1, INVALID, 2],
        [OK, OK, OK, OK, 1, 0, INVALID, 0],
        [OK, 1, 0],
        [OK, 2, 1, 1, 1, 3, 4, 1, 1, 1, 1, 5],
    ]


def test_a_run_is_recorded_waiting_with_its_own_key(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . "
        "RUN @ PSST-R.SERIAL @ . RUN @ PSST-R.PHASE @ . RUN @ KEY? 1 R-THERE? CR",
        "S-REOPEN . SS PSST-RUN-COUNT@ . 1 SS PSST-RUN-SERIAL DUP RUN ! 0<> 1 AND . "
        "RUN @ PSST-R.KIND @ . RUN @ PSST-R.RECORDED @ . RUN @ KEY? "
        "RUN @ PSST-R.CHANGE BSLOT$ S\" chg\" SAME? RUN @ PSST-R.TRIGGER K9 RID= 1 AND . "
        "RUN @ PSST-R.IDENTITY I1 RID= 1 AND . "
        "RUN @ PSST-R.KEY SS PSST-RUN-FIND RUN @ = 1 AND . CR",
        # The serial moves on, though the state file was never saved.
        "NEW-RUN . RUN @ PSST-R.SERIAL @ . S-REOPEN . NEW-RUN . RUN @ PSST-R.SERIAL @ . CR",
    ])
    assert rows == [
        [OK, OK, 1, WAITING, 1, 1],
        [OK, 1, 1, ON_TIME, 1000, 1, 1, 1, 1, 1],
        [OK, 2, OK, OK, 3],
    ]


def test_a_run_moves_through_its_phases_with_its_log(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . "
        "PSST-STARTED RUN @ PSST-R.PHASE ! P1 RUN @ PSST-R.PERMISSION RID-COPY "
        "2 RUN @ PSST-R.PREVISION ! 2000 RUN @ PSST-R.STARTED ! 1 RUN @ PSST-R.STEPS ! "
        "0 0 0 RUN @ PSST-LOG+ . 2 -1 PSST-LF-CHANGE RUN @ PSST-LOG+ . "
        "PSST-RF-CHANGING RUN @ PSST-R.FLAGS ! RUN @ SS PSST-RUN-PUT . CR",
        "S-REOPEN . 1 SS PSST-RUN-SERIAL DUP RUN ! PSST-R.PHASE @ . RUN @ PSST-R.CALLS @ . "
        "RUN @ PSST-LOG-N . 1 RUN @ PSST-LOG@ . . . RUN @ PSST-R.FLAGS @ . CR",
        "0 RUN @ PSST-LOG-STATUS! 0 RUN @ PSST-R.FLAGS ! 1 RUN @ PSST-R.CHANGES ! "
        "0 RUN @ END! 3000 RUN @ PSST-R.ENDED ! S\" Noted it\" RUN @ PSST-R.NOTE BSLOT! . "
        "RUN @ SS PSST-RUN-PUT . S-REOPEN . 1 SS PSST-RUN-SERIAL DUP RUN ! PSST-R.PHASE @ . "
        "RUN @ PSST-R.OUTCOME @ . RUN @ PSST-R.CHANGES @ . 1 RUN @ PSST-LOG@ . . . "
        "RUN @ PSST-R.NOTE BSLOT$ S\" Noted it\" SAME? CR",
    ])
    assert rows == [
        [OK, OK, OK, OK, OK],
        [OK, STARTED, 2, 2, 1, -1, 2, 1],
        [OK, OK, OK, ENDED, COMPLETED, 1, 1, 0, 2, 1],
    ]


def test_a_write_refuses_what_open_would_refuse(forth):
    """Each edit makes a run's file OPEN would refuse; the write refuses it
    and the file on disk stays as it was."""
    edits = [
        "0 RUN @ PSST-R.OUTCOME ! PSST-ENDED RUN @ PSST-R.PHASE !",   # an end the catalog lacks
        "PSST-STARTED RUN @ PSST-R.PHASE !",                         # started with no permission
        "7 RUN @ PSST-R.KIND !",                                     # an unknown kind
        "1 RUN @ PSST-R.KEY +!",                                     # a key that is not its own
        "RUN @ PSST-R.IDENTITY 32 0 FILL",                           # no change
        "3 RUN @ PSST-R.CALLS !",                                    # calls without a log
        "8 RUN @ PSST-R.FLAGS !",                                    # an unknown flag
        "PSST-RF-CHANGING RUN @ PSST-R.FLAGS !",                     # waiting, yet changing
        "1 RUN @ PSST-R.CHANGES !",                                  # a change without a call
    ]
    lines = ["S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . "
             "1 R-GET TBUF TLEN @ CRC32 . CR"]
    for edit in edits:
        lines.append(f"S-REOPEN DROP 1 SS PSST-RUN-SERIAL RUN ! {edit} "
                     "RUN @ SS PSST-RUN-PUT . 1 R-GET TBUF TLEN @ CRC32 . CR")
    rows = run(forth, lines)
    crc = rows[0][2]
    assert rows[0][:2] == [OK, OK]
    assert rows[1:] == [[INVALID, crc]] * len(edits)


def test_pruning_keeps_the_retain_count(forth):
    rows = run(forth, [
        # The oldest ended run is indeterminate, then 34 completed ones.
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . "
        "-1 RUN @ END! RUN @ SS PSST-RUN-PUT . 34 ENDED-RUNS SS PSST-RUN-COUNT@ . CR",
        "R1 SS PSST-PRUNE . SS PSST-RUN-COUNT@ . 1 SS PSST-RUN-SERIAL 0<> 1 AND . "
        "1 R-THERE? 2 R-THERE? 4 R-THERE? 5 R-THERE? CR",
        # Once the person has run it again, it goes first.
        "1 SS PSST-RUN-SERIAL PSST-RF-SETTLED OVER PSST-R.FLAGS ! SS PSST-RUN-PUT . "
        "1 ENDED-RUNS R1 SS PSST-PRUNE . SS PSST-RUN-COUNT@ . 1 R-THERE? 5 R-THERE? CR",
        "S-REOPEN . SS PSST-RUN-COUNT@ . CR",
    ])
    assert rows == [
        [OK, OK, OK, 35],
        [OK, 32, 1, 1, 0, 0, 1],
        [OK, OK, 32, 0, 1],
        [OK, 32],
    ]


def test_damage_blocks_the_store(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP SS PSST-SAVE . NEW-RUN . CR",
        # A state file whose payload changed under its CRC.
        "S-GET 1 TBUF 70 + +! S-PUT S-REOPEN . SS PSST-REASON@ . SS PSST-SCRIPT-COUNT@ . "
        "SS PSST-RUN-COUNT@ . R1 SS PSST-SCRIPT-FIND . SS PSST-SAVE . CR",
        "1 TBUF 70 + -1 SWAP +! S-PUT S-REOPEN . SS PSST-SCRIPT-COUNT@ . CR",
        # A run's file with a key that is not its own, sealed again.
        "1 R-GET 1 TBUF 64 32 + 64 + + +! T-SEAL 1 R-PUT S-REOPEN . SS PSST-REASON@ . CR",
        "-1 TBUF 64 32 + 64 + + +! T-SEAL 1 R-PUT S-REOPEN . SS PSST-RUN-COUNT@ . CR",
        # A run's file of another store, sealed again.
        "1 R-GET 1 TBUF 64 + +! T-SEAL 1 R-PUT S-REOPEN . SS PSST-REASON@ . CR",
        "-1 TBUF 64 + +! T-SEAL 1 R-PUT S-REOPEN . CR",
    ])
    assert rows == [
        [OK, OK, OK],
        [BLOCKED, R_CORRUPT, 0, 0, 0, BLOCKED],
        [OK, 1],
        [BLOCKED, R_CORRUPT],
        [OK, 1],
        [BLOCKED, R_CORRUPT],
        [OK],
    ]


def test_runs_keep_the_store_whose_state_file_is_gone(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . NEW-RUN . "
        "SS PSST-IDENTITY KEY 32 MOVE S-STATE$ T-THERE? 1 AND . CR",
        "S-REOPEN . SS PSST-SCRIPT-COUNT@ . SS PSST-RUN-COUNT@ . "
        "SS PSST-IDENTITY KEY RID= 1 AND . NEW-RUN . RUN @ PSST-R.SERIAL @ . CR",
    ])
    assert rows == [
        [OK, OK, OK, 0],
        [OK, 0, 2, 1, OK, 3],
    ]


def test_a_dropped_script_takes_its_triggers_and_drop_removes_a_run(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP R2 S\" notes\" SS PSST-SCRIPT+ N. DROP "
        "R1 K9 SS PSST-TRIGGER+ N. DROP R2 K9 SS PSST-TRIGGER+ N. DROP "
        "R1 SS PSST-SCRIPT- SS PSST-SCRIPT-COUNT@ . SS PSST-TRIGGER-COUNT@ . "
        "R1 K9 SS PSST-TRIGGER-FIND . R2 K9 SS PSST-TRIGGER-FIND 0<> 1 AND . CR",
        "NEW-RUN . 1 R-THERE? RUN @ SS PSST-RUN-DROP . 1 R-THERE? SS PSST-RUN-COUNT@ . "
        "RUN @ SS PSST-RUN-DROP . CR",
    ])
    assert rows == [
        [OK, OK, OK, OK, 1, 1, 0, 1],
        [OK, 1, OK, 0, 0, INVALID],
    ]


def test_the_newest_run_of_a_change(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . NEW-RUN . "
        "R1 I1 SS PSST-RUN-IDENTITY? PSST-R.SERIAL @ . R2 I1 SS PSST-RUN-IDENTITY? . "
        "R1 I2 SS PSST-RUN-IDENTITY? . CR",
    ])
    assert rows == [[OK, OK, OK, 2, 0, 0]]


def test_dispatch_keys_against_hashlib(forth):
    rows = run(forth, [
        "S-FRESH R1 S\" announce\" SS PSST-SCRIPT+ N. DROP NEW-RUN . "
        "SS PSST-IDENTITY 32 0 DO DUP I + C@ . LOOP DROP CR",
        "RUN @ PSST-R.KEY 32 0 DO DUP I + C@ . LOOP DROP CR",
    ])
    identity = bytes(rows[0][2:])
    expected = hashlib.sha3_256(
        b"akashic.daybook.dispatch.v1" + identity + bytes([1] * 32) + struct.pack("<Q", 1)
    ).digest()
    assert bytes(rows[1]) == expected
