# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Real native shell snapshot validation, ownership and completed-draw lifecycle."""

import re

from toolchain.image.closure import dependency_order
from test_field_model import ROOT
from test_textarea import MEGAPAD_ROOT
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime


def _run(program, minimum=1):
    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=128 << 20, hbw_size=1 << 20),
        execution_backend="native",
    )
    runtime.evaluate((MEGAPAD_ROOT / "kdos.f").read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="shell-snapshot-init")
    for module in dependency_order(ROOT / "akashic", ("tui/shell-snapshot.f",)):
        source = (ROOT / "akashic" / module).read_text()
        source = "\n".join(line for line in source.splitlines()
                           if not line.strip().startswith(("REQUIRE ", "PROVIDED ")))
        runtime.evaluate(source.encode(), source_name=module, step_budget=30_000_000)
    runtime.drain_uart_output()
    try:
        runtime.evaluate(program.encode(), source_name="shell-snapshot-proof", step_budget=40_000_000)
    except Exception as error:
        raise AssertionError(runtime.uart_output.decode(errors="replace")[-16000:]) from error
    output = runtime.drain_uart_output().decode(errors="replace")
    summary = re.search(r"SHELL SNAP PASS\s+(\d+)\s+0", output)
    assert summary, (output[:3000], runtime.main_context.data.snapshot())
    assert int(summary.group(1)) >= minimum
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()


PRELUDE = r'''
VARIABLE _SS-N VARIABLE _SS-FAIL VARIABLE _SS-U VARIABLE _SS-E
CREATE _SS-MS 4103 ALLOT CREATE _SS-FS 4103 ALLOT CREATE _SS-OS 4103 ALLOT
: _SS-M _SS-MS 7 + -8 AND ; : _SS-F _SS-FS 7 + -8 AND ; : _SS-O _SS-OS 7 + -8 AND ;
: _SS-A 1 _SS-N +! 0= IF 1 _SS-FAIL +! ." SHELL SNAP ASSERT " _SS-N @ . CR THEN ;
: _SS-OK 0= _SS-A ;
: _SS-ENTRY ( index -- entry ) _SS-F SHM-ENTRY ;
: _SS-BUILD
    4096 4 _SS-M SHM-INIT _SS-A
    7 _SS-M SHM.OWNER-ID ! 9 _SS-M SHM.OWNER-GEN ! 1 _SS-M SHM.EPOCH !
    32 _SS-M SHM.WIDTH ! 12 _SS-M SHM.HEIGHT ! 4 _SS-M SHM.DIVIDER-COL !
    8 _SS-M SHM.END-COL !
    _SS-M SHM-APPEND DUP _SS-E !
    11 OVER SHME.KEY ! 1 OVER SHME.KIND ! 1 OVER SHME.FLAGS !
    10 OVER SHME.HEIGHT ! 20 OVER SHME.WIDTH !
    9 OVER SHME.CONTENT-H ! 19 OVER SHME.CONTENT-W !
    2 OVER SHME.OWNER-ID ! 3 OVER SHME.OWNER-GEN !
    11 OVER SHME.IDENTITY ! 11 SWAP SHME.ACTION !
    S" Editor" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.TITLE-OFF ! 6 _SS-E @ SHME.TITLE-U !
    _SS-M SHM-APPEND DUP _SS-E !
    11 OVER SHME.KEY ! 2 OVER SHME.KIND ! 1 OVER SHME.FLAGS !
    11 OVER SHME.ROW ! 1 OVER SHME.HEIGHT ! 4 OVER SHME.WIDTH !
    2 OVER SHME.OWNER-ID ! 3 OVER SHME.OWNER-GEN !
    11 OVER SHME.IDENTITY ! 11 SWAP SHME.ACTION !
    S" Edit" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.LABEL-OFF ! 4 _SS-E @ SHME.LABEL-U !
    S" Editor" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.TITLE-OFF ! 6 _SS-E @ SHME.TITLE-U !
    _SS-M SHM-APPEND DUP _SS-E !
    7 OVER SHME.KEY ! 3 OVER SHME.KIND ! 32 OVER SHME.FLAGS !
    11 OVER SHME.ROW ! 5 OVER SHME.COL ! 1 OVER SHME.HEIGHT ! 3 OVER SHME.WIDTH !
    7 OVER SHME.OWNER-ID ! 9 OVER SHME.OWNER-GEN !
    99 OVER SHME.IDENTITY ! 7 SWAP SHME.ACTION !
    S" Run" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.LABEL-OFF ! 3 _SS-E @ SHME.LABEL-U !
    S" Launch" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.TITLE-OFF ! 6 _SS-E @ SHME.TITLE-U !
    S" start" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.ACTION-OFF ! 5 _SS-E @ SHME.ACTION-U !
    _SS-M SHM-SEAL ;
: _SS-FREEZE
    _SS-M SHM.USED @ DUP _SS-U ! _SS-M _SS-F ROT MOVE
    _SS-U @ _SS-F SHM.CAPACITY ! ;
: _SS-VALID _SS-F _SS-U @ SHSN-FROZEN-VALIDATE ;
: _SS-BAD ( value address -- )
    DUP @ >R DUP >R ! _SS-VALID SHSN-S-INVALID = _SS-A R> R> SWAP ! ;
: _SS-DONE _SS-FAIL @ 0= IF ." SHELL SNAP PASS " ELSE ." SHELL SNAP FAIL " THEN
    _SS-N @ . _SS-FAIL @ . CR ;
'''


def test_shell_snapshot_full_closure_and_deep_frozen_contract():
    program = PRELUDE + r'''
0 0 SHSN-BANK-BYTES 192 = _SS-A
4 30 SHSN-BANK-BYTES 894 = _SS-A
-1 0 SHSN-BANK-BYTES 0= _SS-A
0 0x100000000 SHSN-BANK-BYTES 0= _SS-A
0xFFFFFFFF 0 SHSN-BANK-BYTES 0= _SS-A
_SS-BUILD _SS-FREEZE _SS-VALID _SS-OK
_SS-U @ 894 = _SS-A _SS-F SHM.COUNT @ 3 = _SS-A
0 _SS-ENTRY _SS-F SHME-TITLE$ S" Editor" STR-STR= _SS-A
1 _SS-ENTRY _SS-F SHME-LABEL$ S" Edit" STR-STR= _SS-A
2 _SS-ENTRY _SS-F SHME-ACTION$ S" start" STR-STR= _SS-A
2 _SS-F SHM.ABI _SS-BAD 4096 _SS-F SHM.CAPACITY _SS-BAD
893 _SS-F SHM.USED _SS-BAD 0 _SS-F SHM.READY _SS-BAD
0 _SS-F SHM.OWNER-ID _SS-BAD 0 _SS-F SHM.OWNER-GEN _SS-BAD 0 _SS-F SHM.EPOCH _SS-BAD
0 _SS-F SHM.WIDTH _SS-BAD 0x100000000 _SS-F SHM.HEIGHT _SS-BAD
4 _SS-F SHM.FLAGS _SS-BAD 1 _SS-F SHM.FLAGS _SS-BAD
32 _SS-F SHM.DIVIDER-COL _SS-BAD 7 _SS-F SHM.END-COL _SS-BAD
33 _SS-F SHM.END-COL _SS-BAD 5 _SS-F SHM.ENTRY-LIMIT _SS-BAD
5 _SS-F SHM.COUNT _SS-BAD 1 _SS-F 112 + _SS-BAD
1 3 _SS-ENTRY _SS-BAD
0 0 _SS-ENTRY SHME.KEY _SS-BAD 0 0 _SS-ENTRY SHME.OWNER-ID _SS-BAD
0 0 _SS-ENTRY SHME.HEIGHT _SS-BAD -1 0 _SS-ENTRY SHME.ROW _SS-BAD
33 0 _SS-ENTRY SHME.WIDTH _SS-BAD 2 0 _SS-ENTRY SHME.CONTENT-ROW _SS-BAD
12 0 _SS-ENTRY SHME.CONTENT-H _SS-BAD 21 0 _SS-ENTRY SHME.CONTENT-W _SS-BAD
4 0 _SS-ENTRY SHME.FLAGS _SS-BAD 12 0 _SS-ENTRY SHME.IDENTITY _SS-BAD
1 1 _SS-ENTRY SHME.KIND _SS-BAD 3 1 _SS-ENTRY SHME.FLAGS _SS-BAD
10 1 _SS-ENTRY SHME.ROW _SS-BAD 2 1 _SS-ENTRY SHME.HEIGHT _SS-BAD
5 1 _SS-ENTRY SHME.WIDTH _SS-BAD 1 1 _SS-ENTRY SHME.CONTENT-ROW _SS-BAD
3 2 _SS-ENTRY SHME.COL _SS-BAD 2 2 _SS-ENTRY SHME.OWNER-ID _SS-BAD
0 2 _SS-ENTRY SHME.IDENTITY _SS-BAD 0 2 _SS-ENTRY SHME.ACTION _SS-BAD
1 2 _SS-ENTRY SHME.FLAGS _SS-BAD
0 1 _SS-ENTRY SHME.LABEL-OFF _SS-BAD 3 1 _SS-ENTRY SHME.LABEL-U _SS-BAD
895 2 _SS-ENTRY SHME.ACTION-OFF _SS-BAD 4096 2 _SS-ENTRY SHME.ACTION-U _SS-BAD
: _SS-CONTROL
    1 _SS-ENTRY SHME.LABEL-OFF @ _SS-F + DUP C@ >R DUP 10 SWAP C!
    _SS-VALID SHSN-S-INVALID = _SS-A R> SWAP C! ; _SS-CONTROL
_SS-VALID _SS-OK
\ A signed overlay identity is the negative of its positive key.
9 0 _SS-ENTRY SHME.FLAGS ! -11 0 _SS-ENTRY SHME.IDENTITY ! -11 0 _SS-ENTRY SHME.ACTION !
_SS-VALID _SS-OK
\ Freeze remains independent of later ordinary-bank reuse.
_SS-M 4096 0 FILL _SS-VALID _SS-OK
_SS-F 1+ _SS-U @ SHSN-FROZEN-VALIDATE SHSN-S-INVALID = _SS-A
_SS-F _SS-U @ 1- SHSN-FROZEN-VALIDATE SHSN-S-INVALID = _SS-A
_SHSN-V-M SHM-HEADER-SIZE SHSN-FROZEN-VALIDATE SHSN-S-INVALID = _SS-A
_SS-DONE
'''
    _run(program, minimum=60)


def test_queries_prove_the_spans_only_with_every_frame_checks():
    """A query checks the record's identity and slots in both modes, and
    proves the record's and banks' spans only with every-frame checks, where
    a failed proof names the banks as damaged.  The callbacks, which write
    the banks, keep the full check."""
    source = (ROOT / "akashic/tui/shell-snapshot.f").read_text()

    def word(name):
        match = re.search(rf"(?ms)^: {re.escape(name)}(?=\s).*?;\s*$", source)
        assert match is not None, name
        return match.group(0)

    assert "REQUIRE check-mode.f" in source
    query = word("_SHSN-QUERY-VALID?")
    assert (query.index("_SHSN-NAMED?") < query.index("_SHSN-SLOTS?")
            < query.index("CHK-EVERY-FRAME? 0= IF DROP -1 EXIT THEN"))
    assert "SHSN-VALID? S\" the shell snapshot's banks\" CHK-NAME ;" in query
    named = word("_SHSN-NAMED?")
    for identity in ("_SHSN.MAGIC @ _SHSN-MAGIC <>", "_SHSN.SIZE @ SHSN-SIZE <>",
                     "_SHSN.SELF @ 2 PICK <>"):
        assert identity in named
    assert "MSPAN" not in named and "_SHSN-SPAN?" not in named
    for name in ("SHSN-SNAPSHOT-FOR@", "SHSN-RECT-CLEAR?"):
        body = word(name)
        assert "DUP _SHSN-QUERY-VALID? 0= IF" in body
        assert " SHSN-VALID?" not in body
    for name in ("_SHSN-HOST-CALL", "_SHSN-DRAW-CALL"):
        assert "DUP SHSN-VALID? 0= IF DROP 2DROP EXIT THEN" in word(name)


def test_shell_snapshot_completed_draw_lifecycle_and_owned_banks():
    program = PRELUDE + r'''
CREATE _ST-AS 4103 ALLOT CREATE _ST-BS 4103 ALLOT CREATE _ST-CS 167 ALLOT
CREATE _ST-HS AHOST-SIZE 7 + ALLOT CREATE _ST-DS COMP-DESC 7 + ALLOT
CREATE _ST-SLOT-BUF AHS-SIZE 7 + ALLOT
: _ST-SLOT _ST-SLOT-BUF 7 + -8 AND ;
VARIABLE _ST-CHILD VARIABLE _ST-RGN
: _ST-A _ST-AS 7 + -8 AND ; : _ST-B _ST-BS 7 + -8 AND ;
: _ST-C _ST-CS 7 + -8 AND ; : _ST-H _ST-HS 7 + -8 AND ;
: _ST-D _ST-DS 7 + -8 AND ;
VARIABLE _ST-I VARIABLE _ST-STATE VARIABLE _ST-SCREEN VARIABLE _ST-P VARIABLE _ST-U VARIABLE _ST-G
: _ST-BUILD
    _SS-BUILD
    _ST-I @ CINST.ID @ DUP _SS-M SHM.OWNER-ID ! 2 _SS-M SHM-ENTRY SHME.OWNER-ID !
    _ST-I @ CINST.GENERATION @ DUP _SS-M SHM.OWNER-GEN ! 2 _SS-M SHM-ENTRY SHME.OWNER-GEN !
    _ST-CHILD @ CINST.ID @ DUP 0 _SS-M SHM-ENTRY SHME.OWNER-ID ! 1 _SS-M SHM-ENTRY SHME.OWNER-ID !
    _ST-CHILD @ CINST.GENERATION @ DUP 0 _SS-M SHM-ENTRY SHME.OWNER-GEN ! 1 _SS-M SHM-ENTRY SHME.OWNER-GEN !
    _SS-M _ST-H AHOST-SHELL-MODEL! ;
: _ST-BEGIN ASHELL-DRAW-BEGIN _ASHELL-DRAW-OBSERVE _SS-OK ;
: _ST-STAGE _ST-H AHOST-SHELL-DRAW-COMPLETE _SS-OK ;
: _ST-END SCR-DRAW-COMPLETE ASHELL-DRAW-COMPLETE _ASHELL-DRAW-OBSERVE _SS-OK ;
: _ST-GET SCR-DRAW-GENERATION@ _ST-C SHSN-SNAPSHOT-FOR@ ;
: _ST-UNAVAILABLE _ST-GET SHSN-S-UNAVAILABLE = _SS-A 0= _SS-A 0= _SS-A ;
: _ST-GOOD _ST-GET _SS-OK _ST-U ! _ST-P !
    _ST-P @ _ST-U @ SHSN-FROZEN-VALIDATE _SS-OK ;
: _ST-OTHER 3DROP ;
: _ST-BAD-SOURCE ( value field -- )
    DUP @ >R DUP >R !
    _ST-C SHSN-VALID? 0= _SS-A
    _ST-GET SHSN-S-INVALID = _SS-A 0= _SS-A 0= _SS-A
    R> R> SWAP ! ;
: _ST-THROW _ST-BEGIN _ST-STAGE -77 THROW ;
32 12 SCR-NEW DUP _ST-SCREEN ! SCR-USE
_ST-D COMP-DESC-INIT 64 _ST-D COMP.STATE-SIZE !
_ST-D CINST-NEW _SS-OK DUP _ST-I ! _ASHELL-INST !
_ST-I @ CINST.STATE @ _ST-STATE !
_ST-H AHOST-INIT _ST-I @ _ST-H AHOST-CONTEXT!
_ST-D CINST-NEW _SS-OK _ST-CHILD !
0 0 9 19 RGN-NEW _ST-RGN !
_ST-SLOT AHS-SIZE 0 FILL _ST-CHILD @ _ST-SLOT AHS.INST !
_ST-RGN @ _ST-SLOT AHS.RGN ! 11 _ST-SLOT AHS.ID !
AHS-S-FOCUSED _ST-SLOT AHS.STATE ! _ST-SLOT _ST-H AHOST.HEAD !
_ST-SLOT _ST-H AHOST.FOCUS !
_ST-A 4096 90 FILL _ST-B 4096 91 FILL
_ST-A 4096 _ST-A 4096 _ST-C SHSN-INIT SHSN-S-INVALID = _SS-A
_ST-A C@ 90 = _SS-A
_ST-A 4096 _ST-B 4096 _ST-A SHSN-INIT SHSN-S-INVALID = _SS-A
_ST-A 4096 _SHSN-V-M 4096 _ST-C SHSN-INIT SHSN-S-INVALID = _SS-A
_ST-SCREEN @ _SCR-O-BACK + @ 4096 _ST-B 4096 _ST-C SHSN-INIT SHSN-S-INVALID = _SS-A
_ST-A 4096 _ST-B 4096 _ST-I @ SHSN-INIT SHSN-S-INVALID = _SS-A
_ST-I @ CINST.DESC @ _ST-D = _SS-A
_ST-A 4096 _ST-B 4096 _ST-C SHSN-INIT _SS-OK _ST-C SHSN-VALID? _SS-A
_SS-M 4096 _ST-C SHSN-SOURCE-STORAGE-DISJOINT? _SS-A
_ST-A 4096 _ST-C SHSN-SOURCE-STORAGE-DISJOINT? 0= _SS-A
_ST-C SHSN-SIZE _ST-C SHSN-SOURCE-STORAGE-DISJOINT? 0= _SS-A
_ST-C SHSN-INSTALL _SS-OK _ST-C SHSN-INSTALL _SS-OK
_ST-A 4096 _ST-B 4096 _ST-C SHSN-INIT SHSN-S-UNAVAILABLE = _SS-A
_ST-UNAVAILABLE _ST-BUILD
_ST-BEGIN _ST-UNAVAILABLE _ST-STAGE _ST-UNAVAILABLE
_SS-F _ST-C _SHSN.STAGED _ST-BAD-SOURCE
4097 _ST-C _SHSN.STAGED-U _ST-BAD-SOURCE
0 _ST-C _SHSN.STAGED-U _ST-BAD-SOURCE
_ST-C _SHSN.STAGED @ _ST-C _SHSN.ACTIVE _ST-BAD-SOURCE
0 _ST-C _SHSN.HOST _ST-BAD-SOURCE
_ST-END _ST-GOOD
_ST-P @ _ST-A = _SS-A _ST-U @ 894 = _SS-A
\ A publisher must protect the live ordinary graph, not just frozen A/B.
: _ST-LIVE? _ST-C SHSN-LIVE-STORAGE-DISJOINT? ;
_SS-O 4096 _ST-LIVE? _SS-A
_ST-A 4096 _ST-LIVE? 0= _SS-A _ST-B 4096 _ST-LIVE? 0= _SS-A
_ST-C SHSN-SIZE _ST-LIVE? 0= _SS-A
_SS-M 4095 + 1 _ST-LIVE? 0= _SS-A
_ST-H AHOST-SIZE 1- + 1 _ST-LIVE? 0= _SS-A
_ST-I @ COMP-INST 1- + 1 _ST-LIVE? 0= _SS-A
_ST-STATE @ 63 + 1 _ST-LIVE? 0= _SS-A
_ST-D COMP-DESC 1- + 1 _ST-LIVE? 0= _SS-A
_ST-SLOT AHS-SIZE 1- + 1 _ST-LIVE? 0= _SS-A
_ST-CHILD @ COMP-INST 1- + 1 _ST-LIVE? 0= _SS-A
_ST-CHILD @ CINST.STATE @ 63 + 1 _ST-LIVE? 0= _SS-A
_ST-RGN @ RGN-SIZE 1- + 1 _ST-LIVE? 0= _SS-A
_ST-SCREEN @ _SCR-O-BACK + @ 8 _ST-LIVE? 0= _SS-A
\ Each live owner the source's install-time check refuses a span for, the
\ live predicate refuses it for too, so a publisher needs no second check.
: _ST-COVERS ( a u -- ) 2DUP _SHSN-I-AUTHORITY? 0= _SS-A _ST-LIVE? 0= _SS-A ;
_ST-SCREEN @ _SCR-O-BACK + @ 8 _ST-COVERS
_ST-I @ COMP-INST 1- + 1 _ST-COVERS
_ST-D COMP-DESC 1- + 1 _ST-COVERS
_ST-STATE @ 63 + 1 _ST-COVERS
_SS-O 4096 _SHSN-I-AUTHORITY? _SS-A
\ Additional child descriptors, region parents, saved UCTX and UIDL spans.
CREATE _ST-APP APP-DESC ALLOT VARIABLE _ST-PARENT VARIABLE _ST-CONTEXT VARIABLE _ST-UIDL
_ST-APP APP-DESC-INIT _ST-D _ST-APP APP.COMP-DESC !
_ST-APP _ST-SLOT AHS.DESC !
_ST-APP APP-DESC 1- + 1 _ST-LIVE? 0= _SS-A
0 0 12 32 RGN-NEW DUP _ST-PARENT ! _ST-RGN @ _RGN-O-PARENT + !
_ST-PARENT @ RGN-SIZE 1- + 1 _ST-LIVE? 0= _SS-A
UCTX-TOTAL ALLOCATE _SS-OK DUP _ST-CONTEXT ! _ST-SLOT AHS.UCTX !
_ST-CONTEXT @ UCTX-TOTAL 1- + 1 _ST-LIVE? 0= _SS-A
_ASHELL-UIDL-FILE-MAX ALLOCATE _SS-OK DUP _ST-UIDL ! _ST-SLOT AHS.UIDL-BUF !
_ST-UIDL @ _ASHELL-UIDL-FILE-MAX 1- + 1 _ST-LIVE? 0= _SS-A
_SS-O 4096 _ST-LIVE? _SS-A
\ Cyclic live links have a finite proof bound and never gain authority.
_ST-SLOT _ST-SLOT AHS.NEXT ! _SS-O 4096 _ST-LIVE? 0= _SS-A
0 _ST-SLOT AHS.NEXT !
_ST-PARENT @ _ST-PARENT @ _RGN-O-PARENT + ! _SS-O 4096 _ST-LIVE? 0= _SS-A
0 _ST-PARENT @ _RGN-O-PARENT + !
0 _ST-RGN @ _RGN-O-PARENT + ! _ST-PARENT @ RGN-FREE
0 _ST-SLOT AHS.UCTX ! _ST-CONTEXT @ FREE
0 _ST-SLOT AHS.UIDL-BUF ! _ST-UIDL @ FREE
0 _ST-SLOT AHS.DESC !
\ Query/module aliases are refused before storing even private inputs.
123 _SHSN-LD-A ! _SHSN-LD-A 8 _ST-LIVE? 0= _SS-A _SHSN-LD-A @ 123 = _SS-A
0 _SHSN-LD-A ! 0 8 _ST-LIVE? 0= _SS-A -8 16 _ST-LIVE? 0= _SS-A
_SS-O -1 _ST-LIVE? 0= _SS-A _SS-O 4096 _ST-LIVE? _SS-A
_SHSN-LD-A @ _SHSN-LD-U @ OR _SHSN-LD-S @ OR 0= _SS-A
\ A public source pointer substitution must fail before its dereference.
: _ST-LIVE-HOST-BAD
    _ST-C _SHSN.HOST @ >R -4096 _ST-C _SHSN.HOST !
    _SS-O 4096 _ST-LIVE? 0= _SS-A R> _ST-C _SHSN.HOST ! ; _ST-LIVE-HOST-BAD
_ST-GOOD
SCR-DRAW-GENERATION@ _ST-G !
_ST-P @ _SS-F _ST-U @ MOVE _ST-U @ _SS-U !
\ Corrupt source metadata cannot substitute external valid native bytes.
_SS-F _ST-C _SHSN.ACTIVE _ST-BAD-SOURCE
4097 _ST-C _SHSN.USED _ST-BAD-SOURCE
127 _ST-C _SHSN.USED _ST-BAD-SOURCE
_SS-F _ST-C _SHSN.STAGED _ST-BAD-SOURCE
1 _ST-C _SHSN.STAGED-U _ST-BAD-SOURCE
-1 _ST-C _SHSN.OPEN _ST-BAD-SOURCE
0 _ST-C _SHSN.DRAW _ST-BAD-SOURCE
: _ST-HOST-CORRUPT
    _ST-C _SHSN.HOST @ >R _SS-M _ST-C _SHSN.HOST !
    _ST-UNAVAILABLE R> _ST-C _SHSN.HOST ! ; _ST-HOST-CORRUPT
_ST-GOOD
\ Later mutation of ordinary model text cannot change the owned completed bank.
88 _SS-M 864 + C! _ST-GOOD _ST-P @ 864 + C@ 69 = _SS-A
_ST-BUILD 2 _SS-M SHM.EPOCH !
_ST-BEGIN _ST-STAGE _ST-END _ST-GOOD _ST-P @ _ST-B = _SS-A
_ST-A _ST-U @ _SS-F _SS-U @ COMPARE 0= _SS-A
_ST-P @ SHM.EPOCH @ 2 = _SS-A
_ST-G @ _ST-C SHSN-SNAPSHOT-FOR@ SHSN-S-UNAVAILABLE = _SS-A 2DROP
\ Complete final-writer provenance is separate from valid model ownership.
0 0 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? _SS-OK _SS-A
: _ST-FOREGROUND 88 0 0 DRW-CHAR ;
' _ST-FOREGROUND DRW-OVERLAY
0 0 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? _SS-OK 0= _SS-A
0 2 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? _SS-OK _SS-A
11 31 2 2 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? SHSN-S-INVALID = _SS-A 0= _SS-A
\ A query proves the record and its banks are spans lying apart only with
\ every-frame checks on; in normal mode it checks the record's identity and
\ its slots.  The bank the completed draw does not use grows over the other.
: _ST-SPARE-U ( -- a )
    _ST-C _SHSN.ACTIVE @ _ST-A = IF _ST-C _SHSN.B-U ELSE _ST-C _SHSN.A-U THEN ;
8192 _ST-SPARE-U !
-1 CHK-EVERY-FRAME !
0 2 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? SHSN-S-INVALID = _SS-A 0= _SS-A
_ST-GET SHSN-S-INVALID = _SS-A 0= _SS-A 0= _SS-A
0 CHK-EVERY-FRAME !
0 2 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? _SS-OK _SS-A
0 0 1 1 SCR-DRAW-GENERATION@ _ST-C SHSN-RECT-CLEAR? _SS-OK 0= _SS-A
_ST-GOOD
0 _ST-C _SHSN.MAGIC _ST-BAD-SOURCE
0 _ST-C _SHSN.SIZE _ST-BAD-SOURCE
_ST-C 8 + _ST-C _SHSN.SELF _ST-BAD-SOURCE
4097 _ST-C _SHSN.USED _ST-BAD-SOURCE
0 _ST-C _SHSN.DRAW _ST-BAD-SOURCE
4096 _ST-SPARE-U !
_ST-GOOD
\ A resize or different screen cannot reuse the same numeric generation.
31 _ST-SCREEN @ _SCR-O-W + ! _ST-UNAVAILABLE
32 _ST-SCREEN @ _SCR-O-W + !
32 12 SCR-NEW DUP SCR-USE
SCR-DRAW-COMPLETE SCR-DRAW-COMPLETE _ST-UNAVAILABLE
SCR-FREE _ST-SCREEN @ SCR-USE
\ No completion on a failed root paint; an omitted host publication also fails.
' _ST-THROW CATCH -77 = _SS-A _ST-UNAVAILABLE
_ST-BEGIN _ST-END _ST-UNAVAILABLE
_ST-BEGIN _ST-STAGE _ST-STAGE _ST-END _ST-UNAVAILABLE
_ST-BEGIN _ST-STAGE _ST-END _ST-GOOD
\ Inactive-bank capacity refusal leaves both previously completed bytes intact.
_ST-BEGIN _ST-STAGE _ST-END _ST-GOOD
_ST-A _SS-F 4096 MOVE _ST-B _SS-O 4096 MOVE
_ST-C _SHSN.ACTIVE @ _ST-A = IF 893 _ST-C _SHSN.B-U ! ELSE 893 _ST-C _SHSN.A-U ! THEN
_ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
_ST-A 4096 _SS-F 4096 COMPARE 0= _SS-A
_ST-B 4096 _SS-O 4096 COMPARE 0= _SS-A
4096 _ST-C _SHSN.A-U ! 4096 _ST-C _SHSN.B-U !
\ A source bank overlapping borrowed root state is rejected before paint capture.
_ST-A _ST-I @ CINST.STATE ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
_ST-STATE @ _ST-I @ CINST.STATE !
_ST-BEGIN _ST-STAGE _ST-END _ST-GOOD
\ Capture resolves every pane/task against the live signed slot and owner.
0 _ST-H AHOST.FOCUS ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
_ST-SLOT _ST-H AHOST.FOCUS !
1 _ST-SLOT AHS.CLOSE-PHASE ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
0 _ST-SLOT AHS.CLOSE-PHASE !
AHS-S-MINIMIZED _ST-SLOT AHS.STATE ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
AHS-S-FOCUSED _ST-SLOT AHS.STATE !
8 _ST-RGN @ _RGN-O-H + ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
9 _ST-RGN @ _RGN-O-H + !
12 _ST-SLOT AHS.ID ! _ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
11 _ST-SLOT AHS.ID !
\ A rejected graph may alias the descriptor itself: BEGIN is private only.
_ST-C _SS-F SHSN-SIZE MOVE
_ST-CHILD @ CINST.STATE @ _ST-STATE ! _ST-C _ST-CHILD @ CINST.STATE !
_ST-BEGIN _ST-STAGE _ST-END _ST-UNAVAILABLE
_ST-C SHSN-SIZE _SS-F SHSN-SIZE COMPARE 0= _SS-A
_ST-STATE @ _ST-CHILD @ CINST.STATE !
_ST-BEGIN _ST-STAGE _ST-END _ST-GOOD
0 _ST-H AHOST-SHELL-MODEL! _ST-H AHOST-SHELL-DRAW-COMPLETE _SS-OK _ST-UNAVAILABLE
_ST-BUILD _ST-BEGIN _ST-STAGE _ST-END _ST-GOOD
\ Losing one observer revokes authority; uninstall preserves the new observer.
' _ST-OTHER 123 ASHELL-DRAW-OBSERVE! _ST-UNAVAILABLE
_ST-C SHSN-UNINSTALL _SS-OK
ASHELL-DRAW-OBSERVER@ 123 = _SS-A ' _ST-OTHER = _SS-A
AHOST-SHELL-OBSERVER@ OR 0= _SS-A
_ST-C SHSN-INSTALL SHSN-S-UNAVAILABLE = _SS-A
0 0 ASHELL-DRAW-OBSERVE! _ST-C SHSN-INSTALL _SS-OK
_ST-C SHSN-UNINSTALL _SS-OK _ST-UNAVAILABLE
AHOST-SHELL-OBSERVER@ OR ASHELL-DRAW-OBSERVER@ OR OR 0= _SS-A
0 _ASHELL-INST ! _ST-I @ CINST-FREE _ST-CHILD @ CINST-FREE
_ST-RGN @ RGN-FREE _ST-SCREEN @ SCR-FREE
_SS-DONE
'''
    _run(program, minimum=100)



def test_shell_root_observer_catch_preserves_actual_paint():
    program = PRELUDE + r'''
CREATE _AP-CD COMP-DESC ALLOT CREATE _AP-AD APP-DESC ALLOT
VARIABLE _AP-I VARIABLE _AP-S VARIABLE _AP-N VARIABLE _AP-PAINT-N
VARIABLE _AP-THROW VARIABLE _AP-G CREATE _AP-PHASES 64 ALLOT
: _AP-OBSERVER
    123 = _SS-A _AP-I @ = _SS-A
    _AP-PHASES _AP-N @ 8 * + ! 1 _AP-N +! -99 THROW ;
: _AP-PAINT
    _AP-I @ = _SS-A 1 _AP-PAINT-N +!
    65 0 0 DRW-CHAR _AP-THROW @ IF -77 THROW THEN ;
8 3 SCR-NEW DUP _AP-S ! SCR-USE
_AP-CD COMP-DESC-INIT _AP-CD CINST-NEW _SS-OK DUP _AP-I ! _ASHELL-INST !
_AP-AD APP-DESC-INIT _AP-CD _AP-AD APP.COMP-DESC !
' _AP-PAINT _AP-AD APP.PAINT-XT ! _AP-AD _ASHELL-DESC !
' _AP-OBSERVER 123 ASHELL-DRAW-OBSERVE!
ASHELL-DRAW-OBSERVER-IOR@ 0= _SS-A
-1 _ASHELL-DIRTY ! _ASHELL-PAINT
\\ A throwing observer is detached at once and its error kept; the paint
\\ still completes.
_AP-N @ 1 = _SS-A _AP-PAINT-N @ 1 = _SS-A
_AP-PHASES @ ASHELL-DRAW-BEGIN = _SS-A
ASHELL-DRAW-OBSERVER@ OR 0= _SS-A
ASHELL-DRAW-OBSERVER-IOR@ -99 = _SS-A
SCR-DRAW-GENERATION@ 1 = _SS-A
\\ The app's own paint throw still propagates, and no observer runs.
-1 _AP-THROW ! -1 _ASHELL-DIRTY !
' _ASHELL-PAINT CATCH -77 = _SS-A
_AP-N @ 1 = _SS-A _AP-PAINT-N @ 2 = _SS-A
SCR-DRAW-GENERATION@ 1 = _SS-A
0 _AP-THROW ! -1 _ASHELL-DIRTY ! _ASHELL-PAINT
_AP-N @ 1 = _SS-A SCR-DRAW-GENERATION@ 2 = _SS-A
\\ A reinstalled observer runs again.
' _AP-OBSERVER 123 ASHELL-DRAW-OBSERVE!
-1 _ASHELL-DIRTY ! _ASHELL-PAINT
_AP-N @ 2 = _SS-A _AP-PHASES 8 + @ ASHELL-DRAW-BEGIN = _SS-A
ASHELL-DRAW-OBSERVER@ OR 0= _SS-A
SCR-DRAW-GENERATION@ 3 = _SS-A
0 0 ASHELL-DRAW-OBSERVE!
0 _ASHELL-DESC ! 0 _ASHELL-INST ! _AP-I @ CINST-FREE _AP-S @ SCR-FREE
_SS-DONE
'''
    _run(program, minimum=25)


def test_shell_snapshot_signed_overlay_identity_and_empty_hidden_root():
    program = PRELUDE + r'''
: _SO-BASE
    4096 2 _SS-M SHM-INIT _SS-A
    7 _SS-M SHM.OWNER-ID ! 9 _SS-M SHM.OWNER-GEN ! 1 _SS-M SHM.EPOCH !
    32 _SS-M SHM.WIDTH ! 12 _SS-M SHM.HEIGHT ! ;
: _SO-PANE ( slot owner flags -- )
    >R >R >R _SS-M SHM-APPEND DUP _SS-E !
    SHM-K-PANE OVER SHME.KIND ! 2 OVER SHME.KEY !
    3 OVER SHME.HEIGHT ! 4 OVER SHME.WIDTH !
    3 OVER SHME.CONTENT-H ! 4 OVER SHME.CONTENT-W !
    9 OVER SHME.OWNER-GEN !
    R> DUP 2 PICK SHME.IDENTITY ! OVER SHME.ACTION !
    R> OVER SHME.OWNER-ID ! R> SWAP SHME.FLAGS ! ;
_SO-BASE 2 12 0 _SO-PANE -2 13 8 _SO-PANE _SS-M SHM-SEAL
_SS-FREEZE _SS-VALID _SS-OK
0 _SS-ENTRY SHME.KEY @ 1 _SS-ENTRY SHME.KEY @ = _SS-A
0 _SS-ENTRY SHME.IDENTITY @ 2 = _SS-A
1 _SS-ENTRY SHME.IDENTITY @ -2 = _SS-A
\ A positive display-key collision is valid only with exact lifecycle identity.
0 1 _SS-ENTRY SHME.FLAGS ! 2 1 _SS-ENTRY SHME.IDENTITY ! 2 1 _SS-ENTRY SHME.ACTION !
12 1 _SS-ENTRY SHME.OWNER-ID ! _SS-VALID SHSN-S-INVALID = _SS-A
\ Hidden prompt roots may contain panes, and never taskbar entries.
_SO-BASE 2 12 0 _SO-PANE 3 _SS-M SHM.FLAGS ! _SS-M SHM-SEAL
_SS-FREEZE _SS-VALID _SS-OK
1 _SS-F SHM.END-COL _SS-BAD 0 _SS-F SHM.DIVIDER-COL _SS-BAD
\ Full-frame/empty shell snapshots do not fabricate child panes or tasks.
_SO-BASE _SS-M SHM-SEAL _SS-FREEZE _SS-VALID _SS-OK
_SS-F SHM.COUNT @ 0= _SS-A _SS-U @ 528 = _SS-A
\ Two launchers share one catalog generation and root owner, but not keys.
: _SO-LAUNCH ( key col -- )
    >R >R _SS-M SHM-APPEND DUP _SS-E !
    SHM-K-LAUNCHER OVER SHME.KIND ! 11 OVER SHME.ROW !
    1 OVER SHME.HEIGHT ! 1 OVER SHME.WIDTH !
    7 OVER SHME.OWNER-ID ! 9 OVER SHME.OWNER-GEN ! 99 OVER SHME.IDENTITY !
    R> DUP 2 PICK SHME.KEY ! OVER SHME.ACTION ! R> SWAP SHME.COL !
    S" X" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.LABEL-OFF ! 1 _SS-E @ SHME.LABEL-U !
    S" app" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.ACTION-OFF ! 3 _SS-E @ SHME.ACTION-U ! ;
_SO-BASE 1 0 _SO-LAUNCH 2 2 _SO-LAUNCH 3 _SS-M SHM.END-COL ! _SS-M SHM-SEAL
_SS-FREEZE _SS-VALID _SS-OK
_SS-DONE
'''
    _run(program, minimum=20)


# Desk's own prompt on the hidden taskbar row: a model with one pane whose
# title leaves the text cursor off an eight-byte boundary, then the prompt's
# TEXT field "Ask:" "hi", one row as wide as the screen.
PROMPT_MODEL = PRELUDE + r'''
CREATE _SP-BS 47 ALLOT : _SP-B _SP-BS 7 + -8 AND ;
VARIABLE _SP-DST VARIABLE _SP-CAP VARIABLE _SP-OFF
: _SP-FIELD ( dst cap -- bytes status )
    _SP-B UFLD-BUILDER-INIT ?DUP IF 0 SWAP EXIT THEN
    1 UFLD-K-TEXT 3 32 1 7 0 _SP-B UFLD-BEGIN ?DUP IF 0 SWAP EXIT THEN
    0 1 1 4 0 6 1 26 _SP-B UFLD-SLOTS ?DUP IF 0 SWAP EXIT THEN
    S" Ask:" _SP-B UFLD-LABEL ?DUP IF 0 SWAP EXIT THEN
    S" hi" _SP-B UFLD-TEXT ?DUP IF 0 SWAP EXIT THEN
    _SP-B UFLD-FINISH ;
: _SP-BODY
    4096 4 _SS-M SHM-INIT _SS-A
    7 _SS-M SHM.OWNER-ID ! 9 _SS-M SHM.OWNER-GEN ! 1 _SS-M SHM.EPOCH !
    32 _SS-M SHM.WIDTH ! 12 _SS-M SHM.HEIGHT !
    SHM-F-TASKBAR-HIDDEN SHM-F-INPUT-BLOCKED OR _SS-M SHM.FLAGS !
    _SS-M SHM-APPEND DUP _SS-E !
    11 OVER SHME.KEY ! 1 OVER SHME.KIND ! 1 OVER SHME.FLAGS !
    10 OVER SHME.HEIGHT ! 20 OVER SHME.WIDTH !
    9 OVER SHME.CONTENT-H ! 19 OVER SHME.CONTENT-W !
    2 OVER SHME.OWNER-ID ! 3 OVER SHME.OWNER-GEN !
    11 OVER SHME.IDENTITY ! 11 SWAP SHME.ACTION !
    S" Editor" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.TITLE-OFF ! 6 _SS-E @ SHME.TITLE-U !
    _SS-M SHM-PROMPT-ROOM _SS-A _SP-CAP ! _SP-DST !
    _SP-DST @ _SP-CAP @ _SP-FIELD _SS-OK
    _SS-M SHM-PROMPT-TAKE _SS-A ;
: _SP-BUILD _SP-BODY _SS-M SHM-SEAL ;
\ A byte of the frozen copy changed, validated, and put back.
: _SP-BAD-BYTE ( value offset -- )
    _SS-F + DUP C@ >R TUCK C! _SS-VALID SHSN-S-INVALID = _SS-A R> SWAP C! ;
'''


def test_desks_prompt_is_a_text_field_after_every_string_of_its_model():
    program = PROMPT_MODEL + r'''
_SP-BUILD _SS-FREEZE _SS-VALID _SS-OK
\ The prompt follows the title at the next eight-byte boundary.
_SS-F SHM.PROMPT-OFF @ DUP _SP-OFF ! SHM-HEADER-SIZE 4 168 * + 6 + 7 + -8 AND = _SS-A
_SS-F SHM.PROMPT-U @ _SS-F SHM.PROMPT-OFF @ + _SS-U @ = _SS-A
_SS-F SHM-PROMPT@ DUP 0<> _SS-A OVER UFLD-BYTES@ = _SS-A
DUP UFLD-LABEL@ S" Ask:" STR-STR= _SS-A UFLD-TEXT@ S" hi" STR-STR= _SS-A
\ One prompt a build, and none once sealed.
_SS-M SHM-PROMPT-ROOM 0= _SS-A 2DROP
16 _SS-M SHM-PROMPT-TAKE 0= _SS-A
\ Only the hidden taskbar row holds it, its padding is zero, it is a TEXT
\ field 1..8 rows high as wide as the screen, and it ends the model.
0 _SS-F SHM.FLAGS _SS-BAD
1 _SP-OFF @ 1- _SP-BAD-BYTE
_SP-OFF @ 8 + _SS-F SHM.PROMPT-OFF _SS-BAD
_SS-F SHM.PROMPT-U @ 8 - _SS-F SHM.PROMPT-U _SS-BAD
31 _SS-F _SP-OFF @ + UFLD-WIDTH-OFFSET + _SS-BAD
0 _SS-F _SP-OFF @ + UFLD-HEIGHT-OFFSET + _SS-BAD
9 _SS-F _SP-OFF @ + UFLD-HEIGHT-OFFSET + _SS-BAD
1 _SS-F _SP-OFF @ + UFLD-KIND-OFFSET + _SS-BAD
_SS-VALID _SS-OK
\ A model without a prompt keeps both fields zero.
0 _SS-F SHM.PROMPT-U _SS-BAD
_SS-DONE
'''
    _run(program, minimum=20)


# The app shell's notice: "Saved" as a UDLG warning notice nine cells wide,
# its root on the bottom row at column 10, apart from the pane.
NOTICE_MODEL = PROMPT_MODEL + r"""
VARIABLE _SN-OFF
: _SN-SAVED S" Saved" ;
: _SN-NOTICE ( dst -- bytes )
    >R 5 1 9 1 UDLG-F-NOTICE 3 R@ UDLG-START
    0 2 1 5 R@ UDLG-MESSAGE-SLOT! _SN-SAVED R@ UDLG-LINE+ R> UDLG-BYTES@ ;
: _SN-TAKE ( row col -- )
    _SS-M SHM-NOTICE-ROOM _SS-A DROP _SN-NOTICE _SS-M SHM-NOTICE-TAKE _SS-A ;
"""


def test_the_app_shells_notice_follows_every_string_and_the_prompt():
    program = NOTICE_MODEL + r"""
\ After every string, in a model with no prompt.
_SS-BUILD 0 _SS-M SHM.READY !
11 10 _SN-TAKE _SS-M SHM-SEAL _SS-FREEZE _SS-VALID _SS-OK
_SS-F SHM.NOTICE-OFF @ DUP _SN-OFF ! SHM-HEADER-SIZE 4 168 * + 30 + 7 + -8 AND = _SS-A
_SS-F SHM.NOTICE-U @ _SN-OFF @ + _SS-U @ = _SS-A
_SS-F SHM.NOTICE-ROW @ 11 = _SS-A _SS-F SHM.NOTICE-COL @ 10 = _SS-A
_SS-F SHM-NOTICE@ DUP 0<> _SS-A OVER UDLG-BYTES@ = _SS-A
UDLG-MESSAGE@ _SN-SAVED STR-STR= _SS-A
\ One notice a build, none once sealed, and no prompt after it.
_SS-M SHM-NOTICE-ROOM 0= _SS-A 2DROP
0 _SS-M SHM.READY ! _SS-M SHM-NOTICE-ROOM 0= _SS-A 2DROP
_SS-M SHM-PROMPT-ROOM 0= _SS-A 2DROP
\ It sits at the next boundary with zero padding, is a notice, lies
\ inside the screen and apart from every pane, and ends the model.
_SN-OFF @ 8 + _SS-F SHM.NOTICE-OFF _SS-BAD
1 _SN-OFF @ 1- _SP-BAD-BYTE
0 _SS-F _SN-OFF @ + UDLG-FLAGS-OFFSET + _SS-BAD
24 _SS-F SHM.NOTICE-COL _SS-BAD
12 _SS-F SHM.NOTICE-ROW _SS-BAD
5 _SS-F SHM.NOTICE-ROW _SS-BAD
_SS-F SHM.NOTICE-U @ 8 - _SS-F SHM.NOTICE-U _SS-BAD
_SS-VALID _SS-OK
\ A model without a notice keeps its fields zero.
0 _SS-F SHM.NOTICE-U _SS-BAD
\ After Desk's prompt.
_SP-BODY 11 10 _SN-TAKE _SS-M SHM-SEAL _SS-FREEZE _SS-VALID _SS-OK
_SS-F SHM.PROMPT-OFF @ _SS-F SHM.PROMPT-U @ + 7 + -8 AND
    _SS-F SHM.NOTICE-OFF @ = _SS-A
_SS-F SHM.NOTICE-U @ _SS-F SHM.NOTICE-OFF @ + _SS-U @ = _SS-A
_SS-DONE
"""
    _run(program, minimum=24)


# Desk's status: "[Agent: ready]" as a USF fourteen cells wide, its label's
# slot the eight cells of "[Agent: ", on the bottom row at column 17, past
# the taskbar's entries and apart from the pane.
STATUS_MODEL = NOTICE_MODEL + r"""
VARIABLE _SF-OFF
: _SF-AGENT S" Agent" ; : _SF-READY S" ready" ;
: _SF-STATUS ( dst cap -- bytes )
    >R >R 1 14 8 0 USF-F-VISIBLE _SF-AGENT _SF-READY R> R> USF-INIT _SS-OK ;
: _SF-TAKE ( row col -- )
    _SS-M SHM-STATUS-ROOM _SS-A _SF-STATUS _SS-M SHM-STATUS-TAKE _SS-A ;
"""


def test_desks_status_follows_every_string_and_the_notice():
    program = STATUS_MODEL + r"""
\ After every string, in a model with no prompt or notice.
_SS-BUILD 0 _SS-M SHM.READY !
11 17 _SF-TAKE _SS-M SHM-SEAL _SS-FREEZE _SS-VALID _SS-OK
_SS-F SHM.STATUS-OFF @ DUP _SF-OFF ! SHM-HEADER-SIZE 4 168 * + 30 + 7 + -8 AND = _SS-A
_SS-F SHM.STATUS-U @ _SF-OFF @ + _SS-U @ = _SS-A
_SS-F SHM.STATUS-ROW @ 11 = _SS-A _SS-F SHM.STATUS-COL @ 17 = _SS-A
_SS-F SHM-STATUS@ DUP 0<> _SS-A OVER USF-BYTES@ = _SS-A
DUP USF-LABEL@ _SF-AGENT STR-STR= _SS-A USF-VALUE@ _SF-READY STR-STR= _SS-A
\ One status a build, none once sealed, and no prompt or notice after it.
_SS-M SHM-STATUS-ROOM 0= _SS-A 2DROP
0 _SS-M SHM.READY ! _SS-M SHM-STATUS-ROOM 0= _SS-A 2DROP
_SS-M SHM-NOTICE-ROOM 0= _SS-A 2DROP _SS-M SHM-PROMPT-ROOM 0= _SS-A 2DROP
\ It sits at the next boundary with zero padding, is visible, lies on the
\ taskbar's row past its entries and inside the screen, and ends the model.
_SF-OFF @ 8 + _SS-F SHM.STATUS-OFF _SS-BAD
1 _SF-OFF @ 1- _SP-BAD-BYTE
0 _SS-F _SF-OFF @ + USF-FLAGS-OFFSET + _SS-BAD
10 _SS-F SHM.STATUS-ROW _SS-BAD
7 _SS-F SHM.STATUS-COL _SS-BAD
19 _SS-F SHM.STATUS-COL _SS-BAD
_SS-F SHM.STATUS-U @ 8 - _SS-F SHM.STATUS-U _SS-BAD
_SS-VALID _SS-OK
\ A model without a status keeps its fields zero.
0 _SS-F SHM.STATUS-U _SS-BAD
\ After the notice.
_SS-BUILD 0 _SS-M SHM.READY ! 11 10 _SN-TAKE 11 17 _SF-TAKE
_SS-M SHM-SEAL _SS-FREEZE _SS-VALID _SS-OK
_SS-F SHM.NOTICE-OFF @ _SS-F SHM.NOTICE-U @ + 7 + -8 AND
    _SS-F SHM.STATUS-OFF @ = _SS-A
_SS-F SHM.STATUS-U @ _SS-F SHM.STATUS-OFF @ + _SS-U @ = _SS-A
\ The taskbar it lies on must show: none while Desk's prompt holds the row.
_SP-BODY 11 17 _SF-TAKE _SS-M SHM-SEAL _SS-FREEZE _SS-VALID SHSN-S-INVALID = _SS-A
_SS-DONE
"""
    _run(program, minimum=24)


def test_shell_snapshot_live_capture_accepts_negotiated_pane_insets():
    """Live SHSN host-observer capture admits ordinary panes whose outer-to-content
    margins match negotiated SCR-PANE-INSET-* / SCR-PANE-GAP-* metrics, while still
    refusing margins that exceed them or any non-zero margin on overlay panes."""
    program = PRELUDE + r'''
CREATE _SI-AS 4103 ALLOT CREATE _SI-BS 4103 ALLOT CREATE _SI-CS 167 ALLOT
CREATE _SI-HS AHOST-SIZE 7 + ALLOT CREATE _SI-DS COMP-DESC 7 + ALLOT
CREATE _SI-SLOT-BUF AHS-SIZE 7 + ALLOT
: _SI-SLOT _SI-SLOT-BUF 7 + -8 AND ;
: _SI-A _SI-AS 7 + -8 AND ; : _SI-B _SI-BS 7 + -8 AND ;
: _SI-C _SI-CS 7 + -8 AND ; : _SI-H _SI-HS 7 + -8 AND ;
: _SI-D _SI-DS 7 + -8 AND ;
VARIABLE _SI-I VARIABLE _SI-CHILD VARIABLE _SI-RGN VARIABLE _SI-SCREEN
: _SI-BEGIN ASHELL-DRAW-BEGIN _ASHELL-DRAW-OBSERVE _SS-OK ;
: _SI-STAGE _SI-H AHOST-SHELL-DRAW-COMPLETE _SS-OK ;
: _SI-END SCR-DRAW-COMPLETE ASHELL-DRAW-COMPLETE _ASHELL-DRAW-OBSERVE _SS-OK ;
: _SI-GET SCR-DRAW-GENERATION@ _SI-C SHSN-SNAPSHOT-FOR@ ;
: _SI-CAPTURE-OK _SI-BEGIN _SI-STAGE _SI-END _SI-GET _SS-OK 2DROP ;
: _SI-CAPTURE-FAIL _SI-BEGIN _SI-STAGE _SI-END _SI-GET SHSN-S-UNAVAILABLE = _SS-A 2DROP ;
: _SI-MODEL ( row col h w crow ccol ch cw overlay? -- )
    >R >R >R >R >R >R >R >R >R
    4096 2 _SS-M SHM-INIT _SS-A
    _SI-I @ CINST.ID @ _SS-M SHM.OWNER-ID !
    _SI-I @ CINST.GENERATION @ _SS-M SHM.OWNER-GEN !
    1 _SS-M SHM.EPOCH ! 32 _SS-M SHM.WIDTH ! 12 _SS-M SHM.HEIGHT !
    _SS-M SHM-APPEND _SS-E !
    SHM-K-PANE _SS-E @ SHME.KIND !
    11 _SS-E @ SHME.KEY !
    _SI-CHILD @ CINST.ID @ _SS-E @ SHME.OWNER-ID !
    _SI-CHILD @ CINST.GENERATION @ _SS-E @ SHME.OWNER-GEN !
    R> _SS-E @ SHME.ROW !
    R> _SS-E @ SHME.COL !
    R> _SS-E @ SHME.HEIGHT !
    R> _SS-E @ SHME.WIDTH !
    R> _SS-E @ SHME.CONTENT-ROW !
    R> _SS-E @ SHME.CONTENT-COL !
    R> _SS-E @ SHME.CONTENT-H !
    R> _SS-E @ SHME.CONTENT-W !
    R> IF
        SHM-F-SELECTED SHM-F-OVERLAY OR _SS-E @ SHME.FLAGS !
        -11 _SS-E @ SHME.IDENTITY ! -11 _SS-E @ SHME.ACTION !
    ELSE
        SHM-F-SELECTED _SS-E @ SHME.FLAGS !
        11 _SS-E @ SHME.IDENTITY ! 11 _SS-E @ SHME.ACTION !
    THEN
    S" Pad" _SS-M SHM-COPY$ _SS-A _SS-E @ SHME.TITLE-OFF ! 3 _SS-E @ SHME.TITLE-U !
    _SS-M SHM-SEAL
    _SS-M _SI-H AHOST-SHELL-MODEL! ;

32 12 SCR-NEW DUP _SI-SCREEN ! SCR-USE
_SI-D COMP-DESC-INIT 64 _SI-D COMP.STATE-SIZE !
_SI-D CINST-NEW _SS-OK DUP _SI-I ! _ASHELL-INST !
_SI-H AHOST-INIT _SI-I @ _SI-H AHOST-CONTEXT!
_SI-D CINST-NEW _SS-OK _SI-CHILD !
1 3 8 17 RGN-NEW _SI-RGN !
_SI-SLOT AHS-SIZE 0 FILL _SI-CHILD @ _SI-SLOT AHS.INST !
_SI-RGN @ _SI-SLOT AHS.RGN ! 11 _SI-SLOT AHS.ID !
AHS-S-FOCUSED _SI-SLOT AHS.STATE ! _SI-SLOT _SI-H AHOST.HEAD !
_SI-SLOT _SI-H AHOST.FOCUS !
_SI-A 4096 _SI-B 4096 _SI-C SHSN-INIT _SS-OK
_SI-C SHSN-INSTALL _SS-OK

\ Console layout metrics: inset=(l=3,t=1,r=0,b=1), gap=(3,2).
\ Outer=(0,0,10,20), Content=(1,3,8,17): top=1 left=3 bottom=1 right=0 -> accepted.
2 2 3 1 0 1 3 2 SCR-LAYOUT-METRICS! DROP
0 0 10 20 1 3 8 17 0 _SI-MODEL _SI-CAPTURE-OK

\ Exceeding negotiated right margin (right=1 when inset_r=0 and gap_cols=3) -> refused.
0 0 10 21 1 3 8 17 0 _SI-MODEL _SI-CAPTURE-FAIL

\ Exceeding negotiated bottom margin (bottom=2 when inset_b=1 and gap_rows=2) -> refused.
0 0 11 20 1 3 8 17 0 _SI-MODEL _SI-CAPTURE-FAIL

\ Print layout metrics: inset=(0,1,0,0), gap=(1,1) -> bottom/right allow +1 divider cell.
2 2 0 1 0 0 1 1 SCR-LAYOUT-METRICS! DROP
1 _SI-RGN @ _RGN-O-ROW + ! 0 _SI-RGN @ _RGN-O-COL + !
8 _SI-RGN @ _RGN-O-H + ! 19 _SI-RGN @ _RGN-O-W + !
0 0 10 20 1 0 8 19 0 _SI-MODEL _SI-CAPTURE-OK

\ Overlay panes never take outer inset margins, even with non-zero layout metrics.
2 2 3 1 0 1 3 2 SCR-LAYOUT-METRICS! DROP
1 _SI-RGN @ _RGN-O-ROW + ! 3 _SI-RGN @ _RGN-O-COL + !
8 _SI-RGN @ _RGN-O-H + ! 17 _SI-RGN @ _RGN-O-W + !
-11 _SI-SLOT AHS.ID ! -1 _SI-SLOT AHS.OVERLAY !
0 0 10 20 1 3 8 17 -1 _SI-MODEL _SI-CAPTURE-FAIL
1 3 8 17 1 3 8 17 -1 _SI-MODEL _SI-CAPTURE-OK

SCR-LAYOUT-RESET
_SI-C SHSN-UNINSTALL _SS-OK
0 _ASHELL-INST ! _SI-I @ CINST-FREE _SI-CHILD @ CINST-FREE
_SI-RGN @ RGN-FREE _SI-SCREEN @ SCR-FREE
_SS-DONE
'''
    _run(program, minimum=18)

