#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""tui/applets/agent/storage/dispatch-store.f on a RAM filesystem.

The store keeps each run in a file of its own and an index in memory.  The
suite covers the lifecycle; accepting a run, the same hand-over again and a
conflicting one; the refusals of a request that is no occurrence's
hand-over; transcripts and every end a recorded run may have; a run in
flight holding its request and transcript while an ended one's stay on
disk and load when asked for; the index rebuilt from the files across a
cold start; a volume with no room letting the oldest ended runs go before
a write gives up, and refusing with FULL when none is left; reconciling
runs left in flight; RIDs and request digests against hashlib; a run's
file, byte for byte; the rules a write checks its file against; damage on
disk blocking the store; and disk faults, with a cut-off replacement
recovered at the next open.
"""

from __future__ import annotations

import hashlib
import struct

import pytest

from native_forth import NativeForth
from test_daybook_automation_owner import NOW
from test_daybook_automation_store import RAM_VFS


(OK, INVALID, NOMEM, IO, BLOCKED, STATE, ENTROPY, EXISTING, CONFLICT,
 NOT_FOUND, READ_ONLY, FULL) = range(12)
CLOSED, READY, BLOCKED_STATE = range(3)
R_CORRUPT, R_FUTURE, R_UNCERTAIN, R_IO = 1, 2, 3, 4
ACCEPTED, ENDED = 1, 2
(COMPLETED, FAILED, CANCELLED, EXPIRED, STOPPED, BLOCKED_END, INDETERMINATE,
 NOT_STARTED) = range(1, 9)
(R_NONE, R_REVOKED, R_MODEL_UNAVAILABLE, R_USER, R_TOOL, R_TIME,
 R_PROVIDER_ERROR, R_INTERRUPTED) = 0, 2, 6, 14, 16, 19, 22, 26
TITLE = b"Read the news"
MODEL = b"gpt-test"

PRELUDE = RAM_VFS + rf"""
{NOW} CONSTANT T-NOW
CREATE AS-RAW ADST-SIZE 7 + ALLOT  AS-RAW 7 + -8 AND CONSTANT AS
: A-FOLDER  ( -- a u ) S" /agent-runs" ;
: A-INIT  ( -- status ) AS ADST-SIZE 0 FILL TV-PLACE A-FOLDER AS ADST-INIT ;
\ The path of the file of the run with serial N.
: R-PATH  ( n -- a u ) AS _ADST-RUN-PATH$ ;
\ Removes the file of the run with serial N and a replacement's
\ companions of it.
: A-WIPE1  ( n -- )
    DUP R-PATH T-RM
    R-PATH TV-PLACE -1 AS _ADST.REPL PLACE-VREPL! DROP
    AS _ADST.REPL VREPL-STAGE$ T-RM
    AS _ADST.REPL VREPL-BACKUP$ T-RM
    AS _ADST.REPL VREPL-MARKER$ T-RM ;
: A-WIPE  ( -- )
    41 1 DO I A-WIPE1 LOOP
    S" /agent-runs/notes" T-RM S" /agent-runs/r01" T-RM A-FOLDER T-RM ;
\ An open store over no folder.
: A-FRESH  ( -- )
    AS ADST-VALID? IF AS ADST-FINI DROP THEN
    T-OPS-RESET A-INIT DROP A-WIPE AS ADST-OPEN DROP ;
\ A cold start over the same disk.
: A-REOPEN  ( -- status ) AS ADST-FINI DROP A-INIT DROP AS ADST-OPEN ;
\ The bytes of the file of the run with serial N in TBUF and TLEN, and
\ back.
: A-GET  ( n -- )
    R-PATH VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN !
    TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW
    VFS-CLOSE ;
: A-PUT  ( n -- ) R-PATH T-PUT-AT ;
\ Recomputes both CRCs of the record in TBUF.
: T-SEAL  ( -- )
    TBUF 64 + TBUF 32 + @ CRC32 TBUF 40 + !
    CRC32-BEGIN TBUF 48 CRC32-ADD TBUF 56 + 8 CRC32-ADD CRC32-END TBUF 48 + ! ;
: A-FILE-SUM  ( n -- sum ) A-GET TBUF TLEN @ CRC32 TLEN @ 32 LSHIFT + ;
: GEN  ( -- n ) AS ADST-GENERATION@ ;
: READY.  ( -- ) AS ADST-STATE@ . T-OPS-RESET ;
: COUNT.  ( -- ) AS ADST-COUNT@ . ;
: B32.  ( a -- ) 32 0 DO DUP I + C@ . LOOP DROP ;

CREATE KEY1 32 ALLOT

\ An Agent run's operands in OPS: five minutes, 4096 bytes disclosed and
\ 16384 kept, the scripted provider's gpt-test, and a short prompt.
CREATE AD-RAW SACT-DRAFT-SIZE 7 + ALLOT  AD-RAW 7 + -8 AND CONSTANT AD
CREATE OPS-RAW 1031 ALLOT  OPS-RAW 7 + -8 AND CONSTANT OPS
VARIABLE OPS-U
: A-OPS  ( -- )
    AD SACT-DRAFT-INIT
    300000 AD SACT-D.TIME ! 4096 AD SACT-D.DISCLOSURE ! 16384 AD SACT-D.OUTPUT !
    S" org.akashic.agent.testing.scripted" AD SACT-D.PROVIDER SACT-D!
    S" gpt-test" AD SACT-D.MODEL SACT-D!
    S" Summarize the news." AD SACT-D.PROMPT SACT-D!
    AD OPS 1024 SACT-AGENT-ENCODE DROP OPS-U ! ;

\ Occurrence N of schedule bytes S in store bytes 3, handed over in RQ in
\ Practice 4 under permission bytes 6 at revision 1.
CREATE RQ-RAW 2063 ALLOT  RQ-RAW 7 + -8 AND CONSTANT RQ
: R-OCC  ( s n -- )
    >R
    S" Read the news" NIP S" daily at 09:00" NIP OPS-U @ SDSP-REQUEST-SIZE
        RQ SDSP-REQUEST-INIT
    SACT-AGENT-RUN RQ SDSP-R.ACTION ! SACT-SCHEMA RQ SDSP-R.SCHEMA !
    RQ SDSP-R.STORE 32 3 FILL RQ SDSP-R.SCHEDULE 32 ROT FILL
    1 RQ SDSP-R.REVISION ! RQ SDSP-R.TRIGGER-DIGEST 32 7 FILL
    S" Read the news" RQ SDSP-TAIL+ S" daily at 09:00" RQ SDSP-TAIL+
    OPS OPS-U @ RQ SDSP-TAIL+
    SACT-AGENT-RUN SACT-SCHEMA OPS OPS-U @ RQ SDSP-R.OPERANDS-DIGEST SACT-DIGEST
    RQ SDSP-R.PRACTICE 32 4 FILL
    SDSP-K-ON-TIME RQ SDSP-R.KIND !
    R> RQ SDSP-R.OCCURRENCE !
    RQ SDSP-R.STORE RQ SDSP-R.SCHEDULE RQ SDSP-R.OCCURRENCE @ RQ SDSP-R.KEY SDSP-KEY
    RQ SDSP-R.PERMISSION 32 6 FILL 1 RQ SDSP-R.PERMISSION-REVISION ! ;
: RQ.  ( -- ) RQ SDSP-REQUEST-U 0 ?DO RQ I + C@ . LOOP ;

\ Accepts RQ at NOW; RN is the run.
VARIABLE RN
: ACC  ( now -- status ) RQ SWAP AS ADST-ACCEPT SWAP RN ! ;
: HELLO  ( -- a u ) S" hello" ;
\ Sets RN's transcript.
: SAY  ( a u -- status ) RN @ AS ADST-TRANSCRIPT! ;
\ Ends RN at NOW with OUTCOME for REASON, keeping REPLY-U.
: END  ( outcome reason reply-u now -- status ) RN @ AS ADST-FINISH ;
: R0  ( -- run ) 0 AS ADST-NTH ;
: R1  ( -- run ) 1 AS ADST-NTH ;
\ Serial, phase, outcome, reason, Practice, permission, revision, whether
\ it was accepted and ended at T-NOW, reply bytes, whether its file keeps
\ its request, the title's and model's lengths, whether memory holds its
\ request, RQ's bytes, and the length of the transcript memory holds.
: RUN.  ( run -- )
    DUP ADST-R.SERIAL @ . DUP ADST-R.PHASE @ . DUP ADST-R.OUTCOME @ .
    DUP ADST-R.REASON @ . DUP ADST-R.PRACTICE C@ . DUP ADST-R.PERMISSION C@ .
    DUP ADST-R.REVISION @ . DUP ADST-R.ACCEPTED @ T-NOW = .
    DUP ADST-R.ENDED @ T-NOW = . DUP ADST-R.REPLY-U @ . DUP ADST-KEPT? .
    DUP ADST-TITLE$ NIP . DUP ADST-MODEL$ NIP .
    DUP ADST-R.REQUEST BSLOT$ RQ DUP SDSP-REQUEST-U COMPARE 0= .
    ADST-R.TRANSCRIPT BSLOT$ NIP . ;
\ Occurrence 1 accepted.
: A-ONE  ( -- ) A-FRESH A-OPS 1 1 R-OCC T-NOW ACC DROP ;
\ Occurrence N of schedule 1 accepted, told "hello", and ended completed.
: RUN-ONE  ( n -- )
    1 SWAP R-OCC T-NOW ACC DROP HELLO SAY DROP
    SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END DROP ;
\ Occurrence 1 ended with its transcript, and occurrence 2 in flight.  RQ
\ is occurrence 2's request, and RN its run.
: A-BASE  ( -- ) A-FRESH A-OPS 1 RUN-ONE 1 2 R-OCC T-NOW ACC DROP ;
\ Occurrences 1 to N, each run as RUN-ONE runs it.
: RUNS  ( n -- ) 1+ 1 ?DO I RUN-ONE LOOP ;
\ For each run: whether its file keeps its request and transcript.
: KEPT.  ( -- ) AS ADST-COUNT@ 0 ?DO I AS ADST-NTH ADST-KEPT? . LOOP ;
\ The bytes of transcript memory holds, over all the runs.
: HELD-U  ( -- u )
    0 AS ADST-COUNT@ 0 ?DO I AS ADST-NTH ADST-R.TRANSCRIPT BSLOT$ NIP + LOOP ;
\ The status and length of the copy of RUN's transcript the store gives,
\ which the caller frees.
: TR.  ( run -- ) AS ADST-TRANSCRIPT@ . DUP . DROP ?DUP IF FREE THEN ;
\ Transcripts of up to 4096 bytes, from BIG.
CREATE BIG 4096 ALLOT  BIG 4096 7 FILL
\ Occurrence N of schedule 1 accepted, told U of BIG's bytes, and ended.
: RUN-BIG  ( u n -- )
    1 SWAP R-OCC T-NOW ACC DROP BIG SWAP SAY DROP
    SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END DROP ;
\ Takes every block memory gives, largest first, as a chain through each
\ block's first cell; FEED gives them back.
VARIABLE HOGS
: STARVE  ( -- )
    0 HOGS !
    1099511627776 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE 0= IF HOGS @ OVER ! HOGS ! ELSE DROP 2/ THEN
    REPEAT DROP ;
: FEED  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
\ A volume with room for A-ROOM more bytes: a write that would grow a file
\ past them is refused for want of room, and a file removed gives its
\ bytes back.
VARIABLE A-ROOM  VARIABLE A-S1  VARIABLE A-S2
: T-ROOM-WRITE  ( buf len off inode vfs -- actual ior )
    2 PICK 4 PICK + 2 PICK IN.SIZE-LO @ - 0 MAX
    DUP A-ROOM @ > IF DROP 2DROP 2DROP DROP 0 VFS-E-NOSPC EXIT THEN
    NEGATE A-ROOM +! _VFS-RAM-WRITE ;
: T-ROOM-UNLINK  ( inode vfs -- ior ) OVER IN.SIZE-LO @ A-ROOM +! _VFS-RAM-UNLINK ;
: ROOM!  ( u -- )
    A-ROOM ! ['] T-ROOM-WRITE VFS-OP-WRITE T-OP!
    ['] T-ROOM-UNLINK VFS-OP-UNLINK T-OP! ;
\ The bytes the file of RUN takes.
: FILE-U  ( run -- u )
    _ADST-PAYLOAD-U AS _ADST.SPEC CREC-MEASURE THROW ;
"""

SUITE = NativeForth(("tui/applets/agent/storage/dispatch-store.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 4_000_000_000) -> list[list[int]]:
    output = forth.run(lines, max_steps).decode("latin-1")
    assert "??" not in output and "not found" not in output, output[-3000:]
    return [[int(token) for token in line.split()]
            for line in output.replace("\r", "").split("\n") if line.strip()]


def accepted(serial: int, *, now: bool = True) -> list[int]:
    """RUN.'s fields for a run in flight that memory holds whole."""
    return [serial, ACCEPTED, 0, 0, 4, 6, 1, -1 if now else 0, 0, 0, -1,
            len(TITLE), len(MODEL), -1, 0]


def ended(serial: int, outcome: int = COMPLETED, reason: int = R_NONE,
          reply: int = 5, *, kept: bool = True) -> list[int]:
    """RUN.'s fields for an ended run: its request and transcript on disk."""
    return [serial, ENDED, outcome, reason, 4, 6, 1, -1, -1, reply,
            -1 if kept else 0, len(TITLE), len(MODEL), 0, 0]


def test_lifecycle_and_its_refusals(forth):
    rows = run(forth, [
        "A-FRESH AS ADST-STATE@ . GEN . COUNT. A-FOLDER T-THERE? . "
        "AS ADST-IDENTITY RID-ZERO? . CR",
        "TV-PLACE A-FOLDER AS 1+ ADST-INIT . TV-PLACE A-FOLDER 0 ADST-INIT . "
        "TV-PLACE A-FOLDER AS ADST-INIT . 0 A-FOLDER AS ADST-INIT . CR",
        "AS ADST-OPEN . AS ADST-CLOSE . AS ADST-STATE@ . "
        "A-OPS 1 1 R-OCC T-NOW ACC . RN @ . RQ SDSP-R.KEY AS ADST-FIND . "
        "HELLO RQ AS ADST-TRANSCRIPT! . 1 0 0 0 RQ AS ADST-FINISH . "
        "T-NOW AS ADST-RECONCILE . . RQ AS ADST-TRANSCRIPT@ . 2DROP CR",
        # An empty path names no folder.
        "AS ADST-FINI . AS ADST-SIZE 0 FILL TV-PLACE A-FOLDER DROP 0 AS ADST-INIT . CR",
    ])
    assert rows == [
        [READY, 0, 0, 0, -1],
        [INVALID, INVALID, STATE, STATE],
        [STATE, OK, CLOSED, STATE, 0, 0, STATE, STATE, STATE, 0, STATE],
        [OK, INVALID],
    ]


def test_a_store_on_a_read_only_place_refuses_a_run_and_says_so(forth):
    """On a read-only place the store opens over no folder; a run cannot be
    recorded, and nothing reaches the disk."""

    rows = run(forth, [
        "A-FRESH AS ADST-FINI DROP AS ADST-SIZE 0 FILL "
        "TV-RO-PLACE A-FOLDER AS ADST-INIT . AS ADST-OPEN . COUNT. CR",
        "A-OPS 1 1 R-OCC T-NOW ACC . RN @ . COUNT. A-FOLDER T-THERE? . "
        "AS ADST-STATE@ . CR",
    ])
    assert rows == [[OK, OK, 0], [READ_ONLY, 0, 0, 0, READY]]


def test_accepting_a_run_and_its_replays(forth):
    rows = run(forth, [
        "A-FRESH A-OPS 1 1 R-OCC T-NOW ACC . RN @ RUN. GEN . COUNT. 1 R-PATH T-THERE? . CR",
        # The same hand-over again is the same run, unwritten.
        "T-NOW 1000 + ACC . RN @ R0 = . GEN . COUNT. CR",
        # Another request under the key conflicts, and changes nothing.
        "2 RQ SDSP-R.PERMISSION-REVISION ! T-NOW ACC . RN @ R0 = . "
        "R0 ADST-R.REVISION @ . GEN . COUNT. CR",
        # Another occurrence is another run, in a file of its own; with no
        # clock, its time is unknown.
        "1 2 R-OCC -1 ACC . RN @ RUN. GEN . COUNT. 2 R-PATH T-THERE? . CR",
        # Each is found by its key, and a cold start rebuilds the index.
        "RQ SDSP-R.KEY AS ADST-FIND R1 = . 1 1 R-OCC RQ SDSP-R.KEY AS ADST-FIND R0 = . "
        "KEY1 32 9 FILL KEY1 AS ADST-FIND . A-REOPEN . GEN . COUNT. "
        "RQ SDSP-R.KEY AS ADST-FIND R0 = . CR",
        # A run read back in flight holds its request again; a third run
        # takes the next serial.
        "R0 RUN. 1 3 R-OCC T-NOW ACC . RN @ ADST-R.SERIAL @ . 3 R-PATH T-THERE? . CR",
    ])
    assert rows[0] == [OK, *accepted(1), 1, 1, -1]
    assert rows[1] == [EXISTING, -1, 1, 1]
    assert rows[2] == [CONFLICT, -1, 1, 1, 1]
    assert rows[3] == [OK, *accepted(2, now=False), 2, 2, -1]
    assert rows[4] == [-1, -1, 0, OK, 0, 2, -1]
    assert rows[5] == [*accepted(1), OK, 3, -1]


def test_rids_and_digests_against_hashlib(forth):
    rows = run(forth, [
        "A-ONE AS ADST-IDENTITY B32. CR",
        "R0 ADST-R.RID B32. CR",
        "R0 ADST-R.KEY B32. CR",
        "R0 ADST-R.DIGEST B32. CR",
        "RQ. CR",
        "RQ R0 ADST-R.DIGEST ADST-DIGEST R0 ADST-R.DIGEST B32. CR",
    ])
    store, rid, key, digest, request, again = (bytes(b & 0xFF for b in row) for row in rows)
    assert any(store)
    assert key == hashlib.sha3_256(
        b"akashic.daybook.dispatch.v1" + bytes([3]) * 32 + bytes([1]) * 32
        + struct.pack("<Q", 1)).digest()
    assert rid == hashlib.sha3_256(
        b"akashic.agent.dispatch-run.v1" + store + bytes([4]) * 32 + key).digest()
    assert digest == hashlib.sha3_256(
        b"akashic.agent.dispatch-request.v1" + request).digest()
    assert again == digest


ACCEPT_REFUSALS = {
    "no occurrence kind": "0 RQ SDSP-R.KIND !",
    "occurrence zero": "0 RQ SDSP-R.OCCURRENCE !",
    "a key that is not the occurrence's": "RQ SDSP-R.KEY 32 9 FILL",
    "no Practice": "RQ SDSP-R.PRACTICE 32 0 FILL",
    "no permission": "RQ SDSP-R.PERMISSION 32 0 FILL",
    "permission revision zero": "0 RQ SDSP-R.PERMISSION-REVISION !",
    "a size that is not its own": "8 RQ SDSP-R.SIZE +!",
    "operands that are not the digest's": "1 RQ SDSP-R.OPERANDS-DIGEST +!",
    "a reminder": "SACT-REMINDER RQ SDSP-R.ACTION !",
}


def test_accept_refusals(forth):
    """Each refusal comes before any edit or write: over a store holding one
    run, nothing more is recorded."""

    lines = ["A-ONE"]
    for edit in ACCEPT_REFUSALS.values():
        lines.append(f"1 2 R-OCC {edit} T-NOW ACC . RN @ . COUNT. GEN . "
                     "2 R-PATH T-THERE? . CR")
    rows = run(forth, lines)
    assert rows == [[INVALID, 0, 1, 1, 0]] * len(ACCEPT_REFUSALS)


def test_a_transcript_and_an_end(forth):
    rows = run(forth, [
        "A-ONE HELLO SAY . R0 RUN. GEN . R0 TR. CR",
        # The end is written with the transcript, and memory lets both the
        # request and the transcript go.
        "SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END . R0 RUN. GEN . CR",
        # The transcript loads when it is asked for, as a copy its caller
        # owns.
        "R0 AS ADST-TRANSCRIPT@ . 2DUP HELLO COMPARE . DROP FREE CR",
        # A cold start finds the run ended, its transcript still on disk.
        "A-REOPEN . R0 RUN. R0 TR. CR",
    ])
    assert rows[0] == [OK, *accepted(1)[:-1], 5, 1, OK, 5]
    assert rows[1] == [OK, *ended(1), 2]
    assert rows[2] == [OK, 0]
    assert rows[3] == [OK, *ended(1), OK, 5]


def test_end_and_transcript_refusals(forth):
    rows = run(forth, [
        # An end the catalog does not pair, not started, a negative reply,
        # and a run that is not the store's are refused before any edit.
        "A-ONE SACT-O-COMPLETED SACT-R-TOOL 0 T-NOW END . "
        "SACT-O-NOT-STARTED SACT-R-RESTART 0 T-NOW END . "
        "SACT-O-COMPLETED SACT-R-NONE -1 T-NOW END . "
        "SACT-O-COMPLETED SACT-R-NONE 0 T-NOW RQ AS ADST-FINISH . "
        "HELLO RQ AS ADST-TRANSCRIPT! . -1 HELLO DROP SWAP SAY . "
        "R0 ADST-R.PHASE @ . GEN . CR",
        # An ended run takes neither an end nor a transcript.
        "SACT-O-COMPLETED SACT-R-NONE 0 T-NOW END . "
        "SACT-O-FAILED SACT-R-PROVIDER-ERROR 0 T-NOW END . HELLO SAY . "
        "R0 ADST-R.OUTCOME @ . GEN . CR",
    ])
    assert rows == [
        [INVALID, INVALID, INVALID, INVALID, INVALID, INVALID, ACCEPTED, 1],
        [OK, STATE, STATE, COMPLETED, 2],
    ]


ENDS = [
    (COMPLETED, R_NONE), (FAILED, R_PROVIDER_ERROR), (CANCELLED, R_USER),
    (EXPIRED, R_TIME), (STOPPED, R_TOOL), (BLOCKED_END, R_MODEL_UNAVAILABLE),
    (INDETERMINATE, R_INTERRUPTED), (CANCELLED, R_REVOKED),
]


def test_every_end_a_recorded_run_may_have(forth):
    lines = ["A-FRESH A-OPS"]
    for index, (outcome, reason) in enumerate(ENDS, start=1):
        lines.append(f"1 {index} R-OCC T-NOW ACC DROP {outcome} {reason} 0 T-NOW END . CR")
    lines.append("A-REOPEN . COUNT. CR")
    rows = run(forth, lines)
    assert rows[:-1] == [[OK]] * len(ENDS)
    assert rows[-1] == [OK, len(ENDS)]


def test_ended_runs_keep_their_files_whole_while_the_volume_has_room(forth):
    """No count holds runs back: each of 33 ended runs keeps its request and
    transcript in its file, and memory holds none of them."""

    rows = run(forth, [
        "A-FRESH A-OPS 33 RUNS COUNT. KEPT. CR",
        "HELD-U . A-REOPEN . COUNT. 32 AS ADST-NTH TR. CR",
    ])
    assert rows[0] == [33] + [-1] * 33
    assert rows[1] == [0, OK, 33, OK, 5]


def test_a_full_volume_lets_the_oldest_ended_runs_go_first(forth):
    """A write the volume has no room for, once its reclaim hooks freed what
    they could, rewrites the oldest ended runs' files with their rows alone,
    one at a time, until it fits."""

    rows = run(forth, [
        # Three runs ended with 3000 bytes of transcript each, and a fourth
        # in flight, told 3000 bytes more: the volume has room for one byte
        # less than its end's file.
        "A-FRESH A-OPS 3000 1 RUN-BIG 3000 2 RUN-BIG 3000 3 RUN-BIG "
        "1 4 R-OCC T-NOW ACC . BIG 3000 SAY . RN @ FILE-U 1- ROOM! "
        "SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END . KEPT. R0 TR. CR",
        # A new run the volume has room for one byte less of lets the next
        # oldest go.
        "T-OPS-RESET 1 5 R-OCC T-NOW ACC . RN @ FILE-U 1- ROOM! "
        "1 6 R-OCC T-NOW ACC . KEPT. CR",
        "T-OPS-RESET A-REOPEN . KEPT. 3 AS ADST-NTH TR. CR",
    ])
    assert rows[0] == [OK, OK, OK, 0, -1, -1, -1, OK, 0]
    assert rows[1] == [OK, OK, 0, 0, -1, -1, -1, -1]
    assert rows[2] == [OK, 0, 0, -1, -1, -1, -1, OK, 3000]


def test_with_no_room_even_to_let_a_run_go_a_write_is_full(forth):
    """A new run's file the volume has no room for, when the oldest ended
    run cannot be let go either, records nothing and says FULL; an end with
    no room leaves the run in flight with its transcript."""

    rows = run(forth, [
        "A-FRESH A-OPS 2 RUNS 1 3 R-OCC 1 ROOM! T-NOW ACC . RN @ . COUNT. "
        "3 R-PATH T-THERE? . KEPT. AS ADST-STATE@ . CR",
        "T-OPS-RESET T-NOW ACC . RN @ ADST-R.SERIAL @ . BIG 4096 SAY . "
        "1 ROOM! SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END . "
        "R0 ADST-R.PHASE @ . R1 ADST-R.PHASE @ . 2 AS ADST-NTH ADST-R.PHASE @ . "
        "2 AS ADST-NTH TR. KEPT. CR",
        "T-OPS-RESET SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END . "
        "2 AS ADST-NTH RUN. CR",
    ])
    assert rows[0] == [FULL, 0, 2, 0, -1, -1, READY]
    assert rows[1] == [OK, 3, OK, FULL, ENDED, ENDED, ACCEPTED, OK, 4096, -1, -1, -1]
    assert rows[2] == [OK, *ended(3)]


def test_memory_refusals_record_nothing(forth):
    rows = run(forth, [
        "A-ONE 1 2 R-OCC STARVE T-NOW ACC FEED . RN @ . COUNT. "
        "2 R-PATH T-THERE? . AS ADST-STATE@ . CR",
        "STARVE BIG 4096 R0 AS ADST-TRANSCRIPT! FEED . R0 TR. CR",
        "T-NOW ACC . COUNT. CR",
    ])
    assert rows == [
        [NOMEM, 0, 1, 0, READY],
        [NOMEM, OK, 0],
        [OK, 2],
    ]


def test_reconciling_runs_left_in_flight(forth):
    rows = run(forth, [
        # Run 1 ended, runs 2 and 3 in flight when the Agent stopped.
        "A-BASE HELLO SAY DROP 1 3 R-OCC T-NOW ACC DROP A-REOPEN . "
        "1 2 R-OCC R1 RUN. R1 TR. CR",
        "T-NOW AS ADST-RECONCILE . . GEN . R1 RUN. 2 AS ADST-NTH RUN. CR",
        # Nothing is in flight now, and nothing is written.
        "T-NOW AS ADST-RECONCILE . . GEN . A-REOPEN . R1 TR. CR",
    ])
    # A transcript is written with its run's end, so one told to a run in
    # flight is gone with the restart.
    assert rows[0] == [OK, *accepted(2), OK, 0]
    assert rows[1] == [OK, 2, 2, *ended(2, INDETERMINATE, R_INTERRUPTED, 0),
                       *ended(3, INDETERMINATE, R_INTERRUPTED, 0)]
    assert rows[2] == [OK, 0, 2, OK, OK, 0]


def test_a_runs_file(forth):
    """The store's identity, the run's row, then its title, model, request
    and transcript, each padded to a cell, in a checked record whose tag is
    the serial."""

    rows = run(forth, [
        "A-BASE 1 A-GET TBUF @ . TBUF 8 + @ . TBUF 24 + @ . TBUF 32 + @ . TLEN @ . CR",
        "RQ SDSP-REQUEST-U . TBUF 64 + AS ADST-IDENTITY RID= . "
        "TBUF 96 + @ . TBUF 104 + @ . TBUF 112 + @ . TBUF 320 + @ . CR",
        # The slots: offsets and lengths in the region.
        "TBUF 328 + @ . TBUF 336 + @ . TBUF 344 + @ . TBUF 352 + @ . "
        "TBUF 360 + @ . TBUF 368 + @ . TBUF 376 + @ . TBUF 384 + @ . CR",
        "TBUF 392 + TBUF 328 + @ + 13 S\" Read the news\" COMPARE . "
        "TBUF 392 + TBUF 344 + @ + 8 S\" gpt-test\" COMPARE . "
        "TBUF 392 + TBUF 376 + @ + 5 HELLO COMPARE . CR",
        # Run 2, in flight, keeps its request and an empty transcript.
        "2 A-GET TBUF 24 + @ . TBUF 104 + @ . TBUF 376 + @ . TBUF 384 + @ . "
        "TBUF 392 + TBUF 360 + @ + TBUF 368 + @ RQ DUP SDSP-REQUEST-U COMPARE . CR",
    ])
    magic = struct.unpack("<q", b"AKAGDRUN")[0]
    request_u = rows[1][0]
    padded = (request_u + 7) & ~7
    region = 16 + 8 + padded + 8
    assert rows[0] == [magic, 1, 1, 32 + 296 + region, 64 + 32 + 296 + region]
    # Serial 1, ended, the identity of the store, and the KEPT flag.
    assert rows[1] == [request_u, -1, 1, ENDED, COMPLETED, 1]
    assert rows[2] == [0, len(TITLE), 16, len(MODEL), 24, request_u, 24 + padded, 5]
    assert rows[3] == [0, 0, 0]
    assert rows[4] == [2, ACCEPTED, 0, 0, 0]


# Edits a write must refuse, made to A-BASE's run in flight, R1, before
# its end is written: each keeps the rest of the run consistent, so only
# the rule it names refuses it.
WRITE_REFUSALS = {
    "a RID its key does not give": "R1 ADST-R.RID DUP C@ 1 XOR SWAP C!",
    "serial zero": "0 R1 ADST-R.SERIAL !",
    "no digest": "R1 ADST-R.DIGEST 32 0 FILL",
    "no permission": "R1 ADST-R.PERMISSION 32 0 FILL",
    "revision zero": "0 R1 ADST-R.REVISION !",
    "a digest that is not its request's": "1 R1 ADST-R.DIGEST +!",
    "a permission that is not its request's": "R1 ADST-R.PERMISSION 32 7 FILL",
    "a revision that is not its request's": "2 R1 ADST-R.REVISION !",
    "accepted before the epoch": "-1 R1 ADST-R.ACCEPTED !",
    "a flag it does not know": "2 R1 ADST-R.FLAGS !",
    "not keeping its request in flight": "0 R1 ADST-R.FLAGS !",
    "a title that is not its request's": "S\" Other\" R1 ADST-R.TITLE BSLOT! DROP",
    "a model that is not its request's": "S\" other\" R1 ADST-R.MODEL BSLOT! DROP",
    "a request one byte short":
        "R1 ADST-R.REQUEST BSLOT$ 1- R1 ADST-R.REQUEST BSLOT! DROP",
    "in flight with an outcome": "SACT-O-COMPLETED R1 ADST-R.OUTCOME !",
}

WRITE_ACCEPTS = {
    "nothing changed": "",
    "accepted at an unknown time": "0 R1 ADST-R.ACCEPTED !",
    "a transcript": "HELLO R1 ADST-R.TRANSCRIPT BSLOT! DROP",
}


def test_a_write_checks_its_file_as_open_would(forth):
    """A refused write changes nothing on disk; an accepted one rewrites the
    run's file alone."""

    def rows_for(edits):
        lines = [
            f"A-BASE 1 A-FILE-SUM A-S1 ! 2 A-FILE-SUM A-S2 ! {edit} R1 AS _ADST-WRITE . "
            "AS ADST-STATE@ . 2 A-FILE-SUM A-S2 @ = . 1 A-FILE-SUM A-S1 @ = . CR"
            for edit in edits.values()
        ]
        rows = []
        for start in range(0, len(lines), 6):
            rows.extend(run(forth, lines[start:start + 6]))
        return rows

    refused = rows_for(WRITE_REFUSALS)
    assert refused == [[INVALID, READY, -1, -1]] * len(WRITE_REFUSALS), dict(
        zip(WRITE_REFUSALS, refused))
    accepted_rows = rows_for(WRITE_ACCEPTS)
    assert [row[:2] for row in accepted_rows] == [[OK, READY]] * len(WRITE_ACCEPTS)
    # Run 1's file is untouched by run 2's write.
    assert [row[3] for row in accepted_rows] == [-1] * len(WRITE_ACCEPTS)


# Damage on disk, each to run 1's file of A-BASE resealed unless it is the
# CRC itself, and each blocking the store at the next open.
DAMAGE = {
    "a bad CRC": ("1 A-GET TBUF 100 + DUP C@ 1 XOR SWAP C! 1 A-PUT", R_CORRUPT),
    "a truncated file": ("1 A-GET 40 TLEN ! 1 A-PUT", R_CORRUPT),
    "a newer format": ("1 A-GET 2 TBUF 8 + ! T-SEAL 1 A-PUT", R_FUTURE),
    "a tag that is not its name's": ("1 A-GET 7 TBUF 24 + ! T-SEAL 1 A-PUT", R_CORRUPT),
    "another store's identity": ("1 A-GET TBUF 64 + 32 9 FILL T-SEAL 1 A-PUT", R_CORRUPT),
    "a RID its key does not give":
        ("1 A-GET TBUF 128 + DUP C@ 1 XOR SWAP C! T-SEAL 1 A-PUT", R_CORRUPT),
    "an end the catalog does not pair":
        ("1 A-GET SACT-R-TOOL TBUF 120 + ! T-SEAL 1 A-PUT", R_CORRUPT),
    "a title out of place": ("1 A-GET 8 TBUF 328 + ! T-SEAL 1 A-PUT", R_CORRUPT),
    "run 2's file under run 1's name": ("2 A-GET 1 A-PUT", R_CORRUPT),
    "two files with one key":
        ("2 A-GET 3 TBUF 24 + ! 3 TBUF 96 + ! T-SEAL 3 A-PUT", R_CORRUPT),
}


def test_damage_on_disk_blocks_the_store(forth):
    """A file the store cannot trust blocks it instead of opening without
    the run, which would let a repeated hand-over start the run again."""

    lines = []
    for edit, _reason in DAMAGE.values():
        lines.append(f"A-BASE {edit} A-REOPEN . AS ADST-REASON@ . COUNT. "
                     "1 2 R-OCC T-NOW ACC . RQ SDSP-R.KEY AS ADST-FIND . CR")
    rows = []
    for start in range(0, len(lines), 5):
        rows.extend(run(forth, lines[start:start + 5]))
    assert rows == [[BLOCKED, reason, 0, BLOCKED, 0] for _edit, reason in DAMAGE.values()], (
        dict(zip(DAMAGE, rows)))


def test_names_that_are_not_runs_are_left_alone(forth):
    rows = run(forth, [
        "A-BASE 1 A-GET S\" /agent-runs/notes\" T-PUT-AT S\" /agent-runs/r01\" T-PUT-AT "
        "A-REOPEN . COUNT. CR",
    ])
    assert rows == [[OK, 2]]


def test_a_transcript_whose_file_changed_is_refused(forth):
    rows = run(forth, [
        # A reply size the index does not hold: a file that checks, but is
        # not the run the store knows.
        "A-BASE 1 A-GET 7 TBUF 312 + ! T-SEAL 1 A-PUT R0 TR. AS ADST-STATE@ . CR",
    ])
    assert rows == [[INVALID, 0, READY]]


def test_disk_faults(forth):
    rows = run(forth, [
        # A sync fault while accepting records nothing, and the store stays.
        "A-ONE 1 2 R-OCC 1 T-SYNC-N ! T-NOW ACC . RN @ . COUNT. "
        "2 R-PATH T-THERE? . AS ADST-STATE@ . T-OPS-RESET CR",
        # A sync fault while ending leaves the run in flight.
        "HELLO R0 AS ADST-TRANSCRIPT! DROP 1 T-SYNC-N ! "
        "SACT-O-COMPLETED SACT-R-NONE 5 T-NOW R0 AS ADST-FINISH . "
        "R0 ADST-R.PHASE @ . R0 TR. T-OPS-RESET CR",
        # A read fault at open blocks the store.
        "' T-FAIL-READ VFS-OP-READ T-OP! A-REOPEN . AS ADST-REASON@ . T-OPS-RESET CR",
        "A-REOPEN . COUNT. R0 ADST-R.PHASE @ . CR",
    ])
    assert rows[0] == [IO, 0, 1, 0, READY]
    assert rows[1] == [IO, ACCEPTED, OK, 5]
    assert rows[2] == [BLOCKED, R_IO]
    assert rows[3] == [OK, 1, ACCEPTED]


def test_a_replacement_cut_off_is_finished_or_undone_at_open(forth):
    """A fault at a replacement's commit point leaves the outcome unknown and
    blocks the store; the next open recovers whichever file survived, run
    1's file and every serial after the last."""

    rows = run(forth, [
        "A-ONE HELLO SAY DROP 5 T-SYNC-N ! "
        "SACT-O-COMPLETED SACT-R-NONE 5 T-NOW END . AS ADST-STATE@ . "
        "AS ADST-REASON@ . T-OPS-RESET CR",
        "A-REOPEN . COUNT. R0 ADST-R.PHASE @ . R0 TR. CR",
    ])
    assert rows[0] == [BLOCKED, BLOCKED_STATE, R_UNCERTAIN]
    # The new file had passed its commit point: the run ended, its
    # transcript with it.
    assert rows[1] == [OK, 1, ENDED, OK, 5]
